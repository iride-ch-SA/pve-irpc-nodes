<!-- doc-source: 68ef311 claude-remote/claude-remote claude-task/claude-task claude-task/claude-task-new mail-relay/mail-relay nas-access/nas-access qga-ps/qga-ps qga-sh/qga-sh -->
`claude-env` installs no command; `glow` is the command of the Debian package.

## claude-remote

| Command | Effect |
|---|---|
| `start [--for <time>]` | starts Remote Control, without limit or for a time such as `30m`, `8h`, `2d` |
| `stop`, `restart` | `stop` ends every session; `restart` keeps the date of the time limit |
| `limit [<time>\|off]` | shows, changes or removes the time limit of the running instance; the time counts from now |
| `autostart [on\|off]` | shows or changes the start at boot, off by default |
| `password [set\|remove]` | shows, sets or removes the operator password, off by default |
| `status` | unit state, time limit, sessions by state, start at boot, login state |
| `activity [--commands]` | what each session is doing; `--commands` adds the command lines, which can contain secrets |
| `attach` | connects to the Remote Control terminal; detach with `Ctrl+Q` |
| `login` | renews the Claude login; needs a terminal outside Remote Control |
| `login-status` | remaining days of the login; codes `0` ok, `1` warning, `2` critical |
| `first-steps` | steps of the first start on a host |
| `help` | manual page `claude-remote(8)` |

Codes of `start`, `restart`, `limit`, `autostart` and `password`: `0` done, `1` not possible or failed, `2` refused, wrong password or usage.

### Time limit

Without a limit Remote Control runs until `stop` or a reboot. `CLAUDE_REMOTE_MAX_TIME` ([Configuration](Configuration)) sets a limit for every start without `--for`; the maximum is `365d`.

The limit is a date: a restart or a reboot does not extend it. At that date every session ends, without waiting for work in progress. The sessions receive a warning 30 and 10 minutes earlier.

### Start at boot

`autostart on` enables `claude-remote-boot.service`; every interactive root shell shows a red warning while it is on. At boot the unit:

1. ends without starting Remote Control if the time limit has passed;
2. waits up to 5 minutes for an answer of `api.anthropic.com`;
3. starts Remote Control, with the time left if there is a limit;
4. tries again after a minute if there is no answer or Remote Control ends within a minute, up to 10 starts in an hour.

After the boot phase nothing restarts a Remote Control that ends.

### Operator password

`password set` asks for the password in the terminal and stores its scrypt hash in `/var/lib/claude-remote/operator-password`. Without that file no password is asked.

| Command | Password | Inside Claude Code |
|---|---|---|
| `start`, `restart` | asked | refused |
| `limit <time>`, `limit off` | asked | refused |
| `autostart on` | asked | refused |
| `autostart off` | not asked | refused |
| `password set`, `password remove` | asked, if one is set | refused |
| `stop` | not asked | allowed |
| `limit`, `autostart`, `password` without argument, `status` | not asked | allowed |

The start at boot does not ask for the password.

### Confirmation of agent commands

In the sessions of Claude Code as `root`, `pin install`, `pin update`, `pin uninstall`, `qga-ps`, `qga-sh`, `nas-access run`, `nas-access api write` and `mail-relay test` need a confirmation of the operator. The runs of `claude-task` are excluded: they follow the list approved at registration.

### Limits

The agent runs as `root`: password, refusals and confirmations stop mistakes, not a deliberate bypass.

## claude-task

A task is a file `/root/claude/TASKS/<id>.md`. Its validity is at most 30 days.

| Command | Effect |
|---|---|
| `claude-task-new [<id>]` | writes or edits a task in a terminal form |
| `claude-task validate <id\|file> [--until <date>]` | checks a task without registering it |
| `claude-task add <id> [--until <date>] [--yes]` | registers a task and enables its timer |
| `claude-task list` | tasks, state, next run, validity, last result |
| `claude-task history [<id>] [--last <n>]` | runs, 20 by default |
| `claude-task show <id> [<run>]` | report of a run, the last one by default |
| `claude-task run <id>` | immediate run outside the schedule |
| `claude-task enable <id>`, `disable <id>` | resumes or suspends the schedule |
| `claude-task remove <id> [--yes]` | removes the schedule; keeps the task file and the runs |
| `claude-task check [--notify]` | missed runs, problems, validity and login about to end; `--notify` sends them by mail |
| `claude-task assist (--goal <text> \| --review <file>)` | draft or review of a task by the agent, as JSON |

`add`, `enable` and `run` are refused inside Claude Code.

Codes: `0` done, `1` failed run or operation, `2` refused, `3` not confirmed. `check` returns `0` also when it reports items.

## mail-relay

| Command | Effect |
|---|---|
| `status` | configuration, Postfix parameters, queue, destination of the local mail for `root`, last deliveries |
| `test <address> [-w <seconds>]` | sends a message and waits for the result, 60 s by default |
| `dns [--domain <domain>] [--dkim-selector <selector>]` | checks SPF, DKIM and DMARC and prints the records to publish |
| `recipients` | e-mail address of `root@pam` and destination of the local mail for `root` (cron, `smartd`, `zed`) |

Codes: `0` ok, `1` problem found or test failed, `2` usage or configuration.

## nas-access

| Command | Effect | User |
|---|---|---|
| `setup --host <address>` | key with passphrase, NAS identity, line to authorise on the NAS | operator |
| `unlock [<time>]` | opens the access, 30 minutes by default | operator |
| `key` | prints the line to authorise on the NAS | operator |
| `status` | code `0` unlocked, `1` locked | operator, agent |
| `run <command>` | runs a command on the NAS and returns its code | operator, agent |
| `lock` | closes the access and the open connections | operator, agent |
| `api list`, `api describe`, `api read`, `api write` | DSM Web API of a Synology NAS; `read` refuses methods that can change data | operator, agent |

Codes of `run` and `api`: `77` locked, `255` connection failed.

## qga-ps, qga-sh

`qga-ps [options] <vmid> (-c <code> | -f <file>)`, and the same for `qga-sh`. Without `-c` and `-f` the script is read from standard input. The VM needs a running QEMU guest agent.

| Option | Command | Default | Effect |
|---|---|---|---|
| `-c`, `--command` | both | | code to run |
| `-f`, `--file` | both | | script to run |
| `-t`, `--timeout` | both | `300` | seconds to wait, `0` without limit; at the limit the process keeps running and its pid is printed |
| `--status <pid>` | both | | result of a process still running at the timeout, readable once |
| `-q`, `--quiet` | both | | no progress messages |
| `-w`, `--width` | `qga-ps` | `200` | text width of formatted objects |
| `-s`, `--shell` | `qga-sh` | `/bin/sh` | interpreter in the guest |

Codes: those of the script; `124` still running at the timeout; `125` error of the command, VM or guest agent. `qga-ps` returns Windows codes above 255 modulo 256; `qga-sh` returns `128+N` for a script ended by signal N.
