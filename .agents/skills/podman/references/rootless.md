# Rootless Podman in trinisphere

All containers — `equip`, `dolt`, and every worker — run under the existing
`core` user's rootless podman on the machine-os based host (ARCHITECTURE.md
D5). Workers additionally run with `UserNS=auto`, so each worker gets its own
subordinate UID range on top of the rootless mapping (D7/D8). This file covers
the mechanics that make that work and the pitfalls specific to a bootc target.

## Why rootless

Per upstream: "Containers created by a non-root user are not visible to other
users and are not seen or managed by Podman running as root."
(<https://docs.podman.io/en/latest/markdown/podman.1.html>)

For trinisphere the practical wins:

- A worker compromise cannot escalate to root on the host without a separate
  kernel exploit; the rootless user namespace remaps every UID inside the
  container to a non-root subordinate UID outside.
- No daemon. Each `podman` invocation is a self-contained process; there's
  nothing to RCE that's already running as root. (The REST API service that
  `equip` talks to runs as `core`, not root — see `rest-api.md`.)
- bootc / image-mode hosts are happy with rootless because the writable state
  lives in `~/.local/share/containers/storage/` — under the user home, not
  under `/var/lib/containers` which is image-managed.

The machine-os base already sets all of this up for `core` — subordinate ID
ranges, the rootless socket, linger — which is precisely why D1/D5 derive from
it instead of re-creating it.

## subuid / subgid

Rootless mode requires a range of subordinate UIDs and GIDs in `/etc/subuid`
and `/etc/subgid`. Per the docs:

> When podman runs in rootless mode, a user namespace is automatically
> created for the user, defined in `/etc/subuid` and `/etc/subgid`.

The machine-os base ships `core` with ranges already provisioned; the
Containerfile does not need to add them. For a stripped bare-metal base (D3)
that lacks them, pre-populate at image build time:

```
RUN echo 'core:100000:65536' >> /etc/subuid && \
    echo 'core:100000:65536' >> /etc/subgid
```

Or, equivalently, with the `usermod` helper (works at runtime too):

```
sudo usermod --add-subuids 100000-165535 core
sudo usermod --add-subgids 100000-165535 core
```

**Critical warning** from the upstream docs: "Whitespace in any row of
`/etc/subuid` or `/etc/subgid`, including trailing blanks, may result in no
entry failures." If `podman run` reports `newuidmap: Target UID range is
empty`, check the file with `cat -A`.

The 65536 size is the practical minimum per user. Workers running
`UserNS=auto` carve their per-container ranges out of this space, so a range
that is too small caps how many isolated workers can run concurrently.

## User namespaces

Rootless containers use a user namespace to map the rootless user into a
"root-like" identity inside the container. The mapping uses
`/usr/bin/newuidmap` and `/usr/bin/newgidmap`, both of which need their
`cap_setuid` / `cap_setgid` file capabilities intact. On the stock machine-os
base they are; if a security policy strips file capabilities, rootless breaks.

Verify mapping for a running container:

```
podman top <name> huser user
```

### `UserNS=auto` for workers

Workers are spawned with `--userns=auto` (the `UserNS=auto` field on the
libpod create call), which allocates each container a unique, non-overlapping
subordinate range
(<https://docs.podman.io/en/latest/markdown/podman-run.1.html#userns-mode>).
In rootless mode these auto ranges are subdivided from `core`'s own subuid
space. Two consequences trinisphere relies on (D7/D8):

- Worker-to-worker isolation is UID-level, not just namespace-level: two
  workers share no host UIDs.
- Each worker's unique range makes `SO_PEERCRED` on its broker socket a free
  cross-check of the socket-is-identity scheme.

## Storage driver

The default rootless driver is **`overlay`** on kernel 5.12.9+ (every modern
Fedora-derived bootc base qualifies). Older kernels fall back to
`fuse-overlayfs`, which is slower and has different semantics — trinisphere
assumes native overlay.

Verify:

```
podman info --format '{{.Store.GraphDriverName}}'
```

If this returns `vfs`, something is misconfigured (no userns, missing kernel
support, or storage on NFS — see below).

## Storage location

Rootless images and layers live under `XDG_DATA_HOME` or the default
`~/.local/share/containers/storage/`. The bootc image itself is read-only;
this writable area is in `core`'s home (`/var/home/core`), which bootc maps
onto the host's persistent partition. It survives `bootc switch` /
`bootc upgrade` — as do the operator-granted persistence quadlets `equip`
writes next to it in `~core/.config/containers/systemd/` (D10).

`podman info --format '{{.Store.GraphRoot}}'` confirms the path.

## Common pitfalls

### `permission denied` on bind mounts

Rootless containers can only read host paths the unprivileged `core` user can
read. On top of that, a worker's `UserNS=auto` range does not include `core`'s
own UID, so a bind-mounted path owned by `core` appears as `nobody:nobody`
inside the worker and writes fail. Fixes: the `:U` volume option (chowns the
mount to the container's mapping) or pre-chowning into the worker's range.
`equip` must account for this when it mounts a worker's workspace and sockets
(D8).

### NFS / network filesystems

Per upstream: "NFS and other distributed file systems are not supported when
running in rootless mode as these file systems do not understand user
namespace." Don't put `~/.local/share/containers/` on NFS. The bootc bases
put `/var/home` on a local filesystem by default, which is fine.

### `newuidmap: write to uid_map failed: Operation not permitted`

Almost always a missing or zero-length `/etc/subuid` / `/etc/subgid` entry
for `core`. Double-check with `grep ^core: /etc/sub{uid,gid}`.

### `cannot find newuidmap`

`shadow-utils` is missing. The machine-os base includes it, but a stripped
custom base might not. Don't strip it.

### Storage corrupted across host UID changes

If the host UID of `core` ever changes (don't), run `podman system migrate`
to fix up the user namespace mappings on existing layers
(<https://github.com/containers/podman/blob/main/docs/tutorials/rootless_tutorial.md>).

## What rootless does not protect against

Rootless podman is a privilege-reduction measure, not the trust boundary.
The boundary in trinisphere is D7's invariant: no model-bearing container
holds secrets, the podman socket, or network. Specifically:

- A worker that escapes its container lands as an unprivileged subordinate
  UID from its `UserNS=auto` range — not as `core`, and not as root. But the
  podman socket, if it were reachable, is transitively core-equivalent (it can
  mount anything `core` reads, including the secrets store) — which is why the
  socket lives only in `equip` and worker authority is only ever broker verbs
  over the mounted Unix sockets (D7/D8).
- Workers have `Network=none`; exfiltration and callback paths are removed at
  spawn, not filtered later (D7).
- Kernel-level confinement (seccomp, SELinux) layers on top via Podman's
  default profiles. The bootc base ships SELinux in enforcing mode; do not
  disable it.
