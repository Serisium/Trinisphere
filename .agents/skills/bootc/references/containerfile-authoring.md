# Containerfile authoring rules for bootc images

This is the reference for what may and may not appear in the trinisphere bootc Containerfile (the file at the repo root — the whole OS build, ARCHITECTURE.md §3). It derives `FROM quay.io/podman/machine-os:5.8` (ARCHITECTURE.md D1) and stays deliberately tiny: copy quadlets into `/etc/containers/systemd/users/`, stamp a release file, `RUN bootc container lint`. Everything else runs as containers managed at runtime (ARCHITECTURE.md D4). bootc images are OCI images that *also* boot a kernel and run systemd as PID 1. Most normal Containerfile syntax works; the constraints come from how bootc/ostree lay out the running system.

## Filesystem zones at runtime

bootc with composefs presents `/` as read-only. The deployment root is a chroot below `/sysroot`. Mutability splits like this:

| Path | Mutable at runtime? | Updated by `bootc upgrade`? | Notes |
|---|---|---|---|
| `/usr` | no | yes | All OS content. Put binaries, libraries, systemd units, drop-ins here. |
| `/opt` | no by default | yes | Third-party apps. State overlays available, see ostree-state-overlay. |
| `/etc` | yes | yes (3-way merge) | Local edits preserved unless they conflict. Prefer `*.d/` drop-ins. |
| `/var` | yes | **no** — VOLUME semantics | Image `/var` is unpacked on initial install only. Use `tmpfiles.d` for runtime dirs. |
| `/home` | yes | no | Treated like `/var`. |
| `/run`, `/tmp` | yes (tmpfs) | n/a | Recreated on boot; populate via `tmpfiles.d`. |

`/usr/etc` is an internal implementation detail — never write there directly.

## Rules

### DO

- Keep the image minimal: quadlet files plus static configuration. Nothing is installed on the host beyond that — no Node.js, no packages, no users (ARCHITECTURE.md D4). `RUN dnf install -y <pkgs> && dnf clean all` works technically, but any addition must be justified against D4.
- Use `/etc/containers/systemd/users/*.container` (also `*.kube`, `*.volume`) for rootless user quadlets. On machine-os, quadlets under `users/` are instantiated for every linger-enabled user — exactly `core` (ARCHITECTURE.md D5). The generator runs at boot and emits transient systemd user units. Rootful system quadlets would go in `/etc/containers/systemd/`, but trinisphere ships none (ARCHITECTURE.md D5).
- Drop system-level systemd units in `/usr/lib/systemd/system/` and `RUN systemctl enable <unit>` if one is ever needed.
- Use `tmpfiles.d` (`/etc/tmpfiles.d/` or `/usr/lib/tmpfiles.d/`) to declare runtime-needed directories with correct ownership.
- Put data that is read-only at runtime under `/usr/share/...` or `/usr/lib/...` (the release stamp lives at `/usr/lib/trinisphere-release`).
- Run `bootc container lint` as the final `RUN` step. As of bootc 1.1.6+ it warns about missing tmpfiles.d entries, bad `/var` content, and similar.

### DON'T

- Do not embed worker container images in the OS image (no `RUN podman pull`, no `COPY` + `podman load` tarballs). Nesting OCI content during build causes whiteout-file conflicts, and it is the wrong layer anyway: worker images are pulled and managed at runtime by `equip` via the podman API into `core`'s rootless storage under `~core`, which persists across upgrades (ARCHITECTURE.md D4/D7).
- Do not place writable runtime data in the image's `/var`. It will be unpacked once on first install and then frozen across upgrades. Use `tmpfiles.d` to declare directories at boot.
- Do not add users. The `core` user comes from the machine-os base with linger already enabled (ARCHITECTURE.md D5); everything runs rootless under it. (If a user were ever added, run `useradd` at build time and pair it with `loginctl enable-linger` — never edit `/etc/passwd` post-install.)
- Do not modify shipped distro config files in `/etc` directly. Use drop-in directories (`/etc/sudoers.d/`, `/etc/systemd/system/<svc>.d/`, `/etc/profile.d/`).
- Do not assume `/usr/local` content survives a derive build with composefs unless `/usr/local` stays a regular directory (don't symlink it).
- Do not bake secrets into the image. API keys are podman secrets mounted into `equip` only (ARCHITECTURE.md D7/D8).

## machine-id

bootc-derived systems regenerate `/etc/machine-id` on first boot if missing. Do not pre-populate it in the image, and do not rely on a stable machine-id for anything baked into the image.

## Multi-stage builds

Multi-stage is supported for anything that needs build-time tooling not desired in the final image (e.g., compiling `equip`'s container image is a *separate* build — it never enters the OS image). The final stage must produce a valid bootc image — kernel under `/usr/lib/modules/$kver/vmlinuz`, `CMD ["/sbin/init"]`, the `containers.bootc` label, etc. When using `quay.io/podman/machine-os` as the final `FROM`, all of that is inherited.

## Useful labels and metadata

The machine-os base image (built on the Fedora bootc base) already sets:

- `LABEL containers.bootc=1`
- `ENV container=oci`
- `STOPSIGNAL SIGRTMIN+3`
- `CMD ["/sbin/init"]`

Don't override these unless you know why.

## URLs

- Filesystem layout: https://bootc.dev/bootc/filesystem.html
- Building derived images: https://bootc.dev/bootc/building/
- Red Hat best practices: https://developers.redhat.com/articles/2025/02/26/best-practices-building-bootable-containers
- ostree /var handling: https://ostreedev.github.io/ostree/var/
- podman machine-os source: https://github.com/containers/podman-machine-os
- Fedora base image source: https://gitlab.com/fedora/bootc/base-images
- Fedora bootc Containerfile examples: https://docs.fedoraproject.org/en-US/bootc/
- Quadlet unit reference: https://docs.podman.io/en/latest/markdown/podman-systemd.unit.5.html
