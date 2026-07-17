# FCOS ↔ bootc status, and the bare-metal / hypervisor install path

Status as verified 2026-07-06. This is the fastest-moving area of the stack — re-verify before relying on it (see the `skill-maintenance` skill).

## Where FCOS stands on bootc (mid-2026)

FCOS and bootc are converging, but are not merged yet:

- **FCOS 43 (Dec 2025)**: "Fedora CoreOS is now buildable from a Fedora base bootc image using a Containerfile" and "FCOS updates will be delivered exclusively as OCI images ... In FCOS 43, the OSTree updates are disabled entirely" (https://fedoramagazine.org/announcing-fedora-linux-43/).
- **rpm-ostree, not bootc, is still the on-host update engine**: "We will notably keep using rpm-ostree for updates (and not yet bootc). This is preliminary work to switching to bootc" (https://fedoraproject.org/wiki/Changes/CoreOSOstree2OCIUpdates).
- **Custom derived images are possible but officially hedged**: "While we currently don't recommend that as it comes with important caveats, you can already use Fedora CoreOS with bootable container images" (roadmap tracker, https://github.com/coreos/fedora-coreos-tracker/issues/1726, still open). The FAQ's guidance for heavy customization: "it might make more sense to instead build on top of Fedora Bootc directly. It will eventually be possible to layer Ignition and e.g. Zincati on top if desired" (https://docs.fedoraproject.org/en-US/fedora-coreos/faq/).
- **Zincati (FCOS auto-updates) does not follow custom images** — its Cincinnati update graph covers official streams; user-maintained graphs in OCI registries are a stated future goal, and "Integration of bootc will require integration in Zincati" (tracker #1726). Not an issue for the podman machine target: podman disables zincati outright (see `podman-machine-ignition.md`). On a bare-metal custom image, updates are manual (`bootc upgrade` / rebase) until this lands.
- Fedora's Image Mode initiative targets all subprojects (CoreOS, IoT) adopting shared bootc base images "beta by F44 and production by F45" (https://fedoraproject.org/wiki/Initiatives/Fedora_bootc).

Rebasing a running FCOS host onto an OCI image is documented for stream switching — `sudo rpm-ostree rebase "ostree-image-signed:docker://quay.io/fedora/fedora-coreos:${STREAM}"` (https://docs.fedoraproject.org/en-US/fedora-coreos/update-streams/) — and the same mechanism accepts custom refs (`rpm-ostree rebase ostree-unverified-registry:<ref>`, https://coreos.github.io/rpm-ostree/container/). This is exactly what `podman machine os apply` does in podman 5.x.

## Installing on bare metal / a remote hypervisor, FCOS-style

The FCOS route delivers the *stock* FCOS disk image and applies per-machine config via Ignition at first boot ("every instance starts from a generic disk image which is customized on first boot via Ignition", https://docs.fedoraproject.org/en-US/fedora-coreos/getting-started/):

- **Bare metal, from the live ISO**: `sudo coreos-installer install /dev/sda --ignition-url https://example.com/example.ign` (or `--ignition-file config.ign`); "After rebooting, the first boot process begins. It is at this time that Ignition ingests the configuration file" (https://docs.fedoraproject.org/en-US/fedora-coreos/bare-metal/).
- **Unattended install media**: "The coreos-installer iso customize and coreos-installer pxe customize commands can be used to create customized ISO and PXE images with site-specific configuration, including the ability to perform unattended installations" — e.g. `coreos-installer iso customize --dest-device /dev/sda --dest-ignition config.ign -o custom.iso <live.iso>` (same page).
- **Hypervisor VMs**: boot the FCOS qcow2/OVA and supply the Ignition config through the platform channel — QEMU fw_cfg, VMware guestinfo, cloud user-data (see `ignition-model.md`).

To end up on a *custom* image via this route: install stock FCOS with a minimal Butane config (SSH key for `core`, optionally a first-boot unit), then rebase to the derived image over SSH. Combined caveats above apply (unrecommended-but-possible, manual updates).

## How this relates to trinisphere's bare-metal target (D3)

ARCHITECTURE.md D3 fixes the bare-metal install on the **Fedora bootc paths**: Anaconda + `ostreecontainer` kickstart, a bootc-image-builder ISO, or `bootc install to-disk` (https://docs.fedoraproject.org/en-US/bootc/bare-metal/). Those paths install the trinisphere image directly and do not use Ignition (`bootc install` "is agnostic" about provisioning and only offers `--root-ssh-authorized-keys` natively — see `ignition-model.md`).

The FCOS/coreos-installer route above is the *alternative* shape: generic image first, Ignition for identity, rebase for payload. Its appeal is that per-machine identity (SSH keys) rides a first-class mechanism and the install media is stock; its costs are the two-step install, the custom-image caveats, and divergence from D3. Choosing it would be an ARCHITECTURE.md decision change, not a drive-by.

Either way the division of labor stands: **image = payload, install-time config = identity**. Both bootc ("minimal machine-specific configuration should be injected at install time", https://bootc.dev/bootc/bootc-install.html) and Ignition's rationale (immutable, re-provision-don't-mutate) push the same split.
