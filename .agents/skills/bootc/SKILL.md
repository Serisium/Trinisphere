---
name: bootc
description: Reference for bootc and the trinisphere OS image derived from quay.io/podman/machine-os (the podman machine base). Use when authoring or modifying the root Containerfile, the /etc/containers/systemd/users/ quadlet layout, or anything to do with bootc CLI behavior (status, upgrade, switch, install, rollback), `podman machine os apply`, and transactional image-based updates. Also use when reasoning about what survives a bootc upgrade vs. what is wiped, what belongs in /usr vs /var vs /etc vs ~core, or when debugging why something added to the Containerfile did not appear on the running host. Triggers: bootc, machine-os, podman machine os apply, bootable container, bootc upgrade, bootc switch, bootc install, bootc rollback, ostree, composefs, image-based OS, transactional update, read-only root, /etc/containers/systemd/users, quadlet image, derived machine image.
---

# bootc (podman machine-os) for trinisphere

## What bootc is

bootc ships a full Linux OS as an OCI/Docker image. The container includes the kernel, systemd, userspace, and any preinstalled software. The host boots directly into it. Updates are transactional: `bootc upgrade` pulls a new image, stages it as the next boot, and on reboot the system pivots to it. The previous deployment stays on disk for `bootc rollback`. Internally bootc builds on ostree and (with composefs) presents `/` as read-only.

This is the opposite mental model from a package-managed host. You do not `dnf install` on the running machine to add software. You change the Containerfile, rebuild, and re-apply. Anything written to the image-managed paths at runtime is lost on the next deployment swap.

## trinisphere-specific layout

The whole OS build is the root `Containerfile` (ARCHITECTURE.md §3). It is built `FROM quay.io/podman/machine-os:5.8` — the bootc image `podman machine` itself boots; the tag must track the podman client version (ARCHITECTURE.md D1). It copies quadlets from `os/` into `/etc/containers/systemd/users/` (instantiated for the linger-enabled `core` user, ARCHITECTURE.md D5), stamps `/usr/lib/trinisphere-release`, and ends with `RUN bootc container lint`. Nothing else is installed on the host — no Node.js, no packages, no users (ARCHITECTURE.md D4).

Deployment to the VM is `podman machine os apply containers-storage:localhost/trinisphere-os:dev --restart`, which runs `bootc switch` inside the machine (ARCHITECTURE.md D2). Bare metal is the second target (ARCHITECTURE.md D3).

The runtime layout splits into three regions:

| Path | Lifetime | Who owns it |
|---|---|---|
| `/etc/containers/systemd/users/` | image-managed; replaced on deployment swap | bootc image |
| `~core` (`/var/home/core`) | persistent across `bootc upgrade` | `core` |
| `/run` | tmpfs, recreated each boot | systemd |

Anything that must survive an image swap lives under `~core`: persistence-grant quadlets in `~core/.config/containers/systemd/` (ARCHITECTURE.md D10), rootless podman storage (pulled images, volumes), and the dolt work substrate's data (ARCHITECTURE.md D11). Anything that must be reproducible from source goes in the Containerfile.

## What `bootc upgrade` does to workers

Workers are ephemeral containers spawned by `equip` through the podman API, not units the image ships (ARCHITECTURE.md D4/D7). A deployment swap reboots the machine: quadlet-backed infrastructure (`equip`, `dolt`, plus any persistence-granted workers in `~core/.config/containers/systemd/`) restarts on boot; ephemeral workers are gone, which is their designed lifecycle. Task state survives in dolt under `~core` (ARCHITECTURE.md D11).

## Gotchas to watch for

- **`/var` is a volume, not image content.** Anything `COPY`d into `/var` is unpacked once on initial install and then frozen. `bootc upgrade` does not refresh `/var`. For runtime-needed directories, use `tmpfiles.d`.
- **`/etc` uses 3-way merge.** Image changes to `/etc` files are merged against local edits across upgrades. Prefer drop-ins (e.g., `/etc/sudoers.d/`) over editing distro defaults. Quadlets the image ships in `/etc/containers/systemd/users/` are replaced with whatever the new image carries.
- **Do not embed worker images in the OS image.** Worker container images are pulled and managed at runtime by `equip` via the podman API into `core`'s rootless storage under `~core`, which survives upgrades (ARCHITECTURE.md D4/D7). Nesting OCI content into the host image (e.g., `RUN podman pull`) also causes whiteout conflicts at build time.
- **Linger is already enabled for `core`.** The machine-os base ships `core` with linger on, so user quadlets start at boot with no login (ARCHITECTURE.md D5). No `loginctl enable-linger` step; no users are created in the image.
- **Read-only root.** First-boot scripts cannot write outside `/etc`, `/var`, `/home`, `/run`, `/tmp`. Move the work into the image build, or write under `~core`.
- **Run `bootc container lint` as the final Containerfile step.** It catches missing tmpfiles.d entries, bad `/var` content, and other build-time mistakes before they become boot-time mistakes.
- **`bootc switch` vs `bootc upgrade`.** `switch` changes the *image reference being tracked* (what `podman machine os apply` invokes). `upgrade` re-pulls the currently tracked ref. Both stage; neither reboots without `--apply`.

## When to reach for the references

- Writing or auditing the Containerfile (which paths, which RUN steps, where things land): see `references/containerfile-authoring.md`.
- Working out what command to run to inspect, stage, apply, or roll back a deployment: see `references/cli.md`.
- Reasoning about what happens during a `bootc upgrade` (running containers, `/var`, `/etc` merges, bare-metal first install): see `references/update-model.md`.

## Authoritative URLs

- bootc project: https://github.com/bootc-dev/bootc
- bootc docs: https://bootc.dev/bootc/
- Fedora bootc docs: https://docs.fedoraproject.org/en-US/bootc/
- podman machine-os apply: https://docs.podman.io/en/latest/markdown/podman-machine-os-apply.1.html
- Red Hat best-practices: https://developers.redhat.com/articles/2025/02/26/best-practices-building-bootable-containers
