# The Ignition execution model

## What it is and when it runs

> "Ignition is a utility created to manipulate disks during the initramfs. This includes partitioning disks, formatting partitions, writing files (regular files, systemd units, etc.), and configuring users. On first boot, Ignition reads its configuration from a source of truth (remote URL, network metadata service, hypervisor bridge, etc.) and applies the configuration."

(https://coreos.github.io/ignition/)

> "Ignition runs only once during the first boot of the system (while in the initramfs). Because Ignition runs so early in the boot process, it can re-partition disks, format filesystems, create users, and write files before the userspace begins to boot."

(https://docs.fedoraproject.org/en-US/fedora-coreos/producing-ign/)

Latest stable config spec: **v3.6.0** (v3.7.0-experimental in development) (https://coreos.github.io/ignition/specs/).

## What it is not

From the rationale doc (https://coreos.github.io/ignition/rationale/):

> "Ignition is designed to be used as a provisioning tool, not as a configuration management tool. Ignition encourages immutable infrastructure, in which machine modification requires that users discard the old node and re-provision the machine."

- Runs **only on first boot** — there is no day-2 re-run. Fixing a config means re-deploying from a fresh image (FCOS: "you can fix the configuration and re-deploy the instance from a fresh image", https://docs.fedoraproject.org/en-US/fedora-coreos/producing-ign/).
- No package management: "It does not provide distro-specific functionality such as package management."
- No scripts: "Ignition configs do not allow users to provide arbitrary logic (including scripts for Ignition to run)."
- cloud-init configs are not accepted on FCOS: "Existing cloud-init configurations are not supported and will need to be migrated into their Ignition equivalent" (https://docs.fedoraproject.org/en-US/fedora-coreos/faq/).

## How the config reaches the machine, per platform

Each platform has its own delivery channel (https://coreos.github.io/ignition/supported-platforms/):

| Platform | Delivery |
|---|---|
| Bare metal (`metal`) | `ignition.config.url` kernel parameter (`http/https/tftp/s3/gs`), or a config embedded on disk by `coreos-installer` |
| QEMU (`qemu`) | fw_cfg key: "Ignition will read its configuration from the 'opt/com.coreos/config' key on the QEMU Firmware Configuration Device" |
| VMware (`vmware`) | "the VMware Guestinfo variables `ignition.config.data` and `ignition.config.data.encoding`" |
| AWS / GCP / Azure | instance user-data / metadata / custom data |
| Apple Hypervisor (`applehv`) | "an HTTP GET over a vsock connection with its host on port 1024" — this is how podman machine feeds its generated config on macOS |

QEMU invocation shape (https://docs.fedoraproject.org/en-US/fedora-coreos/provisioning-qemu/): `-fw_cfg name=opt/com.coreos/config,file=config.ign`.

## Merge and replace

An Ignition config can reference others (spec v3.6, https://coreos.github.io/ignition/configuration-v3_6/): `ignition.config.merge` ("a list of the configs to be merged to the current config") and `ignition.config.replace` ("the config that will replace the current"). Merge semantics: "When a child config is merged with a parent, generally the child config's values override the parent config's values" (https://coreos.github.io/ignition/operator-notes/).

## Ignition and bootc

`bootc install` does **not** consume Ignition configs. bootc's position (https://bootc.dev/bootc/bootc-install.html):

> "A key design principle is that **minimal machine-specific configuration should be injected at install time**. Instead, most configuration should happen at runtime ... The choice of provisioning tool depends on your base image and deployment environment—bootc itself is agnostic."

bootc lists Ignition as one of several provisioning tools an *image* may ship ("Ignition: Runs in the initramfs before the real root is mounted; used by Fedora CoreOS-style systems"). bootc's only built-in install-time identity knob is `bootc install to-disk --root-ssh-authorized-keys <file>`.

Consequence for trinisphere: a bootc image **derived from an Ignition-carrying base** (FCOS → machine-os → trinisphere-os) still contains the Ignition binary, and first-boot provisioning still works *if the platform supplies a config* (this is exactly how podman machine provisions our base). But installing that image with `bootc install to-disk` bypasses Ignition delivery — the bare-metal bootc paths in ARCHITECTURE.md D3 handle per-machine config through Anaconda/kickstart or bootc's own flags, not Ignition. Ignition applies on the bare-metal target only when installing via the FCOS/coreos-installer route (see `fcos-bootc-and-bare-metal.md`).
