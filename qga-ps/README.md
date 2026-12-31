# qga-ps — PowerShell in Windows VMs through the QEMU guest agent

A command, `qga-ps`, that runs a PowerShell script inside a running Windows VM from the node shell and
returns its output and exit code, through the QEMU guest agent. No network path between node and guest
is needed: the guest can stay isolated from the management networks by the firewall.

## Purpose and scope

Administering a Windows guest from the node — by an operator or by an agent working in the node shell —
without remote-management software in the guest (WinRM, OpenSSH, RDP) and without opening network paths
towards it. `qm guest exec` already offers the channel; `qga-ps` makes it usable for PowerShell:
quoting, character encoding, error streams, exit code, long-running commands.

Out of scope: interactive or graphical programs (use the console), Linux guests (see
[`qga-sh`](../qga-sh/README.md)), file transfer.

## Requirements

- Proxmox VE 9.x; `qm`, `python3`, `iconv`, `base64`, `sha256sum`, `logger` (present on every node).
  `pin install` checks the Debian package `python3` and proposes it if missing.
- VM option **QEMU Guest Agent** enabled and the **QEMU-GA** service running in the guest
  (virtio-win guest tools), with `guest-exec` allowed (default).
- Windows PowerShell 5.1 (`powershell.exe`), present on every supported Windows version.

## How it works

- The script is encoded in base64 (UTF-8) and passed as standard input with
  `qm guest exec --pass-stdin 1 --synchronous 0`; the agent's limit is 1 MiB of input, about 750 KiB of
  script.
- `powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand <loader>` starts a
  small loader that decodes the script, runs it as a script block and turns every PowerShell stream
  into plain UTF-8 text: output and `Write-Host` to standard output; errors, warnings, verbose and debug
  messages to standard error. Without this, PowerShell writes errors as CLIXML when its output is
  redirected.
- `qga-ps` polls `qm guest exec-status` (0.2 s, growing to 2 s) until the end or the timeout. At the
  timeout the process keeps running in the guest: `qga-ps --status <pid> <vmid>` fetches the result
  later, once.
- Objects are formatted with `Out-String -Width` (default 200 columns).
- Every run is logged to the journal with tag `qga-ps`: VM, pid, size and the first 16 hex digits of the
  SHA-256 of the script, exit code and duration. The script content is never logged, as it may hold
  secrets.

Exit codes: the script's `exit N`; otherwise `$LASTEXITCODE` of the last native command if not 0;
otherwise `1` if an error occurred (terminating or not), `0` if none. `124`: still running at the
timeout. `125`: `qga-ps` error (usage, VM not running, guest agent not responding). Windows exit codes
above 255 — for example `3010`, success with reboot required, from DISM or MSI installers — are written
on standard error and returned modulo 256 (`3010` → `194`), as the shell allows 0-255 only.

## Usage

```sh
qga-ps <vmid> -c 'Get-Service QEMU-GA'
qga-ps <vmid> -f script.ps1
qga-ps <vmid> <<'PS'
Get-NetIPConfiguration | Format-Table -AutoSize
Resolve-DnsName <name>
PS
qga-ps -t 3600 <vmid> -f long-task.ps1      # long operations; -t 0 waits without limit
qga-ps --status <pid> <vmid>                # result of a run left at the timeout
```

See `qga-ps --help` for all options.

## Security

- Commands run as **LocalSystem** in the guest: full control of the machine (on a domain controller,
  of the domain). `qga-ps` adds no privilege: whoever is root on the node can already do the same with
  `qm guest exec`. Through the API, the privilege needed is `VM.GuestAgent.Unrestricted`.
- To disable the channel, block `guest-exec` and `guest-exec-status` in the guest agent configuration
  in the guest, or disable the agent in the VM options (this also stops the consistent backups made
  through the agent's filesystem freeze).
- For an audit trail inside the guest, enable PowerShell script block logging (event log
  `Microsoft-Windows-PowerShell/Operational`, event 4104) through policy.

## Limits

- Standard output and standard error are returned separately: their relative order is lost.
- No terminal: commands that ask for input fail or wait until the timeout. Use non-interactive options
  (`-Confirm:$false`, `-Force`, silent installer switches).
- A guest reboot interrupts the run; the agent is available again after the guest starts.
- Output is held by the guest agent; very large output is truncated (reported on standard error).
- The PowerShell language and error messages follow the guest's display language.

## Installation

```sh
pin install qga-ps --dry-run
pin install qga-ps
pin status qga-ps
```

Installed files: `/usr/local/sbin/qga-ps`, mode 0755, and `/usr/local/lib/pve-irpc-nodes/qga.sh`,
mode 0644: the library shared with `qga-sh` (VM checks, start, wait, output, journal), from `lib/qga.sh`
of this repository; installed with either command, removed with the last one. No configuration, no
service, nothing in the guest.

## Tests

- 2026-12-20, PVE 9.3 node, Windows Server 2025 guest (QEMU-GA 110.2.3, PowerShell 5.1, Italian display
  language): command, file and standard input; non-ASCII characters in script and output; objects
  formatted as text; error, warning, verbose and `Write-Host` streams; exit codes (`exit 7`, native
  command exit code, terminating and non-terminating errors); timeout and `--status`; script of 200 KB;
  VM missing. Sandbox cycle with `PIN_SYSROOT`: install, repeated install, status, uninstall.
- 2026-12-20, version 0.1.1: Windows edition conversion with DISM (exit code 3010) and activation
  through the guest agent, including guest reboots between runs.
- Not tested: guests with PowerShell 7 only, output close to the agent's limit, guest reboot during a
  run.

Version 0.2.1, 2026-12-31: code style only (`shellcheck -x` without findings), same behaviour; checks of
the options tried in a container with a fake `qm`, not on a guest.

Version 0.2.0, 2026-12-24: the code shared with `qga-sh` moved to `lib/qga.sh`; refusal of a VM whose
guest agent reports an operating system other than Windows (`get-osinfo`), with a pointer to `qga-sh`.
Tested, 2026-12-24, from the repository with `QGA_LIB=lib/qga.sh`, Windows Server 2025 guest: non-ASCII
output, `Write-Host`, warning and error streams, exit codes (`exit 7`, native 5, `throw` 1, 3010 → 194),
timeout then `--status`, `--width`, script of 200 KB from a file; `qga-sh` refused on the same VM;
refusal of a Debian 13 guest; sandbox cycle with `qga-sh` (shared library kept while the other command
is installed).

Version 0.1.2, 2026-12-23: output only (plan lines instead of diffs and APT output, details in the
journal); same files and same behaviour. Sandbox: install, repeated install, uninstall.

## Rollback

`pin uninstall qga-ps`, or `rm /usr/local/sbin/qga-ps` (and `/usr/local/lib/pve-irpc-nodes/qga.sh` if
`qga-sh` is not installed). Nothing else is changed on the node or in the
guest.
