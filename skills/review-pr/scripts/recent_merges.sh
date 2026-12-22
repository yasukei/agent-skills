#!/usr/bin/env bash
# Print the last five PRs merged into a branch, oldest first, to choose the merge method.
#
#   recent_merges.sh <OWNER/REPO> <base branch>
#
# Uses REST only. Requires: gh (authenticated), jq
#
# Output: one line per PR, "#<number> parents=<number of parents of the merge commit> <subject of the merge commit>".
#         Fewer than five lines mean that fewer PRs were merged into the branch.
# Exit status: 0 on success, 2 for a usage error, 3 if anything could not be read (nothing is printed to stdout).
set -euo pipefail

if [ $# -ne 2 ] || ! [[ "$1" =~ ^[^/[:space:]]+/[^/[:space:]]+$ ]] || [ -z "$2" ]; then
  echo "usage: $0 <OWNER/REPO> <base branch>" >&2
  exit 2
fi
REPO="$1"
BASE="$(jq -rn --arg base "$2" '$base | @uri')"

fail() {
  echo "$0: cannot read the last merges: $1" >&2
  exit 3
}

# REST cannot sort by merge time, so read closed PRs by update time, newest first. A PR is never merged after its last
# update, so once the fifth newest merge is newer than the oldest update read, no later page can hold a newer merge.
# PRs can move between pages while this runs, hence unique_by.
last='[]'
page=1
while :; do
  prs="$(gh api "repos/$REPO/pulls?state=closed&base=$BASE&sort=updated&direction=desc&per_page=100&page=$page")" ||
    fail "page $page of the closed PRs"
  result="$(jq -c --argjson last "$last" '
    ($last + [.[] | select(.merged_at != null) | {number, merged_at, sha: .merge_commit_sha}]
      | unique_by(.number) | sort_by(.merged_at) | .[-5:]) as $new
    | {last: $new, done: (length == 0 or (($new | length) == 5 and $new[0].merged_at > (map(.updated_at) | min)))}
    ' <<<"$prs")" || fail "page $page of the closed PRs is malformed"
  last="$(jq -c .last <<<"$result")"
  if [ "$(jq -r .done <<<"$result")" = true ]; then break; fi
  page=$((page + 1))
done

out=""
while read -r number sha; do
  [ -n "$number" ] || continue
  commit="$(gh api "repos/$REPO/commits/$sha")" || fail "merge commit of #$number"
  line="$(jq -er '"parents=\(.parents | length) \(.commit.message | split("\n")[0])"' <<<"$commit")" ||
    fail "merge commit of #$number is malformed"
  out+="#$number $line"$'\n'
done <<<"$(jq -r '.[] | "\(.number) \(.sha)"' <<<"$last")"
printf '%s' "$out"
