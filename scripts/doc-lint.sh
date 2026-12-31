#!/usr/bin/env bash
# Documentation check: forbidden expressions, local links, structure of CHANGELOG.md.
# Usage: doc-lint.sh [path ...]   .md files or folders; default: docs/ and CHANGELOG.md, if present.
# Exit codes: 0 no findings, 1 findings, 2 usage or configuration error.
set -uo pipefail
export LC_ALL=C.UTF-8   # accented letters in [[:alpha:]] and \b

die() { echo "doc-lint: $*" >&2; exit 2; }

patterns="${DOC_LINT_PATTERNS:-$(cd "$(dirname "$0")" && pwd)/doc-lint-patterns.txt}"
[[ -r "$patterns" ]] || die "pattern file not readable: $patterns"
if (( ! $# )); then
  for p in docs CHANGELOG.md; do [[ ! -e "$p" ]] || set -- "$@" "$p"; done
  (( $# )) || die "no path: give the folder of the wiki or the files to check"
fi
for p in "$@"; do [[ -r "$p" ]] || die "path not readable: $p"; done

active="$(mktemp)"; trap 'rm -f "$active"' EXIT
grep -vE '^[[:space:]]*(#|$)' "$patterns" > "$active" || die "no pattern in $patterns"
grep -qE -f "$active" /dev/null; (( $? < 2 )) || die "invalid expression in $patterns"

# Removes code blocks, inline code, comments and suppressed lines; keeps the line numbers.
# A block ends with the same character, repeated at least as many times as at its start.
strip_md() {
  awk '
    match($0, /^[ \t]*(```+|~~~+)/) {
      m = substr($0, 1, RLENGTH); gsub(/[ \t]/, "", m); c = substr(m, 1, 1)
      if (!fence) { fence = length(m); fc = c } else if (c == fc && length(m) >= fence) fence = 0
      print ""; next }
    fence || /<!-- doc-lint: ignore -->/ { print ""; next }
    { gsub(/``[^`]+``|`[^`]*`/, "`"); gsub(/<!--.*-->/, ""); print }
  ' "$1"
}

check_patterns() {
  local hits line
  hits="$(strip_md "$1" | grep -inE -f "$active")" || return 0
  while IFS= read -r line; do echo "$1:$line"; done <<< "$hits"
  return 1
}

# Links to local files or pages: relative path, with or without the .md extension.
check_links() {
  local n target bad=0
  while IFS=: read -r n target; do
    target="${target#](}"; target="${target%)}"; target="${target%%#*}"
    case "$target" in ''|*://*|mailto:*|/*) continue ;; esac
    [[ -e "$(dirname "$1")/$target" || -e "$(dirname "$1")/$target.md" ]] ||
      { echo "$1:$n: link without a target: $target"; bad=1; }
  done < <(strip_md "$1" | grep -noE '\]\([^) ]+\)')
  return "$bad"
}

check_changelog() {
  awk -v f="$1" '
    BEGIN { split("Added Changed Deprecated Removed Fixed Security", a, " "); for (i in a) ok[a[i]] = 1 }
    /^## \[Unreleased\][ \t]*$/ { unrel = 1; next }
    /^## / {
      if ($0 !~ /^## \[([a-z0-9][a-z0-9._-]* )?[0-9]+\.[0-9]+\.[0-9]+[^] ]*\] - [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]( \[YANKED\])?[ \t]*$/) {
        printf "%s:%d: invalid version heading: %s\n", f, NR, $0; bad = 1 }
      next
    }
    /^### / {
      cat = substr($0, 5); sub(/[ \t]+$/, "", cat)
      if (!(cat in ok)) { printf "%s:%d: category not allowed: %s\n", f, NR, cat; bad = 1 }
    }
    END { if (!unrel) { printf "%s: section [Unreleased] missing\n", f; bad = 1 }; exit bad }
  ' "$1"
}

status=0
while IFS= read -r -d '' f; do
  if [[ "${f##*/}" == CHANGELOG.md ]]; then
    check_changelog "$f" || status=1
  else
    check_patterns "$f" || status=1
    check_links "$f" || status=1
  fi
done < <(find "$@" -type f -name '*.md' ! -path '*/.git/*' ! -path '*/node_modules/*' -print0 | sort -z)
exit "$status"
