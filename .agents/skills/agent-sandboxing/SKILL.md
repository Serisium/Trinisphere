---
name: agent-sandboxing
description: Research reference for the sandboxing pattern behind trinisphere's trust invariant (ARCHITECTURE.md D7/D8) — deny the agent all network, broker every capability through Unix domain sockets, keep credentials outside the sandbox. Use when designing or reviewing worker isolation, equip's socket brokering, Network=none quadlet settings, secret handling, or when tempted to grant a worker network access (never do this). Triggers: sandbox, sandboxing, sandbox-runtime, srt, bubblewrap, unshare-net, network namespace, network isolation, socket bridge, prompt injection containment, credential isolation, egress, allowlist, worker network access.
---

# Agent sandboxing — the network-denial + socket-broker pattern

## What this skill is

Research notes on how production agent sandboxes isolate untrusted
LLM-bearing processes. Trinisphere's rule (ARCHITECTURE.md D7) is the
strict form of this pattern: **a worker never gets network access —
there is no override**. Every capability reaches a worker as a verb on
a Unix domain socket that `equip` mounted into it.

## Role in trinisphere

- D7 trust invariant: no model-bearing container holds secrets, the
  podman socket, or network. `equip` holds all three and contains no
  model.
- D8: sockets are identity — the mounted socket *is* the worker's
  credential. Nothing in this skill weakens that; it documents why the
  industry converged on the same shape.

## The pattern, as shipped by prior art

**Anthropic sandbox-runtime (`srt`)**
(https://github.com/anthropic-experimental/sandbox-runtime) — the
sandbox developed for Claude Code. Secure-by-default: "processes start
with minimal access, and you explicitly poke only the holes you need."
On Linux it uses bubblewrap with **network namespace isolation** — the
sandboxed process has no network at all — and routes permitted traffic
through host-side filtering proxies reachable only over Unix sockets
bind-mounted into the sandbox. It also restricts filesystem paths and
**Unix socket access** as first-class dimensions. Trinisphere lifts
this one level: instead of filtering HTTP bytes, `equip` brokers
semantic verbs.

**syoyo/sandbox-setup** (https://github.com/syoyo/sandbox-setup) —
runs coding agents under bubblewrap `--unshare-net`. API credentials
stay on the host; reverse Unix-socket bridges are bind-mounted
read-only into the sandbox, and the agent holds only a per-session
dummy token the host proxy swaps for the real one. Proof the
"credentials never enter the sandbox, only a bridged socket does"
discipline works end-to-end with real agents.

## Rules this implies for trinisphere work

1. **Worker quadlets always carry `Network=none`.** A task that needs
   the outside world gets a new `equip` verb or a stdio MCP toolkit run
   as an `equip` child process — never a network grant.
2. **Mount sockets, not secrets.** A worker's mounts are its broker
   socket, its dolt socket, and its workspace. `Secret=` lines belong
   only in the `equip` quadlet.
3. **Filter at the semantic layer.** srt filters at the HTTP layer
   because it can't know intent; `equip` knows the verb, so validation
   happens on parsed, typed requests — every byte a worker sends was
   authored by a potentially injected model.
4. **Assume injection succeeds.** The model proposes; deterministic
   code in a separate trust domain decides (the shisa-ai/shisad
   framing, https://github.com/shisa-ai/shisad). Depth and descendant
   caps on spawning are load-bearing, not nice-to-have.

## Authoritative URLs

- sandbox-runtime: https://github.com/anthropic-experimental/sandbox-runtime
- bubblewrap: https://github.com/containers/bubblewrap
- syoyo/sandbox-setup: https://github.com/syoyo/sandbox-setup
