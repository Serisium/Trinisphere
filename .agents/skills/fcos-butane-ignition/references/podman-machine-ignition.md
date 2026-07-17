# podman machine's own Ignition layer

Version context: quotes verified against podman **v5.8.4** (matching our `machine-os:5.8` base, ARCHITECTURE.md D1) and the podman-machine-os `main` branch, 2026-07. Differences in podman 6.0 flagged at the end.

## What the machine image is

> "By default, the VM distribution is a custom [Fedora CoreOS](https://getfedora.org/en/coreos?stream=stable) based image pushed to quay.io/podman/machine-os (build in https://github.com/containers/podman-machine-os)."

(https://docs.podman.io/en/latest/markdown/podman-machine-init.1.html)

Concretely, the build is `FROM ${FCOS_BASE_IMAGE}` where `FCOS_BASE_IMAGE="quay.io/fedora/fedora-coreos:$FCOS_STREAM"`, stream `stable` (https://github.com/containers/podman-machine-os/blob/main/podman-image/Containerfile.COREOS, https://github.com/containers/podman-machine-os/blob/main/util.sh). So our whole image chain is `fedora-coreos:stable` → `machine-os:5.8` → `trinisphere-os`, and the Ignition machinery from FCOS is present throughout it.

## What podman's generated Ignition config provisions

`podman machine init` builds a dynamic Ignition config per machine (podman v5.8.4, `pkg/machine/shim/host.go` → `pkg/machine/ignition/ignition.go`; https://github.com/containers/podman/blob/v5.8.4/pkg/machine/ignition/ignition.go). It carries, at minimum:

- The **`core` user** (name, UID, SSH authorized key) plus the same key on `root`.
- **`podman.socket` enabled** (system) and the user-level `podman.socket` linked into `sockets.target.wants` — the REST API surface Podman Desktop and `equip` rely on (ARCHITECTURE.md D5).
- **`zincati.service` disabled** — podman turns off FCOS auto-updates in machines (comment cites https://github.com/containers/podman/issues/20122). The machine OS only changes when `podman machine os apply` is run.
- **Linger** for the user, by writing `/var/lib/systemd/linger/<user>` — why user quadlets start at boot with no login (ARCHITECTURE.md D5).
- A docker-socket compatibility symlink.
- A **`ready.service`** oneshot the host waits on over vsock to know the VM is up.
- **Virtiofs mount units** for each host mount — "a unit file for the mount, a unit file for automatic mounting on boot, and a 'preparatory' service" per mount (https://github.com/containers/podman/blob/v5.8.4/pkg/machine/apple/apple.go).
- On Apple Silicon + applehv: `rosetta-activation.service`.

On macOS the config is served to the booting VM over vsock (applehv platform: "an HTTP GET over a vsock connection with its host on port 1024", https://coreos.github.io/ignition/supported-platforms/).

## `--ignition-path` replaces everything

The full documented behavior (https://docs.podman.io/en/latest/markdown/podman-machine-init.1.html):

> "**--ignition-path** — Fully qualified path of the ignition file. If an ignition file is provided, the file is copied into the user's CONF_DIR and renamed. Additionally, no SSH keys are generated, nor are any system connections made. It is assumed that the user does these things manually or handled otherwise."

The v5.8.4 source confirms it is a verbatim file copy; when `--ignition-path` is set, podman's generated config — including ready.service and the virtiofs units — is never written (`BuildWithIgnitionFile` vs `Build()` in `pkg/machine/shim/host.go`). A merge mode was requested and explicitly rejected by maintainers in favor of whole-file override (https://github.com/containers/podman/issues/11383). Historical footnote: `--ignition-path` shipped broken in 5.3.0 ("would prevent creation of necessary files for the VM, rendering it unusable", fixed in 5.3.1 — https://github.com/containers/podman/releases/tag/v5.3.1), i.e. it is a lightly-trodden path.

**Bottom line for trinisphere:** `--ignition-path` means re-implementing podman's per-version, per-provider provisioning by hand and keeping it in sync forever. Never use it; deliver payload through the image (D2) instead.

## The additive alternatives

- **`--playbook`**: "Add the provided Ansible playbook to the machine and execute it after the first boot" (https://docs.podman.io/en/latest/markdown/podman-machine-init.1.html). Internally it *merges* an extra unit into podman's generated Ignition (`AddPlaybook()` in ignition.go) — the only supported additive first-boot hook. Requires Ansible in the image (the stock image has it).
- **A derived OCI image + `podman machine os apply`** — trinisphere's chosen path (ARCHITECTURE.md D2).

## `podman machine os apply` mechanics

v5.8 man page: "VM's that use OS's that use rpm-ostreee have the capability to rebase itself from the content of an OCI image" (https://docs.podman.io/en/v5.8.4/markdown/podman-machine-os-apply.1.html). In 5.8 the implementation is `rpm-ostree --bypass-driver rebase ostree-unverified-image:<ref>` over SSH (https://github.com/containers/podman/blob/v5.8.4/pkg/machine/os/ostree.go). WSL machines are excluded; the machine must be running; `--restart` reboots into the new deployment.

## Podman 6.0 changes (flagged, 2026-06)

- `os apply` is now bootc: "The applying of the OCI image is done by a command called `bootc` and specifically `bootc switch`", supporting `containers-storage`, `oci`, `oci-archive`, and `registry` transports (https://docs.podman.io/en/latest/markdown/podman-machine-os-apply.1.html).
- **libkrun became the default macOS provider** (applehv remains available); the Ignition flow is identical across both (https://docs.podman.io/en/latest/markdown/podman-machine.1.html).

When the repo moves past podman 5.8, re-verify this file against the new version (see the `skill-maintenance` skill).
