---
name: systemd-units
description: Author and reason about systemd user units for trinisphere — the quadlet-generated services for the equip broker and dolt work substrate under the core user, [Unit] ordering and dependencies (After=, Before=, PartOf=, BindsTo=, Requires=, Wants=), Restart=/RestartSec= tuning, templated services (foo@.service) and %-specifiers, loginctl linger, tmpfiles.d, and journalctl --user reads. Use when editing a quadlet's [Unit]/[Service]/[Install] sections; debugging why a user unit did not come up at boot; reading quadlet service logs with journalctl --user; verifying linger for the core user; or reasoning about systemctl --user, daemon-reload, and the unit search path. Workers are not systemd units — equip spawns them via the podman API (ARCHITECTURE.md D4); only an operator persistence grant turns a worker into a quadlet user unit (D10).
---

# systemd for trinisphere

systemd's job in trinisphere is narrow: supervise the quadlet-generated **user** services under the existing `core` user — the `equip` broker and `dolt` work substrate shipped in the image (ARCHITECTURE.md D4/D5), the current proof-of-life `trinisphere-hello.service`, and any persistence-granted worker quadlet `equip` writes into `~core/.config/containers/systemd/` (D10). **Workers are not systemd units.** `equip` spawns and stops them through the podman API (D4/D7); inspect a running worker with `podman ps` / `podman logs`, not `systemctl`.

## Why user units (not system units)

Everything runs under the `core` user's rootless podman (ARCHITECTURE.md D5). `systemctl --user` talks to a per-user systemd whose D-Bus socket is `$XDG_RUNTIME_DIR/systemd/private` (= `/run/user/$UID/systemd/private`). User unit files come from, high-to-low precedence: `$XDG_RUNTIME_DIR/systemd/user/` (Quadlet user generator drops here), `~/.config/systemd/user/` (user overrides, drop-ins), `/etc/systemd/user/`, `/usr/lib/systemd/user/`. User units never need sudo and have their own journal stream queryable with `journalctl --user`. See `references/user-units.md`.

## linger: the reason boot works (already enabled)

Without linger, the user manager exits when the last login session ends — user units would die on logout, and nothing would start at boot because nobody is logged in. With linger (`/var/lib/systemd/linger/<user>` exists), systemd-logind spawns the user manager **at system boot** and does **not** tear it down when sessions end. The machine-os base image already has linger enabled for `core` (ARCHITECTURE.md D5) — there is no `loginctl enable-linger` step to ship. That is why quadlet units with `[Install] WantedBy=default.target` (as in `os/trinisphere-hello.container`) auto-start at boot and survive any ssh disconnect. Verify with `loginctl show-user core` (`Linger=yes`) or `ls /var/lib/systemd/linger/`. For ad-hoc ssh shells, set `XDG_RUNTIME_DIR=/run/user/$(id -u)` so `systemctl --user` finds the bus.

## Picking dependency directives

| Want                                       | Use                |
| ------------------------------------------ | ------------------ |
| Ordering only (start A before B)           | `After=` / `Before=` |
| Stop B when A stops (one-way)              | `PartOf=`          |
| Stop B when A goes away unexpectedly       | `BindsTo=`         |
| B refuses to start unless A is running     | `Requisite=`       |
| Strong start dep + stop propagation        | `Requires=` + `After=` |

Trinisphere ships no custom `.target` and has no fleet of worker units to group — dependency questions arise only between the shipped quadlet services (e.g. making `equip` start after `dolt` would be `After=` in equip's `[Unit]`; ordering and dependency are orthogonal dimensions). Full matrix: `references/ordering.md`.

## Reading quadlet service logs

Quadlet-managed containers log to the `core` user's journal:

```
journalctl --user -u trinisphere-hello.service -n 100 --output=json --no-pager
```

One JSON object per line. Always include `--no-pager` from a non-interactive process — otherwise journalctl blocks on a terminal it does not have. Useful fields per entry: `MESSAGE`, `_PID`, `_SYSTEMD_USER_UNIT`, `__REALTIME_TIMESTAMP` (microseconds since epoch, **string**), `PRIORITY`. See `references/journald.md` for the full schema and tailing notes. API-spawned workers are not units — read them with `podman logs <container>`.

## Checking unit state

```
systemctl --user list-units --all                    # all user units, including inactive
systemctl --user --failed                            # only failed
systemctl --user status trinisphere-hello.service
systemctl --user cat trinisphere-hello.service       # effective text after generators + drop-ins
```

## Restart semantics

The hello quadlet sets `Restart=on-failure` (`os/trinisphere-hello.container`):

- **on-failure fires** when the service exits non-zero, is killed by any signal except SIGHUP/SIGINT/SIGTERM/SIGPIPE, or hits a watchdog/timeout. SIGTERM is excluded, so `systemctl --user stop` is final and does not loop.
- **Default rate limit:** `DefaultStartLimitIntervalSec=10s`, `DefaultStartLimitBurst=5`. Five failures in 10 s -> systemd gives up and the unit lands in `failed` state (visible in `list-units`; clear with `systemctl --user reset-failed`).
- API-spawned workers have no systemd restart policy at all — their lifecycle belongs to `equip` (ARCHITECTURE.md D4/D7).

For `on-failure` vs `on-abnormal` vs `always`, see `references/ordering.md`.

## Specifiers cheat sheet

- `%h` -> `$HOME` (`/var/home/core` for user units on the machine-os base).
- `%t` -> `$XDG_RUNTIME_DIR` for user units (`/run/user/<UID>`).
- `%n` -> full unit name; `%N` -> unit name without the type suffix.
- `%i` / `%I` -> template instance string (raw / unescaped) — general knowledge only; v2 ships no template units (ARCHITECTURE.md D4).

Full table + escaping: `references/templates-and-specifiers.md`.

## References

- `references/user-units.md` — user manager lifecycle, `$XDG_RUNTIME_DIR`, ssh caveats, where unit files live.
- `references/templates-and-specifiers.md` — full %-specifier table, `systemd-escape`, when `%i` vs `%I` (general knowledge; no templates in v2).
- `references/tmpfiles.md` — tmpfiles.d file format and type letters (general knowledge; v2 ships no tmpfiles.d entries).
- `references/journald.md` — `journalctl` flags, JSON schema, follow performance.
- `references/ordering.md` — Requires/Wants/PartOf/BindsTo/After + restart policy details.
