#!/usr/bin/env bash
# Read the CI checks of one commit through REST and print those left after deduplication as one JSON object.
#
#   ci_checks.sh <OWNER/REPO> <commit SHA>
#
# It fetches once and does not wait, and leaves the overall verdict to the caller.
# Requires: gh (authenticated), jq
#
# Output: {"source": "check-runs"|"actions", "limits": ["..."],
#          "checks": [{"name", "workflow", "state", "bucket", "url", "details_url"}]}
#   source   check-runs, or actions when check runs return HTTP 403: Actions jobs of the latest attempt of each
#            workflow run, and the runs themselves when they have no jobs. Both include commit statuses.
#   limits   what this result could not cover, one sentence each. Pass them on when reporting CI.
#   checks   an empty list means that no CI was found, not that CI passed.
#     workflow     empty for commit statuses and when the workflow is unknown
#     state        the conclusion, else the status, in upper case
#     bucket       pass, skipping, fail, cancel or pending, as in gh pr checks. Only pass and skipping are successful.
#     url          html_url, or target_url for a commit status. null if missing
#     details_url  the check run's own link, which can differ for apps other than Actions. null if missing
# Exit status: 0 with a result, 2 for a usage error.
# Exit 3 if a required request failed or returned invalid data. Nothing is printed to stdout, and CI is unverified:
# do not read it as "no CI" or as passing.
#
# Copies of this file in several skills must stay byte-identical (SHARED_FILES in scripts/validate-skills.py).
set -euo pipefail

if [ $# -ne 2 ] || ! [[ "$1" =~ ^[^/[:space:]]+/[^/[:space:]]+$ ]]; then
  echo "usage: $0 <OWNER/REPO> <commit SHA>" >&2
  exit 2
fi
# The list of workflow runs matches only a full SHA. A short one would look like a commit without runs.
if ! [[ "$2" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ ]]; then
  echo "ci_checks.sh: not a full commit SHA: $2" >&2
  exit 2
fi
base="repos/$1"
commit="$base/commits/$2"
runs_query="head_sha=$2&per_page=100"

unverified() {
  echo "ci_checks.sh: $1" >&2
  exit 3
}

TMP="$(mktemp -d)" || unverified "could not create a temporary directory"
trap 'rm -rf "$TMP"' EXIT

# request <path> <query> <file>: save every page of a required response
request() {
  gh api --paginate "$1?$2" >"$3" || unverified "GitHub API request failed: $1"
}

# Print the HTTP status gh reports for the failed check-runs request. gh ends its message with it, as in
# "gh: <message> (HTTP 403)". The message itself may name another status, for example one from an upstream server.
error_status() {
  sed -nE 's/^(.*[ (])?HTTP ([0-9]{3})\)?$/\2/p' "$TMP/error" | tail -n 1
}

# items <path> <field> <file>: replace the pages in the file with one array of the items in <field>.
# Require at least one page, so an empty body cannot look like an empty list.
items() {
  jq -cs --arg field "$2" '
    if length > 0 and all(.[]; (.[$field] | type) == "array")
    then [.[][$field][]]
    else error("expected an array in " + $field) end' "$3" >"$3.items" || unverified "invalid response for $1"
  mv "$3.items" "$3"
}

# Check the fields that match a check run to its workflow, because unrelated workflows that look the same could hide
# each other's failures. In GitHub's schema the event is required, while the name and the check suite are optional.
valid_runs() {
  jq -e 'all(.[]; type == "object" and (.event | type) == "string"
                  and (.check_suite_id | type | . == "number" or . == "null")
                  and (.name | type | . == "string" or . == "null"))' "$TMP/runs" >/dev/null
}

# Both print one entry per check for the deduplication below: key, start time and the check itself.
check_run_entries() {
  jq -c --slurpfile runs "$TMP/runs" '
    # A run without a check suite can match only checks without one, and only if every such run is of one workflow.
    # Compare the workflow ID as well as the name, because different workflows can share a name.
    # Otherwise nothing shows which workflow such a check belongs to.
    ($runs[0] | map(select(.check_suite_id == null) | [.workflow_id, .name, .event])
     | unique | length > 1) as $ambiguous
    | ($runs[0] | map(select((.name // .workflow_id) and (.check_suite_id != null or ($ambiguous | not)))
                    | {key: (.check_suite_id | tostring), value: {name, event, workflow_id}}) | from_entries) as $workflow
    | to_entries[] | .key as $i | .value
    | (.check_suite.id | tostring) as $suite
    | $workflow[$suite] as $wf
    # Keep unknown suites and unnamed workflows separate, so they cannot hide a failure in another workflow.
    # The workflow ID still lets a rerun replace the old result of an unnamed workflow.
    | {key: (if $wf.name then [.name, $wf.name, $wf.event]
             elif $wf then [.name, {id: $wf.workflow_id}, $wf.event]
             # Without a suite either, nothing relates the check to another one.
             elif .check_suite.id == null then [.name, "", "", {check: $i}]
             else [.name, "", "", $suite] end),
       # An unfinished check without a start time has yet to start, so it is newer than any check that has one.
       unstarted: (.started_at == null and .status != "completed" and .conclusion == null),
       started: (.started_at // ""),
       workflow: ($wf.name // ""),
       check: {name, status, conclusion, html_url, details_url}}' "$TMP/checks"
}

action_entries() {
  local run id path
  jq -c '
    # Compare all runs before reading jobs. A replacement can have jobs of its own.
    def workflow: [(.workflow_id // .name // {run: .id}), .event];
    def order: [(.created_at // .run_started_at // ""), .id];
    . as $runs | .[] | . as $run
    | {id, workflow_id, name, event, status, conclusion, html_url, run_started_at, created_at}
    | .superseded = (.conclusion == "cancelled" and
        any($runs[]; workflow == ($run | workflow) and order > ($run | order)))' "$TMP/runs" >"$TMP/run-lines" || return
  while IFS= read -r run; do
    id="$(jq -er '.id | numbers' <<<"$run")" || return
    path="$base/actions/runs/$id/jobs"
    request "$path" "filter=latest&per_page=100" "$TMP/jobs"
    items "$path" jobs "$TMP/jobs"
    jq -c --argjson run "$run" '
      if length == 0 and $run.superseded then empty
      elif length == 0 then
        # A run can fail before creating jobs. Keep its result separate from job names.
        {key: [$run.id], started: "", workflow: ($run.name // ""), check: ($run | {name, status, conclusion, html_url})}
      else
        .[]
        # Keep unnamed workflows separate, as for check runs.
        | {key: [.name, ($run.name // {id: ($run.workflow_id // {run: $run.id})}), $run.event],
           # A queued job may have no start time yet.
           started: (.started_at // $run.run_started_at // $run.created_at // ""),
           workflow: ($run.name // ""),
           check: {name, status, conclusion, html_url}}
      end' "$TMP/jobs" || return
  done <"$TMP/run-lines"
}

if gh api --paginate "$commit/check-runs?per_page=100" >"$TMP/checks" 2>"$TMP/error"; then
  source=check-runs
  limits='[]'
  items "$commit/check-runs" check_runs "$TMP/checks"
  # Check runs lack their workflow name and event. Without permission to read them, suites stay separate.
  if gh api --paginate "$base/actions/runs?$runs_query" >"$TMP/runs" 2>/dev/null; then
    items "$base/actions/runs" workflow_runs "$TMP/runs"
    valid_runs || unverified "invalid response for $base/actions/runs"
  else
    echo '[]' >"$TMP/runs"
    limits='["Workflow runs could not be read, so workflow names are missing and results replaced by a rerun may still be listed."]'
  fi
  check_run_entries >"$TMP/entries" || unverified "invalid response for $commit/check-runs"
elif [ "$(error_status)" = 403 ]; then
  source=actions
  limits='["Check runs could not be read (HTTP 403), so checks from GitHub Apps other than Actions are missing."]'
  request "$base/actions/runs" "$runs_query" "$TMP/runs"
  items "$base/actions/runs" workflow_runs "$TMP/runs"
  action_entries >"$TMP/entries" || unverified "invalid response for $base/actions/runs"
else
  cat "$TMP/error" >&2
  unverified "GitHub API request failed: $commit/check-runs"
fi
request "$commit/status" "per_page=100" "$TMP/statuses"
items "$commit/status" statuses "$TMP/statuses"

jq -cs --arg source "$source" --argjson limits "$limits" --slurpfile statuses "$TMP/statuses" '
  def state: (.conclusion // .status // "") | ascii_upcase;
  # GitHub can publish a conclusion while the status still says in_progress.
  def bucket:
    if .conclusion == null and .status != "completed" then "pending"
    else state
      | if . == "SUCCESS" then "pass"
        elif . == "NEUTRAL" or . == "SKIPPED" then "skipping"
        elif . == "CANCELLED" then "cancel"
        else "fail" end
    end;
  # A rerun on the same commit leaves the old checks in place. Like gh pr checks, keep the most recently
  # started one per name, workflow and event, and the first one on ties.
  (to_entries | map(.value + {i: .key})
   | group_by(.key) | map(max_by([(.unstarted == true), .started, -.i])) | sort_by(.i)
   | map(.workflow as $workflow | .check
         | {name, workflow: $workflow, state: state, bucket: bucket, url: .html_url, details_url})) as $checks
  | {source: $source, limits: $limits,
     # The combined status already holds the latest status per context. Its own state is pending
     # when there are no statuses at all, so read only the individual ones.
     checks: ($checks + [$statuses[0][]
       | (.state | ascii_upcase) as $state
       | {name: .context, workflow: "", state: $state,
          bucket: (if $state == "SUCCESS" then "pass" elif $state == "PENDING" then "pending" else "fail" end),
          url: .target_url, details_url: null}])}' "$TMP/entries" >"$TMP/result" ||
  unverified "invalid response for the checks of $2"
cat "$TMP/result"
