# nas-access/common.sh — paths shared by install, check and uninstall.
# Read with source after lib/common.sh.
# shellcheck shell=bash
# shellcheck disable=SC2034 # variables used by the scripts that load this file

S="$PIN_SYSROOT"
CMD_SRC="$PIN_TOOL_DIR/nas-access"
CMD_DST="$S/usr/local/sbin/nas-access"
# Written by "nas-access setup", never by pin install.
CONF_DIR="$S/etc/nas-access"
KEY="$CONF_DIR/key"
STATE_DIR="$S/var/lib/nas-access"
