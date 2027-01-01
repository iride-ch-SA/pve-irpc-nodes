<!-- doc-source: 96c3cba */install */uninstall */common.sh nas-access/nas-access lib/common.sh -->
Commands are installed in `/usr/local/sbin` with mode `0755`.

## Common paths

| Path | Content |
|---|---|
| `/opt/pve-irpc-nodes` | clone of the repository |
| `/usr/local/sbin/pin` | symlink to `pin` in the clone |
| `/var/lib/pve-irpc-nodes/installed/<tool>` | version, ref, commit, date and options of the installation |
| `/var/backups/pve-irpc-nodes/<date>-<tool>/` | copies of the files replaced or removed, with their original path |
| journal, tag `pin` | actions of `pin`: `journalctl -t pin` |

## Files by tool

| Tool | Files |
|---|---|
| `claude-env` | `/root/claude` with `OKF`, `INBOX`, `OUTBOX`, `ARCHIVE` (`0700`); `CLAUDE.md` and `INBOX/00-avvio.md` or `INBOX/00-start.md` (`0600`) |
| `claude-remote` | `claude-remote`; `/usr/local/share/man/man8/claude-remote.8`; symlink `/usr/local/bin/claude`; block in `/root/.bashrc` (`~/.local/bin` in the `PATH`, state banner); hooks in `/root/.claude/settings.json`; `/var/lib/claude-remote/` (`0700`) with a time limit or a password; `/etc/systemd/system/claude-remote-boot.service` with the start at boot on; optional `/etc/default/claude-remote` |
| `claude-task` | `claude-task`, `claude-task-new`; `/usr/local/share/claude-task/`; `/etc/default/claude-task`; `/root/claude/TASKS` and `/var/lib/claude-task` (`0700`) |
| `glow` | Debian package `glow` |
| `mail-relay` | `mail-relay`; `/etc/default/mail-relay`; `/etc/postfix/mail-relay/`, with the password in `sasl_passwd` (`0600`); parameters in `/etc/postfix/main.cf`, with the initial values in `/var/lib/pve-irpc-nodes/mail-relay/previous-main.cf`; `/etc/aliases.db`, only if missing |
| `nas-access` | `nas-access`; `/usr/local/lib/pve-irpc-nodes/nas-access-api.py`; `/root/.claude/skills/nas-access/SKILL.md`; after `setup`: `/etc/nas-access/` with the key, `/var/lib/nas-access/` |
| `qga-ps`, `qga-sh` | command of the tool; `/usr/local/lib/pve-irpc-nodes/qga.sh`, shared |

## systemd units

| Unit | Tool | Type |
|---|---|---|
| `claude-remote.service` | `claude-remote` | transient; started at boot only with `claude-remote autostart on` |
| `claude-remote-stop.timer` | `claude-remote` | transient; only with a time limit |
| `claude-remote-boot.service` | `claude-remote` | only with `claude-remote autostart on` |
| `claude-task-check.timer` | `claude-task` | 10 minutes after boot and daily at 07:40 |
| `claude-task-<id>.timer` | `claude-task` | one for each registered task |
| `nas-access.service` | `nas-access` | transient; active while the access is unlocked |

## Removal

| Tool | Precondition | Kept | Deleted without backup |
|---|---|---|---|
| `claude-env` | | folders, OKF memory, files that differ from the templates | |
| `claude-remote` | unit stopped | Claude Code | time limit, operator password, start at boot |
| `claude-task` | no registered task | `/root/claude/TASKS`, `/etc/default/claude-task` | |
| `glow` | APT removes no other package | | |
| `mail-relay` | | | mailbox password |
| `nas-access` | | | SSH key |
| `qga-ps`, `qga-sh` | | `qga.sh` while the other tool is installed | |

`mail-relay` returns the managed parameters of `main.cf` to their initial values and leaves `/etc/aliases.db` in place.
