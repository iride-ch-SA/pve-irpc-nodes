# lib/common.sh — functions shared by pin and the tool scripts.
# Read with source: no set -e here, the loading script sets it.
# shellcheck shell=bash

PIN_LOG_TAG="pin"
: "${PIN_DRY_RUN:=0}"
: "${PIN_YES:=0}"
# 1: install and uninstall show the unified diff of every file they change (pin --diff).
: "${PIN_DIFF:=0}"

# Root of system paths. Empty on the node; set only for sandbox tests.
: "${PIN_SYSROOT:=}"

# journal message: to the system journal with tag pin; skipped in sandbox tests (PIN_SYSROOT set),
# so that tests do not leave entries that look like actions on the node.
journal() {
    [ -z "$PIN_SYSROOT" ] || return 0
    command -v logger >/dev/null 2>&1 && logger -t "$PIN_LOG_TAG" -- "$*" 2>/dev/null
    return 0
}

# Output. The operator reads a short plan, one confirmation and one result line; details (paths of
# backups, single files written, sizes, checksums) go to the journal only, with note.
log() {
    printf '%s\n' "$*"
    journal "$*"
}

# note message: to the journal only.
note() {
    journal "$*"
}

# item text: one line of a plan, indented, on screen only.
item() {
    printf '  %s\n' "$*"
}

# tool_version: TOOL_VERSION of the tool being run (PIN_TOOL_DIR).
tool_version() {
    # shellcheck source=/dev/null
    (TOOL_VERSION=""; . "$PIN_TOOL_DIR/tool.conf"; echo "$TOOL_VERSION")
}

# shown path: the path without the sandbox prefix, as it is on the node.
shown() {
    printf '%s\n' "${1#"$PIN_SYSROOT"}"
}

# quietly cmd args...: runs the command with its output in a temporary file; on failure prints the
# last lines of that output. Return code of the command.
quietly() {
    local out rc=0
    out=$(mktemp)
    "$@" > "$out" 2>&1 || rc=$?
    if [ "$rc" -ne 0 ]; then
        tail -n 15 "$out" | sed 's/^/  | /' >&2
    fi
    rm -f "$out"
    return "$rc"
}

warn() {
    printf 'WARNING: %s\n' "$*" >&2
    journal "WARNING: $*"
}

err() {
    printf 'ERROR: %s\n' "$*" >&2
    journal "ERROR: $*"
}

require_root() {
    [ -n "$PIN_SYSROOT" ] && return 0
    [ "$(id -u)" -eq 0 ] || { err "root required"; return 2; }
}

# Platforms. A tool declares in tool.conf TOOL_PLATFORMS, a list of <platform>[:<major>]:
#   pve  Proxmox VE (package pve-manager)
#   pbs  Proxmox Backup Server (package proxmox-backup-server)
# A host can be both (Proxmox Backup Server installed on a Proxmox VE node).

# pkg_major package: major version of an installed Debian package, empty if not installed.
pkg_major() {
    { dpkg-query -W -f='${db:Status-Abbrev} ${Version}\n' "$1" 2>/dev/null || true; } |
        awk '$1 == "ii" { split($2, v, "."); print v[1] }'
}

# platforms: platforms of this host, one "<platform> <major>" per line, nothing if none.
platforms() {
    local m
    m=$(pkg_major pve-manager); [ -z "$m" ] || echo "pve $m"
    m=$(pkg_major proxmox-backup-server); [ -z "$m" ] || echo "pbs $m"
    return 0
}

# platform_label name: readable name of a platform.
platform_label() {
    case "$1" in
        pve) echo "Proxmox VE" ;;
        pbs) echo "Proxmox Backup Server" ;;
        *) echo "$1" ;;
    esac
}

# platform_matches "list": 0 if a platform of this host matches the list (TOOL_PLATFORMS format).
# An empty list accepts any host.
platform_matches() {
    local want=$1 have entry p m hp hm
    [ -n "$want" ] || return 0
    have=$(platforms)
    for entry in $want; do
        p=${entry%%:*}
        m=""; [ "$entry" = "$p" ] || m=${entry#*:}
        while read -r hp hm; do
            [ -n "$hp" ] || continue
            if [ "$hp" = "$p" ] && { [ -z "$m" ] || [ "$hm" = "$m" ]; }; then return 0; fi
        done <<< "$have"
    done
    return 1
}

# require_platform "list": 2, with the reason, if no platform of this host matches the list.
require_platform() {
    local want=$1 have hp hm
    platform_matches "$want" && return 0
    have=$(platforms)
    if [ -z "$have" ]; then
        err "not a Proxmox host (neither pve-manager nor proxmox-backup-server installed)"
    else
        err "host: $(while read -r hp hm; do printf '%s %s; ' "$(platform_label "$hp")" "$hm"; done <<< "$have")required: $want"
    fi
    return 2
}

# confirm "question": 0 if confirmed. With PIN_YES=1 confirms without asking;
# without a terminal and without PIN_YES it refuses.
confirm() {
    local answer
    [ "$PIN_YES" = "1" ] && return 0
    [ -t 0 ] || { warn "no terminal to confirm: use --yes"; return 1; }
    printf '%s [y/N] ' "$1"
    read -r answer || return 1
    case "$answer" in
        y|Y|yes|YES) return 0 ;;
        *) return 1 ;;
    esac
}

# run cmd args...: in dry-run prints the command, otherwise runs it.
run() {
    if [ "$PIN_DRY_RUN" = "1" ]; then
        printf '[dry-run] %s\n' "$*"
        return 0
    fi
    "$@"
}

# backup_file /path: copies under PIN_BACKUP_DIR preserving path and permissions.
backup_file() {
    local src=$1 rel dst
    [ -e "$src" ] || return 0
    [ -n "${PIN_BACKUP_DIR:-}" ] || { err "PIN_BACKUP_DIR not set"; return 1; }
    rel=${src#"$PIN_SYSROOT"}
    dst="${PIN_BACKUP_DIR%/}/${rel#/}"
    [ "$PIN_DRY_RUN" != "1" ] || return 0
    mkdir -p "$(dirname "$dst")"
    cp -a "$src" "$dst"
    note "backup $src -> $dst"
}

# show_diff current proposed: 0 if identical, 1 if different or missing. The unified diff is printed
# only with PIN_DIFF=1.
show_diff() {
    local cur=$1 new=$2
    [ -e "$cur" ] && cmp -s "$cur" "$new" && return 0
    if [ "$PIN_DIFF" = "1" ]; then
        if [ -e "$cur" ]; then
            diff -u --label "$(shown "$cur")" --label "$(shown "$cur") (proposed)" "$cur" "$new" || true
        else
            diff -u --label "(missing)" --label "$(shown "$cur") (proposed)" /dev/null "$new" || true
        fi
    fi
    return 1
}

# plan_file destination source [label]: if the destination is missing or differs, prints a plan line
# ("new" or "update", then the label, by default the path) and returns 1; otherwise 0, silently.
plan_file() {
    local dst=$1 src=$2 label=${3:-$(shown "$1")}
    [ -e "$dst" ] && cmp -s "$dst" "$src" && return 0
    if [ -e "$dst" ]; then item "update  $label"; else item "new     $label"; fi
    show_diff "$dst" "$src" || true
    return 1
}

# backup_where: " (backup: <folder>)" if this run saved files, empty otherwise.
backup_where() {
    [ ! -d "${PIN_BACKUP_DIR:-/nonexistent}" ] || printf ' (backup: %s)' "$(shown "$PIN_BACKUP_DIR")"
}

# install_file source destination mode: atomic installation, root:root, only if changed.
# 0 if installed or already identical.
install_file() {
    local src=$1 dst=$2 mode=$3 tmp
    if [ -f "$dst" ] && cmp -s "$src" "$dst" && [ "$(file_mode "$dst")" = "$mode" ]; then
        return 0
    fi
    [ "$PIN_DRY_RUN" != "1" ] || return 0
    mkdir -p "$(dirname "$dst")"
    tmp=$(mktemp "$(dirname "$dst")/.pin.XXXXXX")
    cat "$src" > "$tmp"
    chmod "$mode" "$tmp"
    [ -n "$PIN_SYSROOT" ] || chown root:root "$tmp"
    mv -f "$tmp" "$dst"
    note "installed $dst ($mode)"
}

# replace_file destination new_content: atomic replacement keeping mode and owner.
replace_file() {
    local dst=$1 new=$2 tmp
    [ "$PIN_DRY_RUN" != "1" ] || return 0
    tmp=$(mktemp "$(dirname "$dst")/.pin.XXXXXX")
    cat "$new" > "$tmp"
    chmod "$(file_mode "$dst")" "$tmp"
    [ -n "$PIN_SYSROOT" ] || chown --reference="$dst" "$tmp"
    mv -f "$tmp" "$dst"
    note "updated $dst"
}

# file_mode path: four-digit octal mode (0644).
file_mode() {
    local m
    m=$(stat -c '%a' "$1" 2>/dev/null || stat -f '%Lp' "$1")
    printf '%04d\n' "$m"
}

# file_owner path: user:group.
file_owner() {
    stat -c '%U:%G' "$1" 2>/dev/null || stat -f '%Su:%Sg' "$1"
}

# --- Dependencies -------------------------------------------------------------------------------
# A tool declares the Debian packages it needs in TOOL_DEPENDS_APT and may provide an executable
# <tool>/deps for anything else (see README, "Tool contract"). pin checks both before install and,
# with the operator's confirmation, installs what is missing; if they are not installed, the tool is
# not installed either. Sandbox tests (PIN_SYSROOT set) never call APT: an installed package is a
# marker file.

PIN_SANDBOX_PKG_DIR="${PIN_SYSROOT}/var/lib/pve-irpc-nodes/sandbox-packages"

# apt_installed package: 0 if installed (dpkg status ii).
apt_installed() {
    if [ -n "$PIN_SYSROOT" ]; then
        [ -f "$PIN_SANDBOX_PKG_DIR/$1" ]
        return
    fi
    { dpkg-query -W -f='${db:Status-Abbrev}\n' "$1" 2>/dev/null || true; } | grep -q '^ii'
}

# apt_candidate package: version APT would install, empty if none.
apt_candidate() {
    if [ -n "$PIN_SYSROOT" ]; then
        echo "0.0.0-sandbox"
        return 0
    fi
    { apt-cache policy "$1" 2>/dev/null || true; } | awk '/Candidate:/ { if ($2 != "(none)") print $2 }'
}

# apt_update_lists: apt-get update, tolerating errors from repositories that need a subscription
# (pve-enterprise, pbs-enterprise answer 401 without one) while the Debian repositories answer.
apt_update_lists() {
    local out
    if [ -n "$PIN_SYSROOT" ] || [ "$PIN_DRY_RUN" = "1" ]; then
        echo "APT lists: not updated (${PIN_SYSROOT:+sandbox}${PIN_SYSROOT:-dry-run})"
        return 0
    fi
    echo "Updating the APT lists..."
    out=$(mktemp)
    if ! apt-get -q update > "$out" 2>&1; then
        warn "apt-get update reported errors (normal for an enterprise repository without subscription): continuing with the lists available"
        grep -E '^(E|Err):' "$out" | head -n 5 | while read -r l; do note "apt-get update: $l"; done
    fi
    rm -f "$out"
}

# apt_missing packages...: prints the packages that are not installed.
apt_missing() {
    local p
    for p in "$@"; do
        apt_installed "$p" || echo "$p"
    done
    return 0
}

# apt_install_plan out packages...: simulates apt-get install --no-install-recommends. Prints a plan
# line only if APT would install more than the packages asked for. 1 if APT fails or a package has no
# candidate, 2 if APT would remove anything.
apt_install_plan() {
    local out=$1 p removed extra; shift
    for p in "$@"; do
        [ -n "$(apt_candidate "$p")" ] || {
            err "no installation candidate for $p: rerun with --update-lists, or check the APT repositories"
            return 1
        }
    done
    if [ -n "$PIN_SYSROOT" ]; then
        : > "$out"
        return 0
    fi
    apt-get -s install --no-install-recommends "$@" > "$out" 2>&1 || {
        err "APT cannot install $*:"
        grep -E '^(E:| )' "$out" | head -n 10 | sed 's/^/  | /' >&2
        return 1
    }
    removed=$(awk '/^(Remv|Purg) / { printf "%s ", $2 }' "$out")
    if [ -n "$removed" ]; then
        err "APT would remove: ${removed}- aborted"
        return 2
    fi
    extra=$(awk -v asked=" $* " '/^Inst / && index(asked, " " $2 " ") == 0 { printf "%s ", $2 }' "$out")
    [ -z "$extra" ] || item "also installed by APT: ${extra% }"
}

# apt_install packages...: installs without recommended packages (marker files in a sandbox).
apt_install() {
    local p
    if [ -n "$PIN_SYSROOT" ]; then
        mkdir -p "$PIN_SANDBOX_PKG_DIR"
        for p in "$@"; do echo "0.0.0-sandbox" > "$PIN_SANDBOX_PKG_DIR/$p"; done
        note "[sandbox] installed: $*"
        return 0
    fi
    DEBIAN_FRONTEND=noninteractive quietly apt-get install -y -q --no-install-recommends "$@" || return 1
    note "installed packages: $*"
}
