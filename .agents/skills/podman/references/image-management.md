# Worker image management

Worker images are pulled and managed **at runtime through the podman API by
`equip`** (ARCHITECTURE.md D4, D7). The OS image ships no worker images — it
stays minimal, containing only the two structural quadlets (`equip`, `dolt`)
and static configuration. This replaces the v1 pattern of embedding a worker
tarball in the bootc image with `podman load`; images now live in `core`'s
ordinary rootless storage and are fetched or updated without a `bootc switch`.

## Runtime pulls through the API

`equip` holds the rootless podman socket (D5, D7), so image acquisition is an
API call, not a CLI invocation:

```
POST /v5.0.0/libpod/images/pull?reference=<name>
GET  /v5.0.0/libpod/images/<name>/exists
GET  /v5.0.0/libpod/images/json
```

Reference: <https://docs.podman.io/en/latest/_static/api.html>

The spawn path checks existence first and pulls on miss; a worker never pulls
its own image — like everything else touching podman, it's an `equip` action
(D7). Note that `equip` is the only container with network (D7), which is what
makes runtime registry pulls possible at all: workers run `Network=none` and
could not reach a registry even if they held the socket.

## Why not embed in the OS image

The v1 design baked a worker tarball into the bootc layer (`COPY` +
`podman load` in the Containerfile). That is dead: it tied every worker
release to a full OS image rebuild and `bootc switch`, bloated the host image,
and contradicts D4's rule that the OS image stays minimal while applications
live in containers managed at runtime. Worker images now version and update
independently of the host; only `equip` and `dolt` ride the OS image
lifecycle (D2).

`podman load` remains useful for development — side-loading a locally built
worker image into `core`'s storage over `podman machine ssh` without a
registry round-trip:

```
podman save --format oci-archive -o worker.tar localhost/worker:dev
podman load -i worker.tar
```

`load` reads a local tarball with layer information preserved; `pull` goes to
a registry over HTTPS
(<https://docs.podman.io/en/latest/markdown/podman-load.1.html>). Accepted
load formats: `docker-archive`, `oci-archive`, `docker-dir`/`oci-dir`
directories, and compressed variants. Prefer `oci-archive` — the open
standard, and what skopeo/sigstore tooling speaks.

## Storage layout

All images — pulled by equip or side-loaded — land in `core`'s rootless
storage under `~/.local/share/containers/storage/` (on the bootc host,
`/var/home/core/...`; see `rootless.md`). This is the same store Podman
Desktop displays, so every worker image is visible in its Images list.

```
podman info --format '{{.Store.GraphRoot}}'
```

Two generic facts worth knowing on image-mode hosts:

- **`containers-storage:` transport.** Once an image is in local storage it is
  addressable without a registry
  (<https://docs.podman.io/en/latest/markdown/containers-storage.5.html>).
  A `localhost/` prefix on a name tells Podman "this is not a registry name,
  look only in local storage" — that's why the local OS build is applied as
  `containers-storage:localhost/trinisphere-os:dev` (D2), and why a dev worker
  image tagged `localhost/...` will never trigger a surprise pull. Registry-
  qualified names (`ghcr.io/...`) may pull on cache miss.
- **Additional image stores.** `/etc/containers/storage.conf` can list
  read-only stores (`additionalimagestores = [...]`) that rootless users read
  without copying (<https://docs.podman.io/en/latest/markdown/podman.1.html>).
  Image-mode bases use this to expose system-store images to rootless users.
  trinisphere doesn't rely on it for workers — their images live directly in
  `core`'s writable store — but it explains images that show up in
  `podman images` without being pulled by `core`.

## Updating a worker image

Runtime concern, not an OS concern: `equip` pulls the new reference through
the API and subsequent spawns use it. Running workers are ephemeral (D4) — no
rolling restart machinery; they finish or are stopped, and replacements spawn
from the new image. No `bootc` involvement.

The host side (`equip` and `dolt` themselves, quadlet files, storage config)
updates atomically via the bootc image: rebuild, `podman machine os apply`
(D2) or `bootc upgrade` on bare metal (D3).

## Inspecting images

CLI (over `podman machine ssh`) or Podman Desktop:

```
podman images
podman image inspect <name>
podman image tree <name>
podman history <name>
```

API equivalents under `/v5.0.0/libpod/images/...`. `history` confirms a
deployed worker image's layers match what was published — useful for verifying
what a spawn will actually run
(<https://docs.podman.io/en/latest/markdown/podman-history.1.html>).
