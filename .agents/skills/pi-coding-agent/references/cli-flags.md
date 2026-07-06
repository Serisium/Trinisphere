# Pi CLI flags relevant to trinisphere

Source: `https://github.com/badlogic/pi-mono/blob/main/packages/coding-agent/README.md`. Binary name: `pi` (installed by `npm i -g @mariozechner/pi-coding-agent`).

## Modes

| Flag | Mode | Notes |
|---|---|---|
| (default) | Interactive TUI | Editor + streaming output. The v1 manager ran this (v1 arch option (a), superseded — see ARCHITECTURE.md D6/D7). |
| `-p`, `--print` | Print | Single response, accepts piped stdin, exits. |
| `--mode json` | JSON | Streams every event as a JSON line on stdout. |
| `--mode rpc` | RPC | LF-delimited JSONL request/response over stdin/stdout. The v1 manager ran this for v1 option (b) "manager runs in `--mode rpc` and a thin HTTP wrapper exposes it" (v1 arch, superseded — see ARCHITECTURE.md D6). See `rpc-mode.md`. |

Pi also has SDK mode (importing the package), which is not used by trinisphere — every trinisphere-controlled pi is a child process.

## Session flags

| Flag | Effect | trinisphere usage |
|---|---|---|
| `--no-session` | Ephemeral. Pi neither reads nor writes a session file. | **Worker default** (v1 invocation; workers stay ephemeral by default — ARCHITECTURE.md D10). |
| `--session <path\|id>` | Use a specific session file or partial UUID. | Future: `--session $PI_SWARM_AGENT_ID` once persistent sessions land (v1 arch, superseded — persistence is an operator grant, ARCHITECTURE.md D10). |
| `--fork <path\|id>` | Copy an existing session into a new file in the current project. | Not used by trinisphere v1. |
| `-c`, `--continue` | Resume the most recent session in the current `cwd`. | Not used by workers because each container has a fresh cwd. |
| `-r`, `--resume` | Browse and pick a past session. | Interactive only; not used by trinisphere. |
| `--session-dir <dir>` | Override session storage location for this invocation. | Could be set per-worker if persistence is enabled. See also `PI_CODING_AGENT_SESSION_DIR`. |

## Model flags

| Flag | Notes |
|---|---|
| `--provider <name>` | Anthropic, OpenAI, etc. |
| `--model <pattern>` | Model identifier with optional thinking suffix, e.g. `sonnet:high`. |
| `--thinking <level>` | `off \| minimal \| low \| medium \| high \| xhigh`. |

The Quadlet sets these via env vars baked into the per-instance env file (v1 `swarm_spawn(agentId, model?, initialPrompt?)` — v1 arch, superseded; spawning is an `equip` verb per ARCHITECTURE.md D7).

## Working directory

Pi uses `process.cwd()` at launch as the project root. The Quadlet template sets `WorkingDirectory=` to the worker's per-instance workspace (e.g. `/var/lib/pi-swarm/workers/${agentId}`) so each worker has an isolated cwd.

`PI_CODING_AGENT_SESSION_DIR` overrides where `~/.pi/agent/sessions/` is rooted. Useful if you want session files inside the workspace volume rather than the container's home.

## The exact worker invocation (v1 arch, superseded)

```
Exec=pi --no-session
```

That's the whole worker boot command. Everything else (model, agent id, initial prompt) flows through env vars and the manager-driven RPC channel — there is no static prompt argument because the worker exists to serve bus messages.

## Flags trinisphere does **not** use

- `--print` / `-p` — workers are long-running, not request-response.
- `-r` / `--resume` — interactive picker.
- `--mode json` — the worker extension forwards events to the bus directly, bypassing the JSON-on-stdout channel.

## Verifying the current flag list

`pi --help` against the version pinned in `package.json` is the source of truth. The README is authoritative but lags features by a release or two.
