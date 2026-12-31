#!/usr/bin/env bash
# activity-tests.sh — tests of claude-remote activity with fake-claude, invented transcripts and
# real processes (sleep). Touches nothing on the system: no unit, no real session.
# Run from the repository root: bash claude-remote/tests/activity-tests.sh
set -u
here=$(cd "$(dirname "$0")" && pwd)
cr="$here/../claude-remote"
t=$(mktemp -d); pids=()
trap 'kill "${pids[@]}" 2>/dev/null; rm -rf "$t"' EXIT
export FAKE_CLAUDE_STATE="$t/state" FAKE_CLAUDE_AGENTS="$t/agents" CLAUDE_REMOTE_DEFAULTS="$t/defaults"
printf 'logged=true\nend=2099-01-01T00:00:00.000Z\norg=o\norgname=o\nmode=normal\n' > "$t/state"
printf 'CLAUDE_REMOTE_BIN=%q\nCLAUDE_REMOTE_STATE=%q\nCLAUDE_REMOTE_PROCS=%q\n' \
    "$here/fake-claude" "$t/claude" "$t/procs" > "$t/defaults"
proj="$t/claude/projects/-root-claude"
mkdir -p "$proj/s-busy/subagents" "$t/claude/sessions"
pass=0 fail=0
has() { # has name regex-present text
    if grep -Eq -- "$2" <<< "$3"; then pass=$((pass + 1)); echo "ok    $1"
    else fail=$((fail + 1)); echo "FAIL  $1: missing /$2/"; printf '%s\n' "$3" | sed 's/^/      /'; fi
}
hasnt() { # hasnt name regex-absent text
    if grep -Eq -- "$2" <<< "$3"; then fail=$((fail + 1)); echo "FAIL  $1: found /$2/"; printf '%s\n' "$3" | sed 's/^/      /'
    else pass=$((pass + 1)); echo "ok    $1"; fi
}
code() { # code name want got
    if [ "$2" -eq "$3" ]; then pass=$((pass + 1)); echo "ok    $1"
    else fail=$((fail + 1)); echo "FAIL  $1: code $3 (want $2)"; fi
}
iso() { date -u -d "$1" +%Y-%m-%dT%H:%M:%S.000Z; }
ms() { echo $(($(date -d "$1" +%s) * 1000)); }
use() { # use time message-id tool-id name input-json
    printf '{"type":"assistant","timestamp":"%s","message":{"id":"%s","content":[{"type":"tool_use","id":"%s","name":"%s","input":%s}]}}\n' "$(iso "$1")" "$2" "$3" "$4" "$5"
}
result() { printf '{"type":"user","timestamp":"%s","message":{"content":[{"type":"tool_result","tool_use_id":"%s","content":"x"}]}}\n' "$(iso "$1")" "$2"; }

# A process standing for a session, with two children like the shells of the Bash tool (one in the
# foreground, one in background) and one that is not a shell of the Bash tool (an MCP server).
bash -c 'bash -c "sleep 60; : /root/.claude/shell-snapshots/a" & bash -c "sleep 60; : mcp-server" &
    sleep 7; bash -c "sleep 60; : /root/.claude/shell-snapshots/b" & wait' & busy=$!
sleep 60 & idle=$!
sleep 60 & waiting=$!
sleep 60 & outside=$!
bgtime=$(date +%s)
sleep 8
mapfile -t children < <(pgrep -P "$busy")
pids=("$busy" "$idle" "$waiting" "$outside" "${children[@]}")
for c in "${children[@]}"; do mapfile -t -O "${#pids[@]}" pids < <(pgrep -P "$c"); done
printf '%s\n' "$busy" "$idle" "$waiting" "${children[@]}" > "$t/procs"

session() { printf '{"pid":%s,"cwd":"/root/claude","kind":"interactive","startedAt":%s,"sessionId":"%s","name":"%s","status":"%s"%s}' "$1" "$(ms '-10 min')" "$2" "$3" "$4" "${5:-}"; }
agents() {
    echo "[$(session "$idle" s-idle 'Idle one' idle),$(session "$busy" s-busy 'Busy \u001b[31mone' busy),$(session "$waiting" s-wait 'Waiting one' waiting ',"waitingFor":"permission prompt"'),$(session "$outside" s-out 'Outside one' busy)]" > "$t/agents"
}
agents
printf '{"statusUpdatedAt":%s}' "$(ms '-3 min')" > "$t/claude/sessions/$busy.json"
printf '{"statusUpdatedAt":%s}' "$(ms '-2 hours')" > "$t/claude/sessions/$idle.json"
{
    use '-9 min' m0 t0 Read '{"file_path":"/old/interrupted"}'
    use "@$bgtime" m1 t1 Bash '{"command":"backup --password hunter2","description":"Copy the archive","run_in_background":true}'
    result "@$bgtime" t1
    echo 'not json'
    echo '{"type":"queue-operation"}'
    use '-1 sec' m2 t2 Bash '{"command":"zfs list -o secret","description":"List the datasets"}'
    use '-1 sec' m2 t3 Edit '{"file_path":"/etc/hosts","new_string":"private text"}'
    use '-1 sec' m2 t4 Read '{"file_path":"/done"}'
    result '-1 sec' t4
    use '-1 sec' m2 t5 WebFetch '{"url":"https://user:pw@example.invalid/path?token=abc"}'
    use '-1 sec' m2 t6 Bash '{"command":"nodescription hunter3"}'
} > "$proj/s-busy.jsonl"
use '-2 hours' m9 t9 Bash '{"command":"x","description":"Stale tool"}' > "$proj/s-idle.jsonl"
use '-1 min' m3 t1 Write '{"file_path":"/etc/fstab"}' > "$proj/s-wait.jsonl"
sub="$proj/s-busy/subagents"
echo '{"agentType":"Explore","description":"Look for logs","finished":false}' > "$sub/agent-1.meta.json"
use '-1 sec' m1 t1 Grep '{"pattern":"error"}' > "$sub/agent-1.jsonl"
echo '{"agentType":"Explore","description":"Finished agent","finished":true}' > "$sub/agent-2.meta.json"
: > "$sub/agent-2.jsonl"
echo '{"agentType":"Explore","description":"Cut off agent","finished":false}' > "$sub/agent-3.meta.json"
touch -d '-1 day' "$sub/agent-3.jsonl"

out=$("$cr" activity 2>&1); rc=$?
code  "activity: code"                       0 "$rc"
has   "summary, unit's sessions only"        '^sessions: 1 waiting, 1 working, 1 idle$' "$out"
hasnt "session outside the unit left out"    'Outside one' "$out"
has   "working, since, name without escapes" '^working for 3 min — Busy  ?\[31mone$' "$out"
hasnt "no control characters"                $'\033' "$out"
has   "waiting with its reason"              '^waiting \(permission prompt\) — Waiting one$' "$out"
has   "tool waiting for permission"          'Write: /etc/fstab \(1 min\)' "$out"
has   "idle since"                           '^idle for 2 h 00 min — Idle one$' "$out"
hasnt "idle: no stale tool"                  'Stale tool' "$out"
has   "running tool with description"        '^    Bash: List the datasets \([0-9]+ s\)$' "$out"
has   "running tool on a file"               'Edit: /etc/hosts' "$out"
hasnt "finished tool left out"               '/done' "$out"
hasnt "interrupted tool left out"            'interrupted' "$out"
has   "URL: host only"                       'WebFetch: example\.invalid \(' "$out"
has   "command in background"                'in background: Bash: Copy the archive \(' "$out"
has   "subagent and its tool"                'subagent Look for logs: Grep: error' "$out"
hasnt "finished or cut off subagents"        'Finished agent|Cut off agent' "$out"
hasnt "no command lines, no secrets"         'hunter|zfs list|private text|token|user:pw' "$out"
code  "one background command"               1 "$(grep -c 'in background' <<< "$out")"
out=$("$cr" activity --commands 2>&1)
has   "--commands shows the command line"    'Bash: zfs list -o secret' "$out"
"$cr" activity --wrong >/dev/null 2>&1; code "wrong option" 2 "$?"

out=$("$cr" status 2>/dev/null)
has   "status: summary line"                 '^sessions: 1 waiting, 1 working, 1 idle — details: claude-remote activity$' "$out"
has   "status: login line still there"       '^login: ok' "$out"

echo '{"type":"assistant","timestamp":"'"$(iso '-5 sec')"'","message":{"id":"m8","content":[{"type":"text","text":"private words"}]}}' >> "$proj/s-busy.jsonl"
out=$("$cr" activity 2>&1)
has   "no tool running"                      'thinking or writing \(last step [0-9]+ s ago\)' "$out"
hasnt "text of the conversation not shown"   'private words' "$out"
rm -rf "$t/claude"; mkdir "$t/claude"
out=$("$cr" activity 2>&1); rc=$?
code  "without Claude Code files: code"      0 "$rc"
has   "without Claude Code files: the list"  '^working — Busy' "$out"
echo '[]' > "$t/agents"; has "no session" '^sessions: none$' "$("$cr" activity 2>&1)"
echo 'error' > "$t/agents"; out=$("$cr" activity 2>&1); rc=$?
code  "unusable answer: code"                3 "$rc"
has   "unusable answer: text"                'not readable' "$out"
"$cr" status >/dev/null 2>&1; code "status survives an unusable answer" 0 "$?"

echo "passed $pass, failed $fail"
[ "$fail" -eq 0 ]
