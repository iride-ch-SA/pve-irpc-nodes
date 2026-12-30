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
