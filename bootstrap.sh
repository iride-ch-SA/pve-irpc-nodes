#!/usr/bin/env bash
# bootstrap.sh — installs git if missing, clones pve-irpc-nodes into /opt and installs pin.
# The repository may require authentication: with SSH, pass --repo git@github.com:<owner>/pve-irpc-nodes.git
# and make sure the node key is authorised (e.g. a read-only deploy key).
# Self-contained: it does not load lib/common.sh, because it runs before the clone exists.
#
#   bash bootstrap.sh [--repo <url>] [--ref <tag|branch>]
#
# Repository: --repo, otherwise PIN_REPO_URL, otherwise the default repository.
set -euo pipefail

PIN_DEFAULT_REPO="https://github.com/iride-ch-SA/pve-irpc-nodes.git"
PIN_DIR="/opt/pve-irpc-nodes"
PIN_LINK="/usr/local/sbin/pin"

repo="${PIN_REPO_URL:-}"
ref=""

log() { printf '%s\n' "$*"; logger -t pin -- "bootstrap: $*" 2>/dev/null || true; }
die() { printf 'ERROR: %s\n' "$2" >&2; logger -t pin -- "bootstrap: ERROR: $2" 2>/dev/null || true; exit "$1"; }

while [ $# -gt 0 ]; do
    case "$1" in
        --repo) repo=${2:-}; shift 2 ;;
        --repo=*) repo=${1#--repo=}; shift ;;
        --ref) ref=${2:-}; shift 2 ;;
        --ref=*) ref=${1#--ref=}; shift ;;
        -h|--help) sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) die 2 "unknown option: $1" ;;
    esac
done
explicit_repo=${repo:+1}
: "${repo:=$PIN_DEFAULT_REPO}"

[ "$(id -u)" -eq 0 ] || die 2 "root required"
is_proxmox() {
    local p
    for p in pve-manager proxmox-backup-server; do
        dpkg-query -W -f='${db:Status-Abbrev}\n' "$p" 2>/dev/null | grep -q '^ii' && return 0
    done
    return 1
}
is_proxmox || die 2 "neither pve-manager nor proxmox-backup-server installed: not a Proxmox VE or Proxmox Backup Server host"

# git: only if missing. apt-get update may fail because of the pve-enterprise or pbs-enterprise
# repository without a subscription (401) even when the Debian repositories answer: the error is tolerated, what counts
# is the result of apt-get install. The repository configuration is left untouched.
if ! command -v git >/dev/null 2>&1; then
    log "git not found: installing it"
    out=$(mktemp)
    apt-get -q update > "$out" 2>&1 || log "apt-get update reported errors (normal for an enterprise repository without subscription): continuing"
    DEBIAN_FRONTEND=noninteractive apt-get install -y -q git > "$out" 2>&1 || { tail -n 15 "$out" >&2; rm -f "$out"; die 1 "git installation failed"; }
    rm -f "$out"
fi

same_repo() {
    local origin
    origin=$(git -C "$PIN_DIR" remote get-url origin 2>/dev/null) || return 1
    if [ -n "$explicit_repo" ]; then
        [ "${origin%.git}" = "${repo%.git}" ]
    else
        case "${origin%.git}" in */pve-irpc-nodes) return 0 ;; *) return 1 ;; esac
    fi
}

link_pin() {
    if [ "$(readlink "$PIN_LINK" 2>/dev/null)" != "$PIN_DIR/pin" ]; then
        ln -sfn "$PIN_DIR/pin" "$PIN_LINK"
        log "symlink $PIN_LINK -> $PIN_DIR/pin"
    fi
}

if [ -e "$PIN_DIR" ]; then
    if [ -d "$PIN_DIR/.git" ] && same_repo; then
        link_pin
        log "$PIN_DIR is already a clone of $(git -C "$PIN_DIR" remote get-url origin): no new clone"
        log "to update it: pin update"
        exit 0
    fi
    die 2 "$PIN_DIR exists and is not a clone of $repo: remove it or pass --repo"
fi

log "cloning $repo into $PIN_DIR"
GIT_TERMINAL_PROMPT=0 git clone --quiet "$repo" "$PIN_DIR" ||
    die 1 "clone of $repo failed (authentication required? use an SSH URL with an authorised key)"

if [ -z "$ref" ]; then
    ref=$(git -C "$PIN_DIR" tag -l 'v[0-9]*.[0-9]*.[0-9]*' --sort=-v:refname | head -n1)
fi
if [ -n "$ref" ]; then
    if git -C "$PIN_DIR" rev-parse -q --verify "refs/remotes/origin/$ref^{commit}" >/dev/null; then
        git -C "$PIN_DIR" checkout --quiet --detach "origin/$ref"
    else
        git -C "$PIN_DIR" checkout --quiet --detach "refs/tags/$ref" || die 1 "unknown ref: $ref"
    fi
    log "clone checked out at $ref"
else
    log "no vX.Y.Z tag: the clone stays on the default branch"
fi

link_pin
log "ready: pin list"
