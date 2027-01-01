# pve-irpc-nodes

General-purpose tools for iride.ch SA **Proxmox hosts** — Proxmox VE nodes and Proxmox Backup Server
hosts —, meant to be installed on any host: nothing in this repository is specific to a host, a customer
or a network. Each tool declares the platforms it supports.

Every tool solves one operational gap of a standard Proxmox installation and can be installed,
checked, updated and removed with the same command, `pin`, following the model of
[`pve-micro-nodes`](https://github.com/iride-ch-SA/pve-micro-nodes) and its `pmn`.

## Tools

| Tool | Platforms | Problem | Status |
|---|---|---|---|
| [`claude-env`](claude-env/README.md) | PVE 9, PBS 4 | The Claude agent needs the same working folders, rules and first-task instructions on every host | Sandbox cycle, 2026-12-23 |
| [`claude-remote`](claude-remote/README.md) | PVE 9, PBS 4 | `claude remote-control` started from the Proxmox VE web shell stops as soon as the page is closed or changed | Tested on a PVE 9.3 node, 2026-12-20: sandbox cycle, bootstrap and `pin install` on the node, transient unit. 0.2.0 (PBS support, dependencies): sandbox cycle only, 2026-12-23 |
| [`claude-task`](claude-task/README.md) | PVE 9, PBS 4 | Recurring checks and maintenance by the Claude agent need someone to start a session every time | Tests with fake Claude Code and whiptail, real runs, drafts and reviews, 2026-12-25 and 2026-12-27 |
| [`glow`](glow/README.md) | PVE 9, PBS 4 | Markdown files are hard to read in the web shell with `cat` or `less` | Installed with `pin` on a PVE 9.3 node, 2026-12-20; rendering in the web shell working |
| [`mail-relay`](mail-relay/README.md) | PVE 8-9, PBS 3-4 | Mail from a host (notifications, disk and ZFS alarms, cron) delivered directly is refused or lands in spam, and outbound port 25 is often blocked | Sandbox tests; 0.2.0 on a PVE 9.3 node, 2027-01-01: notifications and local mail for `root` delivered through the relay (reported from the node) |
| [`nas-access`](nas-access/README.md) | PVE 9, PBS 4 | Reading or changing the configuration of a NAS from the host needs an SSH key that would otherwise be usable at any time, also by the agent | Tested on a PVE 9 node with a Synology NAS (DSM 7.4.1), 2026-12-31: SSH access, reading through the DSM Web API; tests with real systemd, a local SSH server and a simulated `synowebapi` |
| [`qga-ps`](qga-ps/README.md) | PVE 9 | Administering a Windows guest from the node shell needs remote-management software in the guest or network paths towards it | Tested on a PVE 9.3 node with a Windows Server 2025 guest, 2026-12-20; sandbox cycle. 0.2.0 (shared library): tested on the same guest, 2026-12-24 |
| [`qga-sh`](qga-sh/README.md) | PVE 9 | The same for a Linux guest, without SSH or network paths towards it | Tested on a PVE 9.3 node with a Debian 13 guest, 2026-12-24; sandbox cycle |

## Installing on a node: `pin`

Tools are installed with **`pin`**, from the repository clone in `/opt/pve-irpc-nodes`, available as
`/usr/local/sbin/pin`. Each tool installs, checks and uninstalls itself; the manual installation
described in each tool's README remains valid.

### Bootstrap

As root, on the host:

```sh
curl -fsSLo /tmp/pin-bootstrap.sh https://raw.githubusercontent.com/iride-ch-SA/pve-irpc-nodes/main/bootstrap.sh
bash /tmp/pin-bootstrap.sh
```

The script is downloaded to a file rather than piped into `bash`, so that it can be read before running
it. With an SSH clone instead of HTTPS (authorised key on the host):

```sh
bash /tmp/pin-bootstrap.sh --repo git@github.com:iride-ch-SA/pve-irpc-nodes.git
```

`bootstrap.sh` checks for root and for a Proxmox host (package `pve-manager` or
`proxmox-backup-server` installed), installs `git` only if missing — an `apt-get update` that fails
because of the `pve-enterprise` or `pbs-enterprise` repository without a subscription is tolerated, and the APT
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
| `pin update [--ref <tag\|branch>] [--no-tools] [--yes] [--diff]` | `git fetch --tags` and checkout of the latest tag — of the default branch if the repository has no tags — or of the given ref; stops if the clone has local changes. Then updates the installed tools that have a new version: one plan, one confirmation. `--no-tools`: only the clone, listing the `pin install` to run |
| `pin list` | available tools: name, version, description |
| `pin status [<tool>]` | one line per tool, plus the checks that are not ok; with `<tool>`, every check and the data recorded at installation |
| `pin install <tool> [--dry-run] [--yes] [--diff] [--update-lists] [options]` | platform and dependency check, then installation: one line per change and one confirmation; also updates a single tool after `pin update --no-tools` |
| `pin install --all [--dry-run] [--yes] [--diff] [--update-lists]` | every tool suited to the host, new or to be updated: one plan, one confirmation (see "Installing every tool") |
| `pin uninstall <tool> [--dry-run] [--yes] [--diff] [options]` | removal, with backup; dependencies are left in place |
| `pin version` | ref and commit of the clone |

Options that `pin` does not recognise are passed to the tool script.

**Output.** Short by design: the plan (one line per change: `new`, `update`, `remove`), one confirmation,
one result line, and the next steps when there are any. The output of APT and of the Claude Code
installer is shown only if they fail (last lines). `--diff` adds the unified diff of every file that
changes. Details — single files written, backup paths, size and SHA-256 of downloaded installers — go
to the journal (`journalctl -t pin`).

Every action is logged to the journal with tag `pin`; backups go to `/var/backups/pve-irpc-nodes/<date>-<tool>/`, keeping the
original path; installation state goes to `/var/lib/pve-irpc-nodes/installed/<tool>`. Without a
terminal, confirmations are given with `--yes`, otherwise the operation is cancelled (code `3`).

### Platforms and dependencies

- **Root.** `bootstrap.sh`, `pin update`, `pin install` and `pin uninstall` run only as root;
  `pin list` and `pin status` also work for other users.
- **Platform.** `pin install` and `pin uninstall` refuse (code `2`) on a host whose platform is not in the
  tool's `TOOL_PLATFORMS`. The platform is read from the installed packages: `pve-manager` (`pve`) and
  `proxmox-backup-server` (`pbs`), with their major version. A host with both matches either.
- **Dependencies.** Before installing, `pin` checks the tool's dependencies: Debian packages
  (`TOOL_DEPENDS_APT`), other tools of this repository (`TOOL_DEPENDS_TOOLS`, installed through `pin`
  together with their Debian packages) and, if the tool provides a `deps` executable, anything else
  (for example Claude Code). If something is missing it lists it, checks it with an APT simulation
  (`apt-get -s install --no-install-recommends`: packages APT would add are listed; aborted if APT would
  remove any package) and **asks for confirmation**. If
  the dependencies are not installed — refused, no terminal without `--yes`, or failed — **the tool is
  not installed** (code `3` if refused, `1` on error, `2` if they cannot be installed by `pin`).
  `--dry-run` shows the missing dependencies and the plan without installing anything.
- APT lists are not refreshed unless `--update-lists` is given; a failing `apt-get update` (enterprise
  repositories without a subscription) is tolerated.
- `pin status` also lists the dependencies: an installed tool with a missing dependency is reported as
  diverging (code `2`).
- `pin uninstall` never removes dependencies: they may be used by other tools or by the operator.

### Installing every tool

`pin install --all` runs `pin install` for every tool of the clone, dependencies first:

- the plan of every tool is shown first, then one confirmation (code `3` if refused). Tools already
  installed and consistent are only listed; a new version, or files that differ from the clone, are updated
  as `pin install <tool>` would, with a backup. The options in `TOOL_UPDATE_OPTIONS` are given again;
- left out, and listed: tools for another platform; tools that ask the operator for data at the first
  installation (`TOOL_ASKS`, now only `mail-relay`), with the command to run. This is not an error;
- installed is not configured: `nas-access setup`, `claude-remote login` and `start` remain to the operator;
- a tool that fails does not stop the others, except those that need it: code `1`, with the names;
- options of a single tool are refused (code `2`): install that tool first, with its options.

### Updating

`pin update` updates the clone and then the tools installed on the node:

- only tools installed through `pin` whose recorded version differs from the clone; nothing new is
  installed, except dependencies a new version needs, shown in the plan. A tool removed by hand is not
  brought back; files changed locally with the version unchanged are left to `pin status` and
  `pin install <tool>`;
- the plan of every tool is shown first (`--diff` for the content), then one confirmation. Refused, or
  without a terminal and without `--yes`: the clone is updated, the tools are not (code `3`), and the
  next `pin update` proposes them again;
- a tool that fails does not stop the others: code `1`, with its name;
- running services are not restarted: a tool that needs it says so (`claude-remote restart`).

To choose tool by tool: `pin update --no-tools`, then `pin install <tool>`. The first time, on a node
whose `pin` predates this behaviour (before 2026-12-31), `pin update` has to be run twice: the first run
only updates `pin` itself.

### Tool contract

A tool is a sub-folder with `tool.conf` and three executables: `install`, `uninstall`, `check`.

- `tool.conf`, read with `source`: `TOOL_NAME`, `TOOL_VERSION`, `TOOL_DESCRIPTION`;
  `TOOL_PLATFORMS`, a space-separated list of `<platform>[:<major>]` with platform `pve` or `pbs`
  (for example `"pve:9 pbs:4"`; empty: any host); optional `TOOL_DEPENDS_APT`, the Debian packages the
  tool needs, and `TOOL_DEPENDS_TOOLS`, tools of this repository it needs (one level: their own
  `TOOL_DEPENDS_APT` is included in the plan, and they are installed with `pin install <tool> --yes`
  after the single confirmation). Optional `TOOL_UPDATE_OPTIONS`:
  options of `install` without a value that `pin update` gives again if they were used at the last
  installation (`--no-banner`); other choices must be kept by the tool in its configuration. Optional
  `TOOL_ASKS`: what `install` asks the operator at the first installation; `pin install --all` then leaves
  the tool out. The older `TOOL_REQUIRES_PVE=<major>` is still read as `TOOL_PLATFORMS="pve:<major>"`.
- Optional executable `deps`, for dependencies that are not Debian packages: `deps check [options]`
  prints `ok|missing <name> <detail>` lines and returns `0` if everything is present, `1` if something
  is missing; `deps install [options]` installs what is missing and returns `0`, `1` on error, `2` if it
  cannot be installed by `pin`. `pin` calls `install` only after the operator's confirmation and passes
  the same tool options as to `install`.
- Variables passed by `pin`: `PIN_ROOT`, `PIN_TOOL_DIR`, `PIN_DRY_RUN`, `PIN_YES` and `PIN_UPDATE_LISTS` (`0`/`1`),
  `PIN_BACKUP_DIR`, `PIN_BACKUP_BASE`, `PIN_STATE_FILE`. Shared functions are in `lib/common.sh`; `lib/qga.sh` is the library installed with `qga-ps` and
  `qga-sh`. A tool may reuse the scripts of another through symlinks (`qga-sh` uses those of `qga-ps`).
- Exit codes of `install` and `uninstall`: `0` done or nothing to do, `1` error, `2` precondition not
  met, `3` cancelled. Exit codes of `check`: `0` installed and consistent, `1` not installed, `2`
  installed but diverging, with a summary on stdout.
- `PIN_SYSROOT` prefixes a root to system paths: it is only meant for sandbox tests, which then write
  nothing to the journal, skip the platform check and simulate dependencies (an installed package is a
  marker file under `var/lib/pve-irpc-nodes/sandbox-packages/`, Claude Code a stub executable).

### Sandbox test

From the repository root, without touching the system:

```sh
export PIN_SYSROOT=$(mktemp -d); mkdir -p "$PIN_SYSROOT/root"
./pin list; ./pin install <tool> --dry-run; ./pin install <tool> --yes
./pin status <tool>; ./pin uninstall <tool> --yes; ./pin status <tool>
```

`bash tests/pin-update-tests.sh` covers `pin update` with a temporary origin and `PIN_SYSROOT`: 22 cases
passed, 2026-12-31, in a container. On a Proxmox VE 9 node, 2026-12-31: `pin update` from the previous
`pin` (tools only listed), then again: two tools updated with one confirmation.

`bash tests/pin-install-all-tests.sh` covers `pin install --all` in the same way, with a fake `dpkg-query` for the
platform: 31 cases passed, 2027-01-01, in a container. On a Proxmox VE 9 node, 2027-01-01: dry-run, then
four tools installed with one confirmation, three already installed left as they were, `mail-relay` left
out. Not yet run on Proxmox Backup Server.

## Conventions

- **One tool, one sub-folder** at the root, with its own `README.md` covering purpose, requirements,
  logic, installation, tests and rollback. This file lists the tools and does not repeat their content.
- **General only.** A tool must work on any host of the platforms it declares; node- or customer-specific values are
  options or configuration files on the node, never defaults in the code.
- **English** for documentation, code comments and script output.
- **Facts and inferences kept apart.** In the READMEs, what has been measured or tested is written as a
  fact, with its date; what is deduced is declared as an inference, with a probability estimate.
- **The git file mode is part of the contract**: a file read with `source` is recorded as `100644`, an
  executable as `100755`.
- **Versions**: the repository is distributed from `main`, without release tags; each tool's
  `TOOL_VERSION` follows its own changes. `pin` still supports semantic tags `vX.Y.Z`: if any exist,
  `bootstrap.sh` and `pin update` prefer the latest one.
- **Updates on nodes are manual**: a node changes only when someone runs `pin update` or
  `pin install <tool>` on it.
- **Wiki and changelog.** The [wiki](https://github.com/iride-ch-SA/pve-irpc-nodes/wiki) describes the
  current state across the tools: commands, configuration, files on the host. Its pages are edited in
  `docs/wiki/`, not from the web: a push to `main` checks and publishes them. A change with an observable
  effect updates [`CHANGELOG.md`](CHANGELOG.md) and the pages involved in the same commit.
  `scripts/doc-stale.sh docs/wiki` lists the pages to review, `scripts/doc-lint.sh docs/wiki CHANGELOG.md`
  checks them.
- **Quality**: `shellcheck -x` with no findings on every script, run from the repository root.
- **No persistent side effects beyond what a tool declares**: no timers, cron jobs or hooks unless they
  are the purpose of the tool and documented in its README.
- **The repository does not act on nodes.** It holds material and procedures; installation on a node is
  carried out by iride.ch staff or by the node agent on their request.
- **Confidentiality**: no reference to real or test nodes — hostnames, domains, customer codes, hardware
  models, IP or MAC addresses, network data — in documentation, comments or examples. Placeholders only:
  `<hostname>`, `<domain>`, `<IP>`.

## License

Copyright (C) 2026 iride.ch SA. Released under the GNU General Public License, version 3 only
(`GPL-3.0-only`); full text in [`LICENSE`](LICENSE). Provided without any warranty.

Whoever distributes a product that incorporates this code must keep the copyright notices and provide
its source code under the same license. If you use these tools in a commercial product, iride.ch SA would
appreciate being told: this is a request, not a condition of the license.
