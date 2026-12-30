# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). The repository has no
release tags: each tool has its own version (`TOOL_VERSION`), with one section per tool version,
`## [<tool> X.Y.Z] - YYYY-MM-DD`. Changes to `pin`, `bootstrap.sh` and `lib/` are listed under
`[Unreleased]`, with the name of the component.

## [Unreleased]

## [claude-remote 0.7.1] - 2027-01-01

### Fixed

- `claude` was "command not found" in the shell after a fresh install on a node. The `/root/.bashrc`
  block now adds `~/.local/bin` to the `PATH` when it is missing, as the Claude Code native installer
  asks, also with `--no-banner` (the block then holds only that line).
- `first-steps` asks to run `. ~/.bashrc` or open a new shell when the current shell does not have
  `~/.local/bin` in its `PATH` yet.
