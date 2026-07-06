# Template units in Quadlet

A template Quadlet is a file whose stem ends with `@`: `foo@.container`. It cannot be started directly. Instead, you start instances of it: `systemctl start foo@alpha.service`. The string `alpha` is the **instance name** and is exposed inside the unit via systemd specifiers.

This is plain systemd template-unit semantics; Quadlet just runs it through the generator first.

**Trinisphere v2 does not use template units.** The image ships only the non-templated `equip` and `dolt` quadlets, and workers are ephemeral containers spawned by `equip` through the podman API — explicitly not systemd template instances (ARCHITECTURE.md D4/D7). Even a persistence-granted worker gets a plain, non-templated quadlet written by `equip` into `~core/.config/containers/systemd/` (D10). Keep this reference as general Quadlet knowledge for reading upstream docs or authoring a future templated unit.

## The generator output

Given `foo@.container` in `/etc/containers/systemd/`, the generator produces a templated `.service` at `/run/systemd/generator/foo@.service`. systemd then instantiates `foo@<id>.service` on demand. The generator path is `/usr/lib/systemd/system-generators/podman-system-generator` (system, rootful) or `/usr/lib/systemd/user-generators/podman-user-generator` (user, rootless).

You do **not** create one `.container` file per instance. One template, many instances.

## Specifiers

systemd specifiers are substituted at unit-start time, not at generator time (so the same generated `foo@.service` template works for every instance). Quadlet preserves them.

| Specifier | Meaning | Example for `foo@alpha.service` |
|-----------|---------|----------------------------------|
| `%i` | Instance name (escaped) | `alpha` |
| `%I` | Instance name (unescaped — restored from systemd's escape encoding) | `alpha` (same when no special chars) |
| `%n` | Full unit name | `foo@alpha.service` |
| `%N` | Unit name without the `.service` suffix | `foo@alpha` |
| `%p` | Prefix (everything before `@`) | `foo` |
| `%h` | User home directory | `/var/home/core` (rootless `core` on the machine-os base) or `/root` (rootful) |
| `%t` | Runtime directory | `/run/user/$UID` (rootless) or `/run` (rootful) |
| `%U` | User UID | (numeric) |
| `%u` | User name | `core` |

**Quirk:** Quadlet does not resolve relative paths that start with `%`. To use a specifier in a relative path, prepend `./` (e.g., `EnvironmentFile=./%n/env`, not `EnvironmentFile=%n/env`). For absolute paths like `%h/...` this isn't an issue.

## Instance lifecycle

1. If the instance name comes from external input, validate it (e.g. `^[a-z0-9-]+$`) before interpolating it into any `systemctl` call — a bad id is a unit-name injection.
2. Run `systemctl --user start foo@<id>.service`.
3. systemd notices it has no instantiated unit for this instance, looks up the template `foo@.service`, instantiates it with `%i=<id>`, and starts it.
4. Quadlet-generated `[Service] ExecStart=` runs `podman run` with all `[Container]` keys translated to flags.
5. On `systemctl stop`, the same path runs `podman stop` / `podman rm`.

**No `daemon-reload` needed for steps 2-5** — the template is already loaded; only its instantiation is new.

## `[Install] DefaultInstance=` (don't use it)

In stock systemd, `DefaultInstance=` in a template's `[Install]` section is the instance enabled when you `systemctl enable foo@.service` without specifying an instance. Quadlet **silently ignores it** — Podman issue #17662, closed as not-planned. The generated symlink is `foo@.service` (no instance) and never auto-starts. Start instances imperatively instead.

## Issue #25902: templated `.volume` cross-reference is broken

You might be tempted to pair a templated container with a templated volume:

```ini
# foo@.container
[Container]
Volume=foo@%i.volume:/data:Z
```

```ini
# foo@.volume
[Volume]
```

This **does not work** in current Podman:

- The generator emits `foo@-volume.service` (template stem mangled) instead of `foo-volume@.service`.
- Quadlet errors with `requested Quadlet source foo@%i.volume was not found` because the cross-reference resolver doesn't substitute `%i` when looking up sibling Quadlet units.

Issue is closed/stale with no fix planned.

**Workarounds:**

1. **Bind-mount host paths.** `Volume=%h/data/%i:/data` — no `.volume` unit, no cross-reference, no bug. The host path is a normal directory created with `mkdir -p` before starting the instance.
2. **Imperatively create a named volume** before `systemctl start`. Run `podman volume create foo-<id>` then reference it as a literal name (`Volume=foo-%i:/data` — note: literal volume name, not a `.volume` Quadlet reference). Adds cleanup burden (`podman volume rm` on stop).
3. **One `.volume` per instance, not templated.** Ship `foo-alpha.volume`, `foo-beta.volume` as concrete files. Defeats the point of templating; only viable when the instance set is small and known at image build time.

## Sources

- `podman-systemd.unit(5)`: <https://docs.podman.io/en/latest/markdown/podman-systemd.unit.5.html>
- systemd specifiers (`systemd.unit(5)`): <https://www.freedesktop.org/software/systemd/man/systemd.unit.html#Specifiers>
- Issue #25902 (templated volume cross-ref): <https://github.com/containers/podman/issues/25902>
- Issue #17662 (DefaultInstance ignored): <https://github.com/containers/podman/issues/17662>
