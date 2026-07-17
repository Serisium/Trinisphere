---
name: fcos-butane-ignition
description: Reference for Fedora CoreOS (FCOS), Butane, and Ignition — the first-boot provisioning stack underneath quay.io/podman/machine-os and the bare-metal/hypervisor install path. Use when reasoning about how the podman machine VM is provisioned (podman's generated Ignition config - core user, ssh keys, podman.socket, virtiofs mounts), whether configuration belongs in the bootc image vs an Ignition config, authoring Butane YAML (.bu → .ign transpile, storage.files, systemd.units, passwd.users, quadlets via Ignition), installing FCOS on bare metal or a remote hypervisor with coreos-installer, or FCOS's bootc/OCI-update migration status. Triggers - Fedora CoreOS, FCOS, Butane, Ignition, .bu, .ign, coreos-installer, first boot provisioning, ignition.config.url, fw_cfg, podman machine init --ignition-path, --playbook, zincati, rpm-ostree rebase, live ISO, iso customize.
---

# Fedora CoreOS, Butane, and Ignition for trinisphere

## What this stack is

Three layers of one provisioning system, all owned by the CoreOS project:

- **Fedora CoreOS (FCOS)** — "an automatically updating, minimal, monolithic, container-focused operating system" (https://docs.fedoraproject.org/en-US/fedora-coreos/). It "does not have a separate install disk. Instead, every instance starts from a generic disk image which is customized on first boot via Ignition" (https://docs.fedoraproject.org/en-US/fedora-coreos/getting-started/).
- **Ignition** — the first-boot provisioner. "Ignition runs only once during the first boot of the system (while in the initramfs)" and can partition disks, format filesystems, write files, create users, and enable systemd units (https://docs.fedoraproject.org/en-US/fedora-coreos/producing-ign/).
- **Butane** — "translates human readable Butane Configs into machine readable Ignition Configs" (https://coreos.github.io/butane/): you author YAML (`.bu`), transpile to Ignition JSON (`.ign`). Latest stable spec: `variant: fcos, version: 1.7.0` → Ignition spec 3.6.0 (https://coreos.github.io/butane/specs/, verified 2026-07).

## Role in trinisphere

This stack already sits **underneath both deployment targets** (ARCHITECTURE.md D3), whether we use it or not:

- `quay.io/podman/machine-os` (our base, D1) is built `FROM quay.io/fedora/fedora-coreos:stable` (https://github.com/containers/podman-machine-os/blob/main/podman-image/Containerfile.COREOS) and still ships Ignition. `podman machine init` generates a per-machine Ignition config that creates the `core` user, installs SSH keys, enables `podman.socket`, disables `zincati.service`, enables linger, and injects the virtiofs mount units and the readiness service (podman v5.8 source, `pkg/machine/ignition/ignition.go`).
- FCOS bare-metal and hypervisor installs are provisioned by an Ignition config supplied at install/first-boot time via `coreos-installer` or platform channels.

The division of labor, and the settled boundary:

> "Ignition is designed to be used as a provisioning tool, not as a configuration management tool." (https://coreos.github.io/ignition/rationale/)

The **bootc image stays the source of truth for the OS payload** (D1/D2/D4): it is versioned, atomic, updatable day-2 (`bootc switch`/`upgrade`), and rollbackable. Ignition is **per-machine, first-boot-only** input: SSH keys, hostname, machine-specific storage. A config change delivered via Ignition requires destroying and reprovisioning the machine; a change delivered via the image is one `podman machine os apply` / `bootc switch` away with rollback. Do not move image payload (quadlets, `os/` config) into a Butane config — even though Ignition *can* write quadlets under `/etc/containers/systemd/` and FCOS documents exactly that pattern (https://docs.fedoraproject.org/en-US/fedora-coreos/running-containers/).

**Never pass `podman machine init --ignition-path` for the VM target.** It replaces podman's entire generated config: "no SSH keys are generated, nor are any system connections made" (https://docs.podman.io/en/latest/markdown/podman-machine-init.1.html) — you would recreate the core user, socket forwarding, and virtiofs mounts by hand, per podman version. Podman maintainers explicitly rejected a merge mode (https://github.com/containers/podman/issues/11383).

## Decision tree

- **"Should X go in the Containerfile or an Ignition config?"** — If it is OS payload identical on every machine (quadlets, static config, packages): the image; Ignition cannot install packages at all ("It does not provide distro-specific functionality such as package management", https://coreos.github.io/ignition/rationale/). If it is per-machine identity at install time (SSH keys, hostname, disk layout) on the bare-metal target: Ignition. On the VM target podman's generated Ignition already covers identity — touch nothing.
- **Authoring or reviewing a Butane config** (`.bu` syntax, transpile command, users/files/units/quadlets, config merging): see `references/butane-authoring.md`.
- **How Ignition itself behaves** (run-once semantics, how configs reach each platform — metal kernel arg, QEMU fw_cfg, VMware guestinfo, applehv vsock — merge/replace, what it cannot do, how it relates to `bootc install`): see `references/ignition-model.md`.
- **Anything involving `podman machine` provisioning** (what podman's generated config contains, `--ignition-path` semantics, `--playbook` as the additive alternative, `os apply` mechanics in 5.x vs 6.0, macOS providers): see `references/podman-machine-ignition.md`.
- **The bare-metal / remote-hypervisor install path, or FCOS's bootc status** (coreos-installer flows, ISO customization, rebasing to custom OCI images, Zincati caveats, FCOS 43+ OCI-only updates): see `references/fcos-bootc-and-bare-metal.md`.

## When to load reference files

- `references/butane-authoring.md` — writing/validating Butane YAML; spec versions; the podman transpile invocation; section-by-section examples.
- `references/ignition-model.md` — Ignition mechanics, platform config delivery, merge semantics, limits, Ignition vs `bootc install`.
- `references/podman-machine-ignition.md` — the VM target's provisioning internals; why `--ignition-path` is off-limits; version differences 5.8 vs 6.0.
- `references/fcos-bootc-and-bare-metal.md` — FCOS↔bootc convergence status (2026), bare-metal/hypervisor install flows, custom-image rebase caveats.
