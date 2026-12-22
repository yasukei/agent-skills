#!/usr/bin/env bash
# The worktree guard shared by author-pr, review-pr and cleanup-local. It serializes agent startup and cleanup,
# because Git can check a worktree's lock just before another process takes that lock, and then remove the worktree
# anyway. Git commands run outside these skills bypass the guard.
# Run the copy in the skill's own directory, never one in a target or PR checkout.
#
#   worktree_guard.sh acquire    <repo dir> <worktree>
#   worktree_guard.sh lock-state <repo dir> <worktree>
#   worktree_guard.sh release    <guard> <token>
#
# <repo dir> is any checkout of the verified target repository. acquire and lock-state verify that <worktree> is the
# root of a linked worktree of that repository.
#
# acquire     takes the guard and prints its path and a token that identifies it. The guard outlives this process.
# lock-state  prints the worktree's Git lock as facts. The caller decides what a lock means, because cleanup and
#             startup differ and a lock reason cannot prove ownership.
# release     removes the guard only if the token still identifies it. It needs no worktree, because the worktree may
#             be gone by then.
#
# The guard is the directory <common dir>/agent-skills-worktree-guards/<worktree ID>. The ID is the last component of
# the worktree's Git directory, because Git can give it a different name than the checkout. The guard is outside that
# Git directory so that removing the worktree cannot clear it. Skills are installed separately, so older copies may
# use the same guard: do not change the path or the ID rule.
#
# Output: acquire and release print "passed: ...", "blocked: <reason>" or "inconclusive: <reason>" on the first line
# of stdout. acquire adds "guard=<path>" and "token=<token>" lines when it passes. lock-state prints
# "lock=<locked | unlocked>" and "reason=<reason>" lines, with control characters in the reason as spaces, or a
# "blocked" or "inconclusive" line if it cannot verify or read the worktree.
# Exit status: 0 done, 1 blocked (the guard is held or belongs to another run, or this is not a linked worktree of the
# repository), 2 inconclusive (including usage and Git errors). A locked worktree is not an error.
#
# cleanup-local's safety_check.sh sources this file to use its functions.
set -uo pipefail

# Inherited repository variables would override the directories given as arguments.
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_NAMESPACE CDPATH
# Do not refresh the index of a checkout that another process may be using.
export GIT_OPTIONAL_LOCKS=0
export LC_ALL=C

GUARD_PARENT=agent-skills-worktree-guards
# Appended to a NUL-delimited listing only when Git succeeded, so a failed or partial listing is detected.
COMPLETE=//complete

result() {
  # Keep the result on one line, even with a newline in a path or lock reason
  printf '%s: %s\n' "$1" "${2//[[:cntrl:]]/ }"
}
passed() { result passed "$1"; exit 0; }
blocked() { result blocked "$1"; exit 1; }
inconclusive() { result inconclusive "$1"; exit 2; }

require_args() {
  # require_args <expected number> <argument...>
  local expected="$1" arg
  shift
  [ "$expected" -eq $# ] || inconclusive "wrong number of arguments; see the usage in the script header"
  for arg in "$@"; do
    # An unset variable in the caller would otherwise make "git -C" use the current directory
    [ -n "$arg" ] || inconclusive "empty argument; see the usage in the script header"
  done
}

physical_dir() {
  [ -n "$1" ] && (cd -P -- "$1" 2>/dev/null && pwd -P)
}

# git_path <directory> <rev-parse option>: the physical path of a directory that Git reports
git_path() {
  local path
  path="$(git -C "$1" rev-parse --path-format=absolute "$2")" && physical_dir "$path"
}

# Physical path of a directory that may be missing: resolve the closest existing parent
physical_path() {
  local path="$1" rest="" dir
  until dir="$(physical_dir "$path")"; do
    case "$path" in
      */*) rest="/${path##*/}$rest"; path="${path%/*}"; path="${path:-/}" ;;
      *) return 1 ;;
    esac
  done
  printf '%s\n' "${dir%/}$rest"
}

# Sets WORKTREE (physical path), COMMON_DIR and WORKTREE_ID after checking that the directory is the root of a
# linked worktree of the target repository. Without the root check, Git would answer for an enclosing worktree
# if the candidate's own .git file is missing.
resolve_linked_worktree() {
  local repo="$1" common top git_dir
  WORKTREE="$(physical_dir "$2")" || inconclusive "cannot open the worktree: $2"
  COMMON_DIR="$(git_path "$repo" --git-common-dir)" || inconclusive "cannot find the common directory of $repo"
  common="$(git_path "$WORKTREE" --git-common-dir)" || inconclusive "cannot find the common directory of $WORKTREE"
  [ "$common" = "$COMMON_DIR" ] || blocked "the worktree belongs to another repository: $common"
  top="$(git_path "$WORKTREE" --show-toplevel)" || inconclusive "cannot find the root of $WORKTREE"
  [ "$top" = "$WORKTREE" ] || inconclusive "not the root of a worktree: $WORKTREE"
  git_dir="$(git_path "$WORKTREE" --absolute-git-dir)" || inconclusive "cannot find the Git directory of $WORKTREE"
  [ "$git_dir" != "$COMMON_DIR" ] || blocked "this is the main worktree: $WORKTREE"
  WORKTREE_ID="${git_dir##*/}"
  [ "$git_dir" = "$COMMON_DIR/worktrees/$WORKTREE_ID" ] ||
    blocked "the Git directory is not directly under $COMMON_DIR/worktrees: $git_dir"
}

list_worktrees() {
  git -C "$1" worktree list --porcelain -z && printf '%s\0' "$COMPLETE"
}

# Sets LOCK (locked or unlocked) and LOCK_REASON for WORKTREE
read_lock() {
  # read_lock <repo dir>
  local field path complete=false current=false found=false
  LOCK=unlocked
  LOCK_REASON=""
  while IFS= read -r -d '' field; do
    complete=false
    case "$field" in
      "$COMPLETE") complete=true ;;
      "worktree "*)
        current=false
        # Another entry that cannot be resolved does not matter here
        path="$(physical_path "${field#worktree }")" || path=""
        if [ "$path" = "$WORKTREE" ]; then
          # A stale entry whose old path is now a symlink to this worktree has its own lock, which could hide this one's
          if "$found"; then inconclusive "several registered worktrees resolve to $WORKTREE"; fi
          current=true
          found=true
        fi
        ;;
      locked | "locked "*)
        if "$current"; then
          LOCK=locked
          LOCK_REASON="${field#locked}"
          LOCK_REASON="${LOCK_REASON# }"
        fi
        ;;
    esac
  done < <(list_worktrees "$1")
  "$complete" || inconclusive "cannot list the worktrees"
  "$found" || inconclusive "the worktree is not registered: $WORKTREE"
}

lock_state() {
  require_args 2 "$@"
  resolve_linked_worktree "$1" "$2"
  read_lock "$1"
  printf 'lock=%s\nreason=%s\n' "$LOCK" "${LOCK_REASON//[[:cntrl:]]/ }"
  exit 0
}

# Identifies one creation of the guard directory. The time distinguishes a later guard that reuses the inode.
guard_token() {
  # GNU stat, then BSD stat
  stat -c '%i:%.9Y' -- "$1" 2>/dev/null || stat -f '%i:%Fm' -- "$1" 2>/dev/null
}

acquire_guard() {
  require_args 2 "$@"
  resolve_linked_worktree "$1" "$2"
  local parent="$COMMON_DIR/$GUARD_PARENT" guard token
  guard="$parent/$WORKTREE_ID"
  mkdir -p -- "$parent" || inconclusive "cannot create $parent"
  # Plain mkdir succeeds for only one caller
  if ! mkdir -- "$guard" 2>/dev/null; then
    if [ -e "$guard" ] || [ -L "$guard" ]; then blocked "the guard is held by another run: $guard"; fi
    inconclusive "cannot create the guard: $guard"
  fi
  if ! token="$(guard_token "$guard")"; then
    rmdir -- "$guard" || inconclusive "cannot identify the new guard, and it was left behind: $guard"
    inconclusive "cannot identify the new guard, so it was released: $guard"
  fi
  result passed "guard acquired"
  printf 'guard=%s\ntoken=%s\n' "$guard" "$token"
  exit 0
}

release_guard() {
  require_args 2 "$@"
  local guard="$1" token="$2" current
  case "$guard" in
    /*/"$GUARD_PARENT"/*) ;;
    *) inconclusive "not a guard path: $guard" ;;
  esac
  [ -d "$guard" ] || inconclusive "the guard does not exist: $guard"
  current="$(guard_token "$guard")" || inconclusive "cannot identify the guard: $guard"
  [ "$current" = "$token" ] || blocked "the guard belongs to another run: $guard"
  rmdir -- "$guard" || inconclusive "cannot remove the guard: $guard"
  passed "guard released: $guard"
}

# Define only the functions when sourced
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  command="${1:-}"
  [ $# -eq 0 ] || shift
  case "$command" in
    acquire) acquire_guard "$@" ;;
    lock-state) lock_state "$@" ;;
    release) release_guard "$@" ;;
    *) inconclusive "unknown command '$command'; see the usage in the script header" ;;
  esac
fi
