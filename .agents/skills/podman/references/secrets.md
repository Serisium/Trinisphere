# Podman secrets in trinisphere

ARCHITECTURE.md D7/D8 mandates that upstream API keys are podman secrets
mounted **into the `equip` broker only** — never baked into an image, never
given to a worker. Workers ask `equip` to *spend* keys over their broker
socket and never hold the values. This file covers the secret lifecycle and
the Quadlet integration for the equip quadlet.

## Why not env files

The legacy pattern — an `.env` file referenced from `EnvironmentFile=` — has
three failure modes that bit teams before Podman shipped first-class secrets:

1. The value lands in the process environment, which means it shows up in
   `podman inspect`, `ps -E`, and any crash dump.
2. Rotating the value requires editing a file the container already opened;
   the container keeps reading the old file descriptor until restart.
3. The file lives on disk somewhere the bootc image-managed layout doesn't
   know about, defeating the image-is-the-source-of-truth property of the
   bootc host (D4).

`podman secret` solves all three: secrets mount into a tmpfs at
`/run/secrets/<target>`, never enter the environment by default, and are
rotated atomically with `--replace`
(<https://docs.podman.io/en/latest/markdown/podman-secret.1.html>).

## CLI lifecycle

```
podman secret create <name> <file|->
podman secret create --replace <name> <file|->
podman secret ls
podman secret inspect <name>      # metadata only — never the value
podman secret exists <name>       # exit code, no output
podman secret rm <name>
```

To create from a string without a temp file:

```
printf '%s' "$TOKEN" | podman secret create equip-anthropic-key -
```

To create from an environment variable:

```
podman secret create --env equip-anthropic-key ANTHROPIC_API_KEY
```

Source: <https://docs.podman.io/en/latest/markdown/podman-secret-create.1.html>

## Storage

Rootless secrets live under `$XDG_DATA_HOME/containers/storage/secrets/`
(typically `~/.local/share/containers/storage/secrets/`). The default driver
is `file`, which stores the value read-protected (mode 0600) on disk under the
`core` user. The `pass` driver (GPG-encrypted) and `shell` driver (custom
script) exist but aren't used in trinisphere — the file driver is sufficient
because the secrets store is inside `core`'s home, which is exactly the
authority tier that already holds it (D7's tier table: `core` holds the
secrets store; `equip` holds the mounted keys).

Maximum size: **512 KiB**. Anthropic API keys, GitHub tokens, etc. are well
under this; do not abuse `podman secret` for blobs.

## Quadlet `Secret=` directive

In the equip quadlet (shipped in the image at
`/etc/containers/systemd/users/`, D4):

```ini
[Container]
Secret=equip-anthropic-key,type=mount,target=anthropic-key,mode=0400
Secret=equip-exa-key,type=mount,target=exa-key,mode=0400
```

Options on `Secret=`
(<https://docs.podman.io/en/latest/markdown/podman-systemd.unit.5.html>):

- `type=mount` — secret appears as a file (default; what we want).
- `type=env` — secret appears as an env var. **Avoid in trinisphere**; defeats
  the point.
- `target=<path-or-name>` — for mount: filename under `/run/secrets/`. Without
  a leading `/`, it's relative; with a leading `/`, it's an absolute path.
- `uid=`, `gid=`, `mode=` — ownership and permissions of the mounted file.
  Use `0400` so only the equip process can read it.

The directive is "equivalent to the Podman `--secret` option", so the same
semantics apply when debugging with `podman run --secret ...` outside the
quadlet.

**Never put a `Secret=` (or the equivalent API field) on a worker.** Workers
are model-bearing containers; the trust invariant (D7) forbids them any
credential. equip spends keys on a worker's behalf when the worker requests a
verb that needs one (D8).

## equip code pattern

equip reads each secret file once at startup and holds the value in memory:

```ts
import { readFileSync } from "node:fs";

const anthropicKey = readFileSync("/run/secrets/anthropic-key", "utf8").trim();
```

Do **not** re-read on every request — the tmpfs is fine but the discipline of
"load once at boot" matches how equip treats the rest of its configuration.
The value must never be echoed back over a broker socket: workers ask equip to
*spend* a key, not to read it (D8).

## Rotation

There is no rotation server. The operator rotates over `podman machine ssh`
(or the D3 SSH connection for bare metal):

```
printf '%s' "$NEW_TOKEN" | podman secret create --replace equip-anthropic-key -
systemctl --user restart trinisphere-equip.service
```

Per the docs, `--replace` "updates an existing secret without affecting
already-running containers; only newly created ones use the updated value"
(<https://docs.podman.io/en/latest/markdown/podman-secret-create.1.html>).
The restart is mandatory — the running container keeps the old mount. Workers
need no restart: they never held the value.

## What does **not** work

- `podman commit` and `podman save` deliberately drop secrets — they are not
  part of any image. This is good (no key leakage in the OS image) but means
  secrets must exist on the host before the equip quadlet starts. Creating
  them is a first-boot / operator bootstrap step.
- Secrets are **per-user**. Rootful and rootless secret stores are separate.
  Since trinisphere is rootless-only (D5), there's only one store and it's the
  `core` user's.
