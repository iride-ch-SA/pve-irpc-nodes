# qga-ps/common.sh — paths shared by install, check and uninstall.
# Read with source after lib/common.sh.
# shellcheck shell=bash
# shellcheck disable=SC2034 # variables used by the scripts that load this file

S="$PIN_SYSROOT"
SCRIPT_SRC="$PIN_TOOL_DIR/qga-ps"
SCRIPT_DST="$S/usr/local/sbin/qga-ps"
