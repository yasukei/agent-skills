#!/usr/bin/env bash
# Tests for skills/author-pr/scripts/wait_pr_head.sh.
# The fake gh (tests/fake-bin/gh) serves the PR, and a local bare repository stands in for the push remote,
# so the tests do not depend on GitHub authentication or the network.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$ROOT/skills/author-pr/scripts/wait_pr_head.sh"
# shellcheck source=tests/lib.sh
. "$ROOT/tests/lib.sh"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

export PATH="$ROOT/tests/fake-bin:$PATH"
export FAKE_REST_DIR="$WORK/rest"
export FAKE_GH_LOG="$FAKE_REST_DIR/requests.log"
PR_RESPONSE="$FAKE_REST_DIR/repos_o_r_pulls_1.json"
REMOTE="$WORK/remote.git"
BRANCH=feat/1-topic

git init -q --bare "$REMOTE"
commit() {
  git -C "$REMOTE" -c user.name=t -c user.email=t@example.com commit-tree -m "$1" \
    "$(git -C "$REMOTE" hash-object -t tree -w /dev/null)"
}
OLD="$(commit old)"
PUSHED="$(commit pushed)"
OTHER="$(commit other)"

pull() {
  printf '{"head": {"sha": "%s", "ref": "%s"}}' "$1" "$BRANCH"
}
# reset <PR head> <branch head>
reset() {
  rm -rf "$FAKE_REST_DIR"
  mkdir -p "$FAKE_REST_DIR"
  pull "$1" >"$PR_RESPONSE"
  git -C "$REMOTE" update-ref "refs/heads/$BRANCH" "$2"
}
# run_wait [option...]: sets OUT, ERR and RC
run_wait() {
  OUT="$("$SCRIPT" 1 o/r "$REMOTE" "$PUSHED" --interval 0 "$@" 2>"$WORK/err")"
  RC=$?
  ERR="$(cat "$WORK/err")"
}
field() { jq -r ".$1" <<<"$OUT"; }
reads() { wc -l <"$FAKE_GH_LOG" | tr -d ' '; }

t "the PR head is already the pushed commit"
reset "$PUSHED" "$PUSHED"
run_wait
assert_eq 0 "$RC" "exit status"
assert_eq caught_up "$(field state)" "state"
assert_eq 1 "$(reads)" "PR reads"

t "the PR head catches up after an old read"
reset "$OLD" "$PUSHED"
pull "$PUSHED" >"$PR_RESPONSE.next"
run_wait --timeout 30
assert_eq 0 "$RC" "exit status"
assert_eq caught_up "$(field state)" "state"
assert_eq "$PUSHED" "$(field pr_head)" "PR head"
assert_eq 2 "$(reads)" "PR reads"

t "the PR head is still old at the limit"
reset "$OLD" "$PUSHED"
run_wait --timeout 0
assert_eq 3 "$RC" "exit status"
assert_eq stale "$(field state)" "state"
assert_eq "$PUSHED" "$(field pushed)" "pushed SHA"
assert_eq "$OLD" "$(field pr_head)" "PR head"
assert_eq "$PUSHED" "$(field branch_head)" "branch head"

# SECONDS counts clock-second boundaries, so a limit of 1 could run out before the second read. Use 3 in the
# next two cases.
t "an interval longer than the limit does not extend the wait"
reset "$OLD" "$PUSHED"
SECONDS=0
run_wait --interval 20 --timeout 3
elapsed=$SECONDS
assert_eq 3 "$RC" "exit status"
assert_eq stale "$(field state)" "state"
assert_eq 2 "$(reads)" "PR reads, including the final one at the limit"
if [ "$elapsed" -lt 15 ]; then pass; else fail "waited ${elapsed}s with a limit of 3s"; fi

t "the final read at the limit can still find the pushed commit"
reset "$OLD" "$PUSHED"
pull "$PUSHED" >"$PR_RESPONSE.next"
SECONDS=0
run_wait --interval 20 --timeout 3
elapsed=$SECONDS
assert_eq 0 "$RC" "exit status"
assert_eq caught_up "$(field state)" "state"
if [ "$elapsed" -lt 15 ]; then pass; else fail "waited ${elapsed}s with a limit of 3s"; fi

t "a different commit on the remote branch is reported without waiting"
reset "$OLD" "$OTHER"
run_wait --timeout 30
assert_eq 4 "$RC" "exit status"
assert_eq branch_moved "$(field state)" "state"
assert_eq "$PUSHED" "$(field pushed)" "pushed SHA"
assert_eq "$OLD" "$(field pr_head)" "PR head"
assert_eq "$OTHER" "$(field branch_head)" "branch head"
assert_eq 1 "$(reads)" "PR reads"

t "a missing remote branch is reported, ignoring a longer ref with the same ending"
reset "$OLD" "$PUSHED"
git -C "$REMOTE" update-ref -d "refs/heads/$BRANCH"
git -C "$REMOTE" update-ref "refs/heads/x/refs/heads/$BRANCH" "$PUSHED"
run_wait --timeout 30
assert_eq 4 "$RC" "exit status"
assert_eq branch_moved "$(field state)" "state"
assert_eq null "$(field branch_head)" "branch head"
git -C "$REMOTE" update-ref -d "refs/heads/x/refs/heads/$BRANCH"

t "a limit with a leading zero is decimal"
reset "$OLD" "$PUSHED"
pull "$PUSHED" >"$PR_RESPONSE.next"
run_wait --timeout 08
assert_eq 0 "$RC" "exit status"

t "API and Git errors are not reported as a delay"
reset "$OLD" "$PUSHED"
rm "$PR_RESPONSE"
run_wait
assert_eq 2 "$RC" "exit status for an API error"
assert_eq "" "$OUT" "output for an API error"
assert_contains "$ERR" "GitHub API request failed" "API error"
reset "$OLD" "$PUSHED"
OUT="$("$SCRIPT" 1 o/r "$WORK/none.git" "$PUSHED" 2>"$WORK/err")"
assert_eq 2 "$?" "exit status for a Git error"
assert_eq "" "$OUT" "output for a Git error"
assert_contains "$(cat "$WORK/err")" "git ls-remote failed" "Git error"

t "usage errors"
reset "$OLD" "$PUSHED"
"$SCRIPT" 1 o/r "$REMOTE" >/dev/null 2>&1
assert_eq 2 "$?" "missing SHA"
"$SCRIPT" 1 o/r "$REMOTE" "${PUSHED:0:7}" >/dev/null 2>&1
assert_eq 2 "$?" "abbreviated SHA"
"$SCRIPT" 1 o/r "$REMOTE" "$PUSHED" --interval x >/dev/null 2>&1
assert_eq 2 "$?" "invalid interval"

done_testing
