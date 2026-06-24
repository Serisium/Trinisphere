# Inspiration — prior art for the `equip` broker

Research notes behind arch.md D7–D9 (June 2026). None of these is
adopted as a dependency; each independently validates a slice of the
design, and the "what we take" line is the part worth re-reading when
implementing that slice. This file is context, not decisions — arch.md
remains the authority.

## The same architecture, independently invented

### [syoyo/sandbox-setup](https://github.com/syoyo/sandbox-setup)

Runs Claude Code / Codex in a bubblewrap sandbox with `--unshare-net`
(no network namespace at all). API credentials and the GitHub MCP
server stay on the host; reverse Unix-socket bridges are bind-mounted
read-only into the sandbox, and the agent receives a per-session dummy
token that the host-side proxy swaps for the real one.

**What we take:** proof that the socket-bridge-into-networkless-sandbox
mechanics work end-to-end with real coding agents; the "credentials
never enter the sandbox, only a bridged socket does" discipline.

### [anthropic-experimental/sandbox-runtime](https://github.com/anthropic-experimental/sandbox-runtime)

Claude Code's own sandbox (`srt`). On Linux it removes the network
namespace entirely and routes all traffic through host-side filtering
proxies listening on Unix sockets bind-mounted into the sandbox.

**What we take:** the same pattern one level down (HTTP proxy rather
than semantic tool calls) — `equip` lifts it from "filter the bytes" to
"broker the verbs."

## Each half of `equip`, productized

### [tomblancdev/stromboli](https://github.com/tomblancdev/stromboli)

REST API that spawns isolated Claude agents in **Podman** containers
via a mounted podman socket: per-container CPU/memory/timeout limits,
lifecycle hooks, agent tokens via podman secrets.

**What we take:** the spawn half — podman-socket spawn discipline,
resource limits per worker, secrets via `podman secret`. Gap: no tool
brokering; agents are assumed to have network.

### [evalops/asb](https://github.com/evalops/asb)

"Agents-first secret broker" (Go). Its `proxy` delivery mode has the
broker execute the downstream call while the agent receives only an
opaque handle — the credential never exists in agent memory. Grants are
bound to one tool/capability/resource with TTL, budgets, allowlisted
operations, and approval gating.

**What we take:** the grant semantics for D8 — narrow, explicit,
audited, default-deny; "agents spend keys via the broker, never hold
them." Gap: enterprise weight (Vault, Redis, Kubernetes attestation).

### [ethanbarclay/conducctor](https://github.com/ethanbarclay/conducctor)

Multi-agent Claude Code orchestration: per-agent Docker containers each
containing a tiny stdio bridge that forwards MCP JSON-RPC to a central
broker hub, which also routes inter-agent messages and spawns agents.

**What we take:** the hub-plus-stdio-bridge skeleton, and the
confirmation that the bus and the tool broker want to be one hub. Gap:
its bridge hop is HTTP to a host port; ours is a mounted UDS, which is
what buys `Network=none`.

### [shisa-ai/shisad](https://github.com/shisa-ai/shisad)

Long-running daemon between an LLM and external systems, built on the
assumption that prompt injection will succeed: the model proposes,
per-call policy enforcement in a separate trust domain decides.

**What we take:** the framing behind D7 — "the LLM is a planner, not an
executor" — and the per-call (not per-session) enforcement posture.
Gap: far heavier policy machinery than a single-VM swarm needs.

## The behind-`equip` catalog (not a replacement for it)

### [stacklok/toolhive](https://github.com/stacklok/toolhive) and [docker/mcp-gateway](https://github.com/docker/mcp-gateway)

MCP gateways: one endpoint, curated server catalog, each MCP server in
its own locked-down container, secrets injected by the gateway,
per-call interceptors/policy. ToolHive supports podman.

We dug into ToolHive specifically as a candidate to *replace* `equip`.
It can't, and the reason is structural, not a missing feature:

- **It isolates the wrong end.** ToolHive's threat model is "the MCP
  *server* may be malicious — wall the server off from the network, let
  the trusted client connect in." `--isolate-network` builds a
  per-server internal network with egress/DNS/ingress proxy sidecars so
  a rogue *tool* can't exfiltrate. Trinisphere's untrusted party is the
  mirror image: the *creature* (prompt-injectable `pi`), while the
  upstream (exa) is benign. ToolHive has no notion of a hostile client
  that must be denied network and pinned to a positional identity —
  that is D7/D8, and it would remain entirely ours to build around the
  outside of ToolHive.
- **Transport.** The proxy always terminates HTTP (SSE or
  streamable-http) on a host port; even for a stdio server it fronts it
  with HTTP. A `Network=none` creature can't reach it without
  reintroducing a socket bridge (socat UDS → loopback port) — so
  ToolHive doesn't free us from Unix sockets, it adds an HTTP segment in
  the middle.
- **Identity.** It authenticates inbound clients with OIDC + Cedar
  policies — the token-and-policy world D8 deliberately deletes. Our
  "which socket was mounted is who you are" has nowhere to live in it.
- **Lifecycle.** ToolHive *is* a spawner (creates containers via the
  podman API), colliding head-on with D7's rule that exactly one
  component (`equip`) spawns.

**The role it actually fits:** an upstream *behind* `equip`, never a
substitute. `equip` keeps every D7/D8 responsibility — network denial,
socket identity, per-creature grants, creature casting, secrets custody,
audit, message routing — and merely delegates *upstream tool execution*
to ToolHive instead of shelling out itself:

```
creature c0.1 (Network=none) ─ stdio MCP → mounted UDS ─┐
creature c0   (Network=none) ─ stdio MCP → mounted UDS ─┤
                                           equip broker ┤  (owns all client-side security)
                                                        └─ socat UDS→:port ─ ToolHive ─ exa server
                                                              (egress-isolated, OIDC, podman-spawned)
```

**What we take:** validation that "single brokered endpoint, servers
unreachable directly, secrets in the gateway" is the industry-standard
shape. **The trigger to add it:** sharpened from "a catalog of
third-party servers" — specifically, *several upstream MCP servers we
don't trust, each wanting its own network jail and audit*. At that
point ToolHive's per-server isolation is real value worth its weight.
For a single trusted upstream (exa by API key) it is pure overhead —
two container runtimes, OIDC we don't need, sidecar containers, and a
reintroduced socket bridge — to avoid the few lines where `equip` calls
exa directly.

## The work substrate (shared memory + dependency graph)

### [gastownhall/beads](https://github.com/gastownhall/beads) — `bd`, by Steve Yegge

A "distributed graph issue tracker for AI agents," Dolt-backed. It
replaces markdown TODO plans with a dependency-aware graph of work items
("beads") so agents handle long-horizon work without losing context.
The pieces that matter for trinisphere's `creature` model:

- **Hierarchical IDs.** Epics nest as `bd-a3f8` → `bd-a3f8.1` →
  `bd-a3f8.1.1`. This is exactly the creature naming tree (a creature
  casts a child named under it), already designed and battle-tested.
- **Typed dependency links** including `parent-child` and
  `discovered-from` (provenance). "Creature discovered new work and
  cast a child to own it" is a first-class edge, not prose.
- **Coordination primitives for a swarm.** `bd ready` deterministically
  lists unblocked work; `bd update --claim` atomically assigns + marks
  in-progress (collision-safe via hash IDs); a `message` issue type with
  threading gives inter-agent mail. These are the exact primitives a
  creature tree needs to pull, claim, and hand off work.
- **Persistent + compacting memory.** `bd remember` / `bd prime` survive
  sessions; old closed work decays to summaries to save context window.
- **Socket-friendly storage.** Server mode speaks a **Unix domain
  socket** — the docs explicitly call this out as better than network
  allowlists "in sandboxed environments (e.g. Claude Code)." That lines
  up precisely with trinisphere's no-network, socket-only model: `equip`
  could host the bd server and expose it to creatures as one more
  positional socket (or as `bd` verbs brokered through `equip`).
- Ships an MCP server (`beads-mcp`) and `bd setup` hooks for Claude/
  Codex; ghostex uses beads for its kanban "dump work, let an
  orchestrator hand it off" board.

**What we take:** the shared work substrate for the creature tree —
hierarchical IDs, `discovered-from`/`parent-child` provenance,
`ready`/`claim` queueing, and a socket-served store. The strong
convergence: creature IDs, bead IDs, and (below) zmx session names can
share **one** hierarchical namespace, so the cast tree, the work graph,
and the session tree are the same tree. **Build-vs-adopt:** unlike
`equip` (which we build), beads is plausibly adoptable as-is — it's a
single static Go binary with a socket mode and an MCP server, exactly
the shape that drops into the VM cleanly. Worth a real spike before we
hand-roll any work-tracking.

## The per-creature session mechanism

### [neurosnap/zmx](https://github.com/neurosnap/zmx) — by Eric Bower (pico.sh)

"Session persistence for terminal processes" — attach/detach without
killing, native scrollback restore (via `libghostty-vt`), multiple
clients per session. Deliberately *not* a window manager: no tabs/splits
(that's the OS WM's job). This is the **upstream** of the zmx fork
ghostex vendors; using it directly keeps us on the maintained tool while
staying ghostex-compatible (ghostex's fork adds a private IPC for native
pane refresh, so plain zmx attaches in a slightly degraded mode).

Why it's the right mechanism for "an interactive shell per creature that
both the human operator and the orchestrator share":

- **One daemon + one Unix socket per session** (the abduco model). That
  composes directly with D8: `equip` binds `<creature-id>.sock` as the
  creature's zmx socket alongside its broker socket. Socket location is
  env-driven (`ZMX_DIR`/`XDG_RUNTIME_DIR`), and **dir/socket permissions
  are configurable** (`ZMX_DIR_MODE`, `ZMX_LOG_MODE`) — the docs cite
  exactly the "shared group can attach" case, which is how we'd let the
  operator attach while keeping creatures out of each other's sockets.
- **Programmatic drive + human attach on the same session.** `zmx send`
  (raw PTY input), `zmx run` (command + exit-code tracking + `wait`),
  `zmx history`/`tail` (read scrollback) mean the manager/`equip` can
  steer a creature's terminal *and* a human can attach to watch — no
  separate control protocol. This is the concrete answer to the Level
  2.1 "shared interactive shell" requirement, and could subsume part of
  the bus for terminal-shaped interactions.
- **Multi-client upsert attach** (`attach` creates-or-joins) partially
  de-risks the gxserver "attach vs. launch" gate: a zmx session that
  `equip` created can be joined by additional clients, so a frontend
  attaching to an `equip`-cast session is the model zmx is built for.
- Built on `libghostty-vt` only (not full ghostty); a `pi` extension
  already exists ([deevus/pi-zmx](https://github.com/deevus/pi-zmx)),
  and creatures run `pi`.

**What we take:** zmx as the per-creature interactive-shell layer —
positional per-session sockets (composes with D8), permission-gated
group attach for the operator, and a programmatic PTY channel for the
orchestrator. **Build-vs-adopt:** adopt; it's a small, single-maintainer
Zig binary with an explicit "finishable, composable smol tool"
philosophy, and it's already what ghostex speaks.
