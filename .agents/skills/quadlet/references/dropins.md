# Drop-in overrides

Drop-ins let you layer changes on top of an existing Quadlet without editing it. The Quadlet generator merges the source `.container` (etc.) plus any matching `.d/*.conf` files into the output `.service` at generator time. You then `daemon-reload` to pick up the new merged result.

## Drop-in directory layout

For a regular `foo.container`, Quadlet searches these `.d` directories (later overrides earlier):

1. `container.d/` — applies to **every** `.container` unit (rare; use with care)
2. `foo-.container.d/` — applies to `foo.container` and any `foo-bar.container` (truncated-name hierarchy, similar to systemd's `foo-.service.d/`)
3. `foo.container.d/` — applies only to `foo.container`

For a templated `foo@.container` instantiated as `foo@bar`:

1. `container.d/`
2. `foo-.container.d/`
3. `foo@.container.d/` — applies to **every** instance of the template
4. `foo@bar.container.d/` — applies only to instance `bar`

These directories are searched under each Quadlet source path (`/etc/containers/systemd/`, `~/.config/containers/systemd/`, etc.). Within a single `.d` directory, files are merged in lexical (alphabetical) order — that's why convention is to prefix with two-digit numbers (`10-network.conf`, `20-resources.conf`).

## Override semantics

Drop-ins are merged at the **section/key level**:

- **Single-valued keys** (e.g., `Image=`, `User=`, `WorkingDir=`) — the last value wins.
- **Multi-valued keys** (e.g., `Environment=`, `Volume=`, `Network=`) — values **accumulate** across the source and all drop-ins. To clear and reset a multi-valued key, set it to empty first (`Environment=`) on its own line, then re-add the values you want.
- **Sections** that don't exist in the source can be added by a drop-in. `[Service] Restart=...` in a drop-in works even if the source had no `[Service]` section.

Drop-ins can also reach into systemd's own sections, not just `[Container]`. Adding `[Unit] After=postgres.service` via a drop-in is fine.

## Example: extra volume for one unit

```ini
# ~/.config/containers/systemd/foo.container.d/10-extra-volume.conf
[Container]
Volume=%h/data:/data:ro
```

This adds a read-only data mount when starting `foo.service`, without touching the source `foo.container`.

## When drop-ins are appropriate (in trinisphere)

Use a drop-in for a **temporary host-side override** of a shipped quadlet (`equip`, `dolt`, the hello container) — a structural change you want to test without rebuilding the image. If the change should be permanent, edit the file in `os/` and rebuild (ARCHITECTURE.md D4).

Do not reach for drop-ins to vary workers: workers are not quadlets — `equip` spawns them through the podman API, and per-worker variation happens at spawn time via `equip`'s verb surface (ARCHITECTURE.md D4/D8).

## Daemon-reload requirement

Adding, removing, or editing a drop-in `.conf` requires `systemctl --user daemon-reload` (or `systemctl daemon-reload` for system units). The template itself does not need to change; the merged generator output does, and that's only re-derived on reload.

In trinisphere a runtime `daemon-reload` happens only when quadlet files on the host change: adding/editing a drop-in, or `equip` writing a persistence-granted worker quadlet into `~core/.config/containers/systemd/` (ARCHITECTURE.md D10). Routine worker spawn/stop goes through the podman API and never touches systemd (D4).

## Known issue #26555: drop-in path mixing

If two drop-in files share the same name (e.g., `10-override.conf`) but live in different parent directories — say one under `/etc/containers/systemd/foo-.container.d/` and another under `~/.config/containers/systemd/foo.container.d/` — the merge precedence is buggy when the parents don't share the same filesystem root. Avoid duplicate filenames across parent directories; prefer unique numeric prefixes (`10-`, `20-`, `30-`).

## Sources

- `podman-systemd.unit(5)` (drop-in section): <https://docs.podman.io/en/latest/markdown/podman-systemd.unit.5.html>
- systemd drop-in semantics (`systemd.unit(5)`): <https://www.freedesktop.org/software/systemd/man/systemd.unit.html>
- Issue #26555 (drop-in path mixing): <https://github.com/containers/podman/issues/26555>
- Issue #27716 (rootless drop-in edge case): <https://github.com/containers/podman/issues/27716>
