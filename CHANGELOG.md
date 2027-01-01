# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). The repository has no
release tags: each tool has its own version (`TOOL_VERSION`), with one section per tool version,
`## [<tool> X.Y.Z] - YYYY-MM-DD`. Changes to `pin`, `bootstrap.sh` and `lib/` are listed under
`[Unreleased]`, with the name of the component.

## [Unreleased]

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
