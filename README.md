# pve-irpc-nodes

General-purpose tools for iride.ch SA **Proxmox VE nodes**, meant to be installed on any node: nothing in
this repository is specific to a node, a customer or a network.

Every tool solves one operational gap of a standard Proxmox VE installation and can be installed,
checked, updated and removed with the same command, `pin`, following the model of
[`pve-micro-nodes`](https://github.com/iride-ch-SA/pve-micro-nodes) and its `pmn`.

## Tools

| Tool | Problem | Status |
|---|---|---|
| [`claude-remote`](claude-remote/README.md) | `claude remote-control` started from the Proxmox VE web shell stops as soon as the page is closed or changed | Tested on a PVE 9.3 node, 2026-12-20: sandbox cycle, bootstrap and `pin install` on the node, transient unit |
| [`glow`](glow/README.md) | Markdown files are hard to read in the web shell with `cat` or `less` | Installed with `pin` on a PVE 9.3 node, 2026-12-20; rendering in the web shell working |
| [`qga-ps`](qga-ps/README.md) | Administering a Windows guest from the node shell needs remote-management software in the guest or network paths towards it | Tested on a PVE 9.3 node with a Windows Server 2025 guest, 2026-12-20; sandbox cycle |

## Installing on a node: `pin`

Tools are installed with **`pin`**, from the repository clone in `/opt/pve-irpc-nodes`, available as
`/usr/local/sbin/pin`. Each tool installs, checks and uninstalls itself; the manual installation
described in each tool's README remains valid.

### Bootstrap

As root, on the node, with a copy of `bootstrap.sh` from this repository:

```sh
bash bootstrap.sh                                   # default repository, HTTPS
bash bootstrap.sh --repo git@github.com:iride-ch-SA/pve-irpc-nodes.git   # SSH, authorised key
```

`bootstrap.sh` checks for root and `pveversion`, installs `git` only if missing — an `apt-get update`
that fails because of the `pve-enterprise` repository without a subscription is tolerated, and the APT
configuration is left untouched —, clones the repository into `/opt/pve-irpc-nodes`, stays on the
default branch (or checks out the latest `vX.Y.Z` tag, if any) and creates the symlink. If
`/opt/pve-irpc-nodes` is already a clone, it does not clone again and points to `pin update`. Options:
`--repo <url>` (or `PIN_REPO_URL`), `--ref <tag|branch>`.

**Access.** If the repository is not public, the node needs read access to clone it and to run
`pin update`: an SSH URL with a read-only deploy key on the node is the recommended way. Credentials are
never stored in this repository.

Manual equivalent:

```sh
apt-get install -y git
git clone <repository URL> /opt/pve-irpc-nodes
git -C /opt/pve-irpc-nodes checkout --detach "$(git -C /opt/pve-irpc-nodes tag -l 'v*' --sort=-v:refname | head -n1)"
ln -sfn /opt/pve-irpc-nodes/pin /usr/local/sbin/pin
```

### Commands

| Command | Function |
|---|---|
| `pin update [--ref <tag\|branch>]` | `git fetch --tags` and checkout of the latest tag — of the default branch if the repository has no tags — or of the given ref; stops if the clone has local changes |
| `pin list` | available tools: name, version, description |
| `pin status [<tool>]` | result of `check` and data recorded at installation |
| `pin install <tool> [--dry-run] [--yes] [options]` | installation, with diff and confirmation; also the way to apply a tool update after `pin update` |
| `pin uninstall <tool> [--dry-run] [--yes] [options]` | removal, with backup |
| `pin version` | ref and commit of the clone |

Options that `pin` does not recognise are passed to the tool script. Every action is logged to the
journal with tag `pin`; backups go to `/var/backups/pve-irpc-nodes/<date>-<tool>/`, keeping the
original path; installation state goes to `/var/lib/pve-irpc-nodes/installed/<tool>`. Without a
terminal, confirmations are given with `--yes`, otherwise the operation is cancelled (code `3`).

Updating a tool: `pin update`, then `pin status <tool>` (code `2` if the installed files differ from the
new version), then `pin install <tool>`, which shows the diff before replacing.

### Tool contract

A tool is a sub-folder with `tool.conf` and three executables: `install`, `uninstall`, `check`.

- `tool.conf`, read with `source`: `TOOL_NAME`, `TOOL_VERSION`, `TOOL_DESCRIPTION`, optional
  `TOOL_REQUIRES_PVE` (major version, for example `9`).
- Variables passed by `pin`: `PIN_ROOT`, `PIN_TOOL_DIR`, `PIN_DRY_RUN` and `PIN_YES` (`0`/`1`),
  `PIN_BACKUP_DIR`, `PIN_BACKUP_BASE`, `PIN_STATE_FILE`. Shared functions are in `lib/common.sh`.
- Exit codes of `install` and `uninstall`: `0` done or nothing to do, `1` error, `2` precondition not
  met, `3` cancelled. Exit codes of `check`: `0` installed and consistent, `1` not installed, `2`
  installed but diverging, with a summary on stdout.
- `PIN_SYSROOT` prefixes a root to system paths: it is only meant for sandbox tests, which then write
  nothing to the journal.

### Sandbox test

From the repository root, without touching the system:

```sh
export PIN_SYSROOT=$(mktemp -d); mkdir -p "$PIN_SYSROOT/root"
./pin list; ./pin install <tool> --dry-run; ./pin install <tool> --yes
./pin status <tool>; ./pin uninstall <tool> --yes; ./pin status <tool>
```

## Conventions

- **One tool, one sub-folder** at the root, with its own `README.md` covering purpose, requirements,
  logic, installation, tests and rollback. This file lists the tools and does not repeat their content.
- **General only.** A tool must work on any Proxmox VE node; node- or customer-specific values are
  options or configuration files on the node, never defaults in the code.
- **English** for documentation, code comments and script output.
- **Facts and inferences kept apart.** In the READMEs, what has been measured or tested is written as a
  fact, with its date; what is deduced is declared as an inference, with a probability estimate.
- **The git file mode is part of the contract**: a file read with `source` is recorded as `100644`, an
  executable as `100755`.
- **Versions**: the repository is distributed from `main`, without release tags; each tool's
  `TOOL_VERSION` follows its own changes. `pin` still supports semantic tags `vX.Y.Z`: if any exist,
  `bootstrap.sh` and `pin update` prefer the latest one.
- **Updates on nodes are manual**: a node changes only when someone runs `pin update` and
  `pin install <tool>` on it.
- **Quality**: `shellcheck -x` with no findings on every script, run from the repository root.
- **No persistent side effects beyond what a tool declares**: no timers, cron jobs or hooks unless they
  are the purpose of the tool and documented in its README.
- **The repository does not act on nodes.** It holds material and procedures; installation on a node is
  carried out by iride.ch staff or by the node agent on their request.
- **Confidentiality**: no reference to real or test nodes — hostnames, domains, customer codes, hardware
  models, IP or MAC addresses, network data — in documentation, comments or examples. Placeholders only:
  `<hostname>`, `<domain>`, `<IP>`.

No license is granted: proprietary material of iride.ch SA, all rights reserved.
