# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). The repository has no
release tags: each tool has its own version (`TOOL_VERSION`), with one section per tool version,
`## [<tool> X.Y.Z] - YYYY-MM-DD`. Changes to `pin`, `bootstrap.sh` and `lib/` are listed under
`[Unreleased]`, with the name of the component.

## [Unreleased]

### Added

- `pin install --all`: installs every tool suited to the host and updates the installed ones, with one plan
  and one confirmation. Tools that ask for data at the first installation (`mail-relay`) are left out and
  listed with their command.

### Fixed

- `pin install claude-task --dry-run` failed on a host without `claude-env`.
- `pin update`: a tool is no longer tried when a tool it needs has just failed.

## [claude-remote 0.8.1] - 2027-01-01

### Fixed

- README, man page and output of `password set`: the operator password and the refusal to the agent also
  apply to `limit off`. The behaviour does not change.

## [claude-remote 0.8.0] - 2027-01-01

### Added

- Time limit: `claude-remote start --for <time>`, `claude-remote limit <time>|off` and
  `CLAUDE_REMOTE_MAX_TIME`. The banner and `status` show the time left. The default stays without limit,
  until `stop` or a reboot.
- `claude-remote autostart on|off`: start at boot, off by default, with a red warning in every interactive
  root shell while it is on. It waits for the network, tries again if Remote Control ends within a minute,
  and does not go past the time limit.
- `claude-remote password set|remove`: optional operator password for `start`, `restart`, `limit` and
  `autostart on`.
- Hooks in `/root/.claude/settings.json`: the sessions know the time left and the settings, and are warned
  at 30 and 10 minutes from the limit. The agent needs a confirmation for `pin install`, `pin update`,
  `pin uninstall`, `qga-ps`, `qga-sh`, `nas-access run`, `nas-access api write` and `mail-relay test`.

### Changed

- `start` and `restart` are refused inside Claude Code: only the operator runs them.

## [claude-task 0.3.0] - 2027-01-01

### Changed

- `add`, `enable` and `run` are refused inside Claude Code: only the operator registers or starts a task.

## [mail-relay 0.2.0] - 2027-01-01

### Added

- `mail-relay status` and `mail-relay recipients` show where the local mail for `root` (cron, `smartd`,
  `zed`) goes: an alias, the Proxmox notifications or the local mailbox.

### Fixed

- Mail for `root` was deferred and then returned when the index of `/etc/aliases` was missing ("alias
  database unavailable"). `pin install mail-relay` and `pin update` build it, and `pin status mail-relay`
  reports it.

## [claude-remote 0.7.1] - 2027-01-01

### Fixed

- `claude` was "command not found" in the shell after a fresh install on a node. The `/root/.bashrc`
  block now adds `~/.local/bin` to the `PATH` when it is missing, as the Claude Code native installer
  asks, also with `--no-banner` (the block then holds only that line).
- `first-steps` asks to run `. ~/.bashrc` or open a new shell when `claude` is not found in the current
  shell.
