# Authoring Butane configs

Butane is the YAML front-end to Ignition: "Butane (formerly the Fedora CoreOS Config Transpiler, FCCT) translates human readable Butane Configs into machine readable Ignition Configs" (https://coreos.github.io/butane/). The FCOS workflow: "Produce a YAML-formatted Butane config. Run Butane to convert the YAML file into a JSON Ignition config" (https://docs.fedoraproject.org/en-US/fedora-coreos/producing-ign/).

## Spec versions (verified 2026-07)

Every config declares `variant` + `version`. "We recommend that you always use the latest **stable** specification for your operating system" (https://coreos.github.io/butane/specs/).

- Latest stable for `variant: fcos`: **1.7.0**, which emits **Ignition spec 3.6.0**. (1.6.0 → 3.5.0; 1.8.0-experimental → 3.7.0-experimental — never use experimental specs in production.)
- Other variants exist (`flatcar`, `openshift`, `r4e`, `fiot`) — irrelevant here; always `fcos`.
- Full field reference for fcos 1.7.0: https://coreos.github.io/butane/config-fcos-v1_7/

## Transpiling

The documented container invocation (https://coreos.github.io/butane/getting-started/):

```sh
podman run --interactive --rm quay.io/coreos/butane:release \
       --pretty --strict < your_config.bu > transpiled_config.ign
```

Or with a file argument (needed when the config uses `local:` references):

```sh
podman run --interactive --rm --security-opt label=disable \
       --volume ${PWD}:/pwd --workdir /pwd quay.io/coreos/butane:release \
       --pretty --strict your_config.bu > transpiled_config.ign
```

Always pass `--strict` so warnings (unknown fields, deprecations) fail the build.

## Core sections, minimal examples

All from the official examples (https://coreos.github.io/butane/examples/, https://coreos.github.io/butane/getting-started/) unless noted; bump `version:` to the current stable.

**User + SSH key** — on FCOS the default user is `core`:

```yaml
variant: fcos
version: 1.7.0
passwd:
  users:
    - name: core
      ssh_authorized_keys:
        - ssh-ed25519 AAAA...
```

**File with inline contents** (`mode` is octal):

```yaml
storage:
  files:
    - path: /opt/file
      contents:
        inline: Hello, world!
      mode: 0644
```

**Directories and symlinks** (https://docs.fedoraproject.org/en-US/fedora-coreos/managing-files/):

```yaml
storage:
  directories:
    - path: /opt/tools
      overwrite: true
  links:
    - path: /usr/local/bin/transmogrifier
      target: /opt/tools/transmogrifier
      hard: false
```

**systemd unit (enable + contents), and drop-in override:**

```yaml
systemd:
  units:
    - name: hello.service
      enabled: true
      contents: |
        [Unit]
        Description=A hello world unit!
        [Service]
        Type=oneshot
        ExecStart=/usr/bin/echo "Hello, World!"
        [Install]
        WantedBy=multi-user.target
    - name: serial-getty@ttyS0.service
      dropins:
        - name: autologin.conf
          contents: |
            [Service]
            ExecStart=
            ExecStart=-/usr/sbin/agetty --autologin core --noclear %I $TERM
```

## Quadlets via Ignition

FCOS officially documents delivering quadlets as plain `storage.files` under `/etc/containers/systemd/` — "functionality included in podman that allows starting containers via systemd using a systemd generator" (https://docs.fedoraproject.org/en-US/fedora-coreos/running-containers/):

```yaml
storage:
  files:
    - path: /etc/containers/systemd/hello.container
      contents:
        inline: |
          [Container]
          Image=docker.io/busybox
          ...
```

A first-class `systemd.quadlets` section exists **only in `1.8.0-experimental`** (https://coreos.github.io/butane/examples/) — do not use it; on stable specs, quadlets are `storage.files`. Note for trinisphere: this pattern is how you *would* ship quadlets via provisioning, but our quadlets belong in the bootc image (SKILL.md, ARCHITECTURE.md D4) — Ignition-delivered files are frozen at first boot and never updated by `bootc upgrade`.

## What Butane/Ignition cannot do

- **No package installation.** The fcos spec has no package section. FCOS's guidance: "you should in general prefer the usage of `podman` containers over layering software"; for real OS changes, "you may instead consider using Fedora Bootc, which is oriented around custom OS builds derived from a starting base image" (https://docs.fedoraproject.org/en-US/fedora-coreos/os-extensions/).
- **No scripts.** "Ignition configs do not allow users to provide arbitrary logic (including scripts for Ignition to run)" (https://coreos.github.io/ignition/rationale/). Imperative first-boot work is done by shipping a systemd unit that runs on first boot.

## Merging configs

A Butane config can pull in other Ignition configs via `ignition.config.merge` (https://coreos.github.io/butane/examples/, "Merging Ignition Configs"):

```yaml
ignition:
  config:
    merge:
      - local: ignition.ign        # or inline: '...', or source: https://...
```

Child values override parent values on conflict (https://coreos.github.io/ignition/operator-notes/). Note: using merge to extend podman machine's *generated* config is not a documented or supported podman pattern — see `podman-machine-ignition.md`.
