---
name: dolt
description: Reference for Dolt, the git-like MySQL-compatible database that ships as trinisphere's second structural quadlet and backs beads (ARCHITECTURE.md D4/D11). Use when authoring or debugging the dolt quadlet, dolt sql-server flags, Unix-socket connections, multi-writer concurrency, branches/commits/remotes of the task database, or backups. Triggers: dolt, dolt sql-server, sql-server --socket, DoltHub, dolt branch, dolt remote, dolt backup, MySQL compatible, versioned database, cell-level merge, task tree storage.
---

# Dolt — the database behind the work substrate

## What this skill is

Dolt (https://github.com/dolthub/dolt) is a MySQL-compatible SQL
database with git semantics: commits, branches, merges (cell-level),
diffs, and remotes for the data itself. Beads uses it as its storage
backend; trinisphere runs it as the `dolt` quadlet — one of the two
containers defined at build time (ARCHITECTURE.md D4).

## Role in trinisphere

README.md: "dolt is a git-like, MySQL compatible database. It stores
your task tree, distributes memory to agents, and is the storage layer
backing beads." Per D11 it runs in **multi-writer server mode** so many
workers and `equip` write the one task tree concurrently — beads'
embedded mode is single-writer and cannot serve a swarm.

## Server mode

`dolt sql-server` starts a MySQL-compatible server
(https://docs.dolthub.com/cli-reference/cli#dolt-sql-server). The
decisions that matter here:

- **Unix domain socket, no TCP.** The server listens on a UDS
  (`--socket` / the `listener.socket` key in `config.yaml`), and the
  quadlet carries `Network=none` — consistent with D7/D8, the socket
  is mounted into exactly the containers that may use it. Beads
  clients reach it with `bd --server-socket <path>`.
- **`--data-dir`** makes subdirectories independently accessible
  databases; the task database lives on a volume that survives
  `bootc upgrade` (image-managed paths are wiped on swap — see the
  `bootc` skill).
- Any MySQL client works for inspection (`mysql -S <socket>`), which
  is also how to debug when `bd` misbehaves: the tables are plain SQL.

## Git semantics worth knowing

- `dolt commit` / `branch` / `merge` version the *data*; cell-level
  merge means concurrent writers rarely conflict, and hash-based ids
  (beads' `bd-a1b2`) avoid the rest.
- `dolt remote` + push/pull sync databases between machines the way
  git syncs repos — the eventual story for moving a task tree between
  a VM and a bare-metal install (D3).
- `dolt backup` manages restorable server backups; prefer it over
  copying the data directory of a live server.

## Quadlet notes

- One writer process per data directory: exactly one `dolt sql-server`
  quadlet owns the database. Workers never get the data directory
  mounted — only the socket.
- The server is infrastructure with no model inside; it sits in the
  D7 tier table between `equip` and `worker` with network `none`.

## Authoritative URLs

- Repo: https://github.com/dolthub/dolt
- CLI reference: https://docs.dolthub.com/cli-reference/cli
- sql-server config (socket, data-dir): https://docs.dolthub.com/sql-reference/server/configuration
