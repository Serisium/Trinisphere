---
name: podman
description: Use this skill for Podman concerns in trinisphere — rootless container runtime under the `core` user (subuid/subgid, user namespaces, UserNS=auto), the Podman REST API socket bind-mounted into the `equip` broker (libpod endpoints, podman.socket activation, socket path), managing upstream API keys with `podman secret` and the Quadlet `Secret=` directive (mounted into equip only), pulling and managing worker images at runtime through the podman API, image storage layout (`containers-storage:` transport, graph root), and reading container state with `podman inspect` or `GET /libpod/containers/<name>/json`. Trigger when work involves the Podman socket, libpod API, secret lifecycle, image pulls or storage, rootless/userns errors (`newuidmap`, `permission denied`), or container metadata inspection.
---

# Podman in trinisphere

Podman is the container runtime for the entire system (ARCHITECTURE.md D4/D5):
everything runs as containers under the existing `core` user's rootless podman
on the machine-os based host. Exactly one container — the `equip` broker —
gets the rootless podman socket bind-mounted and drives the REST API to spawn
and manage sibling worker containers (D5, D7). Workers never see the socket.

## Decision tree

| Task                                                        | Read                             |
| ----------------------------------------------------------- | -------------------------------- |
| Talk to the Podman REST socket from `equip`                 | `references/rest-api.md`         |
| Create or rotate an upstream API key `equip` holds          | `references/secrets.md`          |
| Diagnose `permission denied` / `newuidmap` / userns errors  | `references/rootless.md`         |
| Pull or manage worker images at runtime                     | `references/image-management.md` |

## Project-specific conventions

### Authority boundary (ARCHITECTURE.md D7)

The most important Podman invariant in trinisphere: **workers MUST NOT have
access to the podman socket.** The socket is transitively core-equivalent — it
can mount any path `core` reads, including the secrets store — so it may never
live alongside a model. `equip` is the only container that holds it, via the
documented "podman remote inside a container" pattern
(<https://www.redhat.com/en/blog/podman-inside-container>). Spawning a worker
is an `equip` verb a worker may *request* but never perform. Reject any change
that mounts the socket (or a `Secret=`) into a worker.

### equip → Podman over the REST socket (D5, D7)

`equip` reaches podman through the **rootless user socket**
`unix://$XDG_RUNTIME_DIR/podman/podman.sock`, bind-mounted into its container.
The machine-os base already runs this socket for `core` (Podman Desktop points
at it) and linger is already enabled, so no `systemctl --user enable` or
`loginctl enable-linger` bootstrap is needed (D5). Use libpod endpoints — they
are richer than the Docker-compat layer:

```
GET  /v5.0.0/libpod/containers/<name>/json
POST /v5.0.0/libpod/containers/create
```

Workers are plain API-spawned containers — `UserNS=auto`, `Network=none`,
exactly one per-worker Unix socket mounted in (D7/D8) — not systemd units.
`equip` creates, inspects, stops, and prunes them entirely through the API.
See `references/rest-api.md`.

### Secrets pattern (D7/D8)

Upstream API keys are podman secrets mounted **into `equip` only**. The equip
quadlet references them with `Secret=<name>,type=mount,...`; the value never
enters the environment or journald. Workers never hold credentials — they ask
`equip` to *spend* keys over their broker socket. There is no rotation server:
the operator rotates with `podman secret create --replace` plus a restart of
the equip service. See `references/secrets.md`.

### Worker images at runtime (D4)

Worker images are **not** baked into the OS image. `equip` pulls and manages
them at runtime through the podman API; the OS image ships only the two
structural quadlets, `equip` and `dolt` (D4, D11). See
`references/image-management.md`.

### What Quadlet does with Podman

Quadlet is a systemd generator: at `daemon-reload` it reads `.container` files
and writes `.service` units wrapping `podman run`
(<https://docs.podman.io/en/latest/markdown/podman-systemd.unit.5.html>). In
trinisphere only `equip` and `dolt` are quadlets, shipped in the image at
`/etc/containers/systemd/users/` (D4). The one runtime exception: an
operator-granted **persistence** quadlet that `equip` writes into
`~core/.config/containers/systemd/` (D10). Workers are otherwise never
quadlets — no template units, no `systemctl --user` from inside a container.

## Common pitfalls

- Adding socket-activation or linger bootstrap steps — the machine-os base
  already runs the socket for `core` with linger enabled (D5).
- Bind-mounting the podman socket or a secret into a worker — never (D7).
- Rotating a secret without `--replace` plus an equip restart — the running
  container keeps the old mounted value.
- Writing Quadlet template units for workers — dead v1 pattern; workers are
  API-spawned by `equip` (D4/D7).
