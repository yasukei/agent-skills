#!/usr/bin/env bash
# Tests for the worktree_guard.sh shared by author-pr, review-pr and cleanup-local, using temporary repositories in a
# path with spaces. test_safety_check.sh covers the same guard through cleanup-local's safety_check.sh.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AUTHOR="$ROOT/skills/author-pr/scripts/worktree_guard.sh"
REVIEW="$ROOT/skills/review-pr/scripts/worktree_guard.sh"
CLEANUP="$ROOT/skills/cleanup-local/scripts/safety_check.sh"
# shellcheck source=tests/lib.sh
. "$ROOT/tests/lib.sh"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
WORK="$(cd -P "$TMP" && pwd -P)/with space"

# Ignore the machine's Git configuration
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com

REPO="$WORK/main repo"
WT="$WORK/work tree"

new_repo() {
  rm -rf "$WORK"
  mkdir "$WORK"
  git init -q -b main "$REPO"
  git -C "$REPO" commit -q --allow-empty -m base
  git -C "$REPO" worktree add -q -b topic "$WT" 2>/dev/null
  WT_GUARD="$REPO/.git/agent-skills-worktree-guards/$(basename "$(git -C "$WT" rev-parse --absolute-git-dir)")"
}
# run <script> <argument...>: sets OUT and RC
run() {
  OUT="$("$@" 2>/dev/null)"
  RC=$?
}
# expect <exit status> <output substring>
expect() {
  assert_eq "$1" "$RC" "exit status ($OUT)"
  assert_contains "$OUT" "$2" "output"
}
# expect_lock <locked | unlocked> <reason>: the whole output, so that no verdict is printed with the facts
expect_lock() {
  assert_eq 0 "$RC" "exit status ($OUT)"
  assert_eq "$(printf 'lock=%s\nreason=%s' "$1" "$2")" "$OUT" "lock facts"
}
value() { sed -n "s/^$1=//p" <<<"$OUT"; }
exists() { if [ -d "$1" ]; then pass; else fail "$2: $1 does not exist"; fi; }
missing() { if [ -e "$1" ]; then fail "$2: $1 exists"; else pass; fi; }

t "acquire and release"
new_repo
run "$AUTHOR" acquire "$REPO" "$WT"
expect 0 "passed: guard acquired"
assert_eq "$WT_GUARD" "$(value guard)" "guard path"
exists "$WT_GUARD" "held guard"
run "$AUTHOR" release "$(value guard)" "$(value token)"
expect 0 "passed: guard released"
missing "$WT_GUARD" "released guard"

t "a guard held by one skill stops the others"
new_repo
run "$AUTHOR" acquire "$REPO" "$WT"
GUARD="$(value guard)"
TOKEN="$(value token)"
run "$REVIEW" acquire "$REPO" "$WT"
expect 1 "blocked: the guard is held by another run"
assert_eq "" "$(value token)" "token"
run "$CLEANUP" acquire-guard "$REPO" "$WT"
expect 1 "blocked: the guard is held by another run"
exists "$WT_GUARD" "the first run's guard"
run "$AUTHOR" release "$GUARD" "$TOKEN"
expect 0 "passed"

t "a guard made with mkdir by an older version, and one that an older version releases with rmdir"
new_repo
mkdir -p "$WT_GUARD"
run "$REVIEW" acquire "$REPO" "$WT"
expect 1 "blocked: the guard is held by another run"
rmdir "$WT_GUARD"
run "$REVIEW" acquire "$REPO" "$WT"
expect 0 "passed"
if rmdir "$WT_GUARD"; then pass; else fail "the guard is not an empty directory"; fi

t "a stale token does not release a guard that another run acquired"
new_repo
run "$AUTHOR" acquire "$REPO" "$WT"
GUARD="$(value guard)"
STALE="$(value token)"
run "$AUTHOR" release "$GUARD" "$STALE"
sleep 0.05
run "$REVIEW" acquire "$REPO" "$WT"
expect 0 "passed"
TOKEN="$(value token)"
run "$AUTHOR" release "$GUARD" "$STALE"
expect 1 "blocked: the guard belongs to another run"
exists "$GUARD" "the other run's guard"
run "$REVIEW" release "$GUARD" "$TOKEN"
expect 0 "passed"

t "lock state: unlocked, locked with and without a reason"
new_repo
run "$AUTHOR" lock-state "$REPO" "$WT"
expect_lock unlocked ""
git -C "$REPO" worktree lock --reason "issue-to-pr o/r#1 with  spaces" "$WT"
run "$AUTHOR" lock-state "$REPO" "$WT"
expect_lock locked "issue-to-pr o/r#1 with  spaces"
git -C "$REPO" worktree unlock "$WT"
git -C "$REPO" worktree lock "$WT"
run "$AUTHOR" lock-state "$REPO" "$WT"
expect_lock locked ""

t "lock state: a reason with a newline cannot add an output line"
new_repo
git -C "$REPO" worktree lock --reason "$(printf 'first\nlock=unlocked')" "$WT"
run "$AUTHOR" lock-state "$REPO" "$WT"
expect_lock locked "first lock=unlocked"

t "lock state: another worktree's lock is not reported"
new_repo
git -C "$REPO" worktree add -q --lock --detach "$WORK/work tree 2" 2>/dev/null
run "$AUTHOR" lock-state "$REPO" "$WT"
expect_lock unlocked ""

t "lock state: a stale entry that resolves to the same worktree cannot hide its lock"
# The stale entry is listed after the worktree in one case and before it in the other
for stale in z a; do
  new_repo
  git -C "$REPO" worktree add -q --detach "$WORK/$stale" 2>/dev/null
  git -C "$REPO" worktree add -q --detach "$WORK/m" 2>/dev/null
  git -C "$REPO" worktree lock --reason "pr-review o/r#2" "$WORK/m"
  git -C "$REPO" worktree lock --reason "external harness" "$WORK/$stale"
  mv "$WORK/$stale" "$WORK/moved away"
  ln -s "$WORK/m" "$WORK/$stale"
  run "$AUTHOR" lock-state "$REPO" "$WORK/m"
  expect 2 "inconclusive: several registered worktrees resolve to $WORK/m"
  assert_eq "" "$(value reason)" "reason"
done

t "a locked worktree can be guarded, and the guard outlasts the owner's lock"
new_repo
git -C "$REPO" worktree lock --reason "external owner" "$WT"
run "$AUTHOR" acquire "$REPO" "$WT"
expect 0 "passed: guard acquired"
run "$AUTHOR" lock-state "$REPO" "$WT"
expect_lock locked "external owner"
git -C "$REPO" worktree unlock "$WT"
run "$CLEANUP" acquire-guard "$REPO" "$WT"
expect 1 "blocked: the guard is held by another run"

t "the worktree must be a linked worktree of the repository"
new_repo
git init -q "$WORK/other"
for command in acquire lock-state; do
  run "$AUTHOR" "$command" "$REPO" "$REPO"
  expect 1 "blocked: this is the main worktree"
  run "$AUTHOR" "$command" "$WORK/other" "$WT"
  expect 1 "blocked: the worktree belongs to another repository"
  run "$AUTHOR" "$command" "$REPO" "$WORK/none"
  expect 2 "inconclusive: cannot open"
  run "$AUTHOR" "$command" "$REPO" ""
  expect 2 "inconclusive: empty argument"
done
missing "$WT_GUARD" "guard"

t "usage errors"
run "$AUTHOR"
expect 2 "inconclusive: unknown command"
run "$AUTHOR" remove "$REPO" "$WT"
expect 2 "inconclusive: unknown command"

t "safety_check.sh without its shared script is inconclusive"
new_repo
cp "$CLEANUP" "$WORK/safety_check.sh"
run "$WORK/safety_check.sh" acquire-guard "$REPO" "$WT"
expect 2 "inconclusive: cannot load worktree_guard.sh"
missing "$WT_GUARD" "guard"

done_testing
