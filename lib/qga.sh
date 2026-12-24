# lib/qga.sh — functions shared by qga-ps and qga-sh: checks on the VM, script source, start through
# the QEMU guest agent, wait for the end, output and exit code, journal.
# Installed by pin as /usr/local/lib/pve-irpc-nodes/qga.sh (mode 0644) together with either command;
# read with source. QGA_TAG (command name) and QGA_QUIET (0|1) are set by the caller.
# shellcheck shell=bash

qga_die() {
    printf '%s: %s\n' "$QGA_TAG" "$*" >&2
    logger -t "$QGA_TAG" -- "ERROR: $*" 2>/dev/null || true
    exit 125
}

qga_note() {
    [ "${QGA_QUIET:-0}" -eq 1 ] || printf '%s: %s\n' "$QGA_TAG" "$*" >&2
}

qga_log() {
    logger -t "$QGA_TAG" -- "$*" 2>/dev/null || true
}

# qga_require: root, qm and python3.
qga_require() {
    [ "$(id -u)" -eq 0 ] || qga_die "root required"
    command -v qm >/dev/null 2>&1 || qga_die "qm not found: not a Proxmox VE node"
    command -v python3 >/dev/null 2>&1 || qga_die "python3 not found"
}

# qga_check_vm vmid: VM running and guest agent answering.
qga_check_vm() {
    local status
    status=$(qm status "$1" 2>&1) || qga_die "VM $1: $status"
    [ "$status" = "status: running" ] || qga_die "VM $1 is not running ($status)"
    qm agent "$1" ping >/dev/null 2>&1 ||
        qga_die "VM $1: guest agent not responding (agent enabled in the VM options and guest agent service running in the guest?)"
}

# qga_os vmid: operating system id from get-osinfo ("mswindows", "debian", ...), empty if unknown.
qga_os() {
    { timeout 15 qm guest cmd "$1" get-osinfo 2>/dev/null || true; } |
        python3 -I -c 'import json,sys
try: print(json.load(sys.stdin).get("id",""))
except Exception: pass' 2>/dev/null || true
}

# qga_print_result: reads exec-status JSON on stdin; writes out-data to stdout and err-data to stderr
# (CRLF -> LF); exit code: the guest's, 124 if still running, 125 if the JSON is unreadable.
qga_print_result() {
    QGA_TAG=$QGA_TAG python3 -I -c '
import json, os, sys
tag = os.environ["QGA_TAG"]
try:
    d = json.load(sys.stdin)
except Exception as e:
    sys.stderr.write("%s: unreadable guest agent answer: %s\n" % (tag, e)); sys.exit(125)
if not d.get("exited"):
    sys.exit(124)
for key, stream in (("out-data", sys.stdout), ("err-data", sys.stderr)):
    text = d.get(key) or ""
    # PVE decodes the base64 bytes of the agent as Latin-1: restore the UTF-8 text.
    try:
        text = text.encode("latin-1").decode("utf-8")
    except (UnicodeEncodeError, UnicodeDecodeError):
        pass
    stream.write(text.replace("\r\n", "\n"))
    stream.flush()
for key in ("out-truncated", "err-truncated"):
    if d.get(key):
        sys.stderr.write("%s: %s: the guest agent truncated the output\n" % (tag, key))
code = d.get("exitcode")
if code is None:
    code = 128 + int(d.get("signal") or 0) if d.get("signal") else 125
if not 0 <= code <= 255:
    sys.stderr.write("%s: guest exit code %d, outside 0-255: reported as %d\n" % (tag, code, code & 0xFF or 1))
    code = code & 0xFF or 1
sys.exit(code)
'
}

# qga_status_once vmid pid: one exec-status query, result printed if ended; returns the exit code.
qga_status_once() {
    local json rc=0
    json=$(qm guest exec-status "$1" "$2" 2>&1) || qga_die "exec-status for pid $2 failed: $json"
    printf '%s' "$json" | qga_print_result || rc=$?
    return "$rc"
}

# qga_status vmid pid: --status of a process left at the timeout; exits with its code.
qga_status() {
    local rc=0
    qga_status_once "$1" "$2" || rc=$?
    [ "$rc" -ne 124 ] || qga_note "pid $2 still running in VM $1"
    exit "$rc"
}

# qga_read_script have_code code file: sets QGA_SCRIPT from -c, -f or standard input.
qga_read_script() {
    local have_code=$1 code=$2 file=$3
    if [ "$have_code" -eq 1 ]; then
        [ -z "$file" ] || qga_die "-c and -f are alternatives"
        QGA_SCRIPT=$code
    elif [ -n "$file" ]; then
        if [ "$file" = "-" ]; then QGA_SCRIPT=$(cat); else
            [ -r "$file" ] || qga_die "cannot read $file"; QGA_SCRIPT=$(cat -- "$file"); fi
    elif [ ! -t 0 ]; then
        QGA_SCRIPT=$(cat)
    else
        qga_die "no script: use -c, -f or standard input (see $QGA_TAG --help)"
    fi
    [ -n "${QGA_SCRIPT//[[:space:]]/}" ] || qga_die "empty script"
}

# qga_run vmid timeout payload command...: starts the command in the guest with payload as standard
# input, logs start and end (size and SHA-256 prefix of QGA_SCRIPT, never its content), waits up to
# timeout seconds (0: no limit) and exits with the guest's code, or 124 at the timeout.
qga_run() {
    local vmid=$1 timeout=$2 payload=$3 answer pid start delay=0.2 rc bytes sha
    shift 3
    [ "$(printf '%s' "$payload" | wc -c)" -le 1048000 ] || qga_die "script too large for the guest agent input (1 MiB)"
    bytes=$(printf '%s' "$QGA_SCRIPT" | wc -c)
    sha=$(printf '%s' "$QGA_SCRIPT" | sha256sum | cut -c1-16)
    answer=$(printf '%s' "$payload" | qm guest exec "$vmid" --pass-stdin 1 --synchronous 0 -- "$@" 2>&1) ||
        qga_die "guest exec failed: $answer"
    pid=$(printf '%s' "$answer" | python3 -I -c 'import json,sys; print(json.load(sys.stdin)["pid"])' 2>/dev/null) ||
        qga_die "no pid in the guest agent answer: $answer"
    qga_log "vm=$vmid pid=$pid start bytes=$bytes sha256=$sha"
    start=$SECONDS
    while :; do
        rc=0; qga_status_once "$vmid" "$pid" || rc=$?
        if [ "$rc" -ne 124 ]; then
            qga_log "vm=$vmid pid=$pid end exit=$rc seconds=$((SECONDS - start))"
            exit "$rc"
        fi
        if [ "$timeout" -gt 0 ] && [ $((SECONDS - start)) -ge "$timeout" ]; then
            qga_log "vm=$vmid pid=$pid timeout after ${timeout}s, still running"
            qga_note "still running after ${timeout}s: pid $pid in VM $vmid; result with: $QGA_TAG --status $pid $vmid"
            exit 124
        fi
        sleep "$delay"
        case "$delay" in 0.2) delay=0.5 ;; 0.5) delay=1 ;; 1) delay=2 ;; esac
    done
}
