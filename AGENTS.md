# Project: trinisphere

Trinisphere is a virtual machine or bare-metal OS which provides
container-based isolation and management tools to a tree-based fleet
of agent workers. It is implemented as a custom bootc OS image —
derived from `quay.io/podman/machine-os` for the Podman Desktop VM
target — that hosts the workers as rootless containers under the
`core` user.

## Governing documents

- **`README.md` is a statement of fact for the repository's current
  state.** It is human-curated and sacred. Never modify it. If it
  becomes out of date, suggest edits or additions to the human instead
  of making them yourself.
- **`ARCHITECTURE.md` holds this project's architectural decisions.**
  It may be agent-written and may contain historical detail. Read it
  before any non-trivial change. You are not permitted to make changes
  elsewhere in the project that violate a decision in `ARCHITECTURE.md`
  unless explicitly told to. When such a decision is overridden,
  `ARCHITECTURE.md` must be updated to match the new decision. It
  contains only settled decisions — never add speculative/deferred
  material to it. Where it and `README.md` disagree, the README is the
  newer decision: update `ARCHITECTURE.md` to follow it.
- **[`.agents/INSPIRATION.md`](.agents/INSPIRATION.md) holds the
  prior-art research** behind the `equip` broker and the work/session
  substrate — which external projects validate each design slice and
  what we take from each. It is context, not decisions. **Read it
  whenever the user asks architecture questions, asks about other
  projects, or asks about integration points with other projects**
  (e.g. sandbox-runtime, stromboli, asb, conducctor, shisad, ToolHive,
  beads, zmx).

## Working rules

- **Small and auditable beats fast.** The human is following every
  file. Prefer one well-explained file over three generated ones. Do
  not scaffold ahead of the current iteration's scope
  (`ARCHITECTURE.md` §4).
- The whole OS build is the root `Containerfile` plus `os/`. No build
  scripts, no CI, no TS workspace — don't reintroduce them without
  being asked.
- Everything deploys as a container (ARCHITECTURE.md D4). Nothing is
  installed on the host OS; the manager-on-host design from v1 is dead.
- The trust invariant (ARCHITECTURE.md D7): no model-bearing container
  gets secrets, the podman socket, or network — **workers are never
  given network access; there is no override**. All authority is
  `equip` broker verbs over mounted Unix sockets. Never mount the
  podman socket or a `Secret=` into a worker (the agent containers).
- One agent type: `worker` (ARCHITECTURE.md D7/D8). No manager/worker
  split. A worker *spawns* children via an `equip` verb (it requests;
  `equip` performs), ids are hierarchical and equip-assigned, and
  grants attenuate down the tree. Tree depth is written `t0`, `t1`, …
  (t0 = project roots); same-level authority is a **horizontal
  control** grant (D10). The older terms "creature"/"cast"/"control
  scope" are retired — say "worker"/"spawn"/"horizontal control".
- **After editing any `.md` file, re-check cross-references.** Update
  section numbers, decision ids (D1–D11), file names, and links in the
  other docs (`AGENTS.md`, `ARCHITECTURE.md`, `.agents/INSPIRATION.md`,
  `.agents/skills/`) that point at what you changed. A dangling `§` or renamed
  file reference is a bug.
- Build/test loop: `podman build -t localhost/trinisphere-os:dev .`,
  then `podman machine os apply containers-storage:localhost/trinisphere-os:dev --restart`,
  then verify over `podman machine ssh`.

## Skills

`.agents/skills/` holds reference docs (progressive disclosure: read a
`SKILL.md` only when its trigger hits, follow its `references/` links
only as routed).

Citation convention: skills cite `ARCHITECTURE.md` by decision id
(`D4`) or section (`§3`), never by file:line — line numbers are
brittle and break on every edit (see the `skill-maintenance` skill).

Active for this iteration:

- [`bootc`](.agents/skills/bootc/SKILL.md) — editing the Containerfile; `bootc
  status`/`switch`/`rollback`; what survives an image swap.
- [`podman`](.agents/skills/podman/SKILL.md) — rootless podman, the REST
  socket, image storage.
- [`quadlet`](.agents/skills/quadlet/SKILL.md) — `.container` files under
  `/etc/containers/systemd/users/`, key mapping, daemon-reload rules.
- [`systemd-units`](.agents/skills/systemd-units/SKILL.md) — user units,
  linger, journald debugging.
- [`fcos-butane-ignition`](.agents/skills/fcos-butane-ignition/SKILL.md) —
  Fedora CoreOS, Butane, and Ignition: the first-boot provisioning layer
  under machine-os and the bare-metal/hypervisor install path (D3);
  what podman machine's generated Ignition provisions and why
  `--ignition-path` is off-limits; image-vs-Ignition boundary.
- [`agent-sandboxing`](.agents/skills/agent-sandboxing/SKILL.md) — the
  network-denial + socket-brokering pattern behind D7/D8 (Anthropic
  sandbox-runtime and friends); load before touching worker isolation.
- [`beads`](.agents/skills/beads/SKILL.md) — the `bd` work substrate:
  hierarchical ids, ready/claim queueing, memory, socket server mode.
- [`dolt`](.agents/skills/dolt/SKILL.md) — the database behind beads:
  `dolt sql-server`, Unix-socket multi-writer mode, branches/remotes.
- [`architecture-docs`](.agents/skills/architecture-docs/SKILL.md) —
  conventions for maintaining `ARCHITECTURE.md`; load before editing
  it.
- [`skill-maintenance`](.agents/skills/skill-maintenance/SKILL.md) — **load
  before creating, editing, moving, or deleting any skill**; the Agent
  Skills format (Anthropic level 1/2/3 + agentskills.io spec),
  citation workflow, AGENTS.md sync, `skills-ref validate`.

Dormant (kept for when the `pi` workload returns; don't load
otherwise): [`pi-coding-agent`](.agents/skills/pi-coding-agent/SKILL.md),
[`typebox`](.agents/skills/typebox/SKILL.md), [`vitest`](.agents/skills/vitest/SKILL.md),
[`biome`](.agents/skills/biome/SKILL.md),
[`tsc-project-refs`](.agents/skills/tsc-project-refs/SKILL.md). Each opens
with a dormant-skill banner: their trinisphere-specific passages
(`packages/`, the bus protocol) describe the swept v1 design and are
marked "(v1 arch, superseded)" inline; the upstream technical content
remains valid. Trust `ARCHITECTURE.md` on any conflict.
