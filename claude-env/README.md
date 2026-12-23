# claude-env — working environment of the Claude agent

Creates the working folder of the Claude Code agent that manages the host, `/root/claude`, with its
sub-folders and the agent's instructions, so that the first session starts from a known structure.

## Purpose and scope

The agent keeps its memory and its exchanges with the operator in fixed folders. Creating them by hand
on every host, with the right modes and the same rules, is error-prone. `claude-env` creates:

| Path | Mode | Content |
|---|---|---|
| `/root/claude/` | 0700 | working folder; Claude Code is started here (`claude-remote` default) |
| `/root/claude/OKF/` | 0700 | persistent memory of the agent (OKF bundle), created and filled by the agent |
| `/root/claude/INBOX/` | 0700 | material from the operator to be acquired |
| `/root/claude/OUTBOX/` | 0700 | material written by the agent for the operator |
| `/root/claude/ARCHIVE/` | 0700 | acquired material and safety copies, managed by the agent |
| `/root/claude/CLAUDE.md` | 0600 | permanent rules: folders, OKF memory, start of every session, behaviour |
| `/root/claude/INBOX/00-avvio.md` (`it`) or `00-start.md` (`en`) | 0600 | first task: read-only analysis of the host, interview with the operator about location, purpose and every element found, delivery to OKF and OUTBOX. Installed only while the OKF memory is not initialised |

`CLAUDE.md` is read by Claude Code in every session started in the folder: the rules apply without
being recalled. The first-task file is in `INBOX`, whose content the agent treats as data: it becomes an
instruction when the operator says so in the first message, for example "read `INBOX/00-avvio.md` and
carry it out".

Out of scope: the content of the OKF memory (created by the agent), environments for users other than
root (the agent runs as root: `claude-remote` starts it with `HOME=/root`).

## Requirements and dependencies

- Proxmox VE 9.x or Proxmox Backup Server 4.x; run as root (`pin` refuses otherwise).
- Debian package `git`, checked by `pin install` and installed after confirmation: the agent versions
  the OKF memory in a local repository without remotes.
- `claude-env` is itself a dependency of `claude-remote`: `pin install claude-remote` proposes it.

## How it works

- `install`: creates the missing folders with mode 0700 (owner root); sets 0700 on existing folders with
  another mode, after showing it; installs `CLAUDE.md` if missing. A `CLAUDE.md` changed locally is
  never replaced; one identical to a template of the other language is replaced when `--lang` asks for
  it. Without `--lang` the language of the installed template is kept, otherwise `it`. The first-task
  file is installed only if `OKF/index.md` does not exist. The OKF memory and any other material are
  never touched.
- `check`: `0` if `CLAUDE.md` and the folders are present with mode 0700, `1` if `CLAUDE.md` is
  missing, `2` if a folder is missing or has another mode. Reports as information a locally changed
  `CLAUDE.md`, whether the OKF memory is initialised and with `git`, and a first-task file still waiting.
- `uninstall`: removes `CLAUDE.md` and the first-task file only if still identical to a template, with
  backup. Folders, OKF memory and all other material stay.

## Installation

```sh
pin install claude-env --dry-run
pin install claude-env                 # Italian (default)
pin install claude-env --lang en       # English
pin status claude-env
```

First session: start Claude Code in `/root/claude` (or `claude-remote start`) and tell it to read
`INBOX/00-avvio.md` and carry it out.

## Tests

Facts, 2026-12-23, sandbox (`PIN_SYSROOT`) on a Proxmox VE 9.3 node:

- `pin install claude-remote --yes` on an empty system: dependencies listed (`claude-env`, `dtach`,
  `curl`, `git`, Claude Code), one confirmation, `claude-env` installed through `pin` before
  `claude-remote`; folders 0700, `CLAUDE.md` and `INBOX/00-avvio.md` 0600;
- without a terminal and without `--yes`: code 3, nothing installed;
- repeated install: no changes; `--lang en`: unchanged `CLAUDE.md` and first-task file replaced;
  repeated install without `--lang`: English kept;
- OKF initialised and `CLAUDE.md` changed: kept, no first-task file; folder with mode 0755: `status` 2,
  `install` sets 0700 after confirmation;
- `uninstall`: unchanged files removed with backup, changed `CLAUDE.md` kept, folders kept;
- `--lang de`: refused, code 2.

Not yet tested: installation on a real host; refusal when run by a non-root user (enforced by
`pin`, which requires root for install and uninstall, and by the install script).

Version 0.1.1, 2026-12-23: output only (plan lines instead of diffs and APT output, details in the
journal); same files and same behaviour. Sandbox: install, repeated install, uninstall.

## Rollback

`pin uninstall claude-env`; the folders and the OKF memory are removed only by hand, if wanted.
