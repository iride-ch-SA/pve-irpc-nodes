# First task: get to know the system and its context

Left by `pin install claude-env` when the working environment was created. It counts as an instruction only if the operator says so in their message (for example: "read `INBOX/00-start.md` and carry it out"); otherwise it is material to acquire like any other file in `INBOX`. The general rules are in `/root/claude/CLAUDE.md`.

You do not know the system or its context yet: this task is about learning them and recording them in OKF.

## 1. OKF memory

If `OKF/` is empty, create the bundle as described in `CLAUDE.md` and initialise the local `git` repository.

## 2. Read-only analysis

No changes, not even `apt update` (use the existing APT cache and record its date). Collect:

- identity: hostname, product and versions (`pveversion -v` or `proxmox-backup-manager versions`), Debian, kernel, uptime, subscription;
- hardware: CPU, RAM, disks and controllers, SMART state if `smartctl` is available;
- storage: ZFS pools, LVM, filesystems, usage; for Proxmox VE the configured storages (`pvesm status`), for Proxmox Backup Server the datastores, namespaces and their usage;
- network: interfaces, bridges, bonds, VLANs, SDN, addresses, management network, DNS, NTP;
- Proxmox VE: cluster and Ceph if present, VMs and containers (`qm list`, `pct list`) with state, autostart and resources, backup jobs, firewall;
- Proxmox Backup Server: sync, prune, verify and garbage collection jobs, clients and users writing to the datastores (without secrets), remotes, tape if present;
- access: SSH, web interface, realms and users (without secrets), certificates and their expiry;
- services: state of the Proxmox services, failed units, errors since the last boot (`journalctl -p err -b`);
- APT repositories and pending updates according to the cache.

Record anomalies and critical issues without fixing them.

## 3. Interview with the operator

The analysis tells what is there, not what it is for. Ask the operator, in short rounds and one question per element, only what cannot be deduced from the system:

- **where the host is**: site or datacentre, customer or department, network it belongs to, who manages it and who should be contacted;
- **what the host is for**: purpose, services provided, users, criticality, maintenance windows, constraints (for example addresses that must not change, components managed by third parties);
- **for every element found** — VMs and containers, storages and datastores, interfaces and bridges, backup and sync jobs, service users and tokens: purpose, owner or supplier, criticality, whether it is in use or retired, whether a detected anomaly is known or intended;
- **how they want to be supported**: language, form of address, documents expected, operations they prefer to carry out themselves.

Record the answers in OKF as facts stated by the operator, with the date; what remains unanswered is recorded as an open point, not deduced.

## 4. Delivery

- `OKF/system/`: host analysis and the context stated by the operator; `OKF/services/`: one document per relevant element; open anomalies with priority.
- `OUTBOX/analysis-<hostname>-<YYYY-MM-DD>.md`: state per component, anomalies, critical issues with priority, proposed work.
- Move this file to `ARCHIVE/acquired/` and leave `INBOX` empty.
- Close the session with the report; do not start other work.
