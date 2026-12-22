#!/usr/bin/env bash
# Run the shared CI cases (tests/ci-cases.json) against ci_checks.sh, which holds the rules for reading CI
# through REST, and against both scripts that use it: pr_status.sh (author-pr) and wait_ci.sh (orchestrate-issue).
# The expected results come from the rule stated in each case, not from the output of any script.
#
# In a case, check_runs, workflow_runs, statuses and jobs.<run ID> are one response each:
#   [[item, ...], ...]   the items of each page
#   "..."                the raw body, for an invalid response
#   {"error": "..."}     a failed request with this message
# expect holds the source and every check left after deduplication, or {"error": true}.
#
# Neither caller prints passing checks, so each case runs twice for them: as written for the result, then with every
# result replaced by a failure, which makes both callers list all checks left after deduplication.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CASES="$ROOT/tests/ci-cases.json"
pids=()
# shellcheck source=tests/lib.sh
. "$ROOT/tests/lib.sh"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

export PATH="$ROOT/tests/fake-bin:$PATH"
# GraphQL returns 403, so pr_status.sh reads CI through REST
export FAKE_GRAPHQL_RC=1
export FAKE_GRAPHQL_ERR='gh: GitHub GraphQL is not available (HTTP 403)'
SHA=abc1230000000000000000000000000000000000
JOBS="$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)"

rest_file() {
  printf '%s/%s.json' "$FAKE_REST_DIR" "$(printf '%s' "$1" | tr / _)"
}

# respond <path> <list field> <response>: write one response of a case
respond() {
  local file
  file="$(rest_file "$1")"
  case "$(jq -r type <<<"$3")" in
    array) jq -c --arg field "$2" '.[] | {($field): .}' <<<"$3" >"$file" ;;
    string) jq -j . <<<"$3" >"$file" ;;
    object) jq -r .error <<<"$3" >"$file.err" ;;
    *) fail "the case has no $2 response" ;;
  esac
}

# load <case>: serve the responses of a case, and a PR that is open and mergeable
load() {
  local run
  rm -rf "$FAKE_REST_DIR"
  mkdir -p "$FAKE_REST_DIR"
  : >"$FAKE_GH_LOG"
  jq -n --arg sha "$SHA" '{html_url: "u", state: "open", merged: false, draft: false, mergeable: true,
    user: {login: "me"}, head: {ref: "b", sha: $sha}, base: {ref: "main"}}' >"$(rest_file repos/o/r/pulls/1)"
  for path in pulls/1/reviews pulls/1/comments issues/1/comments pulls/1/ccr/review_threads; do
    echo '[]' >"$(rest_file "repos/o/r/$path")"
  done
  respond "repos/o/r/commits/$SHA/check-runs" check_runs "$(jq -c .check_runs <<<"$1")"
  respond "repos/o/r/commits/$SHA/status" statuses "$(jq -c .statuses <<<"$1")"
  respond repos/o/r/actions/runs workflow_runs "$(jq -c .workflow_runs <<<"$1")"
  while IFS= read -r run; do
    [ -n "$run" ] || continue
    respond "repos/o/r/actions/runs/$run/jobs" jobs "$(jq -c --arg run "$run" '.jobs[$run]' <<<"$1")"
  done <<<"$(jq -r '.jobs // {} | keys[]' <<<"$1")"
}

# Replace every result with a failure. Deduplication does not read results, with two exceptions: it may drop a
# cancelled run without jobs, so a cancelled run stays cancelled, and an unfinished check without a start time is
# the latest, so it gets a late start time.
all_failed() {
  jq -c '
    def failed: .status = "completed" | .conclusion = "failure";
    def started: if .status != "completed" and .conclusion == null and has("started_at")
      then .started_at //= "2099-01-01T00:00:00Z" else . end;
    .check_runs |= (if type == "array" then map(map(started | failed)) else . end)
    | .jobs |= (. // {} | map_values(map(map(failed))))
    | .workflow_runs |= (if type == "array"
                         then map(map(if .conclusion == "cancelled" then . else failed end)) else . end)
    | .statuses |= map(map(.state = "failure"))' <<<"$1"
}

# Each sets OUT, ERR and RC
run_ci_checks() {
  OUT="$("$ROOT/skills/review-pr/scripts/ci_checks.sh" o/r "$SHA" 2>"$DIR/err")"
  RC=$?
  ERR="$(cat "$DIR/err")"
}
run_pr_status() {
  OUT="$("$ROOT/skills/author-pr/scripts/pr_status.sh" 1 o/r 2>"$DIR/err")"
  RC=$?
  ERR="$(cat "$DIR/err")"
}
run_wait_ci() {
  OUT="$("$ROOT/skills/orchestrate-issue/scripts/wait_ci.sh" 1 o/r \
    --interval 0 --register-timeout 0 --timeout 0 2>"$DIR/err")"
  RC=$?
  ERR="$(cat "$DIR/err")"
}

# expected <jq filter>: read the expected checks of the current case
expected() {
  jq -c "$1" <<<"$expect"
}
actual() {
  jq -c "$1" <<<"$OUT"
}

# The fake gh returns every page at once, so check that each list request asks for all pages
assert_requests() {
  local lists
  lists="$(grep -E 'check-runs|/status|actions/runs' "$FAKE_GH_LOG")"
  assert_eq "" "$(grep -v -e '--paginate' <<<"$lists")" "$1 requests without --paginate"
  assert_eq "" "$(grep '/jobs' <<<"$lists" | grep -v 'filter=latest')" "$1 job requests not limited to the latest attempt"
}

# run_case <case> <directory>: check one case. Runs in a subshell with its own responses and counters.
run_case() {
  local case="$1" expect source script
  DIR="$2"
  mkdir -p "$DIR"
  export FAKE_REST_DIR="$DIR/rest" FAKE_GH_LOG="$DIR/gh.log"
  t "$(jq -r .name <<<"$case")"
  expect="$(jq -c .expect <<<"$case")"

  if [ "$(expected .error)" = true ]; then
    for script in ci_checks pr_status wait_ci; do
      load "$case"
      "run_$script"
      # Exit 1 from wait_ci.sh means failed checks, so compare with its error status
      case "$script" in
        ci_checks) assert_eq 3 "$RC" "$script exit status" ;;
        wait_ci) assert_eq 2 "$RC" "$script exit status" ;;
        pr_status) assert_eq 1 "$RC" "$script exit status" ;;
      esac
      assert_eq "" "$OUT" "$script prints no result"
    done
    return
  fi

  source="$(expected .source)"

  load "$case"
  run_ci_checks
  assert_eq 0 "$RC" "ci_checks exit status ($ERR)"
  assert_requests ci_checks
  assert_eq "$source" "$(actual .source)" "ci_checks source"
  assert_eq "$(expected '[.checks[] | [.name, .workflow, .url, .result]]')" \
    "$(actual '[.checks[] | [.name, .workflow, .url,
      ({pass: "pass", skipping: "pass", fail: "fail", cancel: "fail", pending: "pending"}[.bucket])]]')" "ci_checks checks"

  load "$case"
  run_pr_status
  assert_eq 0 "$RC" "pr_status exit status ($ERR)"
  assert_requests pr_status
  assert_eq "$source" "$(actual .checks_source)" "pr_status source"
  # pr_status.sh reports a failure without waiting for pending checks
  assert_eq "$(expected '[.checks[].result] | if . == [] then "none" elif index("fail") then "failing"
    elif index("pending") then "pending" else "passing" end')" "$(actual .ci.summary)" "pr_status summary"
  assert_eq "$(expected '[.checks[] | select(.result == "fail") | [.name, .workflow, .url]] | sort')" \
    "$(actual '[.ci.failing[] | [.name, .workflow, .link]] | sort')" "pr_status failing checks"
  assert_eq "$(expected '[.checks[] | select(.result == "pending") | .name] | sort')" \
    "$(actual '.ci.pending | sort')" "pr_status pending checks"

  load "$case"
  run_wait_ci
  assert_requests wait_ci
  assert_eq "$source" "$(actual .checks_source)" "wait_ci source ($ERR)"
  # wait_ci.sh waits for pending checks first, so with a zero timeout it reports no failures yet
  assert_eq "$(expected '[.checks[].result] | if . == [] then "none" elif index("pending") then "timeout"
    elif index("fail") then "failure" else "success" end')" "$(actual .state)" "wait_ci state"
  assert_eq "$(expected 'if any(.checks[]; .result == "pending") then []
    else [.checks[] | select(.result == "fail") | [.name, .url]] | sort end')" \
    "$(actual '[.failing[] | [.name, .url]] | sort')" "wait_ci failing checks"

  load "$(all_failed "$case")"
  run_pr_status
  assert_eq "$(expected '[.checks[] | [.name, .workflow, .url]] | sort')" \
    "$(actual '[.ci.failing[] | [.name, .workflow, .link]] | sort')" "pr_status checks left after deduplication"
  run_wait_ci
  assert_eq "$(expected '[.checks[] | [.name, .url]] | sort')" \
    "$(actual '[.failing[] | [.name, .url]] | sort')" "wait_ci checks left after deduplication"
}

# The scripts start many processes, so run as many cases at once as there are processors
count=0
while IFS= read -r case; do
  while [ "$(jobs -rp | wc -l)" -ge "$JOBS" ]; do wait -n; done
  (
    run_case "$case" "$WORK/$count"
    done_testing
  ) >"$WORK/$count.log" 2>&1 &
  pids[count]=$!
  count=$((count + 1))
done < <(jq -c '.[]' "$CASES")

for ((i = 0; i < count; i++)); do
  if wait "${pids[i]}"; then pass; else fail "case $((i + 1)) failed"; fi
  cat "$WORK/$i.log"
done

# A broken case file would otherwise run no case and pass
t "every case ran"
if [ "$count" -gt 0 ]; then pass; else fail "no case was read from $CASES"; fi

done_testing
