# qga-sh — shell scripts in Linux VMs through the QEMU guest agent

A command, `qga-sh`, that runs a shell script inside a running Linux VM from the node shell and returns
its output and exit code, through the QEMU guest agent. No network path between node and guest is
needed, and no SSH server or key in the guest. The Windows counterpart is [`qga-ps`](../qga-ps/README.md).

## Purpose and scope

Administering a Linux guest from the node — by an operator or by an agent working in the node shell —
without opening network paths towards it. `qm guest exec` already offers the channel; `qga-sh` makes
it usable for scripts: script passed on standard input instead of as arguments, standard input of the
script detached, defined environment, exit code, long-running commands, journal.

Out of scope: interactive or graphical programs (use the console), Windows guests (`qga-ps`), file
transfer.

## Requirements

- Proxmox VE 9.x; `qm`, `python3`, `base64`, `sha256sum`, `logger` (present on every node).
  `pin install` checks the Debian package `python3` and proposes it if missing.
- VM option **QEMU Guest Agent** enabled and the package `qemu-guest-agent` installed and running in
  the guest, with `guest-exec` allowed.
  - Debian: fact, Debian 13.8 installer: when it detects KVM it installs `qemu-guest-agent` by itself
    (installer log: `hw-detect: detected virtualization 'kvm'`), service active, every command
    allowed.
  - Red Hat Enterprise Linux and derivatives: inference, probability high, not tested: the default
    configuration of the agent (`/etc/sysconfig/qemu-ga`) blocks `guest-exec`, and with SELinux
    enforcing the commands run by the agent are confined (boolean `virt_qemu_ga_run_unconfined`).
- In the guest: `/bin/sh`, `mktemp`, `cat` (present on every distribution).

## How it works

- The script is passed as standard input with `qm guest exec --pass-stdin 1 --synchronous 0` (at most
  1 MiB). A small wrapper run by `/bin/sh` in the guest copies it to a temporary file
  (`/tmp/qga-sh.XXXXXX`, deleted at the end) and runs it with the interpreter (`--shell`, default
  `/bin/sh`). Commands in the script that read standard input get `/dev/null`, not the rest of the
  script.
- Environment of the script: user root, working folder `/root`, `HOME=/root`, `TERM=dumb`,
  `PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin`, the language of the agent
  service (`LANG`). Fact, Debian 13: without the wrapper the agent gives no `HOME` and no `TERM`, and
  a `PATH` without `/sbin` and `/bin`.
- `qga-sh` polls `qm guest exec-status` (0.2 s, growing to 2 s) until the end or the timeout. At the
  timeout the process keeps running in the guest: `qga-sh --status <pid> <vmid>` fetches the result
  later, once.
- Before starting, `get-osinfo`: a Windows VM is refused with a pointer to `qga-ps`.
- Every run is logged to the journal with tag `qga-sh`: VM, pid, size and the first 16 hex digits of the
  SHA-256 of the script, exit code and duration. The script content is never logged.
- Code shared with `qga-ps` (VM checks, start, wait, output, journal): `lib/qga.sh`, installed as
  `/usr/local/lib/pve-irpc-nodes/qga.sh`.

Exit codes: the script's; `128+N` if killed by signal N; `124`: still running at the timeout; `125`:
`qga-sh` error (usage, VM not running, guest agent not responding, temporary file or interpreter
missing in the guest).

## Usage

```sh
qga-sh <vmid> -c 'systemctl --failed; df -h /'
qga-sh <vmid> -f script.sh
qga-sh <vmid> <<'SH'
apt-get -q update && apt-get -s -q upgrade | grep -c ^Inst
SH
qga-sh -s /bin/bash <vmid> -f script.bash
qga-sh -t 3600 <vmid> -f long-task.sh      # long operations; -t 0 waits without limit
qga-sh --status <pid> <vmid>               # result of a run left at the timeout
```

See `qga-sh --help` for all options.

## Security

- Commands run as **root** in the guest. `qga-sh` adds no privilege: whoever is root on the node can
  already do the same with `qm guest exec`. Through the API, the privilege needed is
  `VM.GuestAgent.Unrestricted`.
- To disable the channel, block `guest-exec` and `guest-exec-status` in the guest agent configuration
  in the guest (`--block-rpcs`), or disable the agent in the VM options (this also stops the
  consistent backups made through the agent's filesystem freeze).

## Limits

- Standard output and standard error are returned separately: their relative order is lost.
- No terminal: commands that ask for input get end of file. Use non-interactive options
  (`-y`, `DEBIAN_FRONTEND=noninteractive`).
- A guest reboot interrupts the run; the agent is available again after the guest starts.
- Output is held by the guest agent; very large output is truncated (reported on standard error).
- Script arguments are not supported: set variables at the top of the script.

## Installation

```sh
pin install qga-sh --dry-run
pin install qga-sh
pin status qga-sh
```

Installed files: `/usr/local/sbin/qga-sh`, mode 0755, and the shared library
`/usr/local/lib/pve-irpc-nodes/qga.sh`, mode 0644 (removed with the last of `qga-ps` and `qga-sh`).
The pin scripts (`install`, `check`, `uninstall`, `common.sh`) are symlinks to those of `qga-ps`.

## Tests

Facts, 2026-12-24, PVE 9.3 node, Debian 13.8 guest (kernel 6.12, qemu-guest-agent 10.0.13), from the
repository with `QGA_LIB=lib/qga.sh`:

- command with non-ASCII characters in output, standard error and exit code (`exit 7` → 7);
  environment (root, `/root`, `HOME`, `TERM`, `PATH`);
- `--shell /bin/bash` with `read` from standard input (gets end of file); `--shell /usr/bin/python3`
  with the script on standard input;
- killed by signal 9 → 137; timeout (124) then `--status` → output and 0;
- interpreter missing → 125; empty script → 125; VM missing → 125; scripts of 1 KB and 500 KB copied
  whole, above 1 MiB refused; 200000 lines of output returned whole;
- temporary file deleted after each run; `qga-ps` on the same VM refused (not Windows);
- sandbox cycle with `PIN_SYSROOT`: install, repeated install, status, library changed (both tools
  report it, one install fixes it), uninstall of one tool keeps the library, of the last removes it.

Version 0.1.1, 2026-12-31: code style only (`shellcheck -x` without findings), same behaviour; scripts,
exit codes and checks of the options tried in a container with a fake `qm`, not on a guest.

Not tested: other distributions (RHEL family, Alpine with busybox), guest reboot during a run.

## Rollback

`pin uninstall qga-sh`, or `rm /usr/local/sbin/qga-sh` (and `/usr/local/lib/pve-irpc-nodes/qga.sh` if
`qga-ps` is not installed). Nothing else is changed on the node or in the guest.
