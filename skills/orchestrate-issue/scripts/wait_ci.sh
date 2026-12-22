#!/usr/bin/env bash
# Wait for CI on a PR's head and check for conflicts, then print the result as JSON.
#
#   wait_ci.sh <PR number> <OWNER/REPO> [--mergeability-only] [--interval SECONDS]
#              [--register-timeout SECONDS] [--timeout SECONDS]
#
# It reads CI with ci_checks.sh in the same directory: check runs and commit statuses through REST, with
# Actions jobs as a fallback if check runs return HTTP 403. Run it once in the background and read its output when it exits.
#
# Output: {"state": "...", "sha": "...", "mergeable": true|false|null, "failing": [{"name": ..., "url": ...}],
#          "checks_source": "check-runs"|"actions"|null, "limits": ["..."]}
#   limits   what the CI result could not cover, from ci_checks.sh. Empty if CI was never queried
#   success  every check run and status passed
#   failure  at least one failed (listed in "failing")
#   none     nothing was registered within --register-timeout (default 300 s): the repository may have no CI
#   timeout  CI was still running after --timeout (default 3600 s)
#   no_conflict  the mergeability-only check found no conflict
#   conflicting  the PR conflicts with the base branch
#   mergeability_timeout  GitHub did not return a boolean after five attempts
# Exit status: 0 for success, none or no_conflict, 1 for failure, 3 for either timeout, 4 for conflicting.
# Exit 2 for a usage error, GitHub API error, or changed PR head.
# On a usage or API error, report it and stop. Only explicit results establish "no CI" or "no conflict".
# For a changed head, start a fresh wait.
set -euo pipefail

usage() {
  echo "usage: $0 <PR number> <OWNER/REPO> [--mergeability-only] [--interval SECONDS] [--register-timeout SECONDS] [--timeout SECONDS]" >&2
  exit 2
}

[ $# -ge 2 ] || usage
pr="$1"
repo="$2"
shift 2
interval=30
register_timeout=300
timeout=3600
mergeability_only=false
while [ $# -gt 0 ]; do
  case "$1" in
    --mergeability-only) mergeability_only=true; shift ;;
    --interval) [ $# -ge 2 ] || usage; interval="$2"; shift 2 ;;
    --register-timeout) [ $# -ge 2 ] || usage; register_timeout="$2"; shift 2 ;;
    --timeout) [ $# -ge 2 ] || usage; timeout="$2"; shift 2 ;;
    *) usage ;;
  esac
done
for n in "$pr" "$interval" "$register_timeout" "$timeout"; do
  case "$n" in
    '' | *[!0-9]*) usage ;;
  esac
done
merge_interval=2
if [ "$interval" -lt "$merge_interval" ]; then merge_interval="$interval"; fi

api_error() {
  echo "wait_ci.sh: GitHub API request failed: $1" >&2
  exit 2
}

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
pull_path="repos/${repo}/pulls/${pr}"
sha=""
checks_source=""
limits='[]'

read_pull() {
  local pull_json head
  pull_json="$(gh api "$pull_path")" || api_error "$pull_path"
  head="$(jq -r '.head.sha // empty' <<<"$pull_json")" || api_error "invalid response for PR ${pr}"
  [ -n "$head" ] || api_error "no head SHA for PR ${pr}"
  if [ -n "$sha" ] && [ "$head" != "$sha" ]; then
    echo "wait_ci.sh: PR ${pr} head changed while waiting from ${sha} to ${head}" >&2
    exit 2
  fi
  sha="$head"
  mergeable="$(jq -c '.mergeable' <<<"$pull_json")" || api_error "invalid response for PR ${pr}"
  case "$mergeable" in
    true | false | null) ;;
    *) api_error "invalid mergeable value for PR ${pr}" ;;
  esac
}

emit_result() {
  jq -c --arg state "$1" --arg sha "$sha" --argjson mergeable "$mergeable" \
    --arg checks_source "$checks_source" --argjson limits "$limits" \
    '{state: $state, sha: $sha, mergeable: $mergeable, failing: .,
      checks_source: ($checks_source | select(length > 0) // null), limits: $limits}' <<<"$2"
  exit "$3"
}

finish_with_mergeability() {
  local attempt
  # GitHub computes mergeability asynchronously. Only the boolean indicates a conflict.
  for attempt in 1 2 3 4 5; do
    case "$mergeable" in
      true) emit_result "$@" ;;
      false) emit_result conflicting "$2" 4 ;;
    esac
    [ "$attempt" -lt 5 ] || break
    sleep "$merge_interval"
    read_pull
  done
  emit_result mergeability_timeout "$2" 3
}

finish() {
  # Refresh after CI to catch changes to the base branch while CI was running.
  read_pull
  finish_with_mergeability "$@"
}

# Set checks_source, limits and checks for this poll.
read_ci() {
  local result
  result="$("$script_dir/ci_checks.sh" "$repo" "$sha")" || api_error "CI of $sha is unverified"
  checks_source="$(jq -r .source <<<"$result")"
  limits="$(jq -c .limits <<<"$result")"
  checks="$(jq -c .checks <<<"$result")"
}

evaluate_ci() {
  # Wait for all checks and statuses so a failure report includes every failing result.
  jq -c '
    if length == 0 then {state: "none"}
    elif any(.[]; .bucket == "pending") then {state: "pending"}
    else
      [.[] | select(.bucket == "fail" or .bucket == "cancel") | {name, url}] as $failing
      | if $failing == [] then {state: "success"} else {state: "failure", failing: $failing} end
    end' <<<"$1"
}

read_pull
if [ "$mergeability_only" = true ]; then
  finish_with_mergeability no_conflict '[]' 0
fi

SECONDS=0
while :; do
  if [ "$mergeable" = false ]; then
    emit_result conflicting '[]' 4
  fi

  read_ci
  ci="$(evaluate_ci "$checks")"
  case "$(jq -r .state <<<"$ci")" in
    none)
      if [ "$SECONDS" -ge "$register_timeout" ]; then
        finish none '[]' 0
      fi
      ;;
    success) finish success '[]' 0 ;;
    failure) finish failure "$(jq -c .failing <<<"$ci")" 1 ;;
  esac

  if [ "$SECONDS" -ge "$timeout" ]; then
    finish timeout '[]' 3
  fi
  sleep "$interval"
  read_pull
done
