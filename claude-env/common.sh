# claude-env/common.sh — paths and functions shared by install, check and uninstall.
# Read with source after lib/common.sh.
# shellcheck shell=bash
# shellcheck disable=SC2034 # variables used by the scripts that load this file

S="$PIN_SYSROOT"
# The agent runs as root (claude-remote starts it with HOME=/root): the environment is root's.
WORK="$S/root/claude"
SUBDIRS="OKF INBOX OUTBOX ARCHIVE"
LANGS="it en"
TEMPLATES="$PIN_TOOL_DIR/templates"
CLAUDE_MD="$WORK/CLAUDE.md"

# start_name lang: file name of the first-task instructions in INBOX.
start_name() {
    case "$1" in
        en) echo "00-start.md" ;;
        *) echo "00-avvio.md" ;;
    esac
}

# template_lang file: language of the CLAUDE.md template the file is identical to, empty if none
# (file missing or changed locally).
template_lang() {
    local l
    [ -f "$1" ] || return 0
    for l in $LANGS; do
        if cmp -s "$1" "$TEMPLATES/$l/CLAUDE.md"; then echo "$l"; return 0; fi
    done
}

# start_lang file: language of the start template the file is identical to, empty if none.
start_lang() {
    local l
    [ -f "$1" ] || return 0
    for l in $LANGS; do
        if cmp -s "$1" "$TEMPLATES/$l/$(start_name "$l")"; then echo "$l"; return 0; fi
    done
}

# okf_initialised: 0 if the OKF bundle has its root index.
okf_initialised() {
    [ -f "$WORK/OKF/index.md" ]
}
