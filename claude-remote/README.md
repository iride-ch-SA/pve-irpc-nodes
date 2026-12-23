# claude-remote — persistent Claude Code Remote Control

A command, `claude-remote`, that runs `claude remote-control` so that it keeps running after the web
shell of Proxmox VE or Proxmox Backup Server is closed, with a man page and an optional one-line state banner in interactive root
shells.

## Purpose and scope

`claude remote-control` started from the shell of the Proxmox VE or Proxmox Backup Server web interface
(xterm.js, process chain `termproxy` → `login` → `bash`) ends when the browser page is closed or changed: the terminal and
its login session go away with the websocket. `claude-remote` moves the process out of that session.

Out of scope: updating Claude Code (its own auto-updater does it), signing in, trusting the working
folder (both interactive, done once by the operator), starting Remote Control at boot.

## Requirements and dependencies

- Proxmox VE 9.x or Proxmox Backup Server 4.x (Debian 13), with `systemd-run`.
- Dependencies, checked by `pin install` and installed after the operator's confirmation (if they are
  not installed, claude-remote is not installed either):
  - the tool [`claude-env`](../claude-env/README.md), which creates the working folder `/root/claude`
    with its rules (and needs `git`);
  - Debian packages `dtach` and `curl`. On Proxmox VE `dtach` is already a dependency of `pve-manager`;
    on Proxmox Backup Server it is usually missing (inference, probability high: it is not a dependency
    of `proxmox-backup-server`).
  - **Claude Code** for root at `/root/.local/bin/claude`, installed with the official native installer
    (`https://claude.ai/install.sh`, as documented by Anthropic for Linux): `pin` downloads the script to
    a temporary file, logs its size and SHA-256 and runs it as root. Channel `stable` by default
    (`--claude-channel latest|stable|<version>`). With `--claude-bin` pointing elsewhere, `pin` only
    checks the path and refuses to continue if it is missing.
- After installing Claude Code, once and interactively: sign in by running `claude` as root, and trust
  the working folder.
- Network access from the host to the Anthropic services (at least `api.anthropic.com`, `claude.ai`,
  `platform.claude.com`, `downloads.claude.ai`; list in the Claude Code network configuration
  documentation).
- `man-db` to read the man page (present on a standard installation).

## How it works

- `claude-remote start` runs `systemd-run --unit=claude-remote --collect` with the working folder,
  `HOME=/root` and a `PATH` that includes the Claude Code folder; the unit executes
  `dtach -N /run/claude-remote.sock claude remote-control`. The unit lives in `system.slice`, outside the
  login session of the web shell, and dtach gives Claude a terminal that can be attached to later.
- The unit is **transient**: no unit file is installed, nothing restarts it, it does not survive a node
  reboot. Starting and stopping are explicit operator actions.
- `start` refuses to run if a `claude remote`, `remote-control` or `rc` started by hand is running:
  Claude Code allows one Remote Control per folder ("This folder is already served by a terminal
  `claude remote-control` on this device").
- `attach` uses `dtach -a`; the detach key is **Ctrl+Q** instead of dtach's default `Ctrl+\`, which needs
  several modifiers on some keyboard layouts (for example Swiss French on macOS).
- Claude's output goes to the dtach terminal, not to the journal; `journalctl -u claude-remote` only shows
  the dtach result.

Commands: `start`, `stop`, `restart`, `status`, `attach`, `help` — see `man claude-remote`.

## Installed files

| Path | Mode | Content |
|---|---|---|
| `/usr/local/sbin/claude-remote` | 0755 | the command (`claude-remote/claude-remote`) |
| `/usr/local/share/man/man8/claude-remote.8` | 0644 | man page |
| `/root/.bashrc` | unchanged | block between `# >>> claude-remote` and `# <<< claude-remote <<<`, appended at the end; printed only in interactive shells. Omitted with `--no-banner` |
| `/etc/default/claude-remote` | 0644 | only with `--workdir` or `--claude-bin`: `CLAUDE_REMOTE_WORKDIR`, `CLAUDE_REMOTE_BIN` (`CLAUDE_REMOTE_DETACH_KEY` can be added by hand) |

## Installation

```sh
pin install claude-remote --dry-run          # diff, no changes
pin install claude-remote                    # confirm
pin status claude-remote
```

Options: `--no-banner`, `--workdir <dir>` (default `/root/claude`), `--claude-bin <path>`,
`--claude-channel latest|stable|<version>` (only used if Claude Code is installed by `pin`), and the pin
option `--update-lists`.
An existing banner block is replaced in place by the current one. Installing or updating while
claude-remote is running does not affect the running instance.

Manual installation: copy `claude-remote` (0755) and `claude-remote.8` (0644) to the paths above, run
`mandb -q`, and append `bashrc-block` to `/root/.bashrc` if the banner is wanted.

## Tests

Facts, 2026-12-20, on a Proxmox VE 9.3 node:

- the transient unit with dtach stayed active in `system.slice` with the web shell closed and connected
  to the Anthropic API; `attach` showed the Claude terminal; Ctrl+Q detached (`[detached]`) leaving the
  unit active;
- `start` refused to run while a `claude remote` started by hand served the same folder;
- full `pin` cycle in a sandbox (`PIN_SYSROOT`): `status` not installed (1), `install --dry-run` without
  changes, `install --yes`, `status` consistent (0), repeated install without changes, options
  `--workdir` and `--no-banner`, `uninstall --yes` with `/root/.bashrc` restored byte for byte;
  replacement of a pre-existing banner block shown as a diff of its text only.

- on the node, after removing a previous manual installation: `bootstrap.sh` from the public repository,
  `pin install claude-remote --dry-run`, `pin install claude-remote`, `pin status` consistent (0),
  banner shown in a new web shell, `claude-remote start` with the session reachable from claude.ai/code.

Facts, 2026-12-23, version 0.2.0, sandbox (`PIN_SYSROOT`) on a Proxmox VE 9.3 node:

- dependencies missing: `status` lists `dtach`, `curl`, Claude Code; `install --dry-run` shows them and
  the plan, then the tool diff, without changes;
- without a terminal and without `--yes`, and with the answer "n": code 3, nothing installed;
- answers "y", "y": dependencies simulated, tool installed, `status` consistent (0);
- Claude Code removed afterwards: `status` "installed but dependencies missing" (2); `install --yes`
  restores it; `--claude-bin` towards a missing custom path: code 2, nothing installed;
- `uninstall --yes`: `/root/.bashrc` restored byte for byte, dependencies left in place;
- platform detection on the node: `pve 9`; `pbs:4` alone refused with code 2.

Facts, 2026-12-23, version 0.3.0, sandbox: `claude-env` proposed as a dependency together with its
`git` and installed through `pin` before claude-remote, with a single confirmation.

Not yet tested: installation on a Proxmox Backup Server host; the real download and run of the Claude
Code installer through `pin`; `pin uninstall` on a real host; `shellcheck -x` (not available on the
test node).

Test procedure on a node:

1. `pin install claude-remote --dry-run`, then `pin install claude-remote`;
2. open a new web shell: the banner shows the state;
3. `claude-remote start`, close the browser page, reconnect from claude.ai/code;
4. `claude-remote attach`, Ctrl+Q; `pin status claude-remote`: consistent;
5. `claude-remote stop` from the web shell, `pin uninstall claude-remote`, `pin status`: not installed.

## Rollback

`claude-remote stop` (from the web shell, not from a session running inside it), then
`pin uninstall claude-remote`: removes the command, the man page, `/etc/default/claude-remote` and the
banner block, with backup in `/var/backups/pve-irpc-nodes/`. `uninstall` refuses while the unit is
running.

## Known limits

- After a node reboot Remote Control must be started by hand.
- After a Claude Code update, `claude-remote restart` is needed for Remote Control to use the new
  version (inference, probability high: the running process keeps the binary it started with).
- Stopping claude-remote from a Claude session that runs inside it ends that session.
