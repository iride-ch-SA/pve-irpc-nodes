# claude-remote/common.sh — paths and functions shared by install, check and uninstall.
# Read with source after lib/common.sh.
# shellcheck shell=bash
# shellcheck disable=SC2034 # variables used by the scripts that load this file

S="$PIN_SYSROOT"
SCRIPT_SRC="$PIN_TOOL_DIR/claude-remote"
MAN_SRC="$PIN_TOOL_DIR/claude-remote.8"
BLOCK_SRC="$PIN_TOOL_DIR/bashrc-block"

SCRIPT_DST="$S/usr/local/sbin/claude-remote"
MAN_DST="$S/usr/local/share/man/man8/claude-remote.8"
DEFAULTS="$S/etc/default/claude-remote"
BASHRC="$S/root/.bashrc"
# claude in the PATH of every shell: the native installer puts it in /root/.local/bin, which is not in
# root's PATH on Proxmox, and does not change the PATH itself.
LINK_DST="$S/usr/local/bin/claude"
DEFAULT_CLAUDE_BIN=/root/.local/bin/claude

SETTINGS="$S/root/.claude/settings.json"
BOOT_FILE="$S/etc/systemd/system/claude-remote-boot.service"
BOOT_LINK="$S/etc/systemd/system/multi-user.target.wants/claude-remote-boot.service"
VAR_DIR="$S/var/lib/claude-remote"

BLOCK_BEGIN='^# >>> claude-remote'
BLOCK_END='^# <<< claude-remote'
UNIT=claude-remote

# bashrc_has_block: 0 if /root/.bashrc contains the claude-remote block.
bashrc_has_block() {
    [ -f "$BASHRC" ] && grep -q "$BLOCK_BEGIN" "$BASHRC"
}

# bashrc_without_block out: /root/.bashrc without the claude-remote block (and the blank line
# before it, if any) into out.
bashrc_without_block() {
    local out=$1
    if [ ! -f "$BASHRC" ]; then
        : > "$out"
        return 0
    fi
    awk -v b="$BLOCK_BEGIN" -v e="$BLOCK_END" '
        $0 ~ b { skip = 1; if (pending) pending = 0; next }
        skip && $0 ~ e { skip = 0; next }
        skip { next }
        { if (pending) print ""; pending = 0 }
        /^$/ { pending = 1; next }
        { print }
        END { if (pending && !skip) print "" }
    ' "$BASHRC" > "$out"
}

# bashrc_with_block out [banner]: /root/.bashrc with the current block appended once, into out.
# banner 1 (default): PATH and state banner; 0: PATH only.
bashrc_with_block() {
    local out=$1 banner=${2:-1}
    bashrc_without_block "$out"
    [ ! -s "$out" ] || [ -z "$(tail -c1 "$out")" ] || echo >> "$out"
    [ ! -s "$out" ] || echo >> "$out"
    if [ "$banner" -eq 1 ]; then
        cat "$BLOCK_SRC" >> "$out"
    else
        sed '/^# -- state banner/,/^fi$/d' "$BLOCK_SRC" >> "$out"
    fi
}

# unit_active: 0 if the transient unit is running (always 1 in a sandbox).
unit_active() {
    [ -z "$S" ] && systemctl is-active --quiet "$UNIT"
}

# state_option name: 0 if pin recorded the option at installation.
state_option() {
    [ -f "${PIN_STATE_FILE:-/nonexistent}" ] &&
        grep -q -- "^options=.*$1\( \|$\)" "$PIN_STATE_FILE"
}

# configured_bin: Claude Code path from /etc/default/claude-remote, otherwise the default.
configured_bin() {
    local b=$DEFAULT_CLAUDE_BIN
    # shellcheck source=/dev/null
    [ ! -r "$DEFAULTS" ] || b=$(CLAUDE_REMOTE_BIN=$b; . "$DEFAULTS"; echo "$CLAUDE_REMOTE_BIN")
    echo "$b"
}

# link_state target: ours (symlink to target), missing, or foreign (anything else, left alone).
link_state() {
    if [ -L "$LINK_DST" ] && [ "$(readlink "$LINK_DST")" = "$1" ]; then echo ours
    elif [ ! -e "$LINK_DST" ] && [ ! -L "$LINK_DST" ]; then echo missing
    else echo foreign
    fi
}

# settings_hooks with|without out: settings of Claude Code for root with the hooks of claude-remote, or
# without them, into out; out empty if nothing has to change. Every other setting is kept. 1 if the
# file is not valid JSON.
settings_hooks() {
    python3 -I - "$1" "$SETTINGS" "$2" <<'PY'
import json, os, sys

mode, path, out = sys.argv[1:4]
CALL = "/usr/local/sbin/claude-remote hook "
# Each one also with a path in front, such as /usr/local/sbin/qga-ps or the copy in the clone.
CONFIRM = ["pin install", "pin update", "pin uninstall", "qga-ps", "qga-sh", "nas-access run",
           "nas-access api write", "mail-relay test"]


def handler(action, **more):
    return dict({"type": "command", "command": CALL + action, "timeout": 10}, **more)


OURS = {
    "SessionStart": [{"hooks": [handler("context")]}],
    "UserPromptSubmit": [{"hooks": [handler("context")]}],
    "PostToolUse": [{"hooks": [handler("warn")]}],
    "PostToolUseFailure": [{"hooks": [handler("warn")]}],
    "PreToolUse": [{"matcher": "Bash", "hooks": [handler("confirm", **{"if": "Bash(%s *)" % c}) for c in CONFIRM + ["*/" + c for c in CONFIRM]]}],
}
open(out, "w").close()
try:
    with open(path, encoding="utf-8") as f:
        text = f.read()
    old = json.loads(text) if text.strip() else {}
    new = json.loads(json.dumps(old))
    hooks = new.setdefault("hooks", {})
    for event in list(hooks):
        groups = []
        for group in hooks[event]:
            left = [h for h in group["hooks"] if not str(h.get("command", "")).startswith(CALL)]
            if left or not group["hooks"]:
                groups.append(dict(group, hooks=left))
        hooks[event] = groups
        if not groups:
            del hooks[event]
except FileNotFoundError:
    old, new, hooks = {}, {"hooks": {}}, {}
    new["hooks"] = hooks
except (ValueError, KeyError, TypeError, AttributeError):
    sys.exit(1)
if mode == "with":
    for event, groups in OURS.items():
        hooks.setdefault(event, []).extend(groups)
if not hooks:
    del new["hooks"]
if new != old:
    with open(out, "w", encoding="utf-8") as f:
        json.dump(new, f, indent=2, ensure_ascii=False)
        f.write("\n")
PY
}
settings_with_hooks() { settings_hooks with "$1"; }
settings_without_hooks() { settings_hooks without "$1"; }
