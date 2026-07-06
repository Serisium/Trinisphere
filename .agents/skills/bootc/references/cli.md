# bootc CLI reference

Run on the bootc host (not in the container build). All commands need root. For the Podman Desktop VM target, "the host" is inside the machine: `podman machine ssh sudo bootc <cmd>` (ARCHITECTURE.md D2).

## `bootc status`

Shows current booted deployment, staged (next-boot) deployment, and rollback (previous) deployment. Each entry includes the image reference, digest, version label, and timestamp.

```sh
bootc status              # human-readable
bootc status --json       # machine-readable
bootc status --verbose    # include deployment details, including download-only flag
```

Use this first when debugging "did my upgrade actually stage?" or "what image is actually running?".

## `bootc upgrade`

Pulls the currently tracked image reference and stages it as the next-boot deployment. **Does not reboot by default** — the running system is unchanged until reboot.

```sh
bootc upgrade                       # pull latest, stage for next boot
bootc upgrade --apply               # pull, stage, then reboot if there's an update
bootc upgrade --check               # check only; do not download or stage
bootc upgrade --download-only       # pull + stage, but mark not-yet-applicable
bootc upgrade --from-downloaded     # apply a previously download-only stage
```

If you reboot before applying a `--download-only` stage, the staged deployment is discarded; the cached image data is kept.

## `bootc switch <image-ref>`

Changes the image reference the host tracks, then stages it. Same as `upgrade` mechanically, but updates the tracked ref.

```sh
bootc switch --transport containers-storage localhost/trinisphere-os:dev
```

Use this when moving between channels or pinning to a digest. For the VM target you normally never run `switch` by hand: `podman machine os apply containers-storage:localhost/trinisphere-os:dev --restart` runs `bootc switch` inside the machine for you (ARCHITECTURE.md D2). Once the tracked ref is set, day-2 updates are `bootc upgrade`.

## `bootc rollback`

Swaps the bootloader ordering so the *previous* deployment becomes the next boot. Requires reboot to take effect. Use this when an upgrade boots but misbehaves.

```sh
bootc rollback
systemctl reboot
```

On the VM target: `podman machine ssh sudo bootc rollback`, or re-apply the stock `quay.io/podman/machine-os` tag with `podman machine os apply` (ARCHITECTURE.md D2).

## `bootc install`

Used during initial provisioning of the bare-metal target (ARCHITECTURE.md D3), **not** during normal upgrades and not for the VM target (the VM already exists; it just switches images). Two main forms:

### `bootc install to-disk <device>`

Wipes the device and writes a complete bootable system. Container must be run `--privileged` with the host kernel. Demo/simple-case form.

```sh
podman run --privileged --pid=host -v /dev:/dev -v /var/lib/containers:/var/lib/containers \
  --rm <image> bootc install to-disk /dev/vda
```

### `bootc install to-filesystem <mountpoint>`

Installs into a filesystem prepared by an external installer (Anaconda, bootc-image-builder, custom script). This is what production-grade installs use because it lets the installer set up LUKS, LVM, custom partitioning, etc. before bootc lays down the deployment.

```sh
bootc install to-filesystem /mnt/target
```

For trinisphere bare metal, the supported first-install paths follow the Fedora bootc bare-metal docs (https://docs.fedoraproject.org/en-US/bootc/bare-metal/): Anaconda with the `ostreecontainer` kickstart verb, a bootc-image-builder generated ISO, or `bootc install to-disk` run from the image itself (ARCHITECTURE.md D3). A remote install is then managed by adding it to Podman Desktop: `podman system connection add trinisphere ssh://core@<IP>`.

## Other useful subcommands

- `bootc container lint` — run inside the container during build (final `RUN` step). Validates Containerfile output.
- `bootc edit` — edit the deployment spec (rarely needed; for advanced cases like changing signature policy).
- `bootc usroverlay` — make `/usr` writable for the current boot for emergency debugging. Wiped on next deployment swap. Do not use as a workflow.

## Auto-update

bootc ships a `bootc-fetch-apply-updates.timer` that runs `bootc upgrade --apply` on a schedule. trinisphere does *not* enable this — an unattended reboot kills every ephemeral worker `equip` has spawned (ARCHITECTURE.md D4/D7), so updates are operator-driven (`podman machine os apply` for the VM, `bootc upgrade` for bare metal).

To check or enable:

```sh
systemctl status bootc-fetch-apply-updates.timer
systemctl enable --now bootc-fetch-apply-updates.timer
```

## URLs

- CLI overview: https://bootc.dev/bootc/man/bootc.html
- Upgrade and rollback: https://bootc.dev/bootc/upgrades.html
- Install: https://bootc.dev/bootc/bootc-install.html
- RHEL image-mode CLI chapter: https://docs.redhat.com/en/documentation/red_hat_enterprise_linux/9/html/using_image_mode_for_rhel_to_build_deploy_and_manage_operating_systems/managing-rhel-bootc-images
