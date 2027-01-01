<!-- doc-source: 73911a2 bootstrap.sh */tool.conf -->
`pve-irpc-nodes` provides command-line tools for Proxmox VE nodes and Proxmox Backup Server hosts. The `pin` command installs, checks, updates and removes them.

## Tools

| Tool | Function | Platforms | Requires |
|---|---|---|---|
| [`claude-env`](https://github.com/iride-ch-SA/pve-irpc-nodes/blob/main/claude-env/README.md) | working folder, rules and first task of the Claude agent | PVE 9, PBS 4 | `git` |
| [`claude-remote`](https://github.com/iride-ch-SA/pve-irpc-nodes/blob/main/claude-remote/README.md) | Claude Code Remote Control in a systemd unit, independent of the web shell | PVE 9, PBS 4 | `claude-env`, Claude Code, `dtach`, `curl`, `python3` |
| [`claude-task`](https://github.com/iride-ch-SA/pve-irpc-nodes/blob/main/claude-task/README.md) | scheduled, unattended tasks of the Claude agent | PVE 9, PBS 4 | `claude-remote`, `python3`, `whiptail`, `less` |
| [`glow`](https://github.com/iride-ch-SA/pve-irpc-nodes/blob/main/glow/README.md) | Markdown viewer for the terminal | PVE 9, PBS 4 | none |
| [`mail-relay`](https://github.com/iride-ch-SA/pve-irpc-nodes/blob/main/mail-relay/README.md) | Postfix sends the host mail through an authenticated mailbox | PVE 8-9, PBS 3-4 | `libsasl2-modules` |
| [`nas-access`](https://github.com/iride-ch-SA/pve-irpc-nodes/blob/main/nas-access/README.md) | SSH and DSM Web API access to a NAS, limited to a time window opened by the operator | PVE 9, PBS 4 | `openssh-client`, `python3` |
| [`qga-ps`](https://github.com/iride-ch-SA/pve-irpc-nodes/blob/main/qga-ps/README.md) | PowerShell in Windows VMs through the QEMU guest agent | PVE 9 | `python3` |
| [`qga-sh`](https://github.com/iride-ch-SA/pve-irpc-nodes/blob/main/qga-sh/README.md) | shell scripts in Linux VMs through the QEMU guest agent | PVE 9 | `python3` |

The README of each tool covers its internal logic, security model and tests.

## Quick start

As `root` on the host:

1. Download the bootstrap script: `curl -fsSLo /tmp/pin-bootstrap.sh https://raw.githubusercontent.com/iride-ch-SA/pve-irpc-nodes/main/bootstrap.sh`
2. Run it: `bash /tmp/pin-bootstrap.sh`. The repository is cloned into `/opt/pve-irpc-nodes` and `pin` is linked in `/usr/local/sbin`.
3. List the tools: `pin list`
4. Show the changes of an installation: `pin install <tool> --dry-run`
5. Install: `pin install <tool>`, or `pin install --all` for every tool suited to the host

## Pages

- [pin](pin): commands, options, exit codes, dependencies.
- [Commands](Commands): commands and exit codes of the installed tools.
- [Configuration](Configuration): installation options and configuration files.
- [Host footprint](Host-footprint): files, units and permissions on the host; effect of removal.
- [CHANGELOG](https://github.com/iride-ch-SA/pve-irpc-nodes/blob/main/CHANGELOG.md): changes by version.
