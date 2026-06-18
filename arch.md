# Embercleave — Architecture

**Status:** Target architecture as of 2026-06-18.

This document specifies the project's intended end state — the
architecture every iteration builds toward, not a snapshot of what is
built today. Every entry is a settled decision; if something isn't
here, it isn't decided. Do not add speculative options, maybes, or
deferred "might later" material — only decisions.

---

## 1. What this is

Embercleave is a custom operating system image for the Podman Desktop
virtual machine. The VM that Podman Desktop runs (`podman machine`) is
itself a bootc system booted from `quay.io/podman/machine-os`. We derive
our own image from that base and tell the machine to switch into it.

The goal is a swarm of `pi` coding agents running as containers inside
that VM, visible and manageable through Podman Desktop. This document
specifies that target; the project grows toward it one auditable file
at a time.

## 2. Decisions

### D1 — Base image: `quay.io/podman/machine-os:<podman-major.minor>`

The base is the machine's own OS — the bootc image `podman machine`
boots, `quay.io/podman/machine-os`. Deriving from it keeps every
machine-specific bit — virtiofs mounts, the API socket forwarding, the
`core` user, rootless podman defaults — without re-creating any of it.

The tag must match the podman version inside the VM
(<https://docs.podman.io/en/latest/markdown/podman-machine-os-apply.1.html>).
We build from `:5.8` to match the podman 5.8.2 client.

### D2 — Deployment: `podman machine os apply`

The image reaches the VM with `podman machine os apply <image>` — for a
local build, `podman machine os apply
containers-storage:localhost/embercleave-os:dev --restart` — which runs
`bootc switch` inside the machine. No qcow2 builds, no
bootc-image-builder, no cloud-init, no Proxmox. Rollback is
`podman machine ssh sudo bootc rollback` or re-applying the stock
`quay.io/podman/machine-os` tag.

### D3 — Host architecture only

Images are built for the architecture of the machine doing the building
(Apple Silicon → arm64). No multi-arch manifests, no cross-builds, no
remote machine support.

### D4 — Everything runs as containers; the OS image stays minimal

Red Hat's documented approach for bootc / image-mode hosts is
that the host image stays minimal and applications run as containers
managed by quadlets shipped in the image
(<https://docs.redhat.com/en/documentation/red_hat_enterprise_linux/9/html/using_image_mode_for_rhel_to_build_deploy_and_manage_operating_systems/managing-users-groups-ssh-key-and-secrets-in-image-mode-for-rhel_using-image-mode-for-rhel-to-build-deploy-and-manage-operating-systems>,
and the quadlet docs at
<https://docs.podman.io/en/latest/markdown/podman-systemd.unit.5.html>).

Concretely:

- Two quadlets ship in the image at `/etc/containers/systemd/users/`,
  instantiated for the `core` user's rootless podman: the `equip` broker
  and the **root creature `c0`** (`pi`). These are the only containers
  defined at build time. `c0` is persistent by default and is the
  human's entry point (D6, D10).
- Every other creature is ephemeral — a plain container `equip` casts
  through the podman API when an existing creature requests one (D7). No
  systemd template units, no `systemctl --user` from inside a container.
  A creature gains persistence only by operator grant, which writes a
  quadlet into `core`'s home (`~core/.config/containers/systemd/`), not
  the image (D10).
- Nothing is installed on the host OS beyond quadlet files and static
  configuration. No Node.js on the host.

Every running piece shows up in Podman Desktop's container list.

### D5 — Rootless under `core`, control via the podman socket

All containers run under the existing `core` user's rootless podman —
the same storage and socket Podman Desktop already points at. The VM
already has linger enabled for `core`, so quadlet user units start at
boot.

The one container allowed to manage sibling containers (`equip`, see
D7) gets the rootless podman socket bind-mounted and talks to the REST
API. This is the documented "podman remote inside a container" pattern
(<https://www.redhat.com/en/blog/podman-inside-container>). No rootful
podman; nothing runs as root beyond what the stock machine-os already
does.

### D6 — UI-agnostic; SSH + tmux for now

No user interface is part of the architecture. A frontend — terminal
multiplexer, desktop app, or web client — attaches through `equip` and
the per-creature sockets (D8) without changing anything beneath it. The
current iteration is managed over `podman machine ssh` with tmux inside
the VM; a creature is reached with `podman exec` into its container.

### D7 — One armed container: the `equip` broker

The trust invariant of the whole system:

> **No container that contains a model holds ambient authority — no
> secrets, no podman socket, no network. Exactly one container,
> `embercleave-equip`, holds all three, and it contains no model.**

Rationale: any LLM-bearing process is prompt-injectable, so the model
may only *propose* actions; deterministic code decides what executes.
The podman socket in particular is transitively core-equivalent (it can
mount any path `core` reads, including the secrets store), so it can
never live alongside an agent — which is why casting a creature is an
`equip` verb a creature may *request* but never perform.

The tiers, from most to least privileged:

| Tier       | Form                                  | LLM | Holds                                  | Network |
|------------|---------------------------------------|-----|----------------------------------------|---------|
| `root`     | VM admin plane                        | no  | everything (dormant; replaced by `bootc switch`) | —   |
| `core`     | operator: ssh entry, Podman Desktop   | no  | podman socket, storage, secrets store   | yes     |
| `equip`    | quadlet container, deterministic code | no  | `Secret=` API keys + podman socket      | **yes — the only one** |
| `creature` | `pi`, `UserNS=auto`, resource-limited; root is a boot-time quadlet, children are API-cast on request | yes | its broker socket (+ workspace) | none |

There is **one agent type, `creature`**. The **root creature** (`c0`)
starts from a quadlet shipped in the image and is the human's default
attach point (D6); every other creature is cast on request beneath an
existing one (D8). The root creature plays the orchestrator role for
the swarm.

`equip`'s verb surface, kept deliberately small: cast/stop/list
creatures (`equip` derives the child id from the caller — never raw
podman passthrough), web search via exa, external tool calls (stdio MCP
toolkits run as `equip` child processes), creature↔creature message
routing, and an audit log of every call. Recursive casting makes the
**depth and descendant caps load-bearing** — they are the only thing
between a prompt-injected creature and a fork bomb of agents. Its rigor
budget goes to input validation: every byte it parses was authored by a
potentially injected model.

### D8 — Sockets are identity; grants are explicit

All agent communication is Unix domain sockets, strict hub-and-spoke
with `equip` as the hub. Agents have no other reachable surface.

- `equip` binds one socket per creature *before* casting it, and mounts
  exactly that socket into exactly that container. Which socket a
  connection arrives on *is* the creature's identity and selects its
  verb menu — positional, kernel-enforced by the mount, unforgeable, no
  handshake or token protocol. (`SO_PEERCRED` plus each creature's
  unique `UserNS=auto` UID range is available as a free cross-check.)
- Creature ids are **hierarchical and equip-assigned**: the root is
  `c0`; a `cast` under `c0.1` yields `c0.1.<n>`. The id is derived from
  the caller's positional identity, never taken from the request, so the
  tree is unforgeable. One namespace serves three trees at once — the
  cast hierarchy, the creature's broker/session socket name
  (`<id>.sock`), and (if adopted) its beads work-item id — so cast tree,
  session tree, and work graph coincide. See [`inspiration.md`](./inspiration.md).
- Creature tool menus are **default-empty plus explicit grants**, fixed
  at cast time: `cast(tools=[...])`. A child's menu must be a subset of
  its caster's, so a creature only hands down capability it already
  holds. Every tool a creature has traces to one audited `cast`; a
  missing grant fails loud. Authority is position in the tree plus a
  granted menu, not a type. Grants beyond the tool menu — control scope
  and persistence — are set through the operator channel (D10).
- No OAuth anywhere. The MCP authorization spec applies to HTTP
  transports and explicitly directs local transports to environment
  credentials instead
  (<https://modelcontextprotocol.io/specification/2025-06-18/basic/authorization>).
  Possession of the mounted socket is the authorization. Upstream API
  keys are podman secrets mounted into `equip` only; agents ask `equip`
  to *spend* keys and never hold them.

### D9 — Build `equip`; adopt the substrate

`equip` is written here — small, deterministic, and shaped to D7/D8.
The creature work and session substrate (beads, zmx) is adopted, not
written. Prior art and the reasoning behind each choice live in
[`inspiration.md`](./inspiration.md).

### D10 — Grants beyond tools: scope, persistence, and the operator channel

Two grant dimensions sit alongside the tool menu (D8). Both are
exercised through `equip`: a creature never holds the podman socket, so
even an elevated creature acts only by asking `equip`, which checks the
grant first.

- **Control scope** — which other creatures this one may steer, stop,
  or inspect. The default is the creature's own subtree (its
  descendants). The elevated scope adds adjacent branches — sibling
  subtrees and their descendants — but never ancestors. `c0`, as root,
  defaults to the whole tree.
- **Persistence** — a cast creature is ephemeral and is gone after a
  reboot. A persistence grant has `equip` back the creature with a
  quadlet so it auto-starts. `c0` ships persistent in the image; `equip`
  grants persistence to another creature by writing a quadlet into
  `core`'s home, which survives reboot and `bootc upgrade`.

Grants reach a creature through two channels:

- **Cast-time**, creature to child: tool menus only, attenuated (a
  subset of the caster's). An injected creature cannot mint more
  capability than it holds.
- **Operator**, human to any creature through `equip`'s management
  layer: audited, and able to escalate beyond the parent. Control-scope
  elevation and persistence are operator-only — they cross isolation and
  lifecycle boundaries a creature must not cross on its own.

`c0` is not a distinct type. Its tree-wide scope, persistence, and
default attach point are operator grants the image pre-authorizes. The
same grants are available to any creature through the operator channel;
`c0` is the creature granted the most by default.

## 3. Repository layout

The repo is intentionally small enough to audit in one sitting:

```
Containerfile      The derived machine-os image. The whole OS build.
equip/             Source for the `equip` broker (D7–D10).
os/                Files COPY'd into the image (quadlets, config).
arch.md            This document.
inspiration.md     Prior art for equip + the creature substrate; what we take from each.
AGENTS.md          Agent operating instructions; points here.
skills/            Reference documentation for the tools in play.
```

Every new file must earn its place. Prefer extending the Containerfile
and `os/` over adding scripts, generators, or build layers.
