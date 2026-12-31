#!/usr/bin/env bash
# run-tests.sh — tests of nas-access with the real systemd, ssh-agent and a local sshd in the part of
# the NAS. It writes /etc/nas-access, /usr/local, /usr/syno and /root/.ssh/authorized_keys: only on
# a disposable machine, as root, with systemd running, openssh-server and expect installed.
# Usage: DISPOSABLE=1 bash nas-access/tests/run-tests.sh   (SSHD=<path>: another sshd)
set -u
[ "${DISPOSABLE:-0}" = 1 ] || { echo "only on a disposable machine: set DISPOSABLE=1"; exit 2; }
if [ -e /etc/nas-access ] || [ -e /root/.ssh/authorized_keys ] || [ -e /usr/syno ]; then echo "not a clean machine"; exit 2; fi
repo=$(cd "$(dirname "$0")/../.." && pwd)
sshd=${SSHD:-/usr/sbin/sshd}
t=$(mktemp -d); pass=0 fail=0
cleanup() {
    systemctl stop nas-access.service test-nas.service 2>/dev/null
    rm -rf "$t" /etc/nas-access /var/lib/nas-access /usr/local/sbin/nas-access /root/.ssh/authorized_keys \
        /usr/syno /usr/local/lib/pve-irpc-nodes/nas-access-api.py
}
trap cleanup EXIT
unset CLAUDECODE
na=/usr/local/sbin/nas-access
install -m 755 "$repo/nas-access/nas-access" "$na"
install -D -m 644 "$repo/nas-access/api.py" /usr/local/lib/pve-irpc-nodes/nas-access-api.py
ssh-keygen -q -t ed25519 -N '' -f "$t/hostkey"
mkdir -p /run/sshd /root/.ssh; chmod 700 /root/.ssh
printf '%s\n' "Port 2222" "ListenAddress 127.0.0.1" "HostKey $t/hostkey" "PermitRootLogin prohibit-password" \
    "PidFile none" "StrictModes no" > "$t/sshd_config"
systemd-run --quiet --collect --unit=test-nas "$sshd" -D -f "$t/sshd_config"
sleep 1

ok() { # ok name want-code regex got-code text
    if [ "$4" -eq "$2" ] && printf '%s\n' "$5" | grep -Eq -- "$3"; then pass=$((pass + 1)); echo "ok    $1"
    else fail=$((fail + 1)); echo "FAIL  $1: code $4 (want $2)"; printf '%s\n' "$5" | sed 's/^/      /'; fi
}
cmd() { # cmd name want-code regex args...: without a terminal, as the agent
    local n=$1 c=$2 r=$3 out rc=0; shift 3
    out=$("$na" "$@" 2>&1 </dev/null) || rc=$?
    ok "$n" "$c" "$r" "$rc" "$out"
}
op() { # op name want-code regex passphrase answer args...: on a terminal, outside this session
    local n=$1 c=$2 r=$3 pw=$4 yn=$5 out rc=0; shift 5
    # shellcheck disable=SC2016 # $env and lindex are for expect
    out=$(systemd-run --quiet --wait --pipe --collect -E PW="$pw" -E YN="$yn" expect -c '
        set timeout 30
        eval spawn '"$na $*"'
        expect {
            -re {try again.*: $} { send "\r"; exp_continue }
            -re {passphrase[^\n]*: ?$} { send "$env(PW)\r"; exp_continue }
            -re {\[y/N\] $} { send "$env(YN)\r"; exp_continue }
            eof
        }
        exit [lindex [wait] 3]' 2>&1) || rc=$?
    ok "$n" "$c" "$r" "$rc" "$out"
}
PW='correct horse battery'

cmd "not configured" 2 'no NAS configured' run id
cmd "setup without terminal refused" 2 'terminal' setup --host 127.0.0.1
op "setup: identity refused" 3 'nothing changed' "$PW" n setup --host 127.0.0.1 --port 2222
op "setup: empty passphrase refused" 2 'empty passphrase refused' '' y setup --host 127.0.0.1 --port 2222
[ ! -e /etc/nas-access/key ]; ok "no key left" 0 . $? x
op "setup" 0 'from="127.0.0.1",restrict ssh-ed25519' "$PW" y setup --host 127.0.0.1 --port 2222 --max 1h
ssh-keygen -y -P '' -f /etc/nas-access/key >/dev/null 2>&1; ok "key encrypted" 255 . $? x
op "unlock before the key is authorised" 1 'Locked again' "$PW" y unlock 5m
cmd "locked after failed unlock" 1 '^locked' status
"$na" key > /root/.ssh/authorized_keys

cmd "read refused while locked" 77 'locked' run cat /etc/hostname
cmd "unlock without terminal refused" 2 'terminal' unlock
cmd "API refused while locked" 77 'locked' api list
CLAUDECODE=1 cmd "unlock from Claude Code refused" 2 'reserved to the operator' unlock
op "wrong passphrase" 1 'not unlocked' wrong y unlock 5m
cmd "locked after wrong passphrase" 1 '^locked' status
op "more than the maximum" 2 'more than the maximum' "$PW" y unlock 2h
op "unlock" 0 'Unlocked until' "$PW" y unlock 5m
cmd "status unlocked" 0 '^unlocked until .*5 min' status
cmd "run" 0 '^0$' run id -u
cmd "exit code of the command" 7 '' run exit 7
out=$(echo "echo from-stdin" | "$na" run sh -s); ok "standard input" 0 from-stdin $? "$out"
out=$(SSH_AUTH_SOCK=/run/nas-access/agent.sock ssh-add -T /etc/nas-access/key.pub 2>&1); ok "key refused outside the NAS" 1 . $? "$out."

cmd "API on another NAS" 2 'no DSM Web API' api list
install -D -m 755 "$repo/nas-access/tests/fake-synowebapi" /usr/syno/bin/synowebapi
mkdir -p /usr/syno/synoman/webapi
cat > /usr/syno/synoman/webapi/SYNO.Core.Share.lib <<'EOF'
{"SYNO.Core.Share": {"authLevel": 1, "maxVersion": 2, "minVersion": 1, "methods": {
  "1": [{"list": {"grantable": true}}, {"set": {}}, {"delete": {}}], "2": [{"list": {}}]}},
 "SYNO.Demo.Secrets": {"maxVersion": 1, "minVersion": 1, "methods": {"1": ["list", "get_recovery_key", "export_recovery_key", "set_token"]}},
 "SYNO.Demo.Token": {"maxVersion": 1, "minVersion": 1, "methods": {"1": ["get"]}},
 "SYNO.Core.Share.Permission": {"maxVersion": 1, "minVersion": 1, "methods": {"1": ["list", "set"]}}}
EOF
cmd "API groups" 0 'SYNO.Core.Share 2' api list
cmd "API list by words" 0 'write: set delete' api list share delete
cmd "API without description" 0 'not described' api list undescribed
cmd "API describe" 0 'api write SYNO.Core.Share set version=1' api describe SYNO.Core.Share
cmd "unknown API: similar names" 2 'not on this NAS: SYNO.Core.Share' api describe SYNO.Core.share
cmd "API read, latest version" 0 '"version": "2"' api read SYNO.Core.Share list
cmd "API read, given version" 0 '"version": "1"' api read SYNO.Core.Share list version=1
cmd "read refuses a writing method" 2 'not a reading method' api read SYNO.Core.Share set
cmd "write refuses a reading method" 2 'is a reading method' api write SYNO.Core.Share list
cmd "unknown method" 2 'has no method' api read SYNO.Core.Share get_nothing
cmd "wrong version" 2 'versions 1' api write SYNO.Core.Share set version=2
cmd "parameters reach the API unchanged" 0 "\"it's \\\$\(id\) ; x\"" api write SYNO.Core.Share set "name=it's \$(id) ; x" 'list=["a","b"]'
cmd "API name with a command refused" 2 'not on this NAS|not an API name' api read 'SYNO.Core;id' list
cmd "method given twice refused" 2 'not accepted' api read SYNO.Core.Share list method=delete
cmd "API error" 1 'error 105: not permitted' api write SYNO.Core.Share delete name=x
cmd "method giving out a secret blocked" 2 'gives out a secret' api read SYNO.Demo.Secrets get_recovery_key
cmd "the same among the writes" 2 'gives out a secret' api write SYNO.Demo.Secrets export_recovery_key
cmd "API giving out a secret blocked" 2 'gives out a secret' api read SYNO.Demo.Token get
cmd "setting a secret not blocked" 0 '"method"|smtp' api write SYNO.Demo.Secrets set_token
cmd "blocked methods described as such" 0 'blocked, gives out a secret: get_recovery_key' api describe SYNO.Demo.Secrets
out=$("$na" api read SYNO.Demo.Secrets list 2>"$t/err")
! grep -q S3CRET <<< "$out"; ok "no secret in the answer" 0 . $? "$out"
[ "$(jq -r '[.data | .device_list[0].host, .device_list[0].backup_type, (.config | fromjson | .smtp.port), .settings[1].value,
    .password_min_length, .password_expired, .passwd_last_change, .volume_sid] | join(" ")' <<< "$out")" = "pc1 2 587 blue 8 false 2026-01-01 S-1-5" ]
ok "the rest unchanged" 0 . $? "$out"
ok "hidden fields named" 0 'agent_token.*loginToken' 0 "$(cat "$t/err")"
cmd "hidden value not written back" 2 'overwrite the secret' api write SYNO.Core.Share set 'x={"a":"[hidden by nas-access]"}'
[ -z "$(ls -d /run/nas-access/tmp.* 2>/dev/null)" ]; ok "no answer left behind" 0 . $? x
journalctl -t nas-access -o cat --no-pager | grep -q 'api write .*parameters: name list'; ok "parameter names logged" 0 . $? x
! journalctl -t nas-access -o cat --no-pager | grep -q 'api write.*;'; ok "parameter values not logged" 0 . $? x

"$na" run sleep 60 >/dev/null 2>"$t/err" & bg=$!; sleep 2
cmd "lock" 0 '^locked' lock
wait "$bg"; ok "lock closes the open connection" 77 'window ended' $? "$(cat "$t/err")"
[ ! -e /run/nas-access/api.json ]; ok "API definitions gone" 0 . $? x
! pgrep -f 'ssh -F /dev/null' >/dev/null; ok "no ssh process left" 0 . $? x
[ ! -e /run/nas-access ]; ok "agent socket gone" 0 . $? x

op "unlock again: nothing changed" 0 'Unlocked until' "$PW" n unlock 5m
echo "ssh-ed25519 AAAAintruder extra" >> /root/.ssh/authorized_keys
cmd "lock reports a key added meanwhile" 0 'AAAAintruder' lock
op "changes not accepted: locked" 3 'AAAAintruder' "$PW" n unlock 5m
cmd "locked after refusal" 1 '^locked' status
op "changes accepted" 0 'Unlocked until' "$PW" y unlock 12s
"$na" run sleep 40 >/dev/null 2>"$t/err"; ok "end of the window closes the connection" 77 'window ended' $? "$(cat "$t/err")"
cmd "locked at the end of the window" 1 '^locked' status
systemctl list-units --all 'nas-access*' 'run-*.scope' --no-legend | grep -q .; ok "no unit left" 1 . $? x

ssh-keygen -q -t ed25519 -N '' -f "$t/hostkey2"; sed -i "s|$t/hostkey|$t/hostkey2|" "$t/sshd_config"
systemctl stop test-nas; systemd-run --quiet --collect --unit=test-nas "$sshd" -D -f "$t/sshd_config"; sleep 1
op "another identity on the same address refused" 1 'Locked again' "$PW" y unlock 5m

echo; echo "$pass ok, $fail failed"
[ "$fail" -eq 0 ]
