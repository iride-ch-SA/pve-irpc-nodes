<!-- doc-source: 68ef311 */install claude-remote/deps claude-remote/claude-remote claude-task/defaults claude-task/claude-task nas-access/nas-access mail-relay/providers/* -->
Tools without an entry have no options and no configuration file.

## Installation options

| Tool | Option | Default | Allowed values | Effect |
|---|---|---|---|---|
| `claude-env` | `--lang` | language already installed, otherwise `it` | `it`, `en` | language of `CLAUDE.md` and of the first task |
| `claude-remote` | `--no-banner` | banner on | | leaves `/root/.bashrc` without the state banner; the block keeps the `PATH` line and the red warning of the start at boot |
| `claude-remote` | `--workdir` | `/root/claude` | folder | `CLAUDE_REMOTE_WORKDIR` |
| `claude-remote` | `--claude-bin` | `/root/.local/bin/claude` | path | `CLAUDE_REMOTE_BIN` |
| `claude-remote` | `--claude-channel` | `stable` | `stable`, `latest`, version | Claude Code version installed as a dependency |
| `mail-relay` | `--address` | asked | mailbox | sender and SMTP user |
| `mail-relay` | `--provider` | `infomaniak` | `infomaniak`, `custom` | server, port and SPF values |
| `mail-relay` | `--server` | from the provider | host name | SMTP server; required with `custom` |
| `mail-relay` | `--port` | from the provider, otherwise `587` | `587`, `465` | `587` STARTTLS, `465` implicit TLS |
| `mail-relay` | `--from-name` | host name | letters, digits, space, `._()-` | displayed sender name |
| `mail-relay` | `--spf-include` | from the provider | domain | domain expected in the SPF record |
| `mail-relay` | `--password-file` | asked | path | reads the mailbox password from a file |
| `mail-relay` | `--new-password` | off | | replaces the stored password |
| `mail-relay` | `--no-verify` | off | | skips the login check on the server |
| `mail-relay` | `--test-to` | none | address | sends a test message after the installation |

Except for `--no-banner`, options are not repeated by `pin update`; the values stored in the files below are kept.

## /etc/default/claude-remote

Written only with `--workdir` or `--claude-bin`; without the file the defaults apply.

| Parameter | Type | Default | Effect |
|---|---|---|---|
| `CLAUDE_REMOTE_WORKDIR` | path | `/root/claude` | folder served by Remote Control |
| `CLAUDE_REMOTE_BIN` | path | `/root/.local/bin/claude` | Claude Code executable |
| `CLAUDE_REMOTE_DETACH_KEY` | key | `^Q` | detach key of `claude-remote attach` |
| `CLAUDE_REMOTE_MAX_TIME` | time | empty | time limit of every start without `--for`, such as `8h` or `2d`; empty for none |
| `CLAUDE_REMOTE_LOGIN_WARN_DAYS` | integer | `10` | remaining days at which `login-status` returns `1` |
| `CLAUDE_REMOTE_LOGIN_CRIT_DAYS` | integer | `2` | remaining days at which `login-status` returns `2` |

## /etc/default/claude-task

| Parameter | Type | Default | Allowed values | Effect |
|---|---|---|---|---|
| `CLAUDE_TASK_MAIL_TO` | list | empty | addresses separated by commas | recipients of the notifications; empty disables them |
| `CLAUDE_TASK_MAIL_ON` | string | `problems` | `problems`, `always`, `never` | when to send; `notify:` in a task overrides it |
| `CLAUDE_TASK_MODEL` | string | empty | model name | model of the runs; empty selects the default of Claude Code |

`/etc/claude-task/readonly-commands.local` adds local rules to the read-only commands allowed in the runs.

## /etc/nas-access/config

Written by `nas-access setup`.

| Parameter | `setup` option | Default | Effect |
|---|---|---|---|
| `NAS_HOST` | `--host` | required | address of the NAS |
| `NAS_PORT` | `--port` | `22` | SSH port |
| `NAS_USER` | `--user` | `root` | SSH user |
| `NAS_FROM` | `--from` | detected from the route to the NAS | source address allowed by the authorised key |
| `NAS_MAX` | `--max` | `4h` | longest window accepted by `unlock` |

## /etc/default/mail-relay

Written by the installation: `MAIL_RELAY_PROVIDER`, `MAIL_RELAY_SERVER`, `MAIL_RELAY_PORT`, `MAIL_RELAY_ADDRESS`, `MAIL_RELAY_FROM_NAME`, `MAIL_RELAY_SPF_INCLUDE`, one for each option of the same name. Values are changed with `pin install mail-relay` and the option, which also updates Postfix.
