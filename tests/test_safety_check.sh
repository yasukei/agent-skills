#!/usr/bin/env bash
# Tests for skills/cleanup-local/scripts/safety_check.sh, using temporary repositories in a path with spaces.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$ROOT/skills/cleanup-local/scripts/safety_check.sh"
# shellcheck source=tests/lib.sh
. "$ROOT/tests/lib.sh"

TMP="$(mktemp -d)"
trap 'chmod -R u+rwx "$TMP"; rm -rf "$TMP"' EXIT
WORK="$(cd -P "$TMP" && pwd -P)/with space"
mkdir "$WORK"

# Ignore the machine's Git configuration
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com

REPO="$WORK/main repo"
WT="$WORK/work tree"
GUARDS="$REPO/.git/agent-skills-worktree-guards"

# new_repo: the main checkout and a linked worktree on the branch "topic", one commit ahead of main
new_repo() {
  chmod -R u+rwx "$WORK"
  rm -rf "$WORK"
  mkdir "$WORK"
  git init -q -b main "$REPO"
  echo base >"$REPO/file"
  printf '%s\n' '*.ign' 'build' 'out/' 'nested/' >"$REPO/.gitignore"
  git -C "$REPO" add .
  git -C "$REPO" commit -q -m base
  git -C "$REPO" worktree add -q -b topic "$WT" 2>/dev/null
  commit_in "$WT" topic
  HEAD_SHA="$(git -C "$WT" rev-parse HEAD)"
  # Git chooses the ID, and may replace characters of the directory name in it
  WT_ADMIN="$(git -C "$WT" rev-parse --absolute-git-dir)"
  WT_GUARD="$GUARDS/${WT_ADMIN##*/}"
}
commit_in() {
  git -C "$1" commit -q --allow-empty -m "$2"
}
# run_check <argument...>: sets OUT and RC, and fails if a worktree or ref was changed
run_check() {
  local before after
  before="$(git -C "$REPO" worktree list --porcelain 2>&1; git -C "$REPO" for-each-ref 2>&1; ls "$WORK")"
  OUT="$("$SCRIPT" "$@" 2>/dev/null)"
  RC=$?
  after="$(git -C "$REPO" worktree list --porcelain 2>&1; git -C "$REPO" for-each-ref 2>&1; ls "$WORK")"
  assert_eq "$before" "$after" "worktrees and refs after $1"
}
check_wt() {
  run_check worktree "$REPO" "$REPO" "$WT" "$HEAD_SHA" "${1:-refs/heads/topic}"
}
# expect <passed | blocked | inconclusive> <reason substring>
expect() {
  local rc
  case "$1" in passed) rc=0 ;; blocked) rc=1 ;; *) rc=2 ;; esac
  assert_eq "$rc" "$RC" "exit status ($OUT)"
  assert_contains "$OUT" "$1: " "result"
  assert_contains "$OUT" "$2" "reason"
}
value() { sed -n "s/^$1=//p" <<<"$OUT"; }
exists() { if [ -d "$1" ]; then pass; else fail "$2: $1 does not exist"; fi; }
missing() { if [ -e "$1" ]; then fail "$2: $1 exists"; else pass; fi; }

# --- Guard

t "guard: acquire, hold across processes and release"
new_repo
run_check acquire-guard "$REPO" "$WT"
expect passed "guard acquired"
GUARD="$(value guard)"
TOKEN="$(value token)"
assert_eq "$WT_GUARD" "$GUARD" "guard path"
exists "$GUARD" "held guard"
run_check release-guard "$GUARD" "$TOKEN"
expect passed "guard released"
missing "$GUARD" "released guard"

t "guard: the ID is Git's, not the checkout's basename"
new_repo
git -C "$REPO" worktree move "$WT" "$WORK/renamed"
run_check acquire-guard "$REPO" "$WORK/renamed"
expect passed "guard acquired"
assert_eq "$WT_GUARD" "$(value guard)" "guard path"

t "guard: held by another run"
new_repo
mkdir -p "$WT_GUARD"
run_check acquire-guard "$REPO" "$WT"
expect blocked "held by another run"
assert_eq "" "$(value token)" "token"
exists "$WT_GUARD" "the other run's guard"

t "guard: releasing leaves another run's guard in place"
new_repo
run_check acquire-guard "$REPO" "$WT"
GUARD="$(value guard)"
TOKEN="$(value token)"
rmdir "$GUARD"
sleep 0.05
mkdir "$GUARD"
run_check release-guard "$GUARD" "$TOKEN"
expect blocked "belongs to another run"
exists "$GUARD" "the other run's guard"
run_check release-guard "$GUARD" ""
expect inconclusive "empty argument"
exists "$GUARD" "the other run's guard without a token"

t "guard: released after the worktree is removed"
new_repo
run_check acquire-guard "$REPO" "$WT"
GUARD="$(value guard)"
TOKEN="$(value token)"
git -C "$REPO" worktree remove "$WT"
run_check release-guard "$GUARD" "$TOKEN"
expect passed "guard released"
missing "$GUARD" "released guard"
run_check release-guard "$GUARD" "$TOKEN"
expect inconclusive "does not exist"

t "guard: release refuses a path that is not a guard"
mkdir "$WORK/plain"
run_check release-guard "$WORK/plain" x
expect inconclusive "not a guard path"
exists "$WORK/plain" "directory"

t "guard: the main worktree, another repository and a directory that is not a worktree root"
new_repo
run_check acquire-guard "$REPO" "$REPO"
expect blocked "main worktree"
git init -q "$WORK/other"
run_check acquire-guard "$WORK/other" "$WT"
expect blocked "another repository"
mkdir "$WT/sub"
run_check acquire-guard "$REPO" "$WT/sub"
expect inconclusive "not the root"
run_check acquire-guard "$REPO" "$WORK/none"
expect inconclusive "cannot open"
missing "$GUARDS" "guard directory"

# --- Worktree

t "worktree: attached and detached"
new_repo
check_wt
expect passed "can be removed"
check_wt detached
expect blocked "found refs/heads/topic"
git -C "$WT" checkout -q --detach
check_wt detached
expect passed "can be removed"
check_wt
expect blocked "found detached"

t "worktree: ignored files do not keep it, and a symlink to it is resolved"
new_repo
echo x >"$WT/local.ign"
ln -s "$WT" "$WORK/link"
run_check worktree "$REPO" "$REPO" "$WORK/link" "$HEAD_SHA" refs/heads/topic
expect passed "$WT"

t "worktree: main and invoking"
new_repo
run_check worktree "$WT" "$WT" "$REPO" "$(git -C "$REPO" rev-parse HEAD)" refs/heads/main
expect blocked "main worktree"
mkdir -p "$WT/sub"
ln -s "$WT/sub" "$WORK/link"
run_check worktree "$REPO" "$WORK/link" "$WT" "$HEAD_SHA" refs/heads/topic
expect blocked "invoking session"
mkdir "$WORK/work tree 2"
run_check worktree "$REPO" "$WORK/work tree 2" "$WT" "$HEAD_SHA" refs/heads/topic
expect passed "can be removed"
run_check worktree "$REPO" "$WORK/none" "$WT" "$HEAD_SHA" refs/heads/topic
expect inconclusive "invoking directory"

t "worktree: locked"
new_repo
git -C "$REPO" worktree lock --reason "$(printf 'issue-to-pr o/r#1\nsecond line')" "$WT"
check_wt
expect blocked "locked"
assert_eq 1 "$(wc -l <<<"$OUT" | tr -d ' ')" "output lines"
git -C "$REPO" worktree unlock "$WT"
git -C "$REPO" worktree lock "$WT"
check_wt
expect blocked "locked"

t "worktree: another worktree's lock does not matter"
new_repo
git -C "$REPO" worktree add -q --lock --detach "$WORK/other" 2>/dev/null
check_wt
expect passed "can be removed"

t "worktree: a stale entry whose old path is now a symlink to this worktree"
# Git lists linked worktrees by path, so the stale entry comes before or after the real one
for stale in "a stale" "z stale"; do
  new_repo
  git -C "$WT" checkout -q --detach
  BASE_SHA="$(git -C "$REPO" rev-parse main)"
  git -C "$REPO" worktree add -q --detach "$WORK/$stale" main 2>/dev/null
  mv "$WORK/$stale" "$WORK/moved"
  ln -s "$WT" "$WORK/$stale"
  LISTED="$(git -C "$REPO" worktree list --porcelain | sed -n 's/^worktree //p' | tail -n +2)"
  case "$stale" in
    a*) assert_eq "$WORK/$stale"$'\n'"$WT" "$LISTED" "listing order" ;;
    *) assert_eq "$WT"$'\n'"$WORK/$stale" "$LISTED" "listing order" ;;
  esac
  for path in "$WT" "$WORK/$stale"; do
    for sha in "$BASE_SHA" "$HEAD_SHA"; do
      run_check worktree "$REPO" "$REPO" "$path" "$sha" detached
      expect inconclusive "several registered worktrees resolve to $WT"
    done
  done
  # The stale entry's lock is not this worktree's lock
  git -C "$REPO" worktree lock "$WORK/$stale"
  check_wt detached
  expect inconclusive "several registered worktrees resolve to $WT"
done

t "worktree: nested, ignored and even when its directory is missing"
new_repo
git -C "$REPO" worktree add -q --detach "$WT/nested/inner tree" 2>/dev/null
assert_eq "" "$(git -C "$WT" status --porcelain)" "status with a nested worktree"
check_wt
expect blocked "nested inside: $WT/nested/inner tree"
rm -rf "$WT/nested"
check_wt
expect blocked "nested inside"

t "worktree: moved HEAD"
new_repo
commit_in "$WT" more
check_wt
expect blocked "HEAD is"

t "worktree: dirty"
new_repo
echo x >"$WT/untracked"
check_wt
expect blocked "not clean: ?? untracked"
rm "$WT/untracked"
echo x >>"$WT/file"
check_wt
expect blocked "not clean"

t "worktree: rebase and bisect in progress with clean status"
new_repo
commit_in "$WT" second
HEAD_SHA="$(git -C "$WT" rev-parse HEAD)"
GIT_SEQUENCE_EDITOR='sed -i.bak "1s/^/break\n/"' git -C "$WT" rebase -q -i --keep-empty HEAD~1 >/dev/null 2>&1
assert_eq "" "$(git -C "$WT" status --porcelain)" "status during the rebase"
check_wt detached
expect blocked "rebase or bisect"
git -C "$WT" rebase --abort
check_wt
expect passed "can be removed"
git -C "$WT" bisect start >/dev/null
check_wt
expect blocked "BISECT_START"

t "worktree: missing checkout, broken index and lost .git file"
new_repo
echo broken >"$WT_ADMIN/index"
check_wt
expect inconclusive "git status failed"
rm "$WT/.git"
check_wt
expect inconclusive "cannot find"
rm -rf "$WT"
check_wt
expect inconclusive "cannot open"

t "worktree: Git variables of the caller are ignored"
new_repo
export GIT_DIR="$REPO/.git" GIT_WORK_TREE="$REPO"
OUT="$("$SCRIPT" worktree "$REPO" "$REPO" "$WT" "$HEAD_SHA" refs/heads/topic)"
RC=$?
unset GIT_DIR GIT_WORK_TREE
expect passed "can be removed"

# --- Private ref

# private_refs <SHA> <ref suffix...>
private_refs() {
  local sha="$1" ref
  shift
  for ref in "$@"; do git -C "$REPO" update-ref "refs/agent-skills/$ref" "$sha"; done
}
check_ref() {
  run_check private-ref "$REPO" "refs/agent-skills/$1" "$HEAD_SHA"
}

t "private ref: a branch keeps the HEAD reachable"
new_repo
private_refs "$HEAD_SHA" review-pr/1/a
check_ref review-pr/1/a
expect passed "stays reachable"

t "private ref: the ref protects no worktree"
new_repo
git -C "$REPO" worktree remove "$WT"
private_refs "$HEAD_SHA" review-pr/1/a
check_ref review-pr/1/a
expect passed "stays reachable"

t "private ref: two refs protect the same HEAD, and the last one stays"
new_repo
git -C "$WT" checkout -q --detach
git -C "$REPO" branch -q -D topic
git -C "$REPO" worktree lock "$WT"
private_refs "$HEAD_SHA" review-pr/1/a author-pr/2/b
check_ref review-pr/1/a
expect passed "stays reachable"
git -C "$REPO" update-ref -d refs/agent-skills/review-pr/1/a
check_ref author-pr/2/b
expect blocked "only this ref"

t "private ref: a symbolic ref is not independent"
git -C "$REPO" symbolic-ref refs/heads/alias refs/agent-skills/author-pr/2/b
check_ref author-pr/2/b
expect blocked "only this ref"

t "private ref: an ancestor of the ref is protected too"
new_repo
git -C "$WT" checkout -q --detach
CHILD="$(git -C "$REPO" commit-tree -p "$HEAD_SHA" -m child "$HEAD_SHA^{tree}")"
git -C "$REPO" branch -q -D topic
private_refs "$CHILD" review-pr/1/a
run_check private-ref "$REPO" refs/agent-skills/review-pr/1/a "$CHILD"
expect blocked "only this ref"

t "private ref: changed, missing, symbolic and other refs"
new_repo
private_refs "$(git -C "$REPO" rev-parse main)" review-pr/1/a
check_ref review-pr/1/a
expect blocked "the ref is at"
check_ref review-pr/1/none
expect inconclusive "does not exist"
git -C "$REPO" symbolic-ref refs/agent-skills/review-pr/1/s refs/heads/topic
check_ref review-pr/1/s
expect blocked "symbolic ref"
check_ref author-pr/pending/a
expect blocked "not a refs/agent-skills"
run_check private-ref "$REPO" refs/heads/topic "$HEAD_SHA"
expect blocked "not a refs/agent-skills"

t "private ref: an unborn branch is skipped, and a broken HEAD is inconclusive"
new_repo
private_refs "$HEAD_SHA" review-pr/1/a
git -C "$WT" symbolic-ref HEAD refs/heads/unborn
check_ref review-pr/1/a
expect passed "stays reachable"
echo garbage >"$WT_ADMIN/HEAD"
check_ref review-pr/1/a
expect inconclusive "cannot read the HEAD"
echo 1111111111111111111111111111111111111111 >"$WT_ADMIN/HEAD"
check_ref review-pr/1/a
expect inconclusive "cannot list the refs"

t "private ref: a bare main entry has no HEAD to protect"
new_repo
private_refs "$HEAD_SHA" review-pr/1/a
git clone -q --bare "$REPO" "$WORK/bare.git"
git -C "$WORK/bare.git" update-ref refs/agent-skills/review-pr/1/a "$HEAD_SHA"
run_check private-ref "$WORK/bare.git" refs/agent-skills/review-pr/1/a "$HEAD_SHA"
expect passed "stays reachable"

# --- Worktrees that Git leaves out of a successful listing

t "incomplete listing: a missing, empty or unreadable backlink of a worktree that only the ref protects"
new_repo
git -C "$WT" checkout -q --detach
git -C "$REPO" branch -q -D topic
private_refs "$HEAD_SHA" review-pr/1/a
check_ref review-pr/1/a
expect blocked "only this ref"
mv "$WT_ADMIN/gitdir" "$WORK/backlink"
git -C "$REPO" worktree list --porcelain >"$WORK/list"
assert_eq 0 "$?" "git worktree list without the backlink"
assert_eq 1 "$(grep -c '^worktree ' "$WORK/list")" "listed worktrees"
check_ref review-pr/1/a
expect inconclusive "backlink is unreadable"
: >"$WT_ADMIN/gitdir"
check_ref review-pr/1/a
expect inconclusive "backlink is unreadable"
mv "$WORK/backlink" "$WT_ADMIN/gitdir"
check_ref review-pr/1/a
expect blocked "only this ref"
# root can read every file
if [ "$(id -u)" -ne 0 ]; then
  chmod 000 "$WT_ADMIN/gitdir"
  check_ref review-pr/1/a
  expect inconclusive "backlink is unreadable"
  chmod 644 "$WT_ADMIN/gitdir"
  chmod 000 "$REPO/.git/worktrees"
  check_ref review-pr/1/a
  expect inconclusive "cannot read"
  chmod 755 "$REPO/.git/worktrees"
fi

t "incomplete listing: a missing backlink of an ignored nested worktree"
new_repo
git -C "$REPO" worktree add -q --detach "$WT/nested/inner" 2>/dev/null
INNER_ADMIN="$(git -C "$WT/nested/inner" rev-parse --absolute-git-dir)"
mv "$INNER_ADMIN/gitdir" "$WORK/backlink"
check_wt
expect inconclusive "backlink is unreadable"
mv "$WORK/backlink" "$INNER_ADMIN/gitdir"
check_wt
expect blocked "nested inside"

# --- Ignored paths

# incoming <path...>: a commit on top of main that adds the paths, without touching the main checkout
incoming() {
  local path
  git -C "$WT" checkout -q --detach main
  for path in "$@"; do
    mkdir -p "$(dirname "$WT/$path")"
    echo incoming >"$WT/$path"
    git -C "$WT" add -f -- "$path"
  done
  git -C "$WT" commit -q -m incoming
  INCOMING="$(git -C "$WT" rev-parse HEAD)"
}
check_ignored() {
  run_check ignored-paths "${1:-$REPO}" "$INCOMING"
}

t "ignored paths: none, and unrelated ones"
new_repo
incoming "new file" "dir/new" "out2/x"
check_ignored
expect passed "no ignored path"
mkdir -p "$REPO/out" "$REPO/dir"
echo x >"$REPO/out/x"
echo x >"$REPO/dir/new.ign"
check_ignored
expect passed "no ignored path"

t "ignored paths: the same path, also from a subdirectory"
new_repo
incoming "a dir/local file.ign"
mkdir -p "$REPO/a dir" "$REPO/sub"
echo local >"$REPO/a dir/local file.ign"
check_ignored
expect blocked "a dir/local file.ign"
check_ignored "$REPO/sub"
expect blocked "a dir/local file.ign"
assert_eq local "$(cat "$REPO/a dir/local file.ign")" "the ignored file"

t "ignored paths: an ignored file where a directory comes in"
new_repo
incoming "build/deep/file"
echo local >"$REPO/build"
check_ignored
expect blocked "build (incoming build/deep/file)"

t "ignored paths: ignored files in a directory where a file comes in"
new_repo
incoming "out"
mkdir -p "$REPO/out/deep dir"
echo local >"$REPO/out/deep dir/x"
check_ignored
expect blocked "out/deep dir/x (incoming out)"

t "ignored paths: a file comes into an ignored nested repository"
new_repo
incoming "nested/repo/file"
git init -q "$REPO/nested/repo"
commit_in "$REPO/nested/repo" x
check_ignored
expect blocked "nested/repo"

t "ignored paths: a newline and non-ASCII characters in a path"
new_repo
incoming "$(printf 'new\nline.ign')" "日本語.txt"
check_ignored
expect passed "no ignored path"
echo local >"$REPO/$(printf 'new\nline.ign')"
check_ignored
expect blocked "new"

t "ignored paths: names that differ only in case"
new_repo
git -C "$REPO" config core.ignorecase false
printf '%s\n' '.env' 'Build' 'Out dir/' >>"$REPO/.git/info/exclude"
incoming ".ENV"
echo local >"$REPO/.env"
check_ignored
# The filesystem of the test machine may itself ignore case
if [ "$REPO/.GIT" -ef "$REPO/.git" ]; then
  expect blocked ".env (incoming .ENV)"
else
  expect passed "no ignored path"
fi
git -C "$REPO" config core.ignorecase true
check_ignored
expect blocked ".env (incoming .ENV)"
rm "$REPO/.env"
incoming "bUILD/config"
echo local >"$REPO/Build"
check_ignored
expect blocked "Build (incoming bUILD/config)"
rm "$REPO/Build"
incoming "OUT DIR"
mkdir "$REPO/Out dir"
echo local >"$REPO/Out dir/x"
check_ignored
expect blocked "Out dir/x (incoming OUT DIR)"
incoming "other"
check_ignored
expect passed "no ignored path"
git -C "$REPO" config core.ignorecase maybe
check_ignored
# Git rejects every command with a broken setting
expect inconclusive ""

t "ignored paths: non-ASCII names that may be equal without case sensitivity"
new_repo
git -C "$REPO" config core.ignorecase false
incoming "dir/É.ign"
mkdir "$REPO/dir"
echo local >"$REPO/dir/é.ign"
if [ ! "$REPO/.GIT" -ef "$REPO/.git" ]; then
  check_ignored
  expect passed "no ignored path"
fi
git -C "$REPO" config core.ignorecase true
check_ignored
expect inconclusive "may be the same file"
incoming "É.ign" "dir/ascii"
check_ignored
expect passed "no ignored path"
incoming "dir/é.ign"
check_ignored
expect blocked "dir/é.ign"

t "ignored paths: non-ASCII names that fold or normalize to ASCII"
new_repo
git -C "$REPO" config core.ignorecase true
# expect_alias <ignored path> <incoming path>
expect_alias() {
  incoming "$2"
  mkdir -p "$(dirname "$REPO/$1")"
  echo local >"$REPO/$1"
  check_ignored
  expect inconclusive "may be the same file"
  rm -r "${REPO:?}/${1%%/*}"
}
KELVIN="$(printf '\342\204\252')"
LONG_S="$(printf '\305\277')"
expect_alias "k.ign" "$KELVIN.ign"
expect_alias "$KELVIN.ign" "K.ign"
expect_alias "s.ign" "$LONG_S.ign"
expect_alias "$LONG_S.ign" "s.ign"
expect_alias "d$LONG_S/x.ign" "ds/x.ign"
expect_alias "ds/x.ign" "d$LONG_S/x.ign"
expect_alias "buiLd.ign" "bu$(printf '\304\261')ld.ign/deep/file"
expect_alias "o$KELVIN/x.ign" "ok"
expect_alias "strasse.ign" "stra$(printf '\303\237')e.ign"
expect_alias "$(printf '\357\254\201')le.ign" "file.ign"
expect_alias "$(printf '\304\260').ign" "$(printf 'i\314\207').ign"
expect_alias "a.ign" "a$(printf '\342\200\215').ign"
echo local >"$REPO/kk.ign"
echo local >"$REPO/$KELVIN$(printf '\303\251').ign"
incoming "$KELVIN.ign" "k.ign"
check_ignored
expect passed "no ignored path"

t "ignored paths: an unknown commit and an unreadable directory are inconclusive"
new_repo
INCOMING=1111111111111111111111111111111111111111
check_ignored
expect inconclusive "incomplete"
incoming "x"
# root can read every directory
if [ "$(id -u)" -ne 0 ]; then
  mkdir "$REPO/out"
  echo x >"$REPO/out/x"
  chmod 000 "$REPO/out"
  check_ignored
  expect inconclusive "could not open directory"
  mkdir "$WT/private"
  chmod 000 "$WT/private"
  run_check worktree "$REPO" "$REPO" "$WT" "$INCOMING" detached
  expect inconclusive "could not open directory"
fi

# --- Usage

t "usage errors are inconclusive"
new_repo
run_check remove
expect inconclusive "unknown command"
run_check worktree "$REPO" "$REPO" "$WT" "$HEAD_SHA"
expect inconclusive "number of arguments"
run_check worktree "$REPO" "$REPO" "$WT" "${HEAD_SHA:0:7}" refs/heads/topic
expect inconclusive "not a full object ID"
run_check worktree "$REPO" "$REPO" "$WT" "$HEAD_SHA" topic
expect inconclusive "expected refs/heads/BRANCH"
run_check worktree "" "$REPO" "$WT" "$HEAD_SHA" refs/heads/topic
expect inconclusive "empty argument"

done_testing
