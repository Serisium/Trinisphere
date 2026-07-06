---
name: quadlet
description: Author and modify Quadlet unit files (.container, .pod, .volume, .network, .image, .kube, .build) for trinisphere's bootc OS image. Use when editing the quadlets shipped in /etc/containers/systemd/users/ (the equip broker, the dolt work substrate, os/trinisphere-hello.container); creating drop-in overrides under .container.d/; reasoning about template instances (foo@id.service); deciding when systemctl --user daemon-reload is required; or mapping podman run flags to [Container] keys. Also covers Quadlet quirks (Podman issue #25902 templated-volume cross-ref bug, ignored DefaultInstance=). Quadlet is Podman's systemd integration; .container files under /etc/containers/systemd/users/ are processed by the podman-user-generator at daemon-reload time into transient .service units under the core user's rootless podman.
---

# Quadlet for trinisphere

Quadlet is how trinisphere's infrastructure containers ship inside the bootc image (ARCHITECTURE.md D4). The image places exactly two structural quadlets in `/etc/containers/systemd/users/`, instantiated for the `core` user's rootless podman: the **`equip` broker** (D7) and the **`dolt` work substrate** (D11). The current iteration's proof-of-life quadlet is `os/trinisphere-hello.container`. **Workers are not quadlets** — `equip` spawns them as ephemeral containers through the podman API (D4/D7). The only worker-shaped quadlet that ever exists is the one `equip` writes into `~core/.config/containers/systemd/` when the operator grants persistence (D10).

## Quadlet primer

Quadlet is a systemd generator. Drop a declarative `.container` (or `.pod`, `.volume`, etc.) into a known directory; at boot and on every `daemon-reload` the generator at `/usr/lib/systemd/system-generators/podman-system-generator` (rootful) or `/usr/lib/systemd/user-generators/podman-user-generator` (rootless) emits a transient `.service` into `/run/systemd/generator/`. You then `systemctl start foo.service` like any other unit.

**Source paths.** System (rootful): `/run/containers/systemd/`, `/etc/containers/systemd/`, `/usr/share/containers/systemd/`. User (rootless): `$XDG_RUNTIME_DIR/containers/systemd/`, `~/.config/containers/systemd/` (where `equip` writes persistence-granted worker quadlets, ARCHITECTURE.md D10), then `/etc/containers/systemd/users/${UID}/`, `/etc/containers/systemd/users/` (where the image ships `equip` and `dolt`, D4), `/usr/share/containers/systemd/users/${UID}/`, `/usr/share/containers/systemd/users/`.

**Service name:** `foo.container` -> `foo.service`; `foo@.container` -> `foo@.service`, instantiated as `foo@bar.service`.

**Unit types:** `.container`, `.pod`, `.volume`, `.network`, `.image`, `.kube`, `.build`. See `references/unit-types.md`.

## Trinisphere's quadlets

- **Shipped, image-managed, read-only** — `equip` and `dolt` are baked into the bootc layer at build time under `/etc/containers/systemd/users/` (ARCHITECTURE.md D4). Permanent changes go through `os/` and an image rebuild, never host edits.
- **The trust invariant shapes quadlet content** (D7): `Secret=` lines and the podman-socket mount belong in the `equip` quadlet **only**. A worker quadlet must never carry `Secret=`, a podman-socket `Volume=`, or network access — workers get no network; `equip` is the only networked container.
- **Persistence-granted workers** — a plain, non-templated `.container` that `equip` writes into `~core/.config/containers/systemd/` so the worker auto-starts and survives reboot and `bootc upgrade` (D10). Needs `systemctl --user daemon-reload` before the first start. The worker id flows into the quadlet filename and `ContainerName=`; ids are equip-assigned, never taken from a worker's request (D8), which is what keeps that path free of unit-name injection.
- **No template units** — v2 ships no `foo@.container`; there is no per-worker templating to do. `references/template-units.md` remains as general Quadlet knowledge.

## Varying a shipped quadlet

Worker variation is not a quadlet problem — it happens at spawn time through `equip`'s verb surface (ARCHITECTURE.md D8: tool menus and grants). For the shipped infrastructure quadlets:

1. **Temporary host-side experiment** — a drop-in `.conf` under `~/.config/containers/systemd/<name>.container.d/`, then `systemctl --user daemon-reload`. See `references/dropins.md`.
2. **Permanent change** — edit the file in `os/`, rebuild, `podman machine os apply` (D2). If a drop-in keeps sticking around, fold it into the image.

## When daemon-reload is required

| Change | daemon-reload? |
|--------|----------------|
| `equip` spawning/stopping a worker via the podman API | **No** — systemd is not involved (ARCHITECTURE.md D4) |
| Editing a shipped quadlet (`equip`, `dolt`, hello) | Happens via image rebuild; the new boot regenerates units |
| `equip` writing a persistence quadlet into `~core/.config/containers/systemd/` | Yes, before first start (D10) |
| Adding/removing a `.container.d/*.conf` drop-in | Yes |
| Adding any new `.container` / `.volume` / `.network` file on the host | Yes |

## Known gotchas (constraints, not bugs to fix)

1. **Templated `.volume` cross-reference is broken** (Podman #25902). A templated `.container` cannot reference a templated `.volume` like `Volume=foo@%i.volume:/data` — the generator emits `foo@-volume.service` and source resolution fails. Workaround: bind-mount host paths, or create a named volume imperatively with `podman volume create` before start.
2. **`DefaultInstance=` is silently ignored** (Podman #17662, closed not-planned). Don't auto-enable instances from a template's `[Install]`. Start them imperatively.

## Authoring decision tree

- New long-running infrastructure container? -> new quadlet in `os/`, COPY'd to `/etc/containers/systemd/users/`, image rebuild (ARCHITECTURE.md D4).
- A worker needs to run? -> not a quadlet; an `equip` spawn via the podman API (D4/D7).
- A worker needs to survive reboot? -> operator persistence grant; `equip` writes the quadlet into `~core/.config/containers/systemd/` (D10). Never hand-write worker quadlets into the image.
- Tempted to put `Secret=` or the podman socket anywhere but the `equip` quadlet? -> stop; that violates the trust invariant (D7).
- Tempted to write a templated `.volume`? -> don't (#25902). Bind-mount, or `podman volume create` imperatively.
- Tempted to set `DefaultInstance=`? -> remove it; silently ignored (#17662).

## References

- `references/unit-types.md` — `.container`, `.pod`, `.volume`, `.network`, `.image`, `.kube`, `.build`; when to use each.
- `references/template-units.md` — `@`-template semantics, `%i`/`%I`/`%h`/`%t` specifiers, instance lifecycle, full breakdown of #25902. General quadlet knowledge; v2 does not use templates for workers (ARCHITECTURE.md D4).
- `references/dropins.md` — drop-in directory layout, merge order, override quirks (#26555).
- `references/key-mapping.md` — `[Container]` keys -> `podman run` flag reference.

External: `podman-systemd.unit(5)` <https://docs.podman.io/en/latest/markdown/podman-systemd.unit.5.html>; Red Hat intro <https://www.redhat.com/en/blog/quadlet-podman>.
