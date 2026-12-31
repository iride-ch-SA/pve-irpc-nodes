#!/usr/bin/env bash
# Pages to review: those whose sources changed since the commit named in the page.
# Usage: doc-stale.sh <wiki folder> [ref]   from the root of the repository; ref: default HEAD.
# Each page names its sources in the first line: <!-- doc-source: <commit> <path> ... -->
# A page kept in the same repository counts as reviewed at its last commit, if later.
# Exit codes: 0 no page to review, 1 pages listed, 2 usage error.
set -uo pipefail
die() { echo "doc-stale: $*" >&2; exit 2; }

wiki="${1:-}"; ref="${2:-HEAD}"
[[ -d "$wiki" ]] || die "wiki folder not found: $wiki"
git rev-parse -q --verify "$ref^{commit}" >/dev/null || die "unknown ref: $ref"
status=0
for f in "$wiki"/*.md; do
  case "${f##*/}" in _*) continue ;; esac
  read -r -a src <<< "$(sed -n '1s/^<!-- doc-source: \(.*\) -->$/\1/p' "$f")"
  if (( ${#src[@]} < 2 )); then echo "${f##*/}: doc-source missing"; status=1; continue; fi
  base="${src[0]}"
  last="$(git log -1 --format=%H "$ref" -- "$f" 2>/dev/null)"
  if [[ -n "$last" ]] && git merge-base --is-ancestor "$base" "$last" 2>/dev/null; then base="$last"; fi
  changed="$(git diff --name-only "$base" "$ref" -- "${src[@]:1}")" ||
    die "${f##*/}: commit not available: ${src[0]}"
  [[ -z "$changed" ]] || { echo "${f##*/}: ${changed//$'\n'/ }"; status=1; }
done
exit "$status"
