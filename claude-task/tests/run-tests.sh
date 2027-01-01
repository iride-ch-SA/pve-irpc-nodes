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
    CLAUDE_TASK_SENDMAIL="$here/fake-sendmail" FAKE_DIR="$t/fake" CLAUDE_TASK_CALLER=operator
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
# The last run: runs started in the same second are <time>, <time>-2, ...: sorted without the final slash.
last_result() { cat "$(find "$W/TASKS/runs/$1" -mindepth 1 -maxdepth 1 -type d | LC_ALL=C sort | tail -1)/result.json"; }

# Registration.
task weekly 'schedule: "Mon *-*-* 07:15"' 'description: weekly disk check'
run "add recurring task" 0 'registered: next run' add weekly --yes
expect "units written" 0 'OnCalendar=Mon \*-\*-\* 07:15' 0 "$(cat "$t/units/claude-task-weekly.timer")"
expect "timer enabled" 0 'enable --now claude-task-weekly.timer' 0 "$(cat "$t/fake/systemctl")"
for c in add enable run; do CLAUDE_TASK_CALLER=agent run "$c refused to the agent" 2 'reserved to the operator' "$c" weekly; done
CLAUDE_TASK_CALLER=agent run "list allowed to the agent" 0 'weekly' list
CLAUDE_TASK_CALLER="" CLAUDECODE=1 run "agent detected from its environment" 2 'reserved to the operator' run weekly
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
# shellcheck disable=SC2016 # literal backquotes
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

# Time zone of the host: with UTC systemd-analyze prints no "(in UTC)" lines.
for tz in UTC Etc/GMT Europe/Zurich America/New_York; do
    out=$(TZ=$tz "$ct" validate weekly 2>&1); rc=$?
    expect "validate with time zone $tz" 0 'valid: recurring, [45] run' "$rc" "$out"
done

# Claude Code missing: recorded and reported by mail, not only an exit code.
task lost 'schedule: daily'
run "task for the missing Claude Code" 0 registered add lost --yes
rm -f "$t/fake/mail"
CLAUDE_TASK_CLAUDE=/nonexistent "$ct" exec lost >/dev/null 2>&1; rc=$?
expect "Claude Code missing: run recorded" 1 'Claude Code not found' "$rc" "$(last_result lost)"
expect "Claude Code missing: mail of the run" 0 'lost: error' 0 "$(cat "$t/fake/mail" 2>&1)"
rm -f "$t/fake/mail"
out=$(CLAUDE_TASK_CLAUDE=/nonexistent "$ct" check --notify 2>&1); rc=$?
expect "Claude Code missing: check goes on" 0 'no task can run: Claude Code not found' "$rc" "$out"
expect "Claude Code missing: mail of the check" 0 'no task can run' 0 "$(cat "$t/fake/mail" 2>&1)"
run "task removed" 0 removed remove lost --yes
rm -f "$W/TASKS/lost.md"

# Quotes in allowed, max_turns.
task quotes 'schedule: daily' 'authorization: listed' 'allowed:' "  - qga-ps 100 -c 'Get-Service'" '  - "zpool scrub tank"'
out=$("$ct" add quotes --yes 2>&1); rc=$?
expect "allowed: quotes of the command kept" 0 "allowed      qga-ps 100 -c 'Get-Service'\$" "$rc" "$out"
expect "allowed: quotes around the whole entry removed" 0 'allowed      zpool scrub tank$' "$rc" "$out"
run "task removed" 0 removed remove quotes --yes
rm -f "$W/TASKS/quotes.md"
printf -- '---\nschedule: daily\nmax_turns: abc\n---\nDo it.\n' > "$t/turns.md"
run "max_turns not a number refused" 2 'max_turns must be' validate "$t/turns.md"

# Check without registering, and help of the agent.
run "validate: valid file" 0 'valid: recurring' validate weekly
printf -- '---\nschedule: "*-*-* 05:00"\nbogus: 1\n---\nDo it.\n' > "$t/bad.md"
run "validate: unknown key refused" 2 'unknown keys: bogus' validate "$t/bad.md"
printf -- '---\nschedule: "not a time"\n---\nDo it.\n' > "$t/bad2.md"
run "validate: bad schedule refused" 2 'schedule' validate "$t/bad2.md"
expect "validate registers nothing" 0 '^none$' 0 "$(find "$t/state" -name '*bad*' | grep . || echo none)"
out=$(FAKE_MODE=draft "$ct" assist --goal "check the disks every week" 2>&1); rc=$?
expect "assist: draft as JSON" 0 '"schedule": "Mon' "$rc" "$out"
expect "assist: goal in the prompt" 0 'check the disks every week' 0 "$(cat "$t/fake/stdin")"
expect "assist: no edit rule" 0 '^none$' 0 "$(grep -c '^Edit(' "$t/fake/args" | sed 's/^0$/none/')"
expect "assist: draft schema" 0 'instructions' 0 "$(grep -A1 -- '--json-schema' "$t/fake/args")"
out=$(FAKE_MODE=review "$ct" assist --review "$W/TASKS/weekly.md" 2>&1); rc=$?
expect "assist: review verdict" 0 '"verdict": "improve"' "$rc" "$out"
expect "assist: task in the review prompt" 0 'Check the disks of this host' 0 "$(cat "$t/fake/stdin")"
out=$(FAKE_MODE=review "$ct" assist --review "$W/TASKS/weekly.md" --fields schedule,bogus 2>&1); rc=$?
expect "assist: unknown field refused" 2 'fields' "$rc" "$out"
out=$(FAKE_MODE=review "$ct" assist --review "$W/TASKS/weekly.md" --request "run it on Saturday" --fields schedule 2>&1); rc=$?
expect "assist: review with changes" 0 '"changes"' "$rc" "$out"
expect "assist: request and fields in the prompt" 0 'run it on Saturday.*Fields you may change: schedule\.' 0 "$(tr '\n' ' ' < "$t/fake/stdin")"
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
expect "units removed" 0 '^none$' 0 "$(find "$t/units" -name '*weekly*' | grep . || echo none)"
run "list after removal" 0 'not registered: .*weekly' list
run "exec of a removed task refused" 2 'not registered' exec weekly

# Form (claude-task-new) in a pseudo-terminal, with fake whiptail and the agent answering by schema.
export CLAUDE_TASK_BIN="$ct" CLAUDE_TASK_WHIPTAIL="$here/fake-whiptail" FAKE_WT="$t/wt" EDITOR="sed -i '\$a EDITED LINE'"
tui() { # tui name id answers...: runs the form with these answers; output in $out, code in $rc
    local n=$1 id=$2; shift 2
    printf '%s\n' "$@" > "$FAKE_WT"; : > "$t/fake/whiptail.log"
    out=$(FAKE_MODE=auto python3 "$here/tui-test.py" "$here" "$id" 2>&1); rc=$?
    local left; left=$(cat "$FAKE_WT")
    if grep -q '"error"' "$t/fake/whiptail.log" || [ -n "$left" ]; then
        rc=98; out="$out$(grep '"error"' "$t/fake/whiptail.log") left: $left"
    fi
}
wtlog() { cat "$t/fake/whiptail.log"; }
tui "form: draft" t1 'New task t1|0|draft' 'Draft by the agent|0|check the disks weekly' \
    'Proposed changes|0|one' 'Change 1/4: Description|0|apply' 'Change 2/4: Instructions|0|diff' \
    'Change 2/4: Instructions|0|apply' 'Change 3/4: Schedule|0|edit' 'Change 3/4: Schedule|0|Sat *-*-* 08:30' \
    'Change 4/4: Max duration|0|skip' 'Script disks.sh|0|use' \
    'claude-task-new: t1|0|review' 'Proposed changes|0|all' \
    'claude-task-new: t1|0|until' 'Validity|0|d14' 'claude-task-new: t1|0|save' 'Save|0|' 'Register|0|'
expect "form: draft, review, save, register" 0 'registered' "$rc" "$out"

expect "form: diff shown" 0 '\+Compare with OKF' 0 "$(wtlog)"
expect "form: review summary and question shown" 0 'Keep the backup window free' 0 "$(wtlog)"
expect "form: invalid change not applied" 0 'Not applied, not valid.*Max duration' 0 "$(wtlog)"
f=$(cat "$W/TASKS/t1.md")
expect "form: schedule edited before applying" 0 'schedule: "Sat \*-\*-\* 08:30"' 0 "$f"
expect "form: change of the review applied" 0 'Warning if reallocated sectors grow' 0 "$f"
expect "form: notify from the review" 0 'notify: always' 0 "$f"
expect "form: discarded change not applied" 0 'max_duration: 30min' 0 "$f"
expect "form: validity 14 days" 0 'until: "20' 0 "$f"
expect "form: script listed" 0 'scripts/disks.sh' 0 "$f"
expect "form: task file 0600, script 0700" 0 '^600 700$' 0 "$(stat -c %a "$W/TASKS/t1.md") $(stat -c %a "$W/TASKS/scripts/disks.sh")"
run "form: task registered" 0 't1 .* active' list
run "form: saved file valid" 0 'valid: recurring, 2 run' validate t1

tui "form: quit without saving" t1 'claude-task-new: t1|0|instructions' 'Instructions|0|edit' 'Instructions|1|' \
    'claude-task-new: t1|0|schedule' 'Schedule|0|weekly' 'Weekly|0|Sat\nSun' 'Weekly|0|09:15' 'Schedule|0|' \
    'claude-task-new: t1|1|' 'Quit|0|'
expect "form: quit without saving" 3 'nothing saved' "$rc" "$out"
expect "form: file unchanged" 0 'schedule: "Sat \*-\*-\* 08:30"' 0 "$(cat "$W/TASKS/t1.md")"

tui "form: edit and save" t1 'claude-task-new: t1|0|instructions' 'Instructions|0|edit' 'Instructions|1|' \
    'claude-task-new: t1|0|schedule' 'Schedule|0|weekly' 'Weekly|0|Sat\nSun' 'Weekly|0|09:15' 'Schedule|0|' \
    'claude-task-new: t1|0|save' 'Save|0|' 'Register|1|'
expect "form: edit and save" 0 'claude-task add t1' "$rc" "$out"
expect "form: registered task warned" 0 'does not run until it is registered again' 0 "$(wtlog)"
f=$(cat "$W/TASKS/t1.md")
expect "form: weekly helper" 0 'schedule: "Sat,Sun \*-\*-\* 09:15"' 0 "$f"
expect "form: instructions edited" 0 'EDITED LINE' 0 "$f"
expect "form: old file in ARCHIVE" 0 '_TASKS_t1\.md' 0 "$(ls "$W/ARCHIVE" 2>&1)"

tui "form: change asked for one field" t1 'claude-task-new: t1|0|instructions' 'Instructions|0|agent' \
    'Ask the agent|0|add a threshold' 'Proposed changes|0|one' 'Change 1/1: Instructions|0|apply' \
    'Instructions|1|' 'claude-task-new: t1|1|' 'Quit|0|'
expect "form: change for one field" 3 'nothing saved' "$rc" "$out"
expect "form: request and field passed to the agent" 0 'add a threshold.*Fields you may change: instructions\.' 0 "$(tr '\n' ' ' < "$t/fake/stdin")"
expect "form: other fields not proposed" 0 '^0$' 0 "$(grep -c 'Change 1/3' "$t/fake/whiptail.log")"

tui "form: incomplete task not saved" t2 'New task t2|0|empty' 'claude-task-new: t2|0|save' \
    'claude-task-new: t2|0|description' 'Description|0|x' 'claude-task-new: t2|1|' 'Quit|0|'
expect "form: incomplete task not saved" 3 'nothing saved' "$rc" "$out"
expect "form: what is missing shown" 0 'instructions missing' 0 "$(wtlog)"
expect "form: no file written" 0 '^none$' 0 "$(ls "$W/TASKS/t2.md" 2>/dev/null || echo none)"

echo "passed $pass, failed $fail"
[ "$fail" -eq 0 ]
