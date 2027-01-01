#!/usr/bin/env bash
# login-tests.sh — tests of claude-remote login-status and login with fake-claude.
# Touches nothing on the system: the real login, /etc/default/claude-remote and the unit are not used.
# Run from the repository root: bash claude-remote/tests/login-tests.sh
set -u
here=$(cd "$(dirname "$0")" && pwd)
cr="$here/../claude-remote"
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
export FAKE_CLAUDE_STATE="$t/state" CLAUDE_REMOTE_DEFAULTS="$t/defaults"
printf 'CLAUDE_REMOTE_BIN=%q\nCLAUDE_REMOTE_CGROUP=%q\n' "$here/fake-claude" "$t/cgroup" > "$t/defaults"
echo "0::/user.slice/session-1.scope" > "$t/cgroup"
pass=0 fail=0

state() { # state logged end-offset-or-iso mode [org orgname]
    local end=$2
    case "$end" in [+-]*) end=$(date -u -d "$end" +%Y-%m-%dT%H:%M:%S.000Z) ;; esac
    printf 'logged=%s\nend=%q\norg=%q\norgname=%q\nmode=%q\n' "$1" "$end" "${4:-org-1}" "${5:-Org One}" "$3" > "$FAKE_CLAUDE_STATE"
}
expect() { # expect name want-code want-regex got-code got-text
    if [ "$4" -eq "$2" ] && printf '%s' "$5" | grep -Eq "$3" && ! printf '%s' "$5" | grep -q '@example'; then
        pass=$((pass + 1)); echo "ok    $1"
    else
        fail=$((fail + 1)); echo "FAIL  $1: code $4 (want $2)"; printf '%s\n' "$5" | sed 's/^/      /'
    fi
}
ls_case() { # name want-code regex
    local out rc=0; out=$("$cr" login-status 2>&1) || rc=$?; expect "$1" "$2" "$3" "$rc" "$out"
}
login_case() { # name code-to-paste want-code regex
    local out rc=0
    out=$(printf '%s\n' "$2" | script -qec "$cr login" /dev/null 2>&1) || rc=$?
    # script returns the child's code with -e
    expect "$1" "$3" "$4" "$rc" "$out"
}

state true '+25 days' normal;  ls_case "ok, 25 days"                0 '^login: ok — 2[45] days left'
state true '+8 days' normal;   ls_case "warning, 8 days"            1 '^login: warning — [78] days left.*claude-remote login'
state true '+36 hours' normal; ls_case "critical, 1 day"            2 '^login: critical — 1 days left'
state true '-2 hours' normal;  ls_case "expired"                    2 '^login: expired on'
state false '+20 days' normal; ls_case "not signed in"              2 '^login: not signed in'
state true '+20 days' nofield; ls_case "loginExpiresAt missing"     2 'end not readable'
state true '+20 days' oneline; ls_case "JSON on one line"           0 '^login: ok — (19|20) days left'
state true '+20 days' silent;  ls_case "no answer"                  2 'state not readable'
state true '+20 days' hang;    ls_case "hanging claude (timeout)"   2 'state not readable'
state true '+20 days' ttyread
out=$(script -qec "$cr login-status" /dev/null </dev/null 2>&1); rc=$?
expect "from a terminal (stdin not passed to claude)" 0 'login: ok' "$rc" "$out"
printf 'CLAUDE_REMOTE_LOGIN_WARN_DAYS=30\n' >> "$t/defaults"
state true '+25 days' normal;  ls_case "threshold from defaults"    1 '^login: warning'
sed -i '/LOGIN_WARN_DAYS/d' "$t/defaults"

state true '+5 days' normal;   login_case "renewal, good code"      good 0 'Login renewed until'
state true '+5 days' normal;   login_case "renewal, wrong code"     wrong 1 'NOT renewed'
if grep -q "end=.*$(date -u -d '+5 days' +%Y-%m-%d)" "$FAKE_CLAUDE_STATE"; then
    pass=$((pass + 1)); echo "ok    wrong code leaves the end unchanged"
else
    fail=$((fail + 1)); echo "FAIL  wrong code changed the end"
fi
state false '-1 day' normal;   login_case "renewal from signed out" good 0 'not signed in.*|Login renewed'
state true '+5 days' normal;   login_case "organisation changed"    otherorg 0 'organisation changed, now: Other Org'
state true '+5 days' normal
out=$("$cr" login </dev/null 2>&1); rc=$?; expect "login without a terminal refused" 2 'needs a terminal' "$rc" "$out"
echo "0::/system.slice/claude-remote.service" > "$t/cgroup"
out=$(script -qec "$cr login" /dev/null </dev/null 2>&1); rc=$?; expect "login inside the unit refused" 2 'not from a session served' "$rc" "$out"

mkdir "$t/bin"; ln -s "$here/fake-claude" "$t/bin/claude"
out=$(PATH="$t/bin:/usr/bin:/bin" "$cr" first-steps 2>&1); rc=$?
expect "first-steps: no hint when claude is found" 0 '^0$' "$rc" "$(printf '%s' "$out" | grep -c 'not found in this shell')"
rm "$t/bin/claude"
out=$(PATH="$t/bin:/usr/bin:/bin" "$cr" first-steps 2>&1); rc=$?
expect "first-steps: hint when claude is not found" 0 'not found in this shell' "$rc" "$out"

echo "passed $pass, failed $fail"
[ "$fail" -eq 0 ]
