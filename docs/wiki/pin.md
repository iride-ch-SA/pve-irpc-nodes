<!-- doc-source: 8ca6017 pin lib/common.sh bootstrap.sh */deps */tool.conf -->
`pin` is a symlink in `/usr/local/sbin` to `/opt/pve-irpc-nodes/pin`. It runs the `install`, `uninstall` and `check` scripts of each tool folder.

## Commands

| Command | Effect | Root |
|---|---|---|
| `pin list` | name, version and description of the tools in the clone | no |
| `pin status [<tool>]` | state of every tool; with `<tool>`, every check and the recorded installation | no |
| `pin install <tool>` | platform check, dependencies, plan, confirmation, installation | yes |
| `pin uninstall <tool>` | plan, confirmation, removal with backup | yes |
| `pin update` | updates the clone, then the installed tools whose version differs from it | yes |
| `pin version` | ref and commit of the clone | no |

## Options

| Option | Commands | Effect |
|---|---|---|
| `--dry-run` | `install`, `uninstall` | shows the plan and the missing dependencies, changes nothing |
| `--yes`, `-y` | `install`, `uninstall`, `update` | confirms without asking; required without a terminal |
| `--diff` | `install`, `uninstall`, `update` | adds the unified diff of every changed file |
| `--update-lists` | `install` | refreshes the APT lists before the dependency check |
| `--ref <tag\|branch>` | `update` | checks out the given ref |
| `--no-tools` | `update` | updates the clone only and lists the tools with a new version |

Without `--ref`, `pin update` selects the latest `vX.Y.Z` tag, or the default branch if the repository has no such tag. `install` and `uninstall` pass any other option to the tool ([Configuration](Configuration)).

## Exit codes

| Code | `install`, `uninstall` | `update` | `status` |
|---|---|---|---|
| `0` | done, or nothing to do | done, or nothing to do | installed and consistent |
| `1` | error | at least one tool not updated | not installed |
| `2` | precondition not met: platform, root, unknown tool or option | local changes in the clone, unknown ref or option, not root | installed, differs from the clone or lacks a dependency |
| `3` | cancelled | clone updated, tools not updated | |

`pin status` without a tool returns the highest code found: `1` as soon as one tool of the list is not installed.

## Dependencies

`pin install` lists the missing Debian packages, tools of this repository and other components, simulates the APT transaction and asks for confirmation. A refused or failed dependency stops the installation of the tool. APT transactions that would remove packages are refused.

## Limits

- `pin uninstall` leaves the dependencies on the host and does not check whether another installed tool needs the removed one; `pin status` then reports the missing dependency.
- `pin update` stops if tracked files of the clone have local changes.
- Running services are not restarted.
