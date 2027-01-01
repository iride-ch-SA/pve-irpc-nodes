# claude-remote — persistent Claude Code Remote Control

A command, `claude-remote`, that runs `claude remote-control` so that it keeps running after the web
shell of Proxmox VE or Proxmox Backup Server is closed, with a man page and an optional one-line state banner in interactive root
shells.

## Purpose and scope

`claude remote-control` started from the shell of the Proxmox VE or Proxmox Backup Server web interface
(xterm.js, process chain `termproxy` → `login` → `bash`) ends when the browser page is closed or changed: the terminal and
its login session go away with the websocket. `claude-remote` moves the process out of that session.

Also: the state of the claude.ai login that Remote Control needs (days left) in `status`, in the
banner and in `login-status`, and its interactive renewal with `claude-remote login`; and what the
sessions are doing, with `claude-remote activity`.

Out of scope: updating Claude Code (its own auto-updater does it), trusting the working folder
(interactive, done once by the operator), unattended renewal of the login.

The agent is started on purpose, works, and is stopped. The start at boot exists for the cases that need
it, is off by default and is shown in red in every shell while it is on.

## Requirements and dependencies

- Proxmox VE 9.x or Proxmox Backup Server 4.x (Debian 13), with `systemd-run`.
- Dependencies, checked by `pin install` and installed after the operator's confirmation (if they are
  not installed, claude-remote is not installed either):
  - the tool [`claude-env`](../claude-env/README.md), which creates the working folder `/root/claude`
    with its rules (and needs `git`);
  - Debian packages `dtach`, `curl` and `python3` (used by `activity`). On Proxmox VE `dtach` is already a dependency of `pve-manager`;
    on Proxmox Backup Server it is usually missing (inference, probability high: it is not a dependency
    of `proxmox-backup-server`).
  - **Claude Code** for root at `/root/.local/bin/claude`, installed with the official native installer
    (`https://claude.ai/install.sh`, as documented by Anthropic for Linux): `pin` downloads the script to
    a temporary file, logs its size and SHA-256 and runs it as root. Channel `stable` by default
    (`--claude-channel latest|stable|<version>`). With `--claude-bin` pointing elsewhere, `pin` only
    checks the path and refuses to continue if it is missing.
- After installing Claude Code, once and interactively, from the web shell or SSH:
  1. `claude-remote login` (sign in);
  2. `cd /root/claude && claude` (accept the folder trust prompt, then `/exit`);
  3. `claude-remote start`;
  4. `claude-remote attach`, answer yes to the question "Enable Remote Control?", detach with Ctrl+Q.

  `claude-remote first-steps` prints them; `pin install` prints them when the login is missing;
  `claude-remote start` refuses with the same steps while not signed in or expired. After a start,
  until Claude Code has recorded the answer to "Enable Remote Control?", `start` reminds step 4. It
  reads the key `remoteDialogSeen` in `/root/.claude.json` (not documented; inference from Claude Code
  2.1.353, probability medium: it may change in a later version, and then the reminder is printed at
  every start). The key is never written.
- Network access from the host to the Anthropic services (at least `api.anthropic.com`, `claude.ai`,
  `platform.claude.com`, `downloads.claude.ai`; list in the Claude Code network configuration
  documentation).
- `man-db` to read the man page (present on a standard installation).

## How it works

- `claude-remote start` runs `systemd-run --unit=claude-remote --collect` with the working folder,
  `HOME=/root` and a `PATH` that includes the Claude Code folder; the unit executes
  `dtach -N /run/claude-remote.sock claude remote-control`. The unit lives in `system.slice`, outside the
  login session of the web shell, and dtach gives Claude a terminal that can be attached to later.
- The unit is **transient**: nothing restarts it, and it does not survive a node reboot unless the
  operator turned on the start at boot. Starting is an explicit operator action.
- `start` refuses to run if a `claude remote`, `remote-control` or `rc` started by hand is running:
  Claude Code allows one Remote Control per folder ("This folder is already served by a terminal
  `claude remote-control` on this device").
- `attach` uses `dtach -a`; the detach key is **Ctrl+Q** instead of dtach's default `Ctrl+\`, which needs
  several modifiers on some keyboard layouts (for example Swiss French on macOS).
- Claude's output goes to the dtach terminal, not to the journal; `journalctl -u claude-remote` only shows
  the dtach result.

Commands: `start`, `stop`, `restart`, `limit`, `autostart`, `password`, `status`, `activity`, `attach`, `login`, `login-status`, `first-steps`, `help` — see
`man claude-remote`.

### Time limit and start at boot

```sh
claude-remote start --for 8h      # minutes, hours or days: 30m, 8h, 2d
claude-remote limit 2d            # change it while running, from now; off removes it
claude-remote autostart on        # start at boot; off by default
```

- Without a limit Remote Control runs until `stop` or a reboot. `CLAUDE_REMOTE_MAX_TIME` in
  `/etc/default/claude-remote` gives a limit to every start without `--for`.
- The limit is a date in `/var/lib/claude-remote/deadline`; a transient timer, `claude-remote-stop.timer`,
  stops the unit then, without waiting for work in progress. If the timer cannot be set, `start` fails.
- A restart or a reboot does not extend the limit. With the start at boot on, a reboot before the date
  starts Remote Control for the time left; after it, it stays off until the operator runs `start`.
- `autostart on` writes and enables `claude-remote-boot.service`, which runs `claude-remote start --boot`
  at boot. It waits up to 5 minutes for an answer of `api.anthropic.com`, checks that Remote Control is
  still running after a minute, and otherwise tries again after a minute. It acts at boot only: Claude Code ends
  Remote Control after about 10 minutes without network
  ([documentation](https://code.claude.com/docs/en/remote-control)), and nothing restarts it then.
- The banner shows the time left. The red warning of the start at boot is there also with `--no-banner`.

### What the agent knows and what it cannot do

`pin install` adds hooks to `/root/.claude/settings.json`, keeping every other setting
([hooks](https://code.claude.com/docs/en/hooks)):

| Hook | Effect |
|---|---|
| `SessionStart`, `UserPromptSubmit` | sessions of claude-remote get the time left, the start at boot and the commands reserved to the operator |
| `PostToolUse`, `PostToolUseFailure` | one warning at 30 and one at 10 minutes from the limit |
| `PreToolUse` | confirmation of the operator, also in auto mode, for `pin install`, `update`, `uninstall`, `qga-ps`, `qga-sh`, `nas-access run`, `nas-access api write`, `mail-relay test`; not in `claude-task` runs, which have their own list |

Hooks instead of an MCP server: the state reaches the agent without the agent asking for it, and no
process stays resident.

`start`, `restart`, `limit <time>`, `limit off`, `autostart on|off` and `password set|remove` are refused
inside Claude Code.
`stop` is allowed. `claude-remote password set` adds a password to `start`, `restart`, `limit <time>`,
`limit off` and `autostart on`; off by default, stored as a scrypt hash.

**Not a security boundary.** The agent is root: it could change the script, the timer, the hooks or the
password file. These checks stop mistakes and initiatives, not a deliberate bypass. The confirmation
recognises the usual forms of a command, not every way to run it; `--help`, `pin ... --dry-run` and names inside a
text are not confirmed.

### Activity of the sessions

`claude-remote activity` lists the sessions served by the unit, those waiting for the operator first;
`status` shows only the count. `watch claude-remote activity` follows it. Example:

```
sessions: 1 working, 1 idle

working for 25 s — Storage check
    Bash: List the datasets (5 s)
    subagent Look for errors: Bash: Read the journal (4 s)
    in background: Bash: Copy the archive (12 min)

idle for 20 min — Backup review
```

- **List and state** come from `claude agents --json`, documented by Anthropic
  ([agent view](https://code.claude.com/docs/en/agent-view)): `busy` (shown as working), `waiting` with
  its reason, `idle`. Only the processes in the unit's cgroup are kept: sessions of the web shell, SSH
  and `claude-task` are not shown.
- **Details** come from files under `/root/.claude` (`sessions/<pid>.json`, transcripts, subagents)
  whose format is not documented (read on Claude Code 2.1.352: it may change), and from the shells found
  in `/proc`. If they cannot be interpreted, the list is still printed.
- **Not shown**: the text of the conversation, file contents, URLs beyond the host. Command lines, which
  may contain secrets, only with `--commands`; otherwise the description written by Claude.
- It only reads. Exit codes: 0 printed, 1 not running, 2 usage, 3 list not readable.

### Login of Claude Code

Facts (Claude Code documentation, [remote-control](https://code.claude.com/docs/en/remote-control) and
[authentication](https://code.claude.com/docs/en/authentication)): Remote Control needs a claude.ai
login (`claude auth login`); a long-lived token from `claude setup-token` is refused. Facts reported
by another iride.ch host, 2026-12-08, Claude Code 2.1.337: the login lasts 30 days from when it is made,
using it does not extend it, a renewal restarts the 30 days, Remote Control keeps running after a
renewal, an abandoned login leaves the credentials unchanged.

- **Reading.** `claude auth status --json` as root (`HOME=/root`), at most 5 s; fields `loggedIn`,
  `loginExpiresAt` (ISO 8601 UTC), `orgId`, `orgName`. Parsed with `sed` and GNU `date`, no `jq`.
  `loginExpiresAt` is not documented (inference, probability medium: it may change in a later
  version): if it is missing the state is "not readable", never valid. The e-mail address in the same
  output is never printed or stored.
- **Levels.** `ok`; `warning` at or below `CLAUDE_REMOTE_LOGIN_WARN_DAYS` (default 10: on these hosts
  someone acts only when opening a shell); `critical` at or below `CLAUDE_REMOTE_LOGIN_CRIT_DAYS`
  (default 2), expired, not signed in, or not readable. `login-status` returns 0, 1, 2 accordingly, so
  that a monitoring agent can run it.
- **Where it is shown.** `claude-remote status` (always), `claude-remote login-status` (one line), the
  banner of interactive root shells (only for warning and critical; bounded by `timeout 3`).
- **Renewal.** `claude-remote login` reads the end, runs `claude auth login --claudeai` with
  `BROWSER=/bin/false`, the operator opens the printed link, approves on claude.ai and pastes the code;
  then it reads the end again. **Success only if the end moved forward**; a changed organisation is
  reported, not blocked. Refused without a terminal and inside a session served by claude-remote (the
  unit's cgroup), where the code cannot be pasted and a failed login could end the session itself.
- No timer or unit is installed for the login: the check runs when someone opens a shell or calls
  the command.

## Installed files

| Path | Mode | Content |
|---|---|---|
| `/usr/local/sbin/claude-remote` | 0755 | the command (`claude-remote/claude-remote`) |
| `/usr/local/share/man/man8/claude-remote.8` | 0644 | man page |
| `/root/.bashrc` | unchanged | block between `# >>> claude-remote` and `# <<< claude-remote <<<`, appended at the end: `~/.local/bin` added to the `PATH` when missing (the native installer of Claude Code asks for it and warns at every start otherwise), then the state banner, printed only in interactive shells. With `--no-banner` the block holds the `PATH` line only |
| `/usr/local/bin/claude` | symlink | to the Claude Code executable (default `/root/.local/bin/claude`), so that `claude` works in root's shells: the native installer does not add `~/.local/bin` to the `PATH`. Created only if the path is free; an existing file or a link elsewhere is left alone and reported. Removed by `uninstall` only if it is still this link |
| `/root/.claude/settings.json` | unchanged, 0600 if new | hooks that call `claude-remote hook`; removed by `uninstall` |
| `/var/lib/claude-remote/` | 0700 | only with a time limit or a password: `deadline`, `operator-password` (0600) |
| `/etc/systemd/system/claude-remote-boot.service` | 0644 | only while the start at boot is on |
| `/etc/default/claude-remote` | 0644 | only with `--workdir` or `--claude-bin`: `CLAUDE_REMOTE_WORKDIR`, `CLAUDE_REMOTE_BIN` (`CLAUDE_REMOTE_DETACH_KEY`, `CLAUDE_REMOTE_LOGIN_WARN_DAYS`, `CLAUDE_REMOTE_LOGIN_CRIT_DAYS`, `CLAUDE_REMOTE_MAX_TIME` can be added by hand) |

## Installation

```sh
pin install claude-remote --dry-run          # plan, no changes (--diff: file contents)
pin install claude-remote                    # confirm
pin status claude-remote
```

Options: `--no-banner`, `--workdir <dir>` (default `/root/claude`), `--claude-bin <path>`,
`--claude-channel latest|stable|<version>` (only used if Claude Code is installed by `pin`), and the pin
option `--update-lists`.
An existing block is replaced in place by the current one. Installing or updating while
claude-remote is running does not affect the running instance. `pin install` asks for a
`claude-remote restart`, which ends the sessions, only if the way the unit is started or the
configuration changed; the other commands are new at once.

Manual installation: copy `claude-remote` (0755) and `claude-remote.8` (0644) to the paths above, run
`mandb -q`, and append `bashrc-block` to `/root/.bashrc` (without the banner: only its first three lines
and the closing line).

## Tests

Facts, 2027-01-01, version 0.8.1 (texts only, after 0.8.0), container without Proxmox: `tests/control-tests.sh` (fake `systemctl`,
`systemd-run` and Claude Code), 107 cases passed: time limit, start at boot before and after the limit,
refusals to the agent, password, hooks, settings of Claude Code kept and restored; `pin` cycle in the
sandbox.

Facts, 2027-01-01, version 0.8.0, Proxmox VE 9 node: update with `pin` from 0.6.1 without touching the
running sessions; `start --for 25m` with a real timer at the same time as the limit; in a Remote Control
session the agent knew the time left and the reserved commands, and did not run `limit`. The warning
arrived after a successful command and not after a failed one: fixed. The agent ran
`qga-ps` from the clone by its path: commands with a path are now confirmed too. During an upgrade of the node the
confirmation also appeared for unrelated commands: the `if` filter of Claude Code lets the hook run on every
command with a variable or `$(...)`. Now the hook reads the command itself. At the first
reboot Remote Control ended 8 seconds after the start, with the network not ready yet (inference, probability
high): the start at boot now waits for it. At the next reboot it waited 11 seconds, started with the same
limit and was still running, with the two earlier sessions. A limit of 2 minutes stopped it on time; the
reboot after that did not start it. With an operator password: `limit`,
`autostart on`, `restart` and `start` asked it once and refused a wrong one; `stop`, `autostart off` and the start
at boot did not ask it. Not yet tested: Proxmox Backup Server.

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

Facts, 2026-12-23, version 0.4.0, on a Proxmox VE 9.3 node with Claude Code 2.1.353:

- `claude auth status --json` answered in 0.09 s, JSON on 18 lines with `loginExpiresAt`;
  `claude-remote login-status` with the real login: `ok`, 25 days;
- `claude-remote login` inside the running unit refused (code 2); without a terminal refused (code 2);
- `tests/login-tests.sh` with `tests/fake-claude` (no real login touched), 17 cases passed (18 from 0.4.1): ok,
  warning, critical, expired, not signed in, field missing, JSON on one line, no answer, hanging
  command (timeout), threshold from the configuration; renewal with a good code (end moved), with a
  wrong code (not renewed, end unchanged), from signed out, with a changed organisation; refusals
  without a terminal and inside the unit; the e-mail address never appears in the output.

Facts, 2026-12-23, version 0.4.1: in 0.4.0 `login-status` run from an interactive shell (web shell)
reported "state not readable": `timeout` runs `claude` in a background process group and Claude Code,
with the terminal as stdin, was stopped until the timeout (exit 124; inference on the mechanism,
probability high: SIGTTIN/SIGTTOU). Fixed by giving it `/dev/null` as stdin; reproduced and covered by
a test case (`ttyread`) that fails on 0.4.0 and passes on 0.4.1; with the real Claude Code under a
terminal: `ok`, 25 days.

Facts, 2026-12-23, version 0.5.0. Reported by the operator on a second Proxmox VE node after a fresh
`pin install claude-remote`: `claude-remote start` failed (unit exit 1) with the banner showing
"login: not signed in", and `claude` was not found in the shell because the installer leaves
`~/.local/bin` out of the `PATH`. The unit itself runs Claude Code by its full path with its folder in
`PATH`, so the `PATH` did not stop the start (fact, from the script); the missing login did
(inference, probability high: Remote Control needs a claude.ai login). Changes: the
`/usr/local/bin/claude` link, the refusal of `start` with the steps while not signed in, the steps at
the end of `pin install`. Sandbox: link created, reported missing (status 2) and recreated, an
existing file left alone with a warning, link removed by `uninstall`.

Facts, 2026-12-23, version 0.6.0. Reported by the operator: after the steps of 0.5.0 a first
`claude-remote attach` was needed to answer "Enable Remote Control?", and the output of `pin update`
and `pin install` was too long (the full diff of the script, of the man page and of `.bashrc`, the APT
output). Changes: step 4 in the first steps, `first-steps` command, reminder after `start` while
`remoteDialogSeen` is not set, `status` in two lines, start failure without the journal dump; in `pin`
and in every tool, plan lines instead of diffs (`--diff` to see them), quiet APT and installer.
Sandbox: a fresh `pin install claude-remote --yes` with every dependency missing went from 453 lines
to 16; dry-run, repeated install (1 line), update of a changed script, `status`, `uninstall`, and
`pin update` between two commits (old -> new commit, `pin install` proposed for the tool whose
version changed); `tests/login-tests.sh` 18 cases passed.

Facts, 2026-12-31, version 0.6.1: unused variable removed, no change in behaviour; `shellcheck -x`
without findings; `tests/login-tests.sh` 18 cases passed (in a container, no Proxmox).

Facts, 2026-12-31, version 0.7.0, `activity`: run from a temporary folder (not installed) on a Proxmox VE
9 node with Claude Code 2.1.352, 0.09 s: three sessions with their state; a command in the foreground,
one in background and one of a subagent listed once each, with description and duration; the subagent
gone from the list at its end. `tests/activity-tests.sh` (34 cases, with invented transcripts) and
`tests/login-tests.sh` (18 cases) passed in a container.

Facts, 2026-12-30, version 0.7.1. Reported by the operator on a new Proxmox VE node: after
`pin install claude-remote`, `claude` typed in the shell gave "command not found", so the first steps
could not be followed as written; the operator added `~/.local/bin` to the `PATH` in `~/.bashrc`, as
advised by the Claude Code installer. Why the `/usr/local/bin/claude` link of 0.5.0 did not make
`claude` found on that node is not known yet (no data from the node). Changes: the `.bashrc` block adds
`~/.local/bin` to the `PATH` when missing, also with `--no-banner`; `first-steps` asks to run
`. ~/.bashrc` or open a new shell when `claude` is not found in the current shell. Sandbox: new install,
update of a 0.6.0 block (diff limited to the new lines), `--no-banner` (block with the `PATH` line
only, status consistent), repeated install without changes, `.bashrc` sourced twice without
duplicating the entry, `uninstall` with `.bashrc` restored byte for byte; `tests/login-tests.sh` 20
cases passed.

Not yet tested: `activity` on a node with a session waiting for permission and with a command moved to
the background by its timeout (simulated only); the refusal of `start` (not testable on the test node while its own claude-remote is
running); a real renewal through `claude-remote login`; installation on a Proxmox Backup Server host; the real download and run of the Claude
Code installer through `pin`; `pin uninstall` on a real host.

Test procedure on a node:

1. `pin install claude-remote --dry-run`, then `pin install claude-remote`;
2. open a new web shell: the banner shows the state;
3. `claude-remote start`, close the browser page, reconnect from claude.ai/code;
4. `claude-remote attach` (first time: answer yes to "Enable Remote Control?"), Ctrl+Q;
   `pin status claude-remote`: consistent;
5. `claude-remote stop` from the web shell, `pin uninstall claude-remote`, `pin status`: not installed.

## Rollback

`claude-remote stop` (from the web shell, not from a session running inside it), then
`pin uninstall claude-remote`: removes the command, the man page, `/etc/default/claude-remote` and the
`.bashrc` block, with backup in `/var/backups/pve-irpc-nodes/`. `uninstall` refuses while the unit is
running.

## Known limits

- `activity` shows a tool that waits its turn after another one like a running one, with the time since
  it was requested.
- After a node reboot Remote Control must be started by hand.
- After a Claude Code update, `claude-remote restart` is needed for Remote Control to use the new
  version (inference, probability high: the running process keeps the binary it started with).
- Stopping claude-remote from a Claude session that runs inside it ends that session.
