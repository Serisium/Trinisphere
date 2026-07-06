# Podman REST API socket

The `equip` broker (ARCHITECTURE.md D5, D7) is the one container that talks to
this socket — it is bind-mounted into equip's container per the documented
"podman remote inside a container" pattern
(<https://www.redhat.com/en/blog/podman-inside-container>). equip spawns,
inspects, stops, and prunes worker containers through it. Workers never see it
(D7).

## Activation

The user-mode systemd unit `podman.socket` ships with the Podman package at
`/usr/lib/systemd/user/podman.socket`. The generic bootstrap is:

```
systemctl --user enable --now podman.socket
loginctl enable-linger <user>
```

In trinisphere **neither step is needed**: the machine-os base already runs
the rootless socket for `core` (it's the same socket Podman Desktop points at)
and linger is already enabled for `core`, so the user systemd instance starts
at boot and the socket exists before any quadlet starts (D5). Keep the
commands in mind only for diagnosing a bare-metal install (D3) where the base
image differs.

Source: <https://docs.podman.io/en/latest/markdown/podman-system-service.1.html>

## Path

For rootless mode the API listens at:

```
unix://$XDG_RUNTIME_DIR/podman/podman.sock
```

For the `core` user this expands to `/run/user/$(id -u core)/podman/podman.sock`.
The path is stable across logouts because linger keeps the user manager alive.
The equip quadlet bind-mounts this host path into the container; inside equip,
point the client at the mounted path (conventionally `/run/podman/podman.sock`,
matching the Red Hat pattern above).

The rootful socket — `/run/podman/podman.sock` on the host — is **not** used by
trinisphere. Nothing runs as root beyond what the stock machine-os already does
(D5).

## Two API layers

`podman.socket` exposes two HTTP APIs on the same Unix socket:

1. **Compat API** — Docker Engine wire format under `/v1.40/...`. Useful only
   for existing Docker clients; missing many Podman features.
2. **Libpod API** — Podman-native, richer responses, under
   `/v<version>/libpod/...`. **Use this for trinisphere.**

Reference: <https://docs.podman.io/en/latest/_static/api.html>

## Endpoints equip uses

Spawning a worker (an equip verb a worker may request but never perform, D7):

```
POST /v5.0.0/libpod/containers/create
POST /v5.0.0/libpod/containers/<name>/start
```

The create payload carries the D7/D8 worker shape: `UserNS=auto`, no network
(`Network=none`), resource limits, and exactly one bind mount for the worker's
broker socket (plus its dolt socket and workspace).

Inspecting a worker:

```
GET /v5.0.0/libpod/containers/<name>/json
```

Returns the same JSON shape as `podman inspect <name>`:

- `Id` (full container ID)
- `Name`
- `State.Status` — `running` / `exited` / `created` / `paused`
- `State.Running` (bool), `State.Pid`, `State.StartedAt`, `State.FinishedAt`
- `State.ExitCode`, `State.OOMKilled`, `State.Error`
- `RestartCount`
- `Config.Image`, `ImageName`
- `Mounts[]`, `NetworkSettings`, `HostConfig`

Listing workers (reconciliation pass):

```
GET /v5.0.0/libpod/containers/json?all=true&filters={"name":["<prefix>"]}
```

`filters` is a URL-encoded JSON object; the `name` filter is a substring
match. Worker names follow the hierarchical equip-assigned ids (D8), so a
common prefix selects a subtree.

Stopping and pruning:

```
POST   /v5.0.0/libpod/containers/<name>/stop
DELETE /v5.0.0/libpod/containers/<name>
```

Image pulls (see `image-management.md`):

```
POST /v5.0.0/libpod/images/pull?reference=<name>
```

For events (future use):

```
GET /v5.0.0/libpod/events?stream=true
```

Long-poll endpoint; returns NDJSON.

## Calling from Node.js

Generic client pattern — `undici` over a Unix socket:

```ts
import { Agent, request } from "undici";

const socketPath =
  process.env.CONTAINER_SOCK ?? "/run/podman/podman.sock"; // mounted into equip

const agent = new Agent({
  connect: { socketPath },
});

export async function inspectContainer(name: string) {
  const res = await request(
    `http://d/v5.0.0/libpod/containers/${encodeURIComponent(name)}/json`,
    { dispatcher: agent },
  );
  if (res.statusCode === 404) return null;
  if (res.statusCode !== 200) {
    throw new Error(`podman inspect failed: ${res.statusCode}`);
  }
  return res.body.json();
}
```

The host portion of the URL is irrelevant when `socketPath` is set — `http://d`
is the conventional placeholder.

`got` works too (`got.extend({ enableUnixSockets: true })`), as does the
built-in `node:http` with `socketPath` on the request options.

## Security model

Per the upstream docs: "The API grants full access to all Podman
functionality, and thus allows arbitrary code execution as the user running
the API, with no ability to limit or audit this access."
(<https://docs.podman.io/en/latest/markdown/podman-system-service.1.html>)

In trinisphere that user is `core`. Holding the socket is equivalent to
running arbitrary code as `core` — it is transitively core-equivalent, since
it can mount any path `core` reads, including the secrets store (D7). This is
exactly why the trust invariant confines it to `equip`, the one container with
no model: a worker that could reach the socket could spawn its own containers,
mount the host filesystem (within rootless limits), and mint authority the
grant system never gave it.

Enforcement is structural, not configuration: `equip` builds each worker's
mount list itself and only ever includes the worker's own Unix sockets and
workspace (D8) — the podman socket is simply never in the list. Reviewers
should treat any diff that adds it as a security finding.

## TCP / network exposure

Not used. trinisphere keeps the socket Unix-only; `equip` runs on the same
host as the socket. Remote management of a bare-metal install goes through
Podman's SSH connection mechanism — `podman system connection add trinisphere
ssh://core@<IP>` (D3,
<https://docs.podman.io/en/latest/markdown/podman-system-connection-add.1.html>)
— never a TCP listener on the API.
