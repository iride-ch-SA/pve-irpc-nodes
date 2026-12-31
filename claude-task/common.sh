# claude-task/common.sh — paths shared by install, check and uninstall. Read with source after
# lib/common.sh.
# shellcheck shell=bash
# shellcheck disable=SC2034 # variables used by the scripts that load this file

S="$PIN_SYSROOT"
SCRIPT_SRC="$PIN_TOOL_DIR/claude-task"
SCRIPT_DST="$S/usr/local/sbin/claude-task"
WIZARD_SRC="$PIN_TOOL_DIR/claude-task-new"
WIZARD_DST="$S/usr/local/sbin/claude-task-new"
SHARE_DST="$S/usr/local/share/claude-task"
SHARE_FILES="prompt.md assist-prompt.md readonly-commands denied-commands"
UNIT_DIR="$S/etc/systemd/system"
UNIT_FILES="claude-task-check.service claude-task-check.timer"
DEFAULTS_SRC="$PIN_TOOL_DIR/defaults"
DEFAULTS_DST="$S/etc/default/claude-task"
TASKS="$S/root/claude/TASKS"
TASK_DIRS="$TASKS $TASKS/scripts $TASKS/runs"
STATE="$S/var/lib/claude-task"

# installed_files: destinations of the shared files and of the units, one per line.
installed_files() {
    local n
    for n in $SHARE_FILES; do echo "$SHARE_DST/$n"; done
    for n in $UNIT_FILES; do echo "$UNIT_DIR/$n"; done
}

# registered_tasks: ids of the tasks registered (state files), one per line.
registered_tasks() {
    [ -d "$STATE" ] || return 0
    find "$STATE" -maxdepth 1 -name '*.json' -printf '%f\n' | sed 's/\.json$//' | sort
}

# check_timer_active: 0 if the check timer is enabled and active (always 1 in a sandbox).
check_timer_active() {
    [ -z "$S" ] && systemctl is-enabled --quiet claude-task-check.timer && systemctl is-active --quiet claude-task-check.timer
}
