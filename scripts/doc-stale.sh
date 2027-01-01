#!/usr/bin/env bash
# Pages to review: those whose sources changed since the commit named in the page.
# Usage: doc-stale.sh <wiki folder> [ref]   from the root of the repository; ref: default HEAD.
# Each page names its sources in the first line: <!-- doc-source: <commit> <path> ... -->
# A commit that changes both the page and its sources counts as reviewed, only for that commit.
# Changes to version lines alone (TOOL_VERSION=, VERSION =) are ignored.
# Exit codes: 0 no page to review, 1 pages listed, 2 usage error.
set -uo pipefail
die() { echo "doc-stale: $*" >&2; exit 2; }

wiki="${1:-}"; ref="${2:-HEAD}"
[[ -d "$wiki" ]] || die "wiki folder not found: $wiki"
git rev-parse -q --verify "$ref^{commit}" >/dev/null || die "unknown ref: $ref"
status=0
for f in "$wiki"/*.md; do
  page="${f##*/}"
  case "$page" in _*) continue ;; esac
  read -r -a src <<< "$(sed -n '1s/^<!-- doc-source: \(.*\) -->$/\1/p' "$f")"
  if (( ${#src[@]} < 2 )); then echo "$page: doc-source missing"; status=1; continue; fi
  # After a squash or a rebase the commit of the branch is not in the history of main.
  if ! git merge-base --is-ancestor "${src[0]}" "$ref" 2>/dev/null; then
    echo "$page: commit ${src[0]} is not in the history of $ref"; status=1; continue
  fi
  commits="$(git rev-list --reverse --no-merges "${src[0]}..$ref" -- "${src[@]:1}")" ||
    die "$page: history not readable from ${src[0]}"
  for c in $commits; do
    # Empty for a wiki outside the repository: then every commit counts.
    [[ -z "$(git diff-tree -r --root --no-commit-id --name-only "$c" -- "$f" 2>/dev/null)" ]] || continue
    changed="$(git show --format= --numstat -I '^[A-Za-z_]*VERSION *=' "$c" -- "${src[@]:1}" | cut -f3 | tr '\n' ' ')"
    [[ -z "$changed" ]] || { echo "$page: $(git rev-parse --short "$c") ${changed% }"; status=1; }
  done
done
exit "$status"
