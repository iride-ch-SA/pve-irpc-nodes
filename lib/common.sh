# lib/common.sh — functions shared by pin and the tool scripts.
# Read with source: no set -e here, the loading script sets it.
# shellcheck shell=bash

PIN_LOG_TAG="pin"
: "${PIN_DRY_RUN:=0}"
: "${PIN_YES:=0}"

# Root of system paths. Empty on the node; set only for sandbox tests.
: "${PIN_SYSROOT:=}"

# journal message: to the system journal with tag pin; skipped in sandbox tests (PIN_SYSROOT set),
# so that tests do not leave entries that look like actions on the node.
journal() {
    [ -z "$PIN_SYSROOT" ] || return 0
    command -v logger >/dev/null 2>&1 && logger -t "$PIN_LOG_TAG" -- "$*" 2>/dev/null
    return 0
}

log() {
    printf '%s\n' "$*"
    journal "$*"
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

# require_platform "list": 2 if no platform of this host matches the list (TOOL_PLATFORMS format).
# An empty list accepts any host.
require_platform() {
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
    if [ "$PIN_DRY_RUN" = "1" ]; then
        printf '[dry-run] backup %s -> %s\n' "$src" "$dst"
        return 0
    fi
    mkdir -p "$(dirname "$dst")"
    cp -a "$src" "$dst"
    log "backup $src -> $dst"
}

# show_diff current proposed: unified diff; 0 if identical, 1 if different.
show_diff() {
    local cur=$1 new=$2
    if [ -e "$cur" ]; then
        diff -u --label "$cur" --label "$cur (proposed)" "$cur" "$new" && return 0
    else
        diff -u --label "(missing)" --label "$cur (proposed)" /dev/null "$new" && return 0
    fi
    return 1
}

# install_file source destination mode: atomic installation, root:root, only if changed.
# 0 if installed or already identical.
install_file() {
    local src=$1 dst=$2 mode=$3 tmp
    if [ -f "$dst" ] && cmp -s "$src" "$dst" && [ "$(file_mode "$dst")" = "$mode" ]; then
        return 0
    fi
    if [ "$PIN_DRY_RUN" = "1" ]; then
        printf '[dry-run] install -m %s %s -> %s\n' "$mode" "$src" "$dst"
        return 0
    fi
    mkdir -p "$(dirname "$dst")"
    tmp=$(mktemp "$(dirname "$dst")/.pin.XXXXXX")
    cat "$src" > "$tmp"
    chmod "$mode" "$tmp"
    [ -n "$PIN_SYSROOT" ] || chown root:root "$tmp"
    mv -f "$tmp" "$dst"
    log "installed $dst ($mode)"
}

# replace_file destination new_content: atomic replacement keeping mode and owner.
replace_file() {
    local dst=$1 new=$2 tmp
    if [ "$PIN_DRY_RUN" = "1" ]; then
        printf '[dry-run] replace %s\n' "$dst"
        return 0
    fi
    tmp=$(mktemp "$(dirname "$dst")/.pin.XXXXXX")
    cat "$new" > "$tmp"
    chmod "$(file_mode "$dst")" "$tmp"
    [ -n "$PIN_SYSROOT" ] || chown --reference="$dst" "$tmp"
    mv -f "$tmp" "$dst"
    log "updated $dst"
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
    if [ -n "$PIN_SYSROOT" ]; then
        echo "[sandbox] apt-get update not called"
        return 0
    fi
    if [ "$PIN_DRY_RUN" = "1" ]; then
        echo "[dry-run] apt-get update"
        return 0
    fi
    apt-get update || warn "apt-get update ended with an error: continuing with the lists available"
}

# apt_missing packages...: prints the packages that are not installed.
apt_missing() {
    local p
    for p in "$@"; do
        apt_installed "$p" || echo "$p"
    done
    return 0
}

# apt_install_plan out packages...: simulates apt-get install --no-install-recommends, prints the
# Inst/Remv lines. 1 if APT fails or a package has no candidate, 2 if APT would remove anything.
apt_install_plan() {
    local out=$1 p removed; shift
    for p in "$@"; do
        [ -n "$(apt_candidate "$p")" ] || {
            err "no installation candidate for $p: rerun with --update-lists, or check the APT repositories"
            return 1
        }
    done
    if [ -n "$PIN_SYSROOT" ]; then
        echo "[sandbox] APT not called" > "$out"
        cat "$out"
        return 0
    fi
    apt-get -s install --no-install-recommends "$@" > "$out" 2>&1 || { cat "$out" >&2; return 1; }
    grep -E '^(Inst|Remv|Purg) ' "$out" || true
    removed=$(grep -E '^(Remv|Purg) ' "$out" | awk '{ print $2 }' || true)
    if [ -n "$removed" ]; then
        err "APT would remove: $(echo "$removed" | tr '\n' ' ')- aborted"
        return 2
    fi
}

# apt_install packages...: installs without recommended packages (marker files in a sandbox).
apt_install() {
    local p
    if [ -n "$PIN_SYSROOT" ]; then
        mkdir -p "$PIN_SANDBOX_PKG_DIR"
        for p in "$@"; do echo "0.0.0-sandbox" > "$PIN_SANDBOX_PKG_DIR/$p"; done
        log "[sandbox] installed: $*"
        return 0
    fi
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "$@"
    log "installed packages: $*"
}
