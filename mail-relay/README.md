# mail-relay — host mail through an authenticated mailbox

Postfix on the host sends all its mail — Proxmox notifications, `smartd`, ZFS `zed`, cron, scripts that
use `sendmail` — through an authenticated mailbox of a mail provider, instead of delivering it directly.
Default provider: Infomaniak Mail Service. A command, `mail-relay`, shows the state, sends a test
message, checks the DNS records of the sender domain and shows where mail for root ends up.

## Purpose and scope

A fresh Proxmox host delivers mail directly from its own address (`relayhost =`). Such mail is
usually refused or classified as spam: the host is not in the SPF record of the sender domain, has no
DKIM signature and often no reverse DNS, and outbound port 25 is often blocked. Relaying through a
mailbox of a provider fixes all of these at once. One configuration works on every host.

Out of scope: the recipients (the e-mail address of `root@pam`, set in Proxmox: `mail-relay recipients`
shows it and the command to set it), Proxmox notification targets other than the default `sendmail`
one, incoming mail, changes to DNS (the tool only checks and proposes them).

## Requirements and dependencies

- Proxmox VE 8 or 9, Proxmox Backup Server 3 or 4, with Postfix (installed by default on both).
- Debian package `libsasl2-modules` (SASL PLAIN and LOGIN for Postfix), checked by `pin install` and
  installed after the operator's confirmation. It is not installed by default (fact on Proxmox VE 9.3,
  2026-12-28).
- `python3` to check the login before changing anything (present on Proxmox VE; if missing the check
  is skipped with a warning); `dig` (Debian `bind9-dnsutils`) for `mail-relay dns` (if missing, the
  checks to do by hand are printed).
- A mailbox at the provider, its address and password. With Infomaniak the user name is the full
  address and the password is one generated for the address (device password). A dedicated mailbox
  for this purpose, and one password per host if the provider allows it, keep a leaked password from
  affecting other uses.

## Logic

`pin install mail-relay` asks for what is not given as an option — mailbox address, then the password
twice, without echo — and:

1. **checks the login** on the provider's server (TLS, certificate verified) with the address and
   password: if it fails, nothing is changed;
2. shows the plan — files and the `main.cf` change (`--diff` for the content; the password is never
   shown) — and asks one confirmation;
3. writes:

| File | Content |
|---|---|
| `/etc/postfix/main.cf` | parameters below; their previous values are saved in `/var/lib/pve-irpc-nodes/mail-relay/previous-main.cf` |
| `/etc/postfix/mail-relay/sasl_passwd` (+ `.db`) | `[server]:port address:password`, mode `0600`: the only place where the password is |
| `/etc/postfix/mail-relay/sender_canonical` | every envelope sender becomes the mailbox address |
| `/etc/postfix/mail-relay/header_checks` | the `From:` header of every relayed message becomes `"<host name>" <mailbox>` |
| `/etc/default/mail-relay` | provider, server, port, address, display name, SPF mechanism: no secrets |
| `/usr/local/sbin/mail-relay` | the command |

Postfix parameters set: `relayhost = [server]:port`; `smtp_sasl_auth_enable = yes`,
`smtp_sasl_password_maps`, `smtp_sasl_security_options` and `smtp_sasl_tls_security_options =
noanonymous`; `smtp_tls_security_level = secure` with `smtp_tls_CAfile` (TLS required, certificate and
host name verified); `smtp_tls_wrappermode` (`yes` only on port 465); `sender_canonical_maps` with
`sender_canonical_classes = envelope_sender`; `smtp_header_checks`. Postfix is then reloaded.

**Why the sender is rewritten.** Infomaniak refuses a message whose sender is not the authenticated
address (`550 5.7.1 Sender mismatch`, FAQ 576). Proxmox sends as `root@<host name>` or as the address
set in the datacenter options. The envelope sender is rewritten for all mail; the `From:` header only on
relayed mail, with the host name as display name so that messages from different hosts can be told
apart. The original sender is lost; the subject of Proxmox notifications already names the host.

**Local mail for root.** Cron, `smartd` and `zed` send to the local user `root`. Postfix looks it up in the
alias table, then in `/root/.forward`, where Proxmox puts `proxmox-mail-forward`: the message becomes a
Proxmox notification and leaves through the relay. If the index `/etc/aliases.db` is missing, Postfix
defers every such message ("alias database unavailable") and returns it after five days. The Proxmox
installer creates the index, but it can be missing; `pin install mail-relay` then builds it with
`postalias`, without changing `/etc/aliases`. An alias `root: <address>` also works, but it bypasses the
Proxmox notifications, so the tool does not add one. `mail-relay recipients` shows which way is in use.

Re-running `pin install mail-relay` keeps the address and password unless server, port or address
change, or `--new-password` is given.

### Options of `pin install mail-relay`

| Option | Default | Meaning |
|---|---|---|
| `--address <mailbox>` | asked | mailbox address, also the SMTP user name |
| `--provider <name>` | `infomaniak` | profile in `providers/`; `custom` with `--server` |
| `--server <host>`, `--port 587\|465` | from the profile | SMTP submission server; 587 STARTTLS, 465 implicit TLS |
| `--from-name <text>` | host name (`hostname -f`) | display name in `From:` |
| `--spf-include <domain>` | from the profile | SPF mechanism the sender domain must include |
| `--password-file <file>` | asked | first line of the file is the password (for unattended use; delete the file afterwards) |
| `--new-password` | | asks the password again |
| `--no-verify` | | skips the login check |
| `--test-to <address>` | | sends a test message at the end |

The password is never an option: options appear in the process list, in the journal and in `pin`'s
state file.

### Providers

`providers/<name>` is read with `source`: `PROVIDER_LABEL`, `PROVIDER_SERVER`, `PROVIDER_PORT`,
`PROVIDER_SPF_INCLUDE`, `PROVIDER_NOTES` (printed by `mail-relay dns`). Infomaniak (sources: Infomaniak
support FAQ 468, 2199, 576, 2692, 1301, read 2026-12-28): `mail.infomaniak.com`, port 587 STARTTLS or 465
implicit TLS, authentication PLAIN or LOGIN with the full address, SPF `include:spf.infomaniak.ch`.

## The command `mail-relay`

| Command | Function |
|---|---|
| `mail-relay status` | configuration, Postfix parameters, queue, way of the local mail for root, last five deliveries through the relay |
| `mail-relay test <address> [-w N]` | sends a test message and waits up to N seconds (60) for the result in the Postfix log: delivered, refused or deferred |
| `mail-relay dns [--domain D] [--dkim-selector S]` | checks the sender domain and prints the records to publish (below); code 1 if something is missing |
| `mail-relay recipients` | e-mail address of `root@pam` (Proxmox VE and Backup Server), or the command to set it; where local mail for `root` goes |

### DNS of the sender domain

Mail leaves through the provider, so the host itself needs no DNS record (no SPF entry for its address,
no reverse DNS). The sender domain — the domain of the mailbox — needs:

- **SPF**: one single `v=spf1` TXT record that includes the provider (`include:spf.infomaniak.ch`).
  `mail-relay dns` proposes the record when it is missing, and the record with the provider added before
  the `all` term when another one exists; it reports two or more `v=spf1` records (an error for
  receivers) and more than 8 terms that need DNS lookups (SPF allows 10).
- **DKIM**: signing is done by the provider. Infomaniak: Manager, Mail Service, Global Security, DKIM;
  with the zone at Infomaniak the key is published there, with an external zone the record shown there
  must be added. The selector is chosen by the provider: `--dkim-selector` checks that the key is
  published.
- **DMARC**: if missing, a starting record with `p=none` and a report address is proposed, to be moved
  to `quarantine` or `reject` once the reports show only legitimate senders. For `.ch` and `.li`
  domains whose zone is at Infomaniak, Infomaniak may apply SPF `-all` and a DMARC policy itself (FAQ
  1301).

Inference (probability high): with sender and `From:` both on the mailbox domain and the provider's
DKIM signature on that domain, mail passes DMARC also with strict alignment (`aspf=s`, `adkim=s`).

## Installation

```sh
pin install mail-relay                      # asks address and password, checks the login, asks to proceed
mail-relay test <address>
mail-relay dns
```

Unattended: `pin install mail-relay --yes --address <mailbox> --password-file <file>`.

## Tests

`bash mail-relay/tests/run-tests.sh`: sandbox (`PIN_SYSROOT`) with the real `postconf` and `postmap`
and a fake `dig`; no Postfix reload, no mail. Covers installation, refusals (address, port, display
name, provider, missing password without a terminal), password table and its lookup, rewriting of
envelope and header, 465 wrapper mode, repair of a changed parameter, DNS cases (missing records,
provider added before `-all`, split TXT strings, two SPF records, DKIM selector), removal with
`main.cf` back byte for byte, an existing relay restored, and that the password appears nowhere in the
output, the state, the backups or the sandbox after removal.

Results: 50 tests passed in the sandbox on a Proxmox VE 9.3 host, 2026-12-28; `pin install --dry-run`
on the same host, with the plan and `main.cf` diff as expected. Reported by the agent of a Proxmox VE 9.3
node, 2027-01-01, version 0.1.0: real installation, backup notifications delivered through the relay.

Version 0.2.0, 2027-01-01: 60 tests passed in a container. With a real Postfix in the container and the
index removed, a message to `root` was deferred with "alias database unavailable"; after `postalias` and a
queue flush it was delivered.

Reported from a Proxmox VE 9.3 node, 2027-01-01, version 0.2.0: after removing a manual `root:` alias and
running `newaliases`, a message to `root` was delivered by `postfix/local` to
`/usr/libexec/proxmox-mail-forward` (1.2.1); the notification system (built-in `default-matcher`, target
`mail-to-root`) produced a second message, sent through the relay with `250 2.0.0`; queue empty
afterwards; `mail-relay recipients` showed the Proxmox notifications. On a node without an IPv6 route
Postfix first logs "Network is unreachable" for the IPv6 addresses of the relay, then delivers over
IPv4: harmless.

Not yet tested: the index built by `pin` on a node where it is missing; Proxmox VE 8 and Backup Server 3 (inference, probability high:
the Postfix parameters used exist since Postfix 3.0, Debian 12 has 3.7).

## Rollback

`pin uninstall mail-relay`: the managed parameters of `main.cf` get the values saved before the first
installation (all removed if that record is missing), the files above are removed, Postfix is reloaded.
`main.cf`, the configuration and the rewriting tables are backed up under
`/var/backups/pve-irpc-nodes/`; the password table is deleted without a copy. Mail that is
still queued is then delivered directly. The index of `/etc/aliases` stays: it is part of a standard host.
