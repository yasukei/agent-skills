#!/usr/bin/env bash
# After a successful push, wait until GitHub reports the pushed commit as the PR head.
#
#   wait_pr_head.sh <PR number> <OWNER/REPO> <remote> <pushed SHA> [--interval SECONDS] [--timeout SECONDS]
#
# OWNER/REPO is the PR's repository. <remote> is the remote (name or URL) that received the push, which is
# a fork's for a fork PR. Run it in the checkout that pushed. <pushed SHA> is the full commit SHA.
# The PR is read through REST, so it also works where GraphQL returns HTTP 403. The branch is read with
# git ls-remote, because the PR data and the API can lag behind the Git repository that took the push.
#
# Output: {"state": "...", "pushed": "...", "pr_head": "...", "branch": "...", "branch_head": "..."|null}
#   caught_up     the PR head is the pushed commit (branch_head is null: the branch was not needed)
#   stale         the branch has the pushed commit, but the PR head still differs after --timeout (default 60 s,
#                 read every --interval, default 5 s, with a final read at the limit)
#   branch_moved  the branch has another commit or is gone (branch_head is null). Reported without waiting,
#                 because this is not a delay: someone else may have pushed
# Exit status: 0 for caught_up, 3 for stale, 4 for branch_moved, 2 for a usage, GitHub API or Git error.
set -euo pipefail

usage() {
  echo "usage: $0 <PR number> <OWNER/REPO> <remote> <pushed SHA> [--interval SECONDS] [--timeout SECONDS]" >&2
  exit 2
}

error() {
  echo "wait_pr_head.sh: $1" >&2
  exit 2
}

[ $# -ge 4 ] || usage
pr="$1"
repo="$2"
remote="$3"
pushed="$4"
shift 4
interval=5
timeout=60
while [ $# -gt 0 ]; do
  case "$1" in
    --interval) [ $# -ge 2 ] || usage; interval="$2"; shift 2 ;;
    --timeout) [ $# -ge 2 ] || usage; timeout="$2"; shift 2 ;;
    *) usage ;;
  esac
done
for n in "$pr" "$interval" "$timeout"; do
  case "$n" in
    '' | *[!0-9]*) usage ;;
  esac
done
# Read values such as 08 as decimal, not octal, in the arithmetic below.
interval=$((10#$interval))
timeout=$((10#$timeout))
if [ -z "$repo" ] || [ -z "$remote" ]; then usage; fi
# An abbreviated SHA would never equal the PR head and would look like a moved branch.
[[ "$pushed" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ ]] || error "the pushed SHA must be a full commit SHA: '$pushed'"

emit_result() {
  jq -nc --arg state "$1" --arg pushed "$pushed" --arg pr_head "$pr_head" --arg branch "$branch" \
    --arg branch_head "$branch_head" \
    '{state: $state, pushed: $pushed, pr_head: $pr_head, branch: $branch,
      branch_head: ($branch_head | select(length > 0) // null)}'
  exit "$2"
}

pull_path="repos/${repo}/pulls/${pr}"
SECONDS=0
while :; do
  branch_head=""
  pull_json="$(gh api "$pull_path")" || error "GitHub API request failed: $pull_path"
  pr_head="$(jq -er '.head.sha | strings' <<<"$pull_json")" || error "no head SHA for PR ${pr}"
  branch="$(jq -er '.head.ref | strings' <<<"$pull_json")" || error "no head branch for PR ${pr}"
  [ "$pr_head" != "$pushed" ] || emit_result caught_up 0

  # Check the branch on every read, so a push by someone else during the wait also stops it.
  refs="$(GIT_TERMINAL_PROMPT=0 git ls-remote "$remote" "refs/heads/${branch}")" ||
    error "git ls-remote failed for ${branch} on the push remote"
  # ls-remote patterns also match the end of longer ref names, so compare the whole name.
  branch_head="$(awk -v ref="refs/heads/${branch}" '$2 == ref { print $1 }' <<<"$refs")"
  [ "$branch_head" = "$pushed" ] || emit_result branch_moved 4

  # Never sleep past the limit: the last read starts at the limit, and none starts if a slow call already passed it.
  remaining=$((timeout - SECONDS))
  [ "$remaining" -gt 0 ] || emit_result stale 3
  sleep "$((interval < remaining ? interval : remaining))"
done
