# claude-task — scheduled tasks carried out by the Claude agent, unattended

A command, `claude-task`, that runs tasks written by the operator at set times — once or recurring,
for at most 30 days — by starting the Claude agent of the host non-interactively in `/root/claude`,
so with its rules (`CLAUDE.md`) and its OKF memory. Each run has a result, a report and a summary
line; runs can be listed, missed runs and problems are reported, also by mail.

## Purpose and scope

Recurring checks and maintenance (disk health, backups, updates available, …) carried out by the agent
with the same memory and rules as an interactive session, without an operator present, with limits
that keep the autonomy small:

- at most 30 days of validity per task, and never beyond the end of the claude.ai login;
- read-only by default; anything else only if the task lists it, as written by the operator;
- what needs a permission and is not listed is **not executed**: it becomes a proposal in the report;
- a task or script changed after registration is not run until it is registered again;
- runs missed while the host was down are **not recovered**: they are reported.

Out of scope: tasks lasting more than 6 hours, more than about one run an hour, interaction during a
run, recovery of missed runs.

## Requirements and dependencies

- Proxmox VE 9.x or Proxmox Backup Server 4.x (systemd 257, `systemd-analyze`).
- Dependencies checked by `pin install`: Debian packages `python3`, `whiptail`, `less`; the tool
  [`claude-remote`](../claude-remote/README.md), which brings Claude Code, the working folder
  ([`claude-env`](../claude-env/README.md)) and `claude-remote login` for the renewal of the login.
- A valid claude.ai login of Claude Code for root (`claude-remote login`).
- For mail: `/usr/sbin/sendmail` (postfix on Proxmox VE) able to deliver outside the host.

## A task

`/root/claude/TASKS/<id>.md` (`id`: lower-case letters, digits, `-`), written by the operator:

```markdown
---
schedule: "Mon *-*-* 07:15"        # systemd OnCalendar; a date such as "2027-01-05 03:00" runs once
until: "2027-01-20 00:00"          # optional; default and maximum: 30 days from registration
max_duration: 30min                # optional, 1min–6h, default 30min
max_turns: 60                      # optional, default 60
authorization: read-only           # read-only (default) | listed
allowed:                           # only with authorization: listed; Claude Code Bash rules
  - zpool scrub tank
scripts:                           # optional, executables under TASKS/scripts
  - scripts/smart-report.sh
notify: problems                   # optional: problems | always | never
description: weekly disk check     # optional
---
Check the SSD: SMART attributes, kernel errors, ZFS. Compare with the disk anomaly in OKF and update
it. If the reallocated sectors grow, say so in the summary.
```

## Writing a task: `claude-task-new`

`claude-task-new [<id>]` opens a form in the terminal (whiptail, the look of the Debian installer),
for a new task or an existing one, from any folder:

- **Summary**: every setting on one screen (description, instructions, schedule in words with the
  number of runs and the next one, validity, maximum duration, authorisation, scripts, mail), with
  the state of the check ("ready to save" or what is missing) and the actions. Open a setting to
  change it; Back returns to the summary; nothing is written until *Save*.
- **Settings**: instructions read (in `less` when long) or edited in `$VISUAL`, `$EDITOR`, `nano` or
  `vi`; schedule built from *once*, *every day*, *days of the week*, *every month*, *every few hours*
  or a free `OnCalendar` expression, always with its next runs within the validity before it is
  used; validity chosen among 30 days, the end of the login (when it comes earlier), 7 or 14 days or
  a date, each with its number of runs; duration, authorisation and allowed commands one by one,
  scripts to read and select, mail.
- **Agent**, on request, reading only (`claude-task assist`, 1–3 minutes):
  - *draft* from a goal written in words;
  - *review*: a verdict, a summary of at most three sentences, the decisions left to the operator,
    and the changes it proposes, each with the complete new value of one setting and one sentence of
    reason;
  - *ask for a change* in words ("run it on Saturdays", "shorter instructions"), for the whole task or
    from the screen of one setting (only that setting).

  Every proposed change is shown one at a time (the difference of the text for the instructions):
  *apply*, *edit, then apply*, or *discard*; or all applied or discarded at once. A change that is not
  valid (schedule, date, duration) is not applied. After applying, the setting stays editable from
  its screen. Scripts proposed with a draft are shown in full and kept only if accepted; they are
  written (0700, never over an existing file) only on save.
- **Save**: checks the file as `claude-task add` does, writes it (0600; the previous version in
  `/root/claude/ARCHIVE`), then on request runs `claude-task add`, which shows the plan and asks for
  confirmation. A registered task that is changed does not run until it is registered again.

The file can still be written by hand and checked with `claude-task validate`.

## How it works

- **Registration** (`claude-task add <id>`): checks front matter, schedule (`systemd-analyze calendar`),
  number of runs (at most 744 in the period, about one an hour), validity (at most 30 days) and the
  login: it must last until the last run plus its duration. If it ends earlier, from a terminal it
  offers `claude-remote login`; otherwise registration is refused (`--until` to shorten). It shows the
  plan (runs, first and last, authorisation, commands, scripts), asks for confirmation, writes
  `claude-task-<id>.timer` and `.service` in `/etc/systemd/system` (`Persistent=false`) and enables the
  timer. It records in `/var/lib/claude-task/<id>.json` the SHA-256 of the task file and of its scripts.
- **Run** (`claude-task exec <id>`, from the timer): refuses if task or scripts changed since
  registration; stops the timer when the validity is over; skips if the login ends before the run
  could end; waits up to 30 minutes for another task (one task at a time), then skips. Then:

  ```sh
  claude -p --output-format json --permission-mode dontAsk --max-turns N --no-session-persistence \
         --add-dir / --json-schema <result schema> --disallowedTools <denied-commands> --allowedTools <rules>
  ```

  in `/root/claude` with `HOME=/root`, the prompt (`prompt.md`: unattended rules, authorisation, task)
  on standard input, stopped after `max_duration`. Allowed: `Read`, `Glob`, `Grep` anywhere;
  `Edit(//root/claude/OKF/**)`; the commands of `readonly-commands` (plus
  `/etc/claude-task/readonly-commands.local`); the task's `allowed` and `scripts`. Denied in any case:
  `denied-commands` (options that change state, such as `smartctl -t`, `journalctl --vacuum`). In
  `dontAsk` mode every other call is denied without asking (Claude Code documentation, permission
  modes). `--add-dir /`: without it Claude Code denies the allowed reading commands (`ls`, `cat`) on
  paths outside `/root/claude`, such as `/dev/disk/by-id` or `/etc/pve`, even with a matching rule;
  with it, redirections to files and `Write` outside the `Edit` rule stay denied (tested, Claude Code
  2.1.353).
- **Result**: the agent ends with `status` (`ok`, `warning`, `failed`, `needs_operator`), `summary`,
  `report` and `proposals` (`--json-schema`, field `structured_output`). Without it the run is
  `failed`. Then the runner commits the OKF memory (`task:<id> <run>: <status>`) and sends the mail
  according to `notify`.
- **Check** (`claude-task-check.timer`: 10 minutes after boot and daily at 07:40): runs missed (host or
  timer not running) since the last check, problem runs, tasks ending within 3 days, next runs after
  the end of the login; by mail if there is anything.
- Files of a run: `/root/claude/TASKS/runs/<id>/<date-time>/`: `prompt.md`, `command.json`,
  `output.json`, `stderr.txt`, `report.md`, `result.json`.

Statuses: `ok`, `warning`, `failed`, `needs_operator`, `timeout`, `skipped-login`, `skipped-busy`,
`refused-changed`, `expired`, `error`; in the check: `missed`. "Problems" for mail: all but `ok`,
`warning`, `expired`.

## Commands

| Command | Function |
|---|---|
| `claude-task add <id> [--until 'YYYY-MM-DD HH:MM'] [--yes]` | register or register again (after changing the task or to extend it) |
| `claude-task list` | tasks: state (active, disabled, expired, done), next run, validity, last result |
| `claude-task history [<id>] [--last N]` | runs: start, task, status, minutes, summary |
| `claude-task show <id> [<run>]` | report of a run, default the last |
| `claude-task run <id>` | run now (same unit, same checks) |
| `claude-task disable\|enable <id>` | suspend or resume the timer (`enable` checks task, validity and login) |
| `claude-task remove <id> [--yes]` | remove timer, service and registration; task file and runs are kept |
| `claude-task check [--notify]` | the check described above |
| `claude-task validate <id\|file> [--until …]` | check a task file without registering it: format, schedule, runs, login |
| `claude-task assist --goal '…' [--context '…']` | draft of a task by the agent, as JSON (used by `claude-task-new`) |
| `claude-task assist --review <file> [--request '…'] [--fields a,b]` | review, or a change asked in words, as JSON: verdict, summary, changes (field, reason, new value), questions |
| `claude-task-new [<id>]` | form to write or edit a task (see above) |

`add`, `enable` and `run` are refused inside Claude Code: a task starts the agent again, also after
`claude-remote` has been stopped or its time is over. The agent can write the task file; the operator
registers it. The agent is root: this stops its initiatives, not a deliberate bypass.

`assist` starts Claude Code like a run (`dontAsk`, the read-only commands, the denied options) but
without any `Edit` rule: the agent reads and answers, it writes nothing. Prompt:
`/usr/local/share/claude-task/assist-prompt.md`; it uses the login and the limits of the subscription.

## Configuration

`/etc/default/claude-task` (installed if missing, never overwritten): `CLAUDE_TASK_MAIL_TO`
(recipients, empty: no mail), `CLAUDE_TASK_MAIL_ON` (`problems`, `always`, `never`),
`CLAUDE_TASK_MODEL` (empty: default of Claude Code).

## Installed files

| Path | Mode |
|---|---|
| `/usr/local/sbin/claude-task`, `/usr/local/sbin/claude-task-new` | 0755 |
| `/usr/local/share/claude-task/prompt.md`, `assist-prompt.md`, `readonly-commands`, `denied-commands` | 0644 |
| `/etc/systemd/system/claude-task-check.service`, `.timer` (enabled) | 0644 |
| `/etc/default/claude-task` (only if missing) | 0644 |
| `/root/claude/TASKS`, `TASKS/scripts`, `TASKS/runs`, `/var/lib/claude-task` | 0700 |

Per task, written by `claude-task add`: `/etc/systemd/system/claude-task-<id>.timer` and `.service`.

## Security

- The agent runs as **root** on the host. The permission rules of Claude Code restrict what it runs
  but are not a security boundary around the programs (Claude Code documentation: rules cover the
  usual invocation). The real limits are the short validity, the read-only default, the review of
  task and scripts at registration (fingerprint) and the reports.
- `readonly-commands` lists commands that read state; options that change it are in
  `denied-commands`. Review both before adding local rules.
- A run consumes the limits of the Claude subscription of the login.
- The OKF memory is also written by interactive sessions: one task at a time is guaranteed, not the
  absence of an interactive session in the same moment; git records both.

## Installation

```sh
pin install claude-task --dry-run
pin install claude-task
pin status claude-task
```

## Tests

Facts, 2026-12-25, Proxmox VE 9.3 node, Claude Code 2.1.353:

- `tests/run-tests.sh` (fake Claude Code, systemctl and sendmail; nothing on the system):
  registration (validity beyond 30 days refused, login ending earlier refused without a
  terminal, invalid schedule, more than one run an hour, `allowed` without `listed`, script outside
  `TASKS/scripts`, unknown key), arguments passed to Claude Code, working folder, prompt, structured
  result, report with proposals, OKF commit, mail (always and on problems), run without structured
  result and with a Claude Code error, task or script changed after registration, expired login,
  validity ended (timer disabled), `list`, `history`, `show`, missed runs reported once and by mail,
  `disable`, `remove`; `validate` (valid file, unknown key, invalid schedule, nothing registered);
  `assist` (draft and review as JSON, goal or task in the prompt, no `Edit` rule, answer without
  structured result, no login, unknown field, request and fields in the prompt); `claude-task-new`
  in a pseudo-terminal with a scripted whiptail (`tests/fake-whiptail`, `tests/tui-test.py`): draft
  with changes applied, edited, seen as a difference and discarded, script accepted (0700), review
  with all changes applied and an invalid one refused, validity, save (0600) and registration;
  quit without saving; weekly schedule helper and editor, save with the old file in `ARCHIVE` and
  the warning for a registered task; change asked for one setting (only that setting proposed);
  incomplete task not saved. 92 cases passed.
- The form with the real whiptail in a pseudo-terminal of 100×30, screens rendered and read: start,
  goal, proposed changes, difference, script, summary, schedule, days of the week, runs, quit.
  Found and fixed: with `--scrolltext` Enter does not close a box (scrolling only when the text does
  not fit; long texts in `less`); repeated tags hidden.
- One real review through the form (agent on the real OKF memory, read-only): verdict, three-sentence
  summary, one question, one change of the instructions with its reason and difference; OKF untouched.
- `pin install`, `pin status` and `pin uninstall` of the tool in a sandbox (`PIN_SYSROOT`): plan,
  files, check and removal as expected.
- One real `assist` draft with the real OKF memory (70 s): a complete, consistent task built from the
  memory and the state of the host, with thresholds and notes; OKF untouched. It told the agent to
  commit the OKF memory, which the runner does: `assist-prompt.md` now states the rules of a run.
- Two real runs of Claude Code in a temporary working folder (test `CLAUDE.md` and OKF, fake
  systemctl): options accepted, structured result returned (31 s); `uptime`, `zpool list` and
  `pwd; uptime` run; `touch /tmp/…` denied and the file not created; a write to an OKF folder other than
  the allowed one denied; in the second run the agent wrote its entry in the test OKF and the runner
  committed it; the real OKF memory untouched. The first run showed that the prompt named
  `/root/claude/OKF` literally; fixed (the prompt carries the real paths).
- Registration with the real login (ending 2027-01-17) and a default validity of 30 days: refused with
  the request to renew or shorten, as designed.

Facts, 2026-12-31, version 0.2.1, `tests/run-tests.sh` in a container (systemd 255, no Proxmox), with
the time zone UTC and Europe/Zurich: 106 cases passed. Fixed:

- on a host whose time zone is UTC every task was refused ("no run of ..."): `systemd-analyze calendar`
  prints the `(in UTC)` lines, the only ones read, only in other time zones;
- with Claude Code missing, `exec` and `check --notify` ended without a result and without a mail: now
  the run is recorded as `error` and both send the mail;
- the closing quote of an `allowed` entry such as `qga-ps 100 -c 'Get-Service'` was removed; quotes are
  now removed only when they enclose the whole entry;
- `max_turns` not numeric: a message instead of a Python error;
- `sort --compress-program` (runs a program) and the shortened forms of `--output` added to
  `denied-commands`; the rules have not been tried with the real Claude Code;
- `claude-task-new` no longer writes a `__pycache__` folder next to `claude-task`.

Facts, 2027-01-01, version 0.3.0, same tests in a container: 111 cases passed, including the refusals to
the agent.

Not yet tested: installation through `pin` on a real node, the form used by a person in a real terminal, real timers and the check timer, delivery of the
mail outside the host, a run reaching `max_duration`, two tasks at the same time (lock),
Proxmox Backup Server.

## Rollback

`claude-task remove <id>` for every task, then `pin uninstall claude-task`. Task files and run history
stay in `/root/claude/TASKS`.
