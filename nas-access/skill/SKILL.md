---
name: nas-access
description: Read or change the configuration of the NAS (Synology DSM) connected to this Proxmox host, through SSH and the DSM Web API, with the command nas-access. Use whenever the operator mentions the NAS, Synology, DSM, its volumes, disks, shares, users, packages, network, backups, services or logs.
---

# Working on the NAS with nas-access

This host can run commands on its NAS as the configured user (usually root) and call the DSM Web API,
the same API the DSM web interface uses. Access exists only while the operator keeps it unlocked.

## 1. Check the access

`nas-access status`

- *unlocked until ...*: go on, within that time.
- *locked*, or exit code `77` from any command: stop and ask the operator to run
  `nas-access unlock <time>` (for example `45m`) in the web shell, outside Claude Code. You cannot unlock.
  Never ask for the passphrase, never look for another way to the NAS.
- *no NAS configured*: the operator has to run `nas-access setup`.

## 2. Find out what the NAS offers

The APIs differ with DSM version and installed packages: ask the NAS, do not go by memory.

| Command | Result |
|---|---|
| `nas-access api list` | groups of APIs |
| `nas-access api list <words>` | APIs whose name or methods contain all the words, with reading and writing methods |
| `nas-access api describe <API>` | versions, methods and the exact calls |

Good starting points, if present: `SYNO.Core.System`, `SYNO.Core.System.Utilization`,
`SYNO.Core.Storage.Volume`, `SYNO.Core.Storage.Disk`, `SYNO.Storage.CGI.Storage`, `SYNO.Core.Share`,
`SYNO.Core.Package`, `SYNO.Core.Service`, `SYNO.Core.Network.Interface`, `SYNO.Core.User`,
`SYNO.Core.TaskScheduler`, `SYNO.Core.SyslogClient.Log`.

## 3. Read

```sh
nas-access api read SYNO.Core.System info
nas-access api read SYNO.Core.Share list limit=100 offset=0
nas-access run cat /etc/nginx/nginx.conf      # what the API does not give
```

The answer is JSON on standard output, with exit code `0` only if `success` is true: filter it with `jq`.
Parameters are `name=value`. The value is JSON; anything that is not JSON is taken as a string. A string
made of digits needs its own quotes: `id='"123"'`. Lists: `additional='["size","status"]'`.

DSM does not describe the parameters. To find them: read the current values with the `get` or `list`
method, whose fields usually have the same names; or search how the DSM interface calls that API:
`nas-access run 'grep -rlF "SYNO.Core.Share" /usr/syno/synoman/webman --include="*.js" | head'`.

## 4. Change

`nas-access api write <API> <method> [name=value ...]`

Prefer the API to editing files: DSM regenerates many of its files. Before each change:

1. read and save the current values (this is the rollback);
2. show the operator the exact command, the effect, the risks and the rollback, and wait for an explicit
   confirmation. One confirmation covers one change;
3. carry it out, then **read the values again**: `success: true` does not prove that the change took effect.

These rules also apply to `nas-access run` when the command changes anything. Ask with special care before
touching network, firewall, SSH, users, storage, shutdown or updates: they can cut the access or lose data.

## Limits

- Reading and writing methods are told apart by their name, a convention of DSM and not a guarantee.
- Most `SYNO.Core.*` APIs are not documented by Synology. Do not try methods at random: if the
  meaning of a method or parameter is not clear, say so.
- Secrets in the answers are replaced by `[hidden by nas-access]`, and methods that give out a secret are
  blocked. Do not look for them another way (`synowebapi` or files through `nas-access run`): if one is
  needed, the operator reads it in DSM. Fields are recognised by name, so one can escape: if you see a
  secret, do not repeat or store it, and tell the operator the API and the field.
- Never write a hidden value back: send only the parameters that change. If a method wants the whole
  configuration, secret included, leave that change to the operator.
- Never put passwords or keys in a command: the operator sets them in DSM. Leave serial numbers out of
  reports. `nas-access run` hides nothing: avoid printing files that contain secrets.
- Do not read the content of shared folders unless asked.
- When the work is finished, run `nas-access lock` and tell the operator.
