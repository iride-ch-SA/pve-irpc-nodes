#!/usr/bin/env bash
# control-tests.sh — tests of claude-remote start --for, limit, autostart, password and hook, and of the
# hooks added to the Claude Code settings. systemctl, systemd-run and claude are fake.
# Touches nothing on the system. Run from the repository root: bash claude-remote/tests/control-tests.sh
set -u
here=$(cd "$(dirname "$0")" && pwd)
cr="$here/../claude-remote"
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
mkdir -p "$t/bin" "$t/units" "$t/etc" "$t/work"
ln -s "$here/fake-systemctl" "$t/bin/systemctl"; ln -s "$here/fake-systemctl" "$t/bin/systemd-run"
printf '#!/bin/sh\nexit 1\n' > "$t/bin/pgrep"; printf '#!/bin/sh\n' | tee "$t/bin/logger" > "$t/bin/sleep"
# curl answers unless $t/offline holds a number of failures still to come.
cat > "$t/bin/curl" <<EOT
#!/bin/sh
[ -e "$t/offline" ] || exit 0
n=\$(cat "$t/offline"); [ "\$n" -gt 0 ] || { rm "$t/offline"; exit 0; }
echo \$((n - 1)) > "$t/offline"; exit 6
EOT
chmod +x "$t"/bin/*
export PATH="$t/bin:$PATH" FAKE_UNITS="$t/units" FAKE_ETC="$t/etc" FAKE_CLAUDE_STATE="$t/state" CLAUDE_REMOTE_DEFAULTS="$t/defaults"
printf 'logged=true\nend=2099-01-01T00:00:00.000Z\norg=o\norgname=o\nmode=normal\n' > "$t/state"
V="$t/var"
conf() { # conf caller cgroup [extra-line]
    printf 'CLAUDE_REMOTE_BIN=%q\nCLAUDE_REMOTE_WORKDIR=%q\nCLAUDE_REMOTE_VAR=%q\nCLAUDE_REMOTE_RUN=%q\nCLAUDE_REMOTE_UNITS=%q\nCLAUDE_REMOTE_CGROUP=%q\nCLAUDE_REMOTE_CALLER=%q\n%s\n' \
        "$here/fake-claude" "$t/work" "$V" "$t/run" "$t/etc" "$t/cgroup" "$1" "${3:-}" > "$t/defaults"
    echo "0::/$2" > "$t/cgroup"
}
pass=0 fail=0
expect() { # expect name want-code regex got-code got-text
    if [ "$4" -eq "$2" ] && grep -Eq -- "$3" <<< "$5"; then pass=$((pass + 1)); echo "ok    $1"
    else fail=$((fail + 1)); echo "FAIL  $1: code $4 (want $2)"; printf '%s\n' "$5" | sed 's/^/      /'; fi
}
run() { local n=$1 c=$2 r=$3 out rc=0; shift 3; out=$("$cr" "$@" 2>&1 </dev/null) || rc=$?; expect "$n" "$c" "$r" "$rc" "$out"; }
typed() { # typed name code regex input args...: with a terminal
    local n=$1 c=$2 r=$3 in=$4 out rc=0; shift 4
    # shellcheck disable=SC2059 # the input holds \n
    out=$(printf "$in" | script -qec "$cr $*" /dev/null 2>&1) || rc=$?; expect "$n" "$c" "$r" "$rc" "$out"
}
is() { expect "$1" 0 "$2" 0 "$3"; }
there() { [ -e "$1" ] && echo yes || echo no; }
near() { [ $(($(cat "$V/deadline") - $(date +%s) - $1)) -ge -5 ] && [ $(($(cat "$V/deadline") - $(date +%s) - $1)) -le 5 ] && echo yes || echo no; }

# Time limit.
conf operator user.slice
run "start without limit" 0 'time limit: none' start
is "no timer without limit" '^no$' "$(there "$t/units/claude-remote-stop.timer")"
run "start --for while running does not change it" 1 'not changed' start --for 2h
run "limit 3h" 0 'stops in (3 h 00|2 h 59) min' limit 3h
is "deadline in 3 hours" '^yes$' "$(near 10800)"
is "timer at the deadline" "on-calendar=@$(cat "$V/deadline") .*stop --expired" "$(cat "$t/units/claude-remote-stop.timer")"
run "status shows limit and start at boot" 0 'start at boot: off' status
for v in 0h 5 2w 400d -1h '1h;id'; do run "time refused: $v" 2 'not valid' limit "$v"; done
touch "$t/no-timer"; old=$(cat "$V/deadline")
run "timer not set: limit unchanged" 1 'not changed' limit 5h
is "old deadline kept" "^$old\$" "$(cat "$V/deadline")"
rm "$t/no-timer"
run "timer call before the deadline does nothing" 0 '^$' stop --expired
is "still running" '^yes$' "$(there "$t/units/claude-remote")"
"$cr" limit 3h > /dev/null; old=$(cat "$V/deadline")
run "restart" 0 'stops in' restart
is "restart keeps the deadline" "^$old\$" "$(cat "$V/deadline")"
echo $(($(date +%s) - 1)) > "$V/deadline"
run "timer call at the deadline stops" 0 'stopped' stop --expired
is "stopped" '^no$' "$(there "$t/units/claude-remote")"
run "limit while not running" 1 'not running' limit 1h

# Start at boot.
run "boot after the deadline: not started" 0 'Not started at boot' start --boot
is "not running" '^no$' "$(there "$t/units/claude-remote")"
old=$(($(date +%s) + 7000)); echo "$old" > "$V/deadline"
run "boot before the deadline: started" 0 'stops in 1 h 5' start --boot
is "boot keeps the deadline" "^$old\$" "$(cat "$V/deadline")"
"$cr" stop > /dev/null
echo 3 > "$t/offline"; run "boot waits for the network" 0 'started' start --boot
"$cr" stop > /dev/null
echo 999 > "$t/offline"; run "boot without network: failure, for another attempt" 1 'No answer' start --boot
is "not started without network" '^no$' "$(there "$t/units/claude-remote")"; rm "$t/offline"
echo 4 > "$t/dies"; run "boot: ended shortly after the start" 1 'another attempt' start --boot
is "no timer left" '^no$' "$(there "$t/units/claude-remote-stop.timer")"
is "deadline kept for the next attempt" "^$old\$" "$(cat "$V/deadline")"
echo garbage > "$V/deadline"; run "unreadable deadline counts as passed" 0 'Not started at boot' start --boot
run "start by the operator clears an old deadline" 0 'time limit: none' start
"$cr" stop > /dev/null
touch "$t/no-timer"; run "no timer: not started" 1 'not started' start --for 1h; rm "$t/no-timer"
is "not running without its timer" '^no$' "$(there "$t/units/claude-remote")"
conf operator user.slice 'CLAUDE_REMOTE_MAX_TIME=2d'
run "default limit from the configuration" 0 'stops in (2 d 0 h|1 d 23 h)' start
run "limit off" 0 'none' limit off
run "restart does not bring the default back" 0 'time limit: none' restart
"$cr" stop > /dev/null; conf operator user.slice
run "autostart on" 0 'start at boot: ON' autostart on
is "unit file" 'start --boot' "$(cat "$t/etc/claude-remote-boot.service")"
run "autostart off" 0 'start at boot: off' autostart off
is "unit removed" '^no no$' "$(there "$t/etc/claude-remote-boot.service") $(there "$t/etc/multi-user.target.wants/claude-remote-boot.service")"

# Agent.
"$cr" start > /dev/null
conf agent system.slice/claude-remote.service
for c in "limit 9h" "limit off" "autostart on" "autostart off" "password set" "password remove" restart; do
    # shellcheck disable=SC2086 # words of the command
    run "agent refused: $c" 2 'reserved to the operator' $c; done
run "agent reads the limit" 0 'time limit: none' limit
run "agent stops" 0 'stopped' stop
run "agent refused: start" 2 'reserved' start
conf "" user.slice; CLAUDECODE=1 run "agent detected from its environment" 2 'reserved' start
conf "" system.slice/claude-task-x.service; run "agent detected from a task unit" 2 'reserved' start

# Password.
conf operator user.slice
typed "password set" 0 'password: on' 'one two\none two\n' password set
is "password not stored in clear" '^600 0$' "$(stat -c %a "$V/operator-password") $(grep -c 'one two' "$V/operator-password")"
typed "wrong password" 2 'Wrong' 'nope\n' start
is "not started" '^no$' "$(there "$t/units/claude-remote")"
run "no terminal: refused" 2 'needs a terminal' start
run "boot asks no password" 0 'started' start --boot
run "stop asks no password" 0 'stopped' stop
typed "right password" 0 'started' 'one two\n' start --for 1h
typed "restart asks once" 0 'started' 'one two\n' restart
typed "two different passwords" 2 'differ' 'one two\na\nb\n' password set
typed "password remove" 0 'password: off' 'one two\n' password remove
run "start without password again" 0 'already running' start

# Hooks.
is "no context outside the unit" '^$' "$("$cr" hook context)"
conf "" system.slice/claude-remote.service
is "context in the unit" 'stops in (1 h 00|59) min' "$("$cr" hook context)"
in='{"session_id":"abc-1","tool_response":"x \"session_id\": \"zzz\""}'
is "no warning at 1 hour" '^$' "$("$cr" hook warn <<< "$in")"
echo $(($(date +%s) + 1500)) > "$V/deadline"
out=$("$cr" hook warn <<< "$in"); is "warning below 30 minutes" 'stops in 2[45] min' "$out"
is "valid JSON" '^PostToolUse$' "$(python3 -c 'import json,sys; print(json.load(sys.stdin)["hookSpecificOutput"]["hookEventName"])' <<< "$out")"
is "only once" '^$' "$("$cr" hook warn <<< "$in")"
is "once for each session" 'stops in' "$("$cr" hook warn <<< "${in/abc-1/abc-2}")"
echo $(($(date +%s) + 500)) > "$V/deadline"; is "again below 10 minutes" 'stops in 8 min' "$("$cr" hook warn <<< "$in")"
rm -rf "${t:?}/run"; is "warning after a failed command" '"hookEventName":"PostToolUseFailure"' "$("$cr" hook warn <<< '{"session_id":"abc-1","hook_event_name":"PostToolUseFailure"}')"
bash_call() { python3 -c 'import json,sys; print(json.dumps({"tool_name": "Bash", "tool_input": {"command": sys.argv[1]}}))' "$1"; }
while IFS= read -r line; do
    is "confirmed: $line" '"ask"' "$("$cr" hook confirm <<< "$(bash_call "$(printf '%b' "$line")")")"
done <<'LIST'
qga-ps 100 -c 'Get-Service'
cd /tmp && pin update
pin install qga-ps --yes
pin install --all --yes
X=1 /opt/clone/qga-sh/qga-sh 100 < a.sh
echo "$(nas-access run id)"
for i in 1 2; do qga-sh $i -c id; done
bash -c 'mail-relay test a@b.c'
timeout 60 nas-access api write X set
qga-sh 100 <<'EOF'\nid\nEOF
bash <<'EOF'\npin update\nEOF
ls\npin uninstall glow
LIST
while IFS= read -r line; do
    is "not confirmed: $line" '^$' "$("$cr" hook confirm <<< "$(bash_call "$(printf '%b' "$line")")")"
done <<'LIST'
D=$(date); git -C OKF commit -m "state $D"
cat > note.md <<'EOF'\nRun:\npin update\nqga-ps 100\nEOF\ngit commit -qm x
cat >> log.md <<EOF\n; pin install x\nEOF
git commit -m "then pin update; qga-ps ok"
echo 'it is; pin update'
grep -n pin update.log
ls /opt/clone/qga-ps/README.md; cat /usr/local/sbin/qga-ps
command -v qga-ps
pin status; pin list; nas-access status; nas-access api read X list
pin install claude-remote --dry-run
pin install --all --dry-run
qga-ps --help
dpkg --audit # pin update
LIST
conf "" system.slice/claude-task-x.service; is "no confirmation in a task" '^$' "$("$cr" hook confirm <<< "$(bash_call "pin update")")"

# Settings of Claude Code.
export PIN_SYSROOT="$t/sys" PIN_TOOL_DIR="$here/.."
# shellcheck source=claude-remote/common.sh
. "$here/../common.sh"
mkdir -p "$t/sys/root/.claude"; f="$t/sys/root/.claude/settings.json"
settings_with_hooks "$t/new"; is "settings created" 'hook context' "$(cat "$t/new")"
printf '{"model": "x", "hooks": {"PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "mine"}]}]}}' > "$f"
cp "$f" "$t/orig"; settings_with_hooks "$t/new"; cp "$t/new" "$f"
is "other settings kept" '"mine"' "$(cat "$f")"
settings_with_hooks "$t/new"; is "second time: nothing to do" '^0$' "$(stat -c %s "$t/new")"
settings_without_hooks "$t/new"
is "removal restores the content" '^True$' "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])) == json.load(open(sys.argv[2])))' "$t/new" "$t/orig")"
echo '{broken' > "$f"; rc=0; settings_with_hooks "$t/new" || rc=$?; expect "invalid JSON reported" 1 . "$rc" x

echo "passed $pass, failed $fail"
[ "$fail" -eq 0 ]
