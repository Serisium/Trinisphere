# Trinisphere — Architecture

**Status:** Target architecture as of 2026-07-06.

This document specifies the project's intended end state — the
architecture every iteration builds toward, not a snapshot of what is
built today. Every entry is a settled decision; if something isn't
here, it isn't decided. Do not add speculative options, maybes, or
deferred "might later" material — only decisions.

`README.md` is the human-curated statement of the project and takes
precedence: when this document and the README disagree, the README is
the newer decision and this document must be updated to match it.

---

## 1. What this is

Trinisphere is a virtual machine or bare-metal OS which provides
container-based isolation and management tools to a tree-based fleet
of agent workers.

The primary form is a custom operating system image for the Podman
Desktop virtual machine. The VM that Podman Desktop runs
(`podman machine`) is itself a bootc system booted from
`quay.io/podman/machine-os`. We derive our own image from that base
and tell the machine to switch into it. A bare-metal image with the
same functionality is the second supported target (D3).

The goal is a swarm of agent workers running as containers inside
that system, visible and manageable through Podman Desktop. This
document specifies that target; the project grows toward it one
auditable file at a time.

## 2. Decisions

### D1 — VM base image: `quay.io/podman/machine-os:<podman-major.minor>`

The base for the VM image is the machine's own OS — the bootc image
`podman machine` boots, `quay.io/podman/machine-os`. Deriving from it
keeps every machine-specific bit — virtiofs mounts, the API socket
forwarding, the `core` user, rootless podman defaults — without
re-creating any of it.

The tag must match the podman version inside the VM
(<https://docs.podman.io/en/latest/markdown/podman-machine-os-apply.1.html>).
We build from `:5.8` to match the podman 5.8.2 client.

### D2 — VM deployment: `podman machine os apply`

The image reaches the VM with `podman machine os apply <image>` — for a
local build, `podman machine os apply
containers-storage:localhost/trinisphere-os:dev --restart` — which runs
`bootc switch` inside the machine. No qcow2 builds, no cloud-init, no
Proxmox. Rollback is `podman machine ssh sudo bootc rollback` or
re-applying the stock `quay.io/podman/machine-os` tag.

### D3 — Deployment targets: Podman Desktop VM and bare metal

Two targets are supported, with the same `os/` payload and the same
runtime behavior:

- **Podman Desktop VM** — the primary target; deployed per D2.
- **Bare metal** — an atomic bootc image suited for installation on a
  physical machine and remote control. Installation follows the Fedora
  bootc bare-metal paths
  (<https://docs.fedoraproject.org/en-US/bootc/bare-metal/>): Anaconda
  with the `ostreecontainer` kickstart verb, a bootc-image-builder
  generated ISO, or `bootc install to-disk` run from the image itself.

A remote installation is managed by adding it to Podman Desktop:
`podman system connection add trinisphere ssh://core@<IP>`
(<https://docs.podman.io/en/latest/markdown/podman-system-connection-add.1.html>).

Images are built for the target machine's architecture (Apple Silicon
VM → arm64; typical bare metal → x86_64). One image per target; no
multi-arch manifest lists.

### D4 — Everything runs as containers; the OS image stays minimal

Red Hat's documented approach for bootc / image-mode hosts is
that the host image stays minimal and applications run as containers
managed by quadlets shipped in the image
(<https://docs.redhat.com/en/documentation/red_hat_enterprise_linux/9/html/using_image_mode_for_rhel_to_build_deploy_and_manage_operating_systems/managing-users-groups-ssh-key-and-secrets-in-image-mode-for-rhel_using-image-mode-for-rhel-to-build-deploy-and-manage-operating-systems>,
and the quadlet docs at
<https://docs.podman.io/en/latest/markdown/podman-systemd.unit.5.html>).

Concretely:

- Two structural quadlets ship in the image at
  `/etc/containers/systemd/users/`, instantiated for the `core` user's
  rootless podman: the **`equip` broker** (D7) and the **`dolt` work
  substrate** (D11). These are the only containers defined at build
  time; both are infrastructure and contain no model.
- Every worker is ephemeral — a plain container `equip` spawns through
  the podman API when a task needs one (D7). No systemd template units,
  no `systemctl --user` from inside a container. A worker gains
  persistence only by operator grant, which writes a quadlet into
  `core`'s home (`~core/.config/containers/systemd/`), not the image
  (D10).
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
the per-worker sockets (D8) without changing anything beneath it. The
current iteration is managed over `podman machine ssh` with tmux inside
the VM; a worker is reached with `podman exec` into its container.

### D7 — One armed container: the `equip` broker

The trust invariant of the whole system:

> **No container that contains a model holds ambient authority — no
> secrets, no podman socket, no network. Exactly one container,
> `trinisphere-equip`, holds all three, and it contains no model.**

Rationale: any LLM-bearing process is prompt-injectable, so the model
may only *propose* actions; deterministic code decides what executes.
The podman socket in particular is transitively core-equivalent (it can
mount any path `core` reads, including the secrets store), so it can
never live alongside an agent — which is why spawning a worker is an
`equip` verb a worker may *request* but never perform.

The tiers, from most to least privileged:

| Tier     | Form                                  | LLM | Holds                                  | Network |
|----------|---------------------------------------|-----|----------------------------------------|---------|
| `root`   | admin plane                           | no  | everything (dormant; replaced by `bootc switch`) | —   |
| `core`   | operator: ssh entry, Podman Desktop   | no  | podman socket, storage, secrets store   | yes     |
| `equip`  | quadlet container, deterministic code | no  | `Secret=` API keys + podman socket      | **yes — the only one** |
| `dolt`   | quadlet container, work substrate (D11) | no | the task tree + agent memory store    | none (UDS only) |
| `worker` | `UserNS=auto`, resource-limited; spawned via the podman API per task | yes | its broker socket, its dolt socket (+ workspace) | none |

There is **one agent type, `worker`**. Workers at tier 0 (`t0`) are the
roots of the task tree — one per project — and every other worker is
spawned on request beneath an existing one (D8). Which workers a worker
may steer is a grant, not a type (D10).

`equip`'s verb surface, kept deliberately small: spawn/stop/list
workers (`equip` derives the child id from the caller — never raw
podman passthrough), web search via exa, external tool calls (stdio MCP
toolkits run as `equip` child processes), worker↔worker message
routing, and an audit log of every call. Recursive spawning makes the
**depth and descendant caps load-bearing** — they are the only thing
between a prompt-injected worker and a fork bomb of agents. Its rigor
budget goes to input validation: every byte it parses was authored by a
potentially injected model.

### D8 — Sockets are identity; grants are explicit

All agent communication is Unix domain sockets, strict hub-and-spoke
with `equip` as the hub. Agents have no other reachable surface.

- `equip` binds one socket per worker *before* spawning it, and mounts
  exactly that socket into exactly that container. Which socket a
  connection arrives on *is* the worker's identity and selects its
  verb menu — positional, kernel-enforced by the mount, unforgeable, no
  handshake or token protocol. (`SO_PEERCRED` plus each worker's
  unique `UserNS=auto` UID range is available as a free cross-check.)
- Worker ids are **hierarchical and equip-assigned**, and coincide with
  the task tree stored in dolt (D11): each task gets its own container,
  so one id names the worker, its broker socket (`<id>.sock`), and its
  beads work item — spawn tree, session tree, and work graph are the
  same tree. The id is derived from the caller's positional identity,
  never taken from the request, so the tree is unforgeable. Depth in
  the tree is written `t0`, `t1`, `t2`, … — project roots are t0
  workers, their children t1, and so on. See
  [`INSPIRATION.md`](.agents/INSPIRATION.md).
- Worker tool menus are **default-empty plus explicit grants**, fixed
  at spawn time: `spawn(tools=[...])`. A child's menu must be a subset
  of its spawner's, so a worker only hands down capability it already
  holds. Every tool a worker has traces to one audited `spawn`; a
  missing grant fails loud. Authority is position in the tree plus a
  granted menu, not a type. Grants beyond the tool menu — horizontal
  control and persistence — are set through the operator channel (D10).
- No OAuth anywhere. The MCP authorization spec applies to HTTP
  transports and explicitly directs local transports to environment
  credentials instead
  (<https://modelcontextprotocol.io/specification/2025-06-18/basic/authorization>).
  Possession of the mounted socket is the authorization. Upstream API
  keys are podman secrets mounted into `equip` only; agents ask `equip`
  to *spend* keys and never hold them.

### D9 — Build `equip`; adopt the substrate

`equip` is written here — small, deterministic, and shaped to D7/D8.
The work and session substrate is adopted, not written: beads on dolt
(D11) and zmx. Prior art and the reasoning behind each choice live in
[`INSPIRATION.md`](.agents/INSPIRATION.md).

### D10 — Grants beyond tools: horizontal control, persistence, and the operator channel

Two grant dimensions sit alongside the tool menu (D8). Both are
exercised through `equip`: a worker never holds the podman socket, so
even an elevated worker acts only by asking `equip`, which checks the
grant first.

- **Horizontal control** — which other workers this one may message,
  manage, steer, stop, or start. The default is the worker's own
  subtree (its descendants). A horizontal-control grant adds workers on
  the same node hierarchy — sibling subtrees and their descendants —
  but never ancestors. A t0 worker with horizontal control acts as the
  operator's quick assistant, routing tasks into other t0 projects; a
  t1 worker with horizontal control can spin off workers that report
  back to its project root.
- **Persistence** — a spawned worker is ephemeral and is gone after a
  reboot. A persistence grant has `equip` back the worker with a
  quadlet so it auto-starts, never gets pruned, and suits long-running
  tasks. `equip` grants persistence by writing a quadlet into `core`'s
  home, which survives reboot and `bootc upgrade`.

Grants reach a worker through two channels:

- **Spawn-time**, worker to child: tool menus only, attenuated (a
  subset of the spawner's). An injected worker cannot mint more
  capability than it holds.
- **Operator**, human to any worker through `equip`'s management
  layer: audited, and able to escalate beyond the parent.
  Horizontal-control elevation and persistence are operator-only — they
  cross isolation and lifecycle boundaries a worker must not cross on
  its own.

### D11 — Work substrate: beads on a shared dolt server

The task tree and agent memory live in
[beads](https://github.com/gastownhall/beads) (`bd`), backed by
[Dolt](https://github.com/dolthub/dolt) — a git-like, MySQL-compatible
database. Both are adopted as-is (D9).

- The `dolt` quadlet (D4) runs Dolt in **multi-writer server mode**
  (`dolt sql-server` listening on a Unix domain socket; see
  <https://docs.dolthub.com/cli-reference/cli#dolt-sql-server>), so
  many workers and `equip` can read and write the one task tree
  concurrently. Beads' embedded mode is single-writer and does not fit
  a swarm.
- The server listens on a Unix domain socket only — the container has
  no network, consistent with D7/D8. Clients connect with beads'
  `--server-socket` flag; beads documents socket mode as the fit for
  sandboxed environments (<https://github.com/gastownhall/beads>).
- Beads' hierarchical issue ids (`bd-a3f8` → `bd-a3f8.1`) are the same
  tree as worker ids (D8); `bd ready` / `bd update --claim` are the
  swarm's pull-and-claim queue; `bd remember` / `bd prime` distribute
  memory to agents across sessions.

## 3. Repository layout

The repo is intentionally small enough to audit in one sitting:

```
README.md          Human-curated statement of the project. Takes precedence over this file.
ARCHITECTURE.md    This document.
Containerfile      The derived machine-os image. The whole OS build.
equip/             Source for the `equip` broker (D7–D10).
os/                Files COPY'd into the image (quadlets, config).
.agents/INSPIRATION.md   Prior art for equip + the work substrate; what we take from each.
AGENTS.md          Agent operating instructions; points here.
.agents/skills/    Reference documentation for the tools in play (Agent Skills format).
```

Every new file must earn its place. Prefer extending the Containerfile
and `os/` over adding scripts, generators, or build layers.

## 4. Current iteration

Prove the derived image end-to-end: the Containerfile builds, applies
to the machine per D2, and the hello-world quadlet is visible in Podman
Desktop. Nothing beyond the root `Containerfile` and `os/` is in scope.
