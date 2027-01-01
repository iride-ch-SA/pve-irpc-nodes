#!/usr/bin/env bash
# run-tests.sh — tests of mail-relay in a sandbox (PIN_SYSROOT) with the real postconf and postmap
# and a fake dig. Touches nothing on the system: no Postfix reload, no mail, no journal entry.
# Run from anywhere: bash mail-relay/tests/run-tests.sh
set -u
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
export PIN_SYSROOT="$t/root" FAKE_DNS="$t/dns" MAIL_RELAY_DIG="$here/fake-dig"
S=$PIN_SYSROOT
mkdir -p "$S/root" "$S/etc/postfix" "$S/etc/pve" "$FAKE_DNS"
cp "$here/main.cf" "$S/etc/postfix/main.cf"
: > "$S/etc/postfix/master.cf"
printf 'user:root@pam:1:0:::ops@example.org::x:\n' > "$S/etc/pve/user.cfg"
printf 'postmaster: root\n' > "$S/etc/aliases"
printf '|/usr/libexec/proxmox-mail-forward\n' > "$S/root/.forward"
SECRET='s3cr:et with spaces'
printf '%s\n' "$SECRET" > "$t/pw"
pass=0 fail=0

expect() { # expect name want-code regex got-code got-text
    if [ "$4" -eq "$2" ] && printf '%s' "$5" | grep -Eq "$3" && ! printf '%s' "$5" | grep -qF "$SECRET"; then
        pass=$((pass + 1)); echo "ok    $1"
    else
        fail=$((fail + 1)); echo "FAIL  $1: code $4 (want $2)"; printf '%s\n' "$5" | sed 's/^/      /'
    fi
}
pin() { # pin name want-code regex args...
    local n=$1 c=$2 r=$3 out rc=0; shift 3
    out=$("$repo/pin" "$@" 2>&1 </dev/null) || rc=$?
    expect "$n" "$c" "$r" "$rc" "$out"
}
pcv() { postconf -c "$S/etc/postfix" -h "$1" 2>/dev/null; }
mr() { MAIL_RELAY_CONF="$S/etc/default/mail-relay" MAIL_RELAY_PROVIDERS="$repo/mail-relay/providers" \
       MAIL_RELAY_SYSROOT="$S" "$repo/mail-relay/mail-relay" "$@" 2>&1; }

# Installation.
pin "not installed" 1 'mail-relay' status mail-relay
pin "dry-run without address" 0 'mailbox address would be asked' install mail-relay --dry-run
pin "no terminal, no address: refused" 2 'no terminal' install mail-relay --yes
pin "bad address refused" 2 'not a mailbox address' install mail-relay --yes --address nobody
pin "bad port refused" 2 '587.*465' install mail-relay --yes --address relay@example.org --port 25
pin "no terminal, no password file: refused" 2 'password-file' install mail-relay --yes --address relay@example.org
expect "local mail for root: index missing" 0 'NOT delivered, /etc/aliases.db is missing' 0 "$(mr recipients)"
pin "dry-run plan: index of the aliases" 0 'new +index of /etc/aliases ' install mail-relay --dry-run --address relay@example.org
pin "dry-run plan" 0 'relay through mail.infomaniak.com:587 as relay@example.org' install mail-relay --dry-run --address relay@example.org
expect "dry-run changed nothing" 0 '^empty$' 0 "$(pcv relayhost)empty"
cp "$S/etc/postfix/main.cf" "$t/main.before"
pin "install" 0 'mail-relay 0.2.0 installed: relay mail.infomaniak.com:587, sender relay@example.org' \
    install mail-relay --yes --address relay@example.org --password-file "$t/pw"
expect "relayhost" 0 '^\[mail.infomaniak.com\]:587$' 0 "$(pcv relayhost)"
expect "TLS verified" 0 '^secure$' 0 "$(pcv smtp_tls_security_level)"
expect "no wrapper mode on 587" 0 '^no$' 0 "$(pcv smtp_tls_wrappermode)"
expect "password table mode 0600" 0 '^600 600$' 0 "$(stat -c %a "$S/etc/postfix/mail-relay/sasl_passwd" "$S/etc/postfix/mail-relay/sasl_passwd.db" | paste -sd' ')"
expect "password lookup" 0 '^same$' 0 "$([ "$(postmap -q '[mail.infomaniak.com]:587' "hash:$S/etc/postfix/mail-relay/sasl_passwd")" = "relay@example.org:$SECRET" ] && echo same)"
expect "envelope sender rewritten" 0 '^relay@example.org$' 0 "$(postmap -q root@host.example.invalid "regexp:$S/etc/postfix/mail-relay/sender_canonical")"
expect "From header rewritten" 0 '^REPLACE From: ".+" <relay@example.org>$' 0 "$(postmap -q 'From: root <root@host>' "regexp:$S/etc/postfix/mail-relay/header_checks")"
expect "no secret in the configuration" 0 'MAIL_RELAY_ADDRESS=relay@example.org' 0 "$(cat "$S/etc/default/mail-relay")"
expect "no secret in pin state or backups" 0 'options=' 0 "$(cat "$S/var/lib/pve-irpc-nodes/installed/mail-relay"; grep -rF "$SECRET" "$S/var/backups" 2>/dev/null)"
expect "previous values recorded" 0 '^relayhost =$' 0 "$(grep relayhost "$S/var/lib/pve-irpc-nodes/mail-relay/previous-main.cf")"
pin "status ok" 0 'ok' status mail-relay
pin "reinstall: no changes, password not asked" 0 'already installed: no changes' install mail-relay --yes
pin "from name changed" 0 'installed' install mail-relay --yes --from-name "Node A (lab)"
expect "From name applied" 0 'REPLACE From: "Node A \(lab\)"' 0 "$(cat "$S/etc/postfix/mail-relay/header_checks")"
pin "from name with quotes refused" 2 'letters, digits' install mail-relay --yes --from-name 'a"b'
pin "port change asks the password again" 2 'password-file' install mail-relay --yes --port 465
pin "port 465" 0 'installed: relay mail.infomaniak.com:465' install mail-relay --yes --port 465 --password-file "$t/pw"
expect "wrapper mode on 465" 0 '^yes$' 0 "$(pcv smtp_tls_wrappermode)"
expect "password key follows the port" 0 '^found$' 0 "$(postmap -q '[mail.infomaniak.com]:465' "hash:$S/etc/postfix/mail-relay/sasl_passwd" >/dev/null && echo found)"
pin "unknown provider refused" 2 'unknown provider' install mail-relay --yes --provider nosuch
pin "custom provider needs a server" 2 'give --server' install mail-relay --yes --provider custom
postconf -c "$S/etc/postfix" -e relayhost=other.example.org
pin "status: changed parameter diverges" 2 'differs.*relayhost' status mail-relay
pin "install repairs it" 0 'installed' install mail-relay --yes
pin "status ok again" 0 'ok' status mail-relay

# Local aliases.
expect "index built by install" 0 '^root$' 0 "$(postalias -q postmaster "hash:$S/etc/aliases")"
expect "local mail for root: Proxmox notifications" 0 'zed\): Proxmox notifications' 0 "$(mr recipients)"
rm "$S/etc/aliases.db"
pin "status: missing index diverges" 2 'missing +index of .*/etc/aliases' status mail-relay
pin "install builds only the index" 0 'mail-relay 0.2.0 installed' install mail-relay --yes
pin "status ok with the index" 0 'ok +local aliases' status mail-relay
printf 'root: admin@example.org\n' >> "$S/etc/aliases"; postalias "hash:$S/etc/aliases"
expect "local mail for root: alias" 0 'admin@example.org \(alias in /etc/aliases\)' 0 "$(mr recipients)"
mv "$S/etc/aliases" "$t/aliases"; rm "$S/etc/aliases.db"
pin "aliases file missing: warning" 0 'WARNING: /etc/aliases missing' install mail-relay --yes
pin "status: aliases file missing diverges" 2 'create it, then run newaliases' status mail-relay
mv "$t/aliases" "$S/etc/aliases"; postalias "hash:$S/etc/aliases"

# Recipients and DNS.
expect "recipient of root" 0 'root@pam\): ops@example.org' 0 "$(mr recipients)"
out=$(mr dns); rc=$?
expect "dns: nothing published" 1 'SPF +MISSING.*v=spf1 include:spf.infomaniak.ch -all' "$rc" "$out"
expect "dns: DMARC suggestion" 0 'DMARC +MISSING' 0 "$out"
expect "dns: provider notes" 0 'Global Security' 0 "$out"
printf '"v=spf1 include:_spf.other.example -all"\n' > "$FAKE_DNS/TXT_example.org"
printf '"v=DMARC1; p=none"\n' > "$FAKE_DNS/TXT__dmarc.example.org"
out=$(mr dns); rc=$?
expect "dns: include proposed before -all" 1 'v=spf1 include:_spf.other.example include:spf.infomaniak.ch -all"' "$rc" "$out"
printf '"v=spf1 include:spf.infomaniak." "ch ~all"\n' > "$FAKE_DNS/TXT_example.org"
printf '"v=DKIM1; k=rsa; p=MIIB"\n' > "$FAKE_DNS/TXT_sel1._domainkey.example.org"
out=$(mr dns --dkim-selector sel1); rc=$?
expect "dns: split strings joined, all ok" 0 'SPF +ok.*DKIM +ok.*DMARC +ok' "$rc" "$(printf '%s' "$out" | paste -sd' ')"
printf '"v=spf1 -all"\n"v=spf1 include:spf.infomaniak.ch -all"\n' > "$FAKE_DNS/TXT_example.org"
out=$(mr dns); rc=$?
expect "dns: two SPF records" 1 'ERROR: 2 v=spf1 records' "$rc" "$out"

# Removal.
pin "uninstall dry-run" 0 'remove +password.*no backup' uninstall mail-relay --dry-run
pin "uninstall" 0 'Postfix delivers directly again' uninstall mail-relay --yes
expect "main.cf as before" 0 'same' 0 "$(diff "$t/main.before" "$S/etc/postfix/main.cf" && echo same)"
expect "password files gone" 0 '^0$' 0 "$(find "$S/etc/postfix" -name 'sasl_passwd*' | wc -l)"
expect "no secret anywhere in the sandbox" 0 '^none$' 0 "$(grep -rlF "$SECRET" "$S" 2>/dev/null || echo none)"
pin "status after removal" 1 'mail-relay' status mail-relay
pin "uninstall again: nothing to do" 0 'not installed: no changes' uninstall mail-relay --yes

# A main.cf that already had a relay keeps it after removal.
postconf -c "$S/etc/postfix" -e 'relayhost=[smarthost.example.org]:25'
pin "install over an existing relay" 0 'installed' install mail-relay --yes --address relay@example.org --password-file "$t/pw"
pin "uninstall restores it" 0 'delivers directly' uninstall mail-relay --yes
expect "previous relay restored" 0 '^\[smarthost.example.org\]:25$' 0 "$(pcv relayhost)"

echo "passed $pass, failed $fail"
[ "$fail" -eq 0 ]
