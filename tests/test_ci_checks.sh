#!/usr/bin/env bash
# Tests for scripts/ci_checks.sh, shared by author-pr, review-pr and orchestrate-issue: output format, limits,
# requests and usage errors. The rules for reading CI are tested with the shared cases in test_ci_cases.sh.
# A fake gh (tests/fake-bin/gh) goes first in PATH and serves REST responses from files.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$ROOT/skills/author-pr/scripts/ci_checks.sh"
# shellcheck source=tests/lib.sh
. "$ROOT/tests/lib.sh"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

export PATH="$ROOT/tests/fake-bin:$PATH"
export FAKE_REST_DIR="$WORK/rest"
export FAKE_GH_LOG="$WORK/gh.log"
mkdir "$FAKE_REST_DIR"
SHA=abc1230000000000000000000000000000000000
CHECKS="$FAKE_REST_DIR/repos_o_r_commits_${SHA}_check-runs.json"
STATUS="$FAKE_REST_DIR/repos_o_r_commits_${SHA}_status.json"
RUNS="$FAKE_REST_DIR/repos_o_r_actions_runs.json"

run() {
  : >"$FAKE_GH_LOG"
  OUT="$("$SCRIPT" "$@" 2>"$WORK/err")"
  RC=$?
  ERR="$(cat "$WORK/err")"
}

t "check runs and commit statuses: every field"
echo '{"check_runs":[
  {"name":"build","status":"completed","conclusion":"neutral","html_url":"h1","details_url":"d1","check_suite":{"id":1}},
  {"name":"app","status":"completed","conclusion":"cancelled","check_suite":{"id":2}},
  {"name":"slow","status":"in_progress","conclusion":null,"html_url":"h3","check_suite":{"id":1}}]}' >"$CHECKS"
echo '{"workflow_runs":[{"id":11,"check_suite_id":1,"name":"CI","event":"push"}]}' >"$RUNS"
echo '{"state":"pending","statuses":[{"context":"deploy","state":"success","target_url":"t1"},{"context":"scan","state":"error","target_url":null}]}' >"$STATUS"
run o/r "$SHA"
assert_eq 0 "$RC" "exit status ($ERR)"
assert_eq "$(jq -c . <<<'{"source":"check-runs","limits":[],"checks":[
  {"name":"build","workflow":"CI","state":"NEUTRAL","bucket":"skipping","url":"h1","details_url":"d1"},
  {"name":"app","workflow":"","state":"CANCELLED","bucket":"cancel","url":null,"details_url":null},
  {"name":"slow","workflow":"CI","state":"IN_PROGRESS","bucket":"pending","url":"h3","details_url":null},
  {"name":"deploy","workflow":"","state":"SUCCESS","bucket":"pass","url":"t1","details_url":null},
  {"name":"scan","workflow":"","state":"ERROR","bucket":"fail","url":null,"details_url":null}]}')" "$OUT" "output"
assert_eq 3 "$(wc -l <"$FAKE_GH_LOG" | tr -d ' ')" "one request per list, without polling"

t "unreadable workflow runs are reported as a limit"
rm "$RUNS"
run o/r "$SHA"
assert_eq 0 "$RC" "exit status"
assert_eq 1 "$(jq '.limits | length' <<<"$OUT")" "one limit"
assert_contains "$(jq -r '.limits[0]' <<<"$OUT")" "Workflow runs could not be read" "limit"

t "the Actions fallback is reported as a limit, also when it finds nothing"
echo 'gh: Resource not accessible by personal access token (HTTP 403)' >"$CHECKS.err"
echo '{"workflow_runs":[]}' >"$RUNS"
echo '{"statuses":[]}' >"$STATUS"
run o/r "$SHA"
assert_eq 0 "$RC" "exit status"
assert_eq '["actions",[],1]' "$(jq -c '[.source, .checks, (.limits | length)]' <<<"$OUT")" "empty result"
assert_contains "$(jq -r '.limits[0]' <<<"$OUT")" "other than Actions" "limit"

t "unverified CI prints the reason and no result"
rm "$STATUS"
run o/r "$SHA"
assert_eq 3 "$RC" "exit status"
assert_eq "" "$OUT" "stdout"
assert_contains "$ERR" "GitHub API request failed: repos/o/r/commits/$SHA/status" "stderr"

t "usage errors make no request"
for args in "" "o/r" "o $SHA" "o/r/x $SHA" "o/r $SHA x"; do
  # shellcheck disable=SC2086
  run $args
  assert_eq 2 "$RC" "exit status for '$args'"
  assert_contains "$ERR" "usage:" "stderr for '$args'"
done
# A short SHA would find no workflow runs and look like a commit without CI
for sha in abc123 main "${SHA}0"; do
  run o/r "$sha"
  assert_eq 2 "$RC" "exit status for $sha"
  assert_contains "$ERR" "not a full commit SHA" "stderr for $sha"
done
assert_eq "" "$(cat "$FAKE_GH_LOG")" "requests"

done_testing
