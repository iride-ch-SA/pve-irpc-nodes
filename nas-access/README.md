# nas-access — SSH access to a NAS, only while the operator keeps it unlocked

A command, `nas-access`, that lets the operator and the Claude agent of a host run commands on a NAS over
SSH, for reading as well as for writing, **only during a window that a person opens** by typing the
passphrase of the key. Outside the window the key on the host is encrypted and cannot be used.

## Purpose and scope

Reading or changing the configuration of a NAS usually requires `root` on it. A key that is always usable
on the host would give that access to every session and every scheduled task of the agent. With
`nas-access`:

- the key is stored encrypted, and its passphrase is not stored on the host;
- `nas-access unlock 30m` keeps the decrypted key in memory for 30 minutes at most;
- at the end of the window, or with `nas-access lock`, the key is gone and open connections are closed.

One NAS per host. Out of scope: mounting shares, backups, the web interface and Web API of the NAS.

## Requirements

- Proxmox VE 9.x or Proxmox Backup Server 4.x, with `systemd-run`, `ip` and `logger` (present on every
  host) and the Debian package `openssh-client`, checked by `pin install`.
- A NAS with an SSH server reachable from the host and a user that can log in with a key.

## Installation

On the host, in the web shell or over SSH, **outside Claude Code**:

```sh
pin install nas-access
nas-access setup --host <IP>
```

`setup` shows the fingerprints of the NAS and asks for confirmation, creates an ed25519 key asking its
passphrase (an empty one is refused) and prints the line to authorise on the NAS:

```
from="<IP of the host>",restrict ssh-ed25519 AAAA... nas-access@<hostname>
```

`from` accepts the key only from that address; `restrict` excludes terminals and forwarding. Options:
`--port`, `--user` (default `root`), `--from` (default: the address the host uses towards the NAS), `--max`
(longest window, default `4h`), `--new-key`. Running `setup` again changes only what is given.

### On a Synology NAS

1. *Control Panel > Terminal & SNMP*: enable SSH. In *Security > Firewall*, allow its port only from the
   host.
2. Log in over SSH as an administrator, become root with `sudo -i`, then:

   ```sh
   mkdir -p /root/.ssh && chmod 700 /root/.ssh
   vi /root/.ssh/authorized_keys      # add the line printed by nas-access setup
   chmod 600 /root/.ssh/authorized_keys
   ```

Fact, DSM 7.4.1, 2026-12-31: root logins with a key are accepted without changes to `sshd_config`
(`PermitRootLogin without-password`). Inference, probability about 85%: the same on the other DSM 7
versions. If `unlock` answers `no access`, check it on the NAS, as root:
`$(which sshd) -T | grep -i permitrootlogin`.

## Usage

```sh
nas-access unlock 45m          # operator; default 30m
nas-access status
nas-access run cat /etc/synoinfo.conf
nas-access run sh -s < script.sh
nas-access run 'cat /etc/nginx/nginx.conf' > nginx.conf
nas-access lock
```

As with `ssh`, the words after `run` are joined and interpreted by the shell of the NAS. While locked,
`run` ends with code `77` and says that the operator has to unlock; the agent then asks the operator.

`unlock` and `setup` refuse to run without a terminal or from a session of Claude Code, so that the
passphrase never goes through the agent. `lock` can be run by anyone who is root.

**Reading and writing are not told apart** by this tool: a command is free text. Confirmation of each
write is left to the permission prompts of Claude Code: do not add `nas-access run` to its allowed
commands, nor to those of a `claude-task` task.

## How it works

- `unlock` starts the transient unit `nas-access.service`: an `ssh-agent` of its own, with
  `RuntimeMaxSec` equal to the window and no swap, whose socket is in `/run/nas-access` (mode `0700`).
  `ssh-add` loads the key with the same life time and limited to the recorded NAS and user.
- Each connection runs in a scope bound to that unit (`BindsTo`): when the unit stops, systemd ends the
  connections too. The window closes even if the shell that opened it is gone.
- Only the recorded identity of the NAS is accepted; passwords, agent forwarding and tunnels are off.
- At each `unlock`, the authorised keys, the administrators and a checksum of `sshd_config` of the NAS are
  compared with the last state accepted by the operator (`/var/lib/nas-access/baseline`): differences
  are shown and have to be accepted, otherwise the access is locked again. `lock` shows the differences
  too, without accepting them. If the window ends by itself, the comparison is made at the next `unlock`.
- Setup, unlock, commands with their exit code, refusals and closing go to the journal:
  `journalctl -t nas-access`. Standard input is not logged; the command line is, so no secrets there.

Files: `/etc/nas-access/` (`config`, `key`, `key.pub`, `known_hosts`), written by `setup` only.

## Limits

- **Not a barrier against a compromised host.** Whoever is root can alter this command, capture the
  passphrase while it is typed, or use the agent socket directly during the window. The refusals towards
  Claude Code prevent mistakes, not a deliberate bypass.
- During the window a wrong command has its full effect on the NAS.
- When a connection is closed, a command already started on the NAS may go on: check there.
- The comparison covers authorised keys, administrators and `sshd_config`, not every possible way in
  (scheduled tasks, packages, web interface). With a user other than root it is partial.
- Keep backups that neither the host nor the NAS can delete.

## Tests

`tests/run-tests.sh` uses the real `systemd`, `ssh-agent` and a local `sshd`, on a disposable machine only.
Fact, 2026-12-31, container with Ubuntu 24.04 (systemd 255, OpenSSH 9.6): 34 of 34 with `sshd` 9.6 and with
`sshd` 8.2; `pin` cycle in the sandbox.
Fact, 2026-12-31, Proxmox VE 9 node and Synology NAS with DSM 7.4.1: `setup`, `unlock`, `run id` as root,
`lock`. Not yet tested there: the end of the window by itself, use by the agent, Proxmox Backup Server.

## Removal

`pin uninstall nas-access` locks the access and removes command, configuration and key (the key without a
backup). Then delete the line of the host from `authorized_keys` on the NAS and, if nothing else uses it,
disable SSH.
