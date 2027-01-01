#!/usr/bin/env bash
# pin-install-all-tests.sh — tests of pin install --all: a copy of this working copy, everything under
# PIN_SYSROOT, the platform of the host given by a fake dpkg-query. Touches nothing on the system.
# Run from anywhere: bash tests/pin-install-all-tests.sh
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
export GIT_CONFIG_GLOBAL="$t/gitconfig" FAKE_PLATFORM="" PATH="$t/bin:$PATH"
unset PIN_YES PIN_DRY_RUN PIN_DIFF PIN_UPDATE_LISTS
git config --global user.name test; git config --global user.email test@example.invalid
mkdir -p "$t/clone" "$t/bin"
cat > "$t/bin/dpkg-query" <<'EOF'
#!/bin/sh
# FAKE_PLATFORM: "<package> <version>", empty for a host that is not Proxmox.
for p in "$@"; do :; done
[ -n "$FAKE_PLATFORM" ] && [ "$p" = "${FAKE_PLATFORM% *}" ] && echo "ii  ${FAKE_PLATFORM#* }"
EOF
chmod 0755 "$t/bin/dpkg-query"
(cd "$root" && git ls-files -co --exclude-standard -z | tar --null -T - -cf -) | tar -xf - -C "$t/clone"
C="$t/clone"
git -C "$C" init -q && git -C "$C" add -A && git -C "$C" commit -qm start
pass=0 fail=0

expect() { # expect name want-code regex: on the last pin run
    if [ "$rc" -eq "$2" ] && printf '%s' "$out" | grep -Eq -- "$3"; then
        pass=$((pass + 1)); echo "ok    $1"
    else
        fail=$((fail + 1)); echo "FAIL  $1: code $rc (want $2)"; printf '%s\n' "$out" | sed 's/^/      /'
    fi
}
absent() { # absent name regex: not in the output of the last pin run
    if printf '%s' "$out" | grep -Eq -- "$2"; then
        fail=$((fail + 1)); echo "FAIL  $1"; printf '%s\n' "$out" | sed 's/^/      /'
    else pass=$((pass + 1)); echo "ok    $1"; fi
}
pin() { out=$("$C/pin" "$@" 2>&1 </dev/null); rc=$?; }
node() { # node name: an empty system
    export PIN_SYSROOT="$t/$1"; mkdir -p "$PIN_SYSROOT/root"; STATE="$PIN_SYSROOT/var/lib/pve-irpc-nodes/installed"
}
count() { out=$(printf '%s\n' "$out" | grep -c -- "$1"); rc=0; }
recorded() { out=$(cd "$STATE" 2>/dev/null && echo * || echo none); rc=0; }

# Proxmox VE 9, nothing installed.
node pve; FAKE_PLATFORM="pve-manager 9.1.2"
pin install --all --dry-run
expect "dry-run: plan" 0 'new +command /usr/local/sbin/claude-task$'
expect "dry-run: dependencies" 0 'dtach \(Debian package\)'
absent "dry-run: tools of the same run are not missing dependencies" '\(pin tool\)'
expect "mail-relay left out with its command" 0 'mail-relay: asks for .*password: pin install mail-relay'
count 'python3 (Debian package)'; expect "a dependency is listed once" 0 '^1$'
recorded; expect "dry-run: nothing installed" 0 '^none$'
pin install --all --dry-run --diff; expect "--diff" 0 '^\+TOOL_|^\+#!/'
pin install --all; expect "no terminal, no --yes: cancelled" 3 'cancelled'
recorded; expect "cancelled: nothing installed" 0 '^none$'
pin install --all glow; expect "a tool with --all refused" 2 'does not accept: glow'
pin install --all --lang en; expect "options of a tool refused" 2 'does not accept: --lang'
out=$(printf 'y\n' | script -qec "$C/pin install --all" /dev/null); rc=$?
expect "one confirmation" 0 'Install claude-env claude-remote claude-task glow nas-access qga-ps qga-sh\? \[y/N\]'
expect "result lines" 0 'claude-task [0-9.]+ installed'
count '\[y/N\]'; expect "asked once" 0 '^1$'
recorded; expect "all but mail-relay installed" 0 '^claude-env claude-remote claude-task glow nas-access qga-ps qga-sh$'
pin install --all; expect "again: nothing to do, no question" 0 'Nothing to install'

# Installed tools: options kept, new versions, files changed or removed by hand.
pin uninstall claude-remote --yes; pin install claude-remote --no-banner --yes
sed -i 's/^TOOL_VERSION=.*/TOOL_VERSION="9.0.0"/' "$C/claude-remote/tool.conf"; echo '# 9' >> "$C/claude-remote/claude-remote"
echo '# local' >> "$PIN_SYSROOT/usr/local/sbin/qga-ps"; rm -f "$PIN_SYSROOT/usr/local/sbin/nas-access"
pin install --all --yes
expect "new version in the plan" 0 'claude-remote [0-9.]+ -> 9\.0\.0'
expect "changed file in the plan" 0 'update +command /usr/local/sbin/qga-ps'
expect "missing command installed again" 0 'nas-access [0-9.]+ installed'
expect "the others untouched" 0 'Already installed: claude-env glow qga-sh claude-task'
out=$(cat "$STATE/claude-remote"); expect "options given again" 0 'options=--no-banner$'

# A state that an installation does not change is reported, not proposed for ever.
mkdir -p "$PIN_SYSROOT/root/.ssh"; key=$(PIN_ROOT=$C PIN_TOOL_DIR=$C/nas-access bash -c '. "$PIN_ROOT/lib/common.sh"; . "$PIN_TOOL_DIR/common.sh"; echo "$KEY"')
mkdir -p "$(dirname "$key")"; : > "$key"; chmod 0644 "$key"
pin install --all; expect "needs attention" 0 'nas-access: installed, needs attention: pin status nas-access'

# A failing tool: what depends on it is not tried, the others are installed.
node broken
# shellcheck disable=SC2016 # text of the script
printf '#!/bin/sh\n[ "$PIN_DRY_RUN" = 1 ] && exit 0\necho broken >&2\nexit 1\n' > "$C/claude-env/install"
pin install --all --yes
expect "failed tools named" 1 'not installed: claude-env claude-remote claude-task$'
expect "reason for the dependent tool" 1 'claude-remote needs claude-env, which failed'
recorded; expect "the others installed" 0 '^glow nas-access qga-ps qga-sh$'
printf '#!/bin/sh\necho no plan >&2\nexit 2\n' > "$C/claude-env/install"
pin install --all --yes; expect "a tool without a plan blocks those that need it" 1 'claude-remote needs claude-env, which failed'
git -C "$C" checkout -q .

# Platforms.
node pbs; FAKE_PLATFORM="proxmox-backup-server 4.1.0"
pin install --all --yes
expect "PBS 4: tools for PVE left out" 0 'qga-ps: not for this host \(required: pve:9\)'
recorded; expect "PBS 4: the others installed" 0 '^claude-env claude-remote claude-task glow nas-access$'
node pbs3; FAKE_PLATFORM="proxmox-backup-server 3.4.0"
pin install --all; expect "PBS 3: nothing to install" 0 'Nothing to install'
expect "PBS 3: mail-relay named" 0 'pin install mail-relay'
unset PIN_SYSROOT; FAKE_PLATFORM=""
pin install --all --dry-run; expect "not a Proxmox host" 2 'not a Proxmox host'

echo "passed $pass, failed $fail"
[ "$fail" -eq 0 ]
