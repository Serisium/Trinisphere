# Quadlet unit types

Quadlet recognizes seven file extensions. Each generates a corresponding systemd `.service` (or `.target`-friendly) unit and maps to a Podman subcommand.

| Extension | Generates | Maps to | Default `Type=` | When to reach for it |
|-----------|-----------|---------|-----------------|----------------------|
| `.container` | `name.service` | `podman run` | `notify` | A long-running container. What every quadlet trinisphere ships is (the `equip` broker, the `dolt` substrate, the hello proof-of-life). |
| `.pod` | `name-pod.service` | `podman pod create` + member services | `forking` | Multiple containers sharing a network/IPC namespace. Not currently used in trinisphere. |
| `.volume` | `name-volume.service` | `podman volume create` | `oneshot` | A named Podman volume (lifecycle managed by systemd). **Avoid templating** — see template-units.md. |
| `.network` | `name-network.service` | `podman network create` | `oneshot` | Custom Podman networks. Not used in trinisphere: workers get no network at all, and agent communication is per-container mounted Unix domain sockets (ARCHITECTURE.md D7/D8). |
| `.image` | `name-image.service` | `podman pull` | `oneshot` | Pre-pull an image so a container start doesn't block on registry I/O. Not currently used in trinisphere. |
| `.kube` | `name.service` | `podman kube play` | `notify` | Kubernetes-style YAML deployments. Out of scope for trinisphere. |
| `.build` | `name-build.service` | `podman build` | `oneshot` | Build an image from a Containerfile at unit-start time. Not used; image is built upstream. |

## Section conventions

Each unit file has a Quadlet-owned section keyed by the type:

| Extension | Quadlet section |
|-----------|-----------------|
| `.container` | `[Container]` |
| `.pod` | `[Pod]` |
| `.volume` | `[Volume]` |
| `.network` | `[Network]` |
| `.image` | `[Image]` |
| `.kube` | `[Kube]` |
| `.build` | `[Build]` |

Standard systemd sections (`[Unit]`, `[Service]`, `[Install]`) are passed through to the generated unit untouched. So `[Service] Restart=on-failure` in a `.container` ends up verbatim in the generated `.service`.

## Decision rules for trinisphere

- **Infrastructure (`equip` broker, `dolt` substrate)** -> `.container`, non-templated, shipped in the image at `/etc/containers/systemd/users/` and enabled at boot via `[Install] WantedBy=default.target` (ARCHITECTURE.md D4).
- **Workers** -> **no quadlet at all.** Workers are ephemeral containers `equip` spawns through the podman API (ARCHITECTURE.md D4/D7). A worker only becomes a `.container` unit when the operator grants persistence and `equip` writes one into `~core/.config/containers/systemd/` (D10) — still non-templated, and never carrying `Secret=`, the podman socket, or network access (D7).
- **Per-worker storage** -> bind mounts set at spawn time through the podman API, not `.volume` units. (The templated-volume bug #25902 makes templated `.volume` units unusable anyway; bind mounts are simpler.)
- **Per-worker network** -> none, ever: a worker's only reachable surface is the Unix sockets `equip` mounts into it (ARCHITECTURE.md D7/D8). No `.network` unit needed anywhere.

## Sources

- `podman-systemd.unit(5)`: <https://docs.podman.io/en/latest/markdown/podman-systemd.unit.5.html>
- Arch manpage mirror: <https://man.archlinux.org/man/podman-systemd.unit.5.en>
- Red Hat overview: <https://www.redhat.com/en/blog/quadlet-podman>
