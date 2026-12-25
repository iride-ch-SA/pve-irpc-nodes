#!/usr/bin/env bash
# run-tests.sh — tests of claude-task with fake Claude Code, systemctl and sendmail in a temporary
# folder. Touches nothing on the system: no unit, no timer, no login, no mail, no journal entry.
# Run from anywhere: bash claude-task/tests/run-tests.sh
set -u
here=$(cd "$(dirname "$0")" && pwd)
ct="$here/../claude-task"
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
export CLAUDE_TASK_TEST=1 CLAUDE_TASK_WORKDIR="$t/claude" CLAUDE_TASK_STATE="$t/state" \
    CLAUDE_TASK_UNITS="$t/units" CLAUDE_TASK_SHARE="$here/.." CLAUDE_TASK_DEFAULTS="$t/defaults" \
    CLAUDE_TASK_LOCAL_RULES="$t/local-rules" CLAUDE_TASK_RUNDIR="$t/run" \
    CLAUDE_TASK_SYSTEMCTL="$here/fake-systemctl" CLAUDE_TASK_CLAUDE="$here/fake-claude" \
    CLAUDE_TASK_SENDMAIL="$here/fake-sendmail" FAKE_DIR="$t/fake"
W="$CLAUDE_TASK_WORKDIR"
mkdir -p "$W/OKF" "$W/TASKS/scripts" "$t/fake" "$t/units"
git -C "$W/OKF" init -q && echo "# log" > "$W/OKF/log.md" &&
    git -C "$W/OKF" -c user.name=t -c user.email=t@t add -A && git -C "$W/OKF" -c user.name=t -c user.email=t@t commit -qm init
login_in() { FAKE_LOGIN_END=$(date -u -d "$1" +%Y-%m-%dT%H:%M:%S.000Z); export FAKE_LOGIN_END; }
login_in '+30 days 2 hours'
pass=0 fail=0

expect() { # expect name want-code regex got-code got-text
    if [ "$4" -eq "$2" ] && printf '%s' "$5" | grep -Eq "$3" && ! printf '%s' "$5" | grep -q '@example'; then
        pass=$((pass + 1)); echo "ok    $1"
    else
        fail=$((fail + 1)); echo "FAIL  $1: code $4 (want $2)"; printf '%s\n' "$5" | sed 's/^/      /'
    fi
}
run() { # run name want-code regex args...
    local n=$1 c=$2 r=$3 out rc=0; shift 3
    out=$("$ct" "$@" 2>&1 </dev/null) || rc=$?
    expect "$n" "$c" "$r" "$rc" "$out"
}
task() { # task id front-matter-lines...
    local id=$1; shift
    { echo "---"; printf '%s\n' "$@"; echo "---"; echo "Check the disks of this host and record the result."; } > "$W/TASKS/$id.md"
}
last_result() { cat "$(ls -d "$W/TASKS/runs/$1"/*/ | tail -1)result.json"; }

# Registration.
task weekly 'schedule: "Mon *-*-* 07:15"' 'description: weekly disk check'
run "add recurring task" 0 'registered: next run' add weekly --yes
expect "units written" 0 'OnCalendar=Mon \*-\*-\* 07:15' 0 "$(cat "$t/units/claude-task-weekly.timer")"
expect "timer enabled" 0 'enable --now claude-task-weekly.timer' 0 "$(cat "$t/fake/systemctl")"
run "until beyond 30 days refused" 2 'beyond 30 days' add weekly --yes --until "$(date -d '+40 days' '+%Y-%m-%d %H:%M')"
login_in '+5 days'
run "login ending before the task: refused without a terminal" 2 'renew the login' add weekly --yes
login_in '+30 days 2 hours'
run "shorter until within the login accepted" 0 'registered' add weekly --yes --until "$(date -d '+10 days' '+%Y-%m-%d %H:%M')"
task bad 'schedule: "every day"'
run "invalid schedule refused" 2 'not valid for systemd' add bad --yes
task often 'schedule: "*:0/30"'
run "more than one run an hour refused" 2 'at most about once an hour' add often --yes
task hourly 'schedule: "hourly"'
run "hourly accepted" 0 'registered' add hourly --yes
task ro-allowed 'schedule: daily' 'allowed:' '  - zpool scrub tank'
run "allowed without authorization: listed refused" 2 'needs authorization: listed' add ro-allowed --yes
task outside 'schedule: daily' 'scripts:' '  - ../x.sh'
run "script outside TASKS/scripts refused" 2 'executable file under' add outside --yes
printf '#!/bin/sh\necho report\n' > "$W/TASKS/scripts/report.sh"; chmod 755 "$W/TASKS/scripts/report.sh"
task listed 'schedule: daily' 'authorization: listed' 'allowed:' '  - zpool scrub tank' \
    'scripts:' '  - scripts/report.sh' 'notify: always'
run "listed task with script accepted" 0 'allowed      zpool scrub tank' add listed --yes
task once "schedule: \"$(date -d '+2 days' '+%Y-%m-%d 03:00')\""
run "one-shot task" 0 '\(once\), 1 run' add once --yes
printf -- '---\nschedule: daily\nfoo: 1\n---\nx\n' > "$W/TASKS/foo.md"
run "unknown key in front matter refused" 2 'unknown keys: foo' add foo --yes
rm -f "$W/TASKS/foo.md" "$W/TASKS/bad.md" "$W/TASKS/often.md" "$W/TASKS/ro-allowed.md" "$W/TASKS/outside.md"

# Execution.
printf 'CLAUDE_TASK_MAIL_TO=ops@mail.invalid\nCLAUDE_TASK_MAIL_ON=problems\n' > "$t/defaults"
FAKE_MODE=ok "$ct" exec listed >/dev/null 2>&1
expect "run: structured result recorded" 0 '"status": "warning"' 0 "$(last_result listed)"
args=$(cat "$t/fake/args")
expect "run: dontAsk, OKF editable, read-only and listed rules" 0 \
    "dontAsk" 0 "$args"
for want in '--add-dir' "Edit(/$W/OKF/**)" 'Bash(zpool status *)' 'Bash(zpool scrub tank)' \
    "Bash($W/TASKS/scripts/report.sh *)" 'Bash(smartctl *-t *)' '--json-schema' '--no-session-persistence'; do
    n=$(printf '%s\n' "$args" | grep -cxF -- "$want" || true)
    expect "run: argument $want" 0 '^1$' 0 "$n"
done
expect "run: working folder" 0 "^$W\$" 0 "$(cat "$t/fake/cwd")"
expect "run: prompt with task, id and authorisation" 0 'task `listed`' 0 "$(cat "$t/fake/stdin")"
expect "run: prompt with the instructions" 0 'Check the disks of this host' 0 "$(cat "$t/fake/stdin")"
expect "run: OKF committed by the runner" 0 'task:listed .*: warning' 0 "$(git -C "$W/OKF" log --oneline -1)"
expect "run: notify always sends a mail" 0 'Subject: \[claude-task\] .* listed: warning' 0 "$(cat "$t/fake/mail")"
run "show: report with proposals" 0 'run zpool scrub' show listed
FAKE_MODE=nostruct "$ct" exec weekly >/dev/null 2>&1
expect "run without structured result: failed" 0 '"status": "failed"' 0 "$(last_result weekly)"
expect "failed run: mail (problems)" 0 'weekly: failed' 0 "$(cat "$t/fake/mail")"
FAKE_MODE=error "$ct" exec weekly >/dev/null 2>&1
expect "Claude Code error: failed" 0 'Claude Code error: Not logged in' 0 "$(last_result weekly)"
echo "extra line" >> "$W/TASKS/weekly.md"
"$ct" exec weekly >/dev/null 2>&1
expect "task changed after registration: refused" 0 'refused-changed' 0 "$(last_result weekly)"
echo "echo changed" >> "$W/TASKS/scripts/report.sh"
"$ct" exec listed >/dev/null 2>&1
expect "script changed after registration: refused" 0 'refused-changed' 0 "$(last_result listed)"
login_in '-1 hour'
"$ct" exec hourly >/dev/null 2>&1
expect "login expired: skipped" 0 'skipped-login' 0 "$(last_result hourly)"
login_in '+30 days 2 hours'
python3 - "$t/state/hourly.json" <<'PY'
import json, sys
p = sys.argv[1]; r = json.load(open(p)); r["until"] = "2020-01-01T00:00:00+00:00"; json.dump(r, open(p, "w"))
PY
"$ct" exec hourly >/dev/null 2>&1
expect "validity ended: expired, timer disabled" 0 'expired' 0 "$(last_result hourly)$(tail -1 "$t/fake/systemctl")"
expect "disable called" 0 'disable --now claude-task-hourly.timer' 0 "$(cat "$t/fake/systemctl")"

# Check without registering, and help of the agent.
run "validate: valid file" 0 'valid: recurring' validate weekly
printf -- '---\nschedule: "*-*-* 05:00"\nbogus: 1\n---\nDo it.\n' > "$t/bad.md"
run "validate: unknown key refused" 2 'unknown keys: bogus' validate "$t/bad.md"
printf -- '---\nschedule: "not a time"\n---\nDo it.\n' > "$t/bad2.md"
run "validate: bad schedule refused" 2 'schedule' validate "$t/bad2.md"
expect "validate registers nothing" 0 '^none$' 0 "$(ls "$t/state" | grep bad || echo none)"
out=$(FAKE_MODE=draft "$ct" assist --goal "check the disks every week" 2>&1); rc=$?
expect "assist: draft as JSON" 0 '"schedule": "Mon' "$rc" "$out"
expect "assist: goal in the prompt" 0 'check the disks every week' 0 "$(cat "$t/fake/stdin")"
expect "assist: no edit rule" 0 '^none$' 0 "$(grep -c '^Edit(' "$t/fake/args" | sed 's/^0$/none/')"
expect "assist: draft schema" 0 'instructions' 0 "$(grep -A1 -- '--json-schema' "$t/fake/args")"
out=$(FAKE_MODE=review "$ct" assist --review "$W/TASKS/weekly.md" 2>&1); rc=$?
expect "assist: review verdict" 0 '"verdict": "improve"' "$rc" "$out"
expect "assist: task in the review prompt" 0 'Check the disks of this host' 0 "$(cat "$t/fake/stdin")"
out=$(FAKE_MODE=nostruct "$ct" assist --goal x 2>&1); rc=$?
expect "assist: no structured answer" 1 'no structured answer' "$rc" "$out"
(unset FAKE_LOGIN_END; out=$("$ct" assist --goal x 2>&1); rc=$?
 expect "assist: no login" 1 'claude-remote login' "$rc" "$out"; echo "$pass $fail" > "$t/sub")
read -r pass fail < "$t/sub"

# Monitoring.
run "list" 0 'weekly .* active' list
run "list: one-shot active" 0 'once .* active' list
run "list: expired" 0 'hourly .* expired' list
run "history" 0 'listed .*refused-changed' history
run "history of one task" 0 'weekly .*failed' history weekly

# Missed runs: a daily task registered 3 days ago and never run.
task daily 'schedule: "*-*-* 04:00"'
"$ct" add daily --yes >/dev/null 2>&1
python3 - "$t/state/daily.json" <<'PY'
import json, sys, datetime as dt
p = sys.argv[1]; r = json.load(open(p))
r["checked"] = (dt.datetime.now(dt.timezone.utc) - dt.timedelta(days=3)).isoformat()
json.dump(r, open(p, "w"))
PY
: > "$t/fake/mail"
run "check: missed runs reported" 0 'daily: run of .* missed' check --notify
expect "check: mail with the missed runs" 0 'check: .* item' 0 "$(cat "$t/fake/mail")"
out=$("$ct" check 2>&1); n=$(printf '%s\n' "$out" | grep -c 'daily: run of' || true)
expect "check: missed runs not reported twice" 0 '^0$' 0 "$n"
"$ct" disable weekly >/dev/null 2>&1
run "disable" 0 'weekly .* disabled' list

# Removal.
run "remove" 0 'removed; task file' remove weekly --yes
expect "units removed" 0 '^none$' 0 "$(ls "$t/units" | grep weekly || echo none)"
run "list after removal" 0 'not registered: .*weekly' list
run "exec of a removed task refused" 2 'not registered' exec weekly

# Guided creation (claude-task-new) in a pseudo-terminal.
out=$(python3 "$here/wizard-test.py" "$here" 2>&1); rc=$?
expect "wizard: draft, script, review, written, registered" 0 "^end" "$rc" "end$out"
expect "wizard: task file 0600" 0 '^600$' 0 "$(stat -c %a "$W/TASKS/disk-weekly.md" 2>&1)"
expect "wizard: script 0700" 0 '^700$' 0 "$(stat -c %a "$W/TASKS/scripts/disks.sh" 2>&1)"
expect "wizard: file content" 0 'scripts/disks.sh' 0 "$(cat "$W/TASKS/disk-weekly.md" 2>&1)"
run "wizard: task registered" 0 'disk-weekly .* active' list

echo "passed $pass, failed $fail"
[ "$fail" -eq 0 ]
