# mail-relay/common.sh — paths and functions shared by install, check and uninstall.
# Read with source after lib/common.sh.
# shellcheck shell=bash
# shellcheck disable=SC2034 # variables used by the scripts that load this file

S="$PIN_SYSROOT"
CMD_SRC="$PIN_TOOL_DIR/mail-relay"
CMD_DST="$S/usr/local/sbin/mail-relay"
PROVIDERS_DIR="$PIN_TOOL_DIR/providers"

PF_DIR="$S/etc/postfix"
MAIN_CF="$PF_DIR/main.cf"
# Files of the tool, under the Postfix configuration. Paths written into main.cf are the node paths.
RELAY_SUB=/etc/postfix/mail-relay
RELAY_DIR="$S$RELAY_SUB"
SASL_FILE="$RELAY_DIR/sasl_passwd"
CANON_FILE="$RELAY_DIR/sender_canonical"
HEADER_FILE="$RELAY_DIR/header_checks"
CONF="$S/etc/default/mail-relay"
# Values the managed parameters had before the first installation, restored by uninstall.
PREV="$S/var/lib/pve-irpc-nodes/mail-relay/previous-main.cf"

MANAGED_KEYS="relayhost smtp_sasl_auth_enable smtp_sasl_password_maps smtp_sasl_security_options
smtp_sasl_tls_security_options smtp_tls_security_level smtp_tls_CAfile smtp_tls_wrappermode
sender_canonical_maps sender_canonical_classes smtp_header_checks"
CA_FILE=/etc/ssl/certs/ca-certificates.crt

# pc args...: postconf on the Postfix configuration of the node (or of the sandbox).
pc() {
    postconf -c "$PF_DIR" "$@"
}

# db_type: database type Postfix uses for indexed tables (hash on Debian).
db_type() {
    local t
    t=$(pc -h default_database_type 2>/dev/null || true)
    echo "${t:-hash}"
}

# db_file: indexed file postmap builds from the password table.
db_file() {
    case "$(db_type)" in
        lmdb) echo "$SASL_FILE.lmdb" ;;
        cdb) echo "$SASL_FILE.cdb" ;;
        *) echo "$SASL_FILE.db" ;;
    esac
}

# load_conf: MAIL_RELAY_* from /etc/default/mail-relay, if present.
load_conf() {
    MAIL_RELAY_PROVIDER="" MAIL_RELAY_SERVER="" MAIL_RELAY_PORT="" MAIL_RELAY_ADDRESS=""
    MAIL_RELAY_FROM_NAME="" MAIL_RELAY_SPF_INCLUDE=""
    # shellcheck source=/dev/null
    [ ! -r "$CONF" ] || . "$CONF"
}

# desired_params: "key=value" lines of main.cf for the configuration in MAIL_RELAY_*.
desired_params() {
    local wrapper=no
    [ "$MAIL_RELAY_PORT" != 465 ] || wrapper=yes
    cat <<EOF
relayhost=[$MAIL_RELAY_SERVER]:$MAIL_RELAY_PORT
smtp_sasl_auth_enable=yes
smtp_sasl_password_maps=$(db_type):$RELAY_SUB/sasl_passwd
smtp_sasl_security_options=noanonymous
smtp_sasl_tls_security_options=noanonymous
smtp_tls_security_level=secure
smtp_tls_CAfile=$CA_FILE
smtp_tls_wrappermode=$wrapper
sender_canonical_maps=regexp:$RELAY_SUB/sender_canonical
sender_canonical_classes=envelope_sender
smtp_header_checks=regexp:$RELAY_SUB/header_checks
EOF
}

# write_canonical out: every envelope sender becomes the authenticated address.
write_canonical() {
    {
        echo "# Written by pin install mail-relay: every envelope sender becomes the authenticated address."
        printf '/.+/ %s\n' "$MAIL_RELAY_ADDRESS"
    } > "$1"
}

# write_header_checks out: the From header of every message relayed becomes the authenticated
# address, with the host name (or --from-name) as display name, so that hosts can be told apart.
write_header_checks() {
    {
        echo "# Written by pin install mail-relay: From header of every relayed message."
        printf '/^From:/ REPLACE From: "%s" <%s>\n' "$MAIL_RELAY_FROM_NAME" "$MAIL_RELAY_ADDRESS"
    } > "$1"
}

# write_conf out: /etc/default/mail-relay (no secrets).
write_conf() {
    {
        echo "# /etc/default/mail-relay — written by pin install mail-relay. Read with source. No secrets here:"
        echo "# the password is only in $RELAY_SUB/sasl_passwd (mode 0600)."
        printf 'MAIL_RELAY_PROVIDER=%q\n' "$MAIL_RELAY_PROVIDER"
        printf 'MAIL_RELAY_SERVER=%q\n' "$MAIL_RELAY_SERVER"
        printf 'MAIL_RELAY_PORT=%q\n' "$MAIL_RELAY_PORT"
        printf 'MAIL_RELAY_ADDRESS=%q\n' "$MAIL_RELAY_ADDRESS"
        printf 'MAIL_RELAY_FROM_NAME=%q\n' "$MAIL_RELAY_FROM_NAME"
        printf 'MAIL_RELAY_SPF_INCLUDE=%q\n' "$MAIL_RELAY_SPF_INCLUDE"
    } > "$1"
}

# sasl_key: key of the password table, as Postfix looks it up for the relayhost.
sasl_key() {
    printf '[%s]:%s' "$MAIL_RELAY_SERVER" "$MAIL_RELAY_PORT"
}

# sasl_user: user name recorded in the password table for the current relayhost, empty if none.
# The password itself is never read out of the file.
sasl_user() {
    [ -r "$SASL_FILE" ] || return 0
    awk -v k="$(sasl_key)" '$1 == k { u = $2; sub(/:.*/, "", u); print u; exit }' "$SASL_FILE"
}

# alias_problems: one line "no-index|no-source <type>:<file>" for each alias database of main.cf that
# Postfix cannot open. Until it can, every message for a local user (root: cron, smartd, zed) is
# deferred and returned after five days, before /root/.forward is even read.
alias_problems() {
    local e type file ext
    for e in $(pc -h alias_database 2>/dev/null | tr ',' ' '); do
        type=${e%%:*} file=${e#*:}
        case "$type" in hash|btree) ext=db ;; lmdb|cdb) ext=$type ;; *) continue ;; esac
        [ ! -f "$S$file.$ext" ] || continue
        if [ -f "$S$file" ]; then echo "no-index $e"; else echo "no-source $e"; fi
    done
}

# postfix_running: 0 if Postfix runs on the node (always 1 in a sandbox).
postfix_running() {
    [ -z "$S" ] && postfix status >/dev/null 2>&1
}

# valid_address text: 0 for a plain mailbox address.
valid_address() {
    [[ $1 =~ ^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$ ]]
}
