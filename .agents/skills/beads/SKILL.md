---
name: beads
description: Reference for beads (bd), the Dolt-backed distributed graph issue tracker adopted as trinisphere's work substrate (ARCHITECTURE.md D11). Use when working on the task tree, worker ids, work queueing, agent memory, inter-agent messaging, or the dolt quadlet's clients. Triggers: beads, bd, bd init, bd ready, bd claim, bd remember, bd prime, beads-mcp, issue tracker, task graph, work item, hierarchical ids, dependency graph, agent memory, --server-socket.
---

# beads (`bd`) — the work substrate

## What this skill is

Beads is a "distributed graph issue tracker for AI agents, powered by
Dolt" (https://github.com/gastownhall/beads). It replaces markdown
TODO plans with a dependency-aware graph of work items so agents
handle long-horizon work without losing context. Trinisphere adopts it
as-is (ARCHITECTURE.md D9/D11) — a single static Go binary plus an MCP
server (`beads-mcp`).

## Role in trinisphere

The task tree README.md describes ("each task gets its own container")
*is* the beads issue graph, stored in the `dolt` quadlet (D11):

- **Hierarchical ids** — epics nest as `bd-a3f8` → `bd-a3f8.1` →
  `bd-a3f8.1.1`. This is the worker naming tree (D8): one id names the
  work item, the worker container, and its socket.
- **Queueing** — `bd ready` deterministically lists unblocked work;
  `bd update --claim` atomically assigns + marks in-progress
  (collision-safe via hash ids like `bd-a1b2`).
- **Provenance** — typed links (`parent-child`, `discovered-from`,
  `relates_to`, `duplicates`, `supersedes`) make "worker discovered
  new work and spawned a child to own it" a first-class edge.
- **Memory** — `bd remember` / `bd prime` persist agent knowledge
  across sessions; compaction ("memory decay") summarizes old closed
  work to save context window.
- **Messaging** — a `message` issue type with threading (`--thread`)
  gives inter-agent mail.

## Deployment mode: server, not embedded

Beads has two Dolt modes (https://github.com/gastownhall/beads):

- **Embedded (upstream default)** — Dolt runs in-process under
  `.beads/embeddeddolt/`, **single-writer only** (file locking
  enforced). Right for one agent; wrong for a swarm.
- **Server** — connects to an external `dolt sql-server` and
  **supports multiple concurrent writers**. This is trinisphere's mode
  (D11): the `dolt` quadlet runs the server, and clients connect over
  a **Unix domain socket** with `--server-socket`. The beads docs call
  socket mode out as the fit for sandboxed environments where
  file-level access control is simpler than network allowlists —
  exactly the D7/D8 no-network model. Note auto-start is not supported
  in socket mode: the server must already be running (the quadlet's
  job).

## Working notes

- Install is a system-wide CLI (`npm install -g @beads/bd`, Homebrew
  `beads`, or the install script); never vendor the beads repo.
- `bd init` wants to write `AGENTS.md` guidance and agent hooks into
  the repo it runs in; inside trinisphere that initialization belongs
  to the image/equip setup, not to this repo — use `--stealth` /
  `--skip-agents` when experimenting locally.
- `.beads/issues.jsonl` is an export for viewers and interchange, not
  the source of truth; use `bd backup` for restorable backups.
- Ships an MCP server (`beads-mcp` on PyPI) if verbs-over-MCP ever
  beats shelling out to `bd`.

## Authoritative URLs

- Repo: https://github.com/gastownhall/beads
- Docs: https://gastownhall.github.io/beads/
- Embedded-mode background: https://www.dolthub.com/blog/2026-04-02-restoring-beads-classic/
