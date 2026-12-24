# qga-ps/common.sh — paths shared by install, check and uninstall of qga-ps and qga-sh (qga-sh uses
# these files through symlinks). Read with source after lib/common.sh.
# shellcheck shell=bash
# shellcheck disable=SC2034 # variables used by the scripts that load this file

S="$PIN_SYSROOT"
NAME=$(basename "$PIN_TOOL_DIR")
SCRIPT_SRC="$PIN_TOOL_DIR/$NAME"
SCRIPT_DST="$S/usr/local/sbin/$NAME"
# Library shared by qga-ps and qga-sh: installed with either, removed with the last one.
LIB_SRC="$PIN_ROOT/lib/qga.sh"
LIB_DST="$S/usr/local/lib/pve-irpc-nodes/qga.sh"
case "$NAME" in qga-ps) OTHER=qga-sh ;; *) OTHER=qga-ps ;; esac
OTHER_DST="$S/usr/local/sbin/$OTHER"
# Commands needed on the node.
NEEDED="qm python3 base64 sha256sum logger"
[ "$NAME" != qga-ps ] || NEEDED="$NEEDED iconv"
