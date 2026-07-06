# bootc transactional update model

This is what *actually happens* when a trinisphere host upgrades, and how to reason about state preservation. On the VM target, the swap is driven by `podman machine os apply <image> --restart`, which runs `bootc switch` inside the machine (ARCHITECTURE.md D2); on bare metal it is `bootc upgrade`/`bootc switch` directly (ARCHITECTURE.md D3). The mechanics below are identical.

## The A/B deployment model

bootc keeps multiple deployments on disk, each rooted under `/ostree/deploy/<stateroot>/deploy/<checksum>/`. At any moment there are up to three relevant ones:

- **booted** — what is currently running.
- **staged** — what `bootc upgrade` or `bootc switch` queued. Becomes the booted deployment on next reboot.
- **rollback** — the previously-booted deployment, kept for `bootc rollback`.

`bootc status` lists all three. The bootloader (managed by `bootupd`) decides which one boots.

## What `bootc upgrade` actually does

1. Resolves the tracked image reference.
2. Pulls the image into ostree's container store (only changed layers are fetched — content addressing means unchanged layers are deduplicated against the booted deployment).
3. Materializes a new deployment under `/ostree/deploy/...`.
4. Computes a 3-way merge for `/etc` between (image's old `/etc`) → (image's new `/etc`) ↔ (running system's `/etc`). Local edits survive unless they conflict.
5. Updates the bootloader to point next-boot at the new deployment.
6. **Does not reboot.** The running system is untouched until you reboot (or pass `--apply`).

The running root filesystem is not modified. This is the "transactional, in-place" guarantee — there is no partial-update window. Either you boot the new deployment cleanly, or you boot the old one.

## What survives an upgrade

| Path | Survives? | Why |
|---|---|---|
| `/usr` content | replaced | image-managed |
| `/etc` (changes) | merged | 3-way merge against image baseline |
| `/var` | preserved as-is | VOLUME semantics; image `/var` only seeds initial install |
| `/home` | preserved | not touched by bootc |
| `/root` | preserved | not touched by bootc |
| `/run`, `/tmp` | n/a | tmpfs, gone on reboot regardless |

For trinisphere: everything under `~core` (`/var/home/core`) survives — persistence-grant quadlets in `~core/.config/containers/systemd/` (ARCHITECTURE.md D10), `core`'s rootless podman storage (worker images `equip` has pulled, volumes), and the dolt data behind the task tree (ARCHITECTURE.md D11). Image-shipped quadlets in `/etc/containers/systemd/users/` are replaced with whatever the new image carries. `/run` is tmpfs — the per-worker sockets `equip` binds there are recreated when it starts.

## What happens to running containers

1. Operator applies the new image (`podman machine os apply ... --restart` on the VM; `bootc upgrade` + reboot on bare metal).
2. systemd stops all units in shutdown order; podman stops containers SIGTERM → grace → SIGKILL.
3. The host pivots to the new deployment.
4. On next boot, the quadlet generator re-reads `/etc/containers/systemd/users/` from the new image plus `~core/.config/containers/systemd/` and emits transient `*.service` user units for `core`.
5. The `equip` and `dolt` quadlets start fresh (ARCHITECTURE.md D4), as do any persistence-granted worker quadlets from `~core` (ARCHITECTURE.md D10).
6. Ephemeral workers — the containers `equip` spawned via the podman API — do **not** come back; that is their designed lifecycle, not a loss. Task state lives in dolt under `~core` and survives (ARCHITECTURE.md D11); re-spawning workers for open tasks is `equip`'s job, not bootc's.

## When to drain manually

Before an image swap on a busy host, the operator should:

1. Stop handing new work to the swarm (via `equip`'s operator channel, ARCHITECTURE.md D10).
2. Let active workers finish or record their state in dolt.
3. Confirm via `bootc status` (over `podman machine ssh` on the VM) that the right image is staged.
4. Reboot / `--restart`.

## First install (bare-metal target)

For initial provisioning of a fresh bare-metal host (ARCHITECTURE.md D3 — not an upgrade, and not the VM target, which just switches images per D2), the path is one of:

- **Anaconda with the `ostreecontainer` kickstart verb** — Anaconda is the standard Fedora installer; kickstart points it at the OCI image (https://docs.fedoraproject.org/en-US/bootc/bare-metal/).
- **bootc-image-builder** — converts the OCI image into a disk image or installer ISO (also qcow2, raw, AMI).
- **`bootc install to-disk`** — direct-to-block-device flow, run from the image itself.

Day-2 updates are then `bootc upgrade`. A remote install is managed from Podman Desktop via `podman system connection add trinisphere ssh://core@<IP>` (ARCHITECTURE.md D3).

## Auto-apply timer

bootc ships `bootc-fetch-apply-updates.timer`, which would run `bootc upgrade --apply` automatically. **Do not enable it on trinisphere hosts** — an unattended reboot kills ephemeral workers mid-task without the operator draining first (ARCHITECTURE.md D4/D10). Updates are operator-driven.

## Failure modes and rollback

If a new deployment boots but fails (a critical service crash-loops, network is broken, etc.):

```sh
bootc rollback
systemctl reboot
```

This swaps the bootloader to the previous deployment. The failed deployment stays on disk; you can investigate with `bootc status` and `journalctl --boot=-1`.

If a new deployment fails to even reach a usable shell, GRUB's "previous deployment" entry is the manual fallback. bootc/ostree keeps the previous deployment bootable specifically for this case.

## URLs

- Upgrade and rollback: https://bootc.dev/bootc/upgrades.html
- Filesystem and what survives: https://bootc.dev/bootc/filesystem.html
- Install paths: https://bootc.dev/bootc/bootc-install.html
- bootc-image-builder: https://osbuild.org/docs/bootc/
- Anaconda + bootc: https://docs.fedoraproject.org/en-US/bootc/
- ostree /var handling: https://ostreedev.github.io/ostree/var/
