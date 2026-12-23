# lib/claude-code.sh — Claude Code as a dependency: check and installation with the official native
# installer. Read with source after lib/common.sh; used by the deps script of the tools that need it.
# shellcheck shell=bash

# Official native installer (Claude Code documentation, "Advanced setup", native install for Linux):
#   curl -fsSL https://claude.ai/install.sh | bash [-s stable|latest|<version>]
# It installs ~/.local/bin/claude as a symlink into ~/.local/share/claude/versions/.
CLAUDE_INSTALL_URL="https://claude.ai/install.sh"
: "${CLAUDE_CODE_BIN:=${PIN_SYSROOT}/root/.local/bin/claude}"

# claude_code_present: 0 if the Claude Code executable exists.
claude_code_present() {
    [ -x "$CLAUDE_CODE_BIN" ]
}

# claude_code_install [channel]: downloads the official installer to a temporary file, shows its
# size and SHA-256, and runs it as root with HOME=/root. The caller has already asked for
# confirmation. In a sandbox nothing is downloaded: a stub executable is created.
claude_code_install() {
    local channel=${1:-stable} tmp rc=0
    if [ -n "$PIN_SYSROOT" ]; then
        mkdir -p "$(dirname "$CLAUDE_CODE_BIN")"
        printf '#!/bin/sh\necho "claude (sandbox stub)"\n' > "$CLAUDE_CODE_BIN"
        chmod 0755 "$CLAUDE_CODE_BIN"
        log "[sandbox] Claude Code stub created at $CLAUDE_CODE_BIN"
        return 0
    fi
    command -v curl >/dev/null 2>&1 || { err "curl missing: needed to download $CLAUDE_INSTALL_URL"; return 1; }
    tmp=$(mktemp)
    if ! curl -fsSL --proto '=https' --tlsv1.2 -o "$tmp" "$CLAUDE_INSTALL_URL"; then
        rm -f "$tmp"
        err "download of $CLAUDE_INSTALL_URL failed (network access to claude.ai and downloads.claude.ai needed)"
        return 1
    fi
    log "downloaded $CLAUDE_INSTALL_URL: $(wc -c < "$tmp") bytes, sha256 $(sha256sum "$tmp" | cut -d' ' -f1)"
    HOME=/root bash "$tmp" "$channel" || rc=$?
    rm -f "$tmp"
    [ "$rc" -eq 0 ] || { err "Claude Code installer ended with code $rc"; return 1; }
    claude_code_present || { err "Claude Code not found at $CLAUDE_CODE_BIN after the installer"; return 1; }
    log "Claude Code installed at $CLAUDE_CODE_BIN ($("$CLAUDE_CODE_BIN" --version 2>/dev/null || echo 'version unknown'))"
    log "the installer does not add $(dirname "$CLAUDE_CODE_BIN") to the PATH: until a tool links it (claude-remote: /usr/local/bin/claude), call it by its full path"
}
