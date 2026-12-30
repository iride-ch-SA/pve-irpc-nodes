#!/usr/bin/env bash
# pin-update-tests.sh — tests of pin update and of the update of the installed tools: a clone of this
# working copy, new versions committed in a temporary origin, everything under PIN_SYSROOT.
# Touches nothing on the system. Run from anywhere: bash tests/pin-update-tests.sh
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
export PIN_SYSROOT="$t/sys" GIT_CONFIG_GLOBAL="$t/gitconfig"
unset PIN_YES PIN_DRY_RUN PIN_DIFF
git config --global user.name test; git config --global user.email test@example.invalid
git config --global init.defaultBranch main
mkdir -p "$PIN_SYSROOT/root" "$t/origin"
# The working copy as it is, also with changes not committed.
(cd "$root" && git ls-files -co --exclude-standard -z | tar --null -T - -cf -) | tar -xf - -C "$t/origin"
O="$t/origin"
git -C "$O" init -q && git -C "$O" add -A && git -C "$O" commit -qm start
git clone -q "$O" "$t/clone"
PIN="$t/clone/pin" STATE="$PIN_SYSROOT/var/lib/pve-irpc-nodes/installed"
pass=0 fail=0

expect() { # expect name want-code regex got-code got-text
    if [ "$4" -eq "$2" ] && printf '%s' "$5" | grep -Eq -- "$3"; then
        pass=$((pass + 1)); echo "ok    $1"
    else
        fail=$((fail + 1)); echo "FAIL  $1: code $4 (want $2)"; printf '%s\n' "$5" | sed 's/^/      /'
    fi
}
pin() { out=$("$PIN" "$@" 2>&1 </dev/null); rc=$?; }
version() { sed -n 's/^version=//p' "$STATE/$1"; }
bump() { # bump version tool...: new version and a changed command
    local v=$1 x; shift
    for x in "$@"; do
        sed -i "s/^TOOL_VERSION=.*/TOOL_VERSION=\"$v\"/" "$O/$x/tool.conf"
        [ ! -f "$O/$x/$x" ] || echo "# $v" >> "$O/$x/$x"
    done
    git -C "$O" commit -qam "$v"
}

pin install claude-task --yes
expect "setup: claude-task and its dependencies" 0 'claude-task .* installed' "$rc" "$out"
pin install claude-remote --no-banner --yes
pin install qga-sh --yes
pin update
expect "nothing new" 0 'already up to date.*' "$rc" "$out"
expect "nothing new: tools" 0 'Installed tools: no new version' "$rc" "$out"

bump 9.0.0 claude-task claude-remote glow
pin update
expect "without a terminal and without --yes: clone updated, tools not" 3 'pin updated.*' "$rc" "$out"
expect "plan with versions" 3 'claude-task [0-9.]+ -> 9\.0\.0' "$rc" "$out"
expect "plan with files" 3 'update +command /usr/local/sbin/claude-task' "$rc" "$out"
expect "dependencies updated in the same run not listed as missing" 0 '^0$' 0 "$(printf '%s' "$out" | grep -c 'Missing')"
expect "tool not installed left out" 0 '^0$' 0 "$(printf '%s' "$out" | grep -c glow)"
pin update --no-tools
expect "--no-tools: only the list" 0 'claude-task .* -> 9\.0\.0: pin install claude-task' "$rc" "$out"
expect "--no-tools: tool unchanged" 0 '^0\.' 0 "$(version claude-task)"
pin update --yes
expect "clone already updated: tools updated" 0 'claude-task 9\.0\.0 installed' "$rc" "$out"
expect "versions recorded" 0 '^9\.0\.0 9\.0\.0$' 0 "$(version claude-task) $(version claude-remote)"
expect "--no-banner given again" 0 '^0 1$' 0 "$(grep -c 'is-active --quiet claude-remote' "$PIN_SYSROOT/root/.bashrc" 2>/dev/null) $(grep -c 'local/bin:' "$PIN_SYSROOT/root/.bashrc" 2>/dev/null)"
expect "--no-banner recorded again" 0 'options=--no-banner$' 0 "$(cat "$STATE/claude-remote")"
pin status claude-remote
expect "status after the update" 0 'installed' "$rc" "$out"

bump 9.1.0 claude-env qga-sh
answer=$(printf 'n\n' | script -qec "$PIN update" /dev/null); rc=$?
expect "answer n: cancelled" 3 'Update claude-env qga-sh\? \[y/N\]' "$rc" "$answer"
answer=$(printf 'y\n' | script -qec "$PIN update" /dev/null); rc=$?
expect "answer y: updated with one confirmation" 0 'qga-sh 9\.1\.0 installed' "$rc" "$answer"
expect "version without changed files recorded" 0 '^9\.1\.0$' 0 "$(version claude-env)"

rm -f "$PIN_SYSROOT/usr/local/sbin/qga-sh"
bump 9.2.0 qga-sh claude-task
printf '#!/bin/sh\necho broken >&2\nexit 1\n' > "$O/claude-task/install"; git -C "$O" commit -qam broken
bump 9.2.0 claude-remote
pin update --yes
expect "a failing tool does not stop the others" 1 'claude-remote 9\.2\.0 installed' "$rc" "$out"
expect "failing tool named" 1 'not updated: claude-task' "$rc" "$out"
expect "tool removed by hand not brought back" 0 '^no$' 0 "$([ -e "$PIN_SYSROOT/usr/local/sbin/qga-sh" ] && echo yes || echo no)"

# An older pin without this step, reached with --ref.
git -C "$O" checkout -q -b old && sed -i '/^        update-tools)/d' "$O/pin" && git -C "$O" commit -qam old
pin update --ref old --yes
expect "older pin: tools only listed" 0 'claude-task .*: pin install claude-task' "$rc" "$out"

echo "passed $pass, failed $fail"
[ "$fail" -eq 0 ]
