# glow/common.sh — package handling shared by install, check and uninstall.
# Read with source after lib/common.sh.
# shellcheck shell=bash
# shellcheck disable=SC2034 # variables used by the scripts that load this file

S="$PIN_SYSROOT"
PKG=glow
# Sandbox tests (PIN_SYSROOT set) never call APT: the package state is a marker file.
SANDBOX_MARK="$S/var/lib/pve-irpc-nodes/sandbox-packages/$PKG"

# pkg_version: installed version, empty if not installed.
pkg_version() {
    if [ -n "$S" ]; then
        [ -f "$SANDBOX_MARK" ] && cat "$SANDBOX_MARK"
        return 0
    fi
    # dpkg-query fails when the package is unknown: not an error here.
    { dpkg-query -W -f='${db:Status-Abbrev} ${Version}\n' "$PKG" 2>/dev/null || true; } |
        awk '$1 == "ii" { print $2 }'
}

# pkg_status: dpkg status abbreviation (ii, rc, iU, ...), empty if unknown.
pkg_status() {
    if [ -n "$S" ]; then
        [ -f "$SANDBOX_MARK" ] && echo ii
        return 0
    fi
    { dpkg-query -W -f='${db:Status-Abbrev}\n' "$PKG" 2>/dev/null || true; } | tr -d ' '
}

# pkg_candidate: version APT would install, empty if none.
pkg_candidate() {
    if [ -n "$S" ]; then
        echo "0.0.0-sandbox"
        return 0
    fi
    { apt-cache policy "$PKG" 2>/dev/null || true; } | awk '/Candidate:/ { if ($2 != "(none)") print $2 }'
}

# apt_plan action out: APT simulation (install|remove) into out; prints a plan line only for packages
# APT would install besides glow.
# Returns 2 if the plan removes any package other than $PKG.
apt_plan() {
    local action=$1 out=$2 others
    local extra
    if [ -n "$S" ]; then
        : > "$out"
        return 0
    fi
    if [ "$action" = install ]; then
        apt-get -s install --no-install-recommends "$PKG" > "$out" 2>&1 || { tail -n 10 "$out" | sed 's/^/  | /' >&2; return 1; }
    else
        apt-get -s purge "$PKG" > "$out" 2>&1 || { tail -n 10 "$out" | sed 's/^/  | /' >&2; return 1; }
    fi
    extra=$(awk -v p="$PKG" '/^Inst / && $2 != p { printf "%s ", $2 }' "$out")
    [ -z "$extra" ] || item "also installed by APT: ${extra% }"
    others=$(grep -E '^(Remv|Purg) ' "$out" | awk '{ print $2 }' | grep -vx "$PKG" || true)
    if [ -n "$others" ]; then
        err "APT would also remove: $(echo "$others" | tr '\n' ' ')— aborted"
        return 2
    fi
}
