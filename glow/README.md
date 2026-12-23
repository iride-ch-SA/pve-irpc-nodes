# glow — Markdown viewer for the web shell

Installs [glow](https://github.com/charmbracelet/glow), a terminal Markdown renderer, from the **Debian
repositories** already configured on the node, so that `.md` files can be read comfortably in the
web shell (xterm.js) of Proxmox VE or Proxmox Backup Server.

## Purpose and scope

Nodes carry Markdown documentation (tool READMEs, operator notes, agent memory). In the web shell `cat`
and `less` show the raw source. `glow` renders headings, tables, lists and code blocks with colours and
paging.

Out of scope: third-party APT repositories (the Charm repository is not added), glow configuration
files, newer upstream versions than the one packaged by Debian.

## Choice

Facts, 2026-12-20, from the APT cache of a Proxmox VE 9.3 node (Debian 13 trixie):

| Package | Version | Notes |
|---|---|---|
| `glow` | 2.0.0-1+b5 | 16.9 MB, depends only on `libc6`; one new package, nothing upgraded or removed |
| `lowdown` | 2.0.2-2 | 329 KB; simpler output (`lowdown -Tterm file.md \| less -R`) |
| `bat` | 0.25.0-2+b2 | highlights Markdown source, does not render it; 6 packages |

`mdcat`, `mdless`, `rich-cli`, `frogmouth`, `mdv` are not in the Debian repositories. `glow` was chosen as
the most readable renderer with the smallest dependency footprint among the renderers available.

## How it works

- `install`: if `glow` is already installed, nothing to do. Otherwise it reads the APT candidate,
  simulates `apt-get install --no-install-recommends glow` and shows the plan; it **aborts (code 2) if
  APT would remove any package**. After confirmation it runs the installation.
  The APT lists are not refreshed unless `--update-lists` is given; a failing `apt-get update` (for
  example `pve-enterprise` or `pbs-enterprise` without a subscription) is tolerated.
- Platforms: Proxmox VE 9 and Proxmox Backup Server 4 (both Debian 13). On Proxmox Backup Server the
  package comes from the same Debian repositories (inference, probability high; not yet tested).
- `uninstall`: simulates `apt-get purge glow`, aborts if anything else would be removed, then purges.
  User files such as `~/.config/glow` are not touched.
- `check`: `0` if the package is installed (`ii`) and `glow` is in `PATH`, `1` if not installed, `2` for
  any other dpkg state. Reports a newer APT candidate as information: updates come with the normal
  `apt full-upgrade` of the node.
- Sandbox tests (`PIN_SYSROOT`) never call APT: the package state is a marker file under the sandbox.

Installed: the `glow` package (`/usr/bin/glow` and its documentation). No services, timers or
configuration files.

## Installation

```sh
pin install glow --dry-run      # APT plan, no changes
pin install glow                # confirm
pin status glow
```

Option: `--update-lists` (runs `apt-get update` first).

Manual installation: `apt-get install --no-install-recommends glow`.

## Usage in the web shell

```sh
glow -p README.md        # render and page with less
glow                     # browse the .md files under the current folder
glow -s dark -w 100 file.md
```

Inference, probability medium: glow queries the terminal background colour; if the web shell does not
answer, glow falls back to its default style after a short delay. `-s dark` (or `-s light`) forces the
style.

## Tests

Facts, 2026-12-20, on a Proxmox VE 9.3 node:

- sandbox cycle (`PIN_SYSROOT`): `status` not installed (1), `install --yes`, `status` consistent (0),
  repeated install without changes, unknown option refused (2), `uninstall --yes`, `status` not
  installed;
- `pin install glow --dry-run` on the node: plan `Inst glow (2.0.0-1+b5 …)`, no changes;
  `pin uninstall glow --dry-run` with the package absent: nothing to do;
- removal guard: with a simulated APT plan that also removes `proxmox-ve`, `install` aborted with code 2;
- `pin install glow` on the node: one new package (`glow` 2.0.0-1+b5, 17.3 MB), `pin status glow`
  consistent (0); rendering in the Proxmox VE web shell reported working by the operator.

Not yet tested: `pin uninstall glow` on a node.

Version 0.2.1, 2026-12-23: output only (plan lines instead of diffs and APT output, details in the
journal); same files and same behaviour. Sandbox: install, repeated install, uninstall.

## Rollback

`pin uninstall glow`, or `apt-get purge glow`.
