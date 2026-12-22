#!/usr/bin/env bash
# Safety checks for cleanup-local. No command here deletes a worktree or a ref, or changes a checkout.
#
#   safety_check.sh acquire-guard <repo dir> <worktree>
#   safety_check.sh release-guard <guard> <token>
#   safety_check.sh worktree      <repo dir> <invoking dir> <worktree> <HEAD SHA> <refs/heads/BRANCH | detached>
#   safety_check.sh private-ref   <repo dir> <ref> <checked SHA>
#   safety_check.sh ignored-paths <main checkout> <incoming SHA>
#
# <repo dir> is any checkout of the verified target repository. SHAs are full object IDs.
#
# acquire-guard  and release-guard are the acquire and release commands of worktree_guard.sh, which is shared with
#                author-pr and review-pr. Hold the guard through teardown and removal.
# worktree       passes if the worktree can be removed as far as local state shows: it is not the main or
#                invoking worktree, is not locked, contains no other worktree, has the expected HEAD and branch or
#                detached state, is clean, and has no rebase or bisect in progress. It compares physical paths, so a
#                symlink or a session in a subdirectory cannot hide the invoking worktree. Any lock blocks, whatever
#                its reason. A nested worktree blocks because Git can delete an ignored one with its parent, even if
#                it is locked or dirty. A rebase or bisect can hold unfinished work even if the status is clean. A
#                missing checkout is inconclusive, and so are several registered entries that resolve to its path.
# private-ref    passes if deleting the ref leaves every worktree HEAD reachable from another ref.
# ignored-paths  passes if no ignored local path collides with a path in the incoming tree. It ignores case if the
#                checkout does, and is inconclusive there if Unicode names might be equal.
#
# Output: "passed: ...", "blocked: <reason>" or "inconclusive: <reason>" on the first line of stdout.
# acquire-guard adds "guard=<path>" and "token=<token>" lines when it passes.
# Exit status: 0 passed, 1 blocked, 2 inconclusive (including usage and Git errors). Anything but 0 means keep.
set -uo pipefail

# The guard commands and the helpers for results, paths and worktree identity
# shellcheck source=skills/cleanup-local/scripts/worktree_guard.sh
. "$(dirname -- "${BASH_SOURCE[0]}")/worktree_guard.sh" || {
  echo "inconclusive: cannot load worktree_guard.sh"
  exit 2
}

require_sha() {
  # An abbreviated SHA would never match
  [[ "$1" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ ]] || inconclusive "not a full object ID: '$1'"
}

is_same_or_inside() {
  # is_same_or_inside <path> <directory>
  case "$1/" in
    "$2"/*) return 0 ;;
    *) return 1 ;;
  esac
}

# Git leaves a linked worktree out of the listing, and still succeeds, when it cannot read the worktree's
# "gitdir" backlink or the directory that holds the entries. Check that no registered worktree is missing.
require_all_listed() {
  # require_all_listed <repo dir> <number of listed worktrees, including the main entry>
  local entries entry backlink count=0
  entries="$(git_path "$1" --git-common-dir)" || inconclusive "cannot find the common directory of $1"
  entries="$entries/worktrees"
  if [ -e "$entries" ] || [ -L "$entries" ]; then
    if [ ! -r "$entries" ] || [ ! -x "$entries" ]; then inconclusive "cannot read $entries"; fi
    for entry in "$entries"/* "$entries"/.[!.]*; do
      # An unmatched pattern stays as it is
      if [ ! -e "$entry" ] && [ ! -L "$entry" ]; then continue; fi
      count=$((count + 1))
      backlink=""
      { IFS= read -r backlink <"$entry/gitdir"; } 2>/dev/null
      [ -n "$backlink" ] || inconclusive "Git cannot list a registered worktree; its backlink is unreadable: $entry/gitdir"
    done
  fi
  [ "$count" -eq $(($2 - 1)) ] || inconclusive "$count linked worktrees are registered, but Git listed $(($2 - 1))"
}

check_worktree() {
  require_args 5 "$@"
  local repo="$1" invoking want_head="$4" want_branch="$5"
  local field path="" index=0 complete=false current=false found=false head="" branch="" lock="" status name file
  require_sha "$want_head"
  case "$want_branch" in
    refs/heads/?* | detached) ;;
    *) inconclusive "expected refs/heads/BRANCH or detached: '$want_branch'" ;;
  esac
  resolve_linked_worktree "$repo" "$3"
  invoking="$(physical_dir "$2")" || inconclusive "cannot open the invoking directory: $2"
  if is_same_or_inside "$invoking" "$WORKTREE"; then blocked "the invoking session is in this worktree"; fi

  while IFS= read -r -d '' field; do
    complete=false
    case "$field" in
      "$COMPLETE") complete=true ;;
      "worktree "*)
        index=$((index + 1))
        current=false
        path="$(physical_path "${field#worktree }")" ||
          inconclusive "cannot resolve a registered worktree: ${field#worktree }"
        if [ "$path" = "$WORKTREE" ]; then
          [ "$index" -ne 1 ] || blocked "this is the main worktree"
          # A stale entry whose old path is now a symlink to this worktree has its own HEAD, branch and lock
          if "$found"; then inconclusive "several registered worktrees resolve to $WORKTREE"; fi
          current=true
          found=true
        elif is_same_or_inside "$path" "$WORKTREE"; then
          blocked "another registered worktree is nested inside: $path"
        fi
        ;;
      locked | "locked "*)
        # Judge it after the loop, because a later entry can show that this one is not reliable
        if "$current"; then lock="$field"; fi
        ;;
      prunable | "prunable "*)
        if "$current"; then inconclusive "Git reports the worktree as prunable: ${field#prunable}"; fi
        ;;
      "HEAD "*) if "$current"; then head="${field#HEAD }"; fi ;;
      "branch "*) if "$current"; then branch="${field#branch }"; fi ;;
      detached) if "$current"; then branch=detached; fi ;;
    esac
  done < <(list_worktrees "$repo")
  "$complete" || inconclusive "cannot list the worktrees"
  require_all_listed "$repo" "$index"
  "$found" || inconclusive "the worktree is not registered: $WORKTREE"
  [ -z "$lock" ] || blocked "the worktree is locked: ${lock#locked}"

  for name in rebase-merge rebase-apply BISECT_START; do
    file="$(git -C "$WORKTREE" rev-parse --path-format=absolute --git-path "$name")" ||
      inconclusive "cannot check for a rebase or bisect"
    if [ -e "$file" ] || [ -L "$file" ]; then blocked "a rebase or bisect is in progress: $name exists"; fi
  done
  [ "$branch" = "$want_branch" ] || blocked "expected $want_branch, found ${branch:-an unknown state}"
  [ "$head" = "$want_head" ] || blocked "HEAD is ${head:-unknown}, not $want_head"

  # Git exits with 0 after warning about a directory it cannot read, so check its messages too
  status="$(git -C "$WORKTREE" status --porcelain --untracked-files=all 2>&1)" ||
    inconclusive "git status failed: $status"
  case "$status" in
    '') ;;
    *warning:*) inconclusive "git status gave a warning: $status" ;;
    *) blocked "the worktree is not clean: ${status%%$'\n'*}" ;;
  esac
  passed "the worktree can be removed: $WORKTREE"
}

# Fails the check unless deleting the ref keeps this worktree HEAD reachable
check_head_reachable() {
  # check_head_reachable <repo dir> <ref> <worktree path> <HEAD SHA> <branch>
  local repo="$1" ref="$2" path="$3" head="$4" branch="$5" refs name symref held=false
  if [[ "$head" =~ ^0+$ ]]; then
    # An unborn branch has no commit to protect. Any other HEAD without a commit is a broken one.
    if [ -n "$branch" ] && refs="$(git -C "$repo" for-each-ref "$branch" 2>&1)" && [ -z "$refs" ]; then
      return 0
    fi
    inconclusive "cannot read the HEAD of $path"
  fi
  [ -n "$head" ] || inconclusive "cannot read the HEAD of $path"
  refs="$(git -C "$repo" for-each-ref --contains="$head" --format='%(refname) %(symref)')" ||
    inconclusive "cannot list the refs that contain the HEAD of $path"
  while read -r name symref; do
    if [ "$name" = "$ref" ]; then
      held=true
    elif [ -n "$name" ] && [ -z "$symref" ]; then
      return 0
    fi
    # A symbolic ref does not count. If its target is independent, the target is listed too.
  done <<<"$refs"
  if "$held"; then blocked "only this ref keeps the HEAD of $path reachable: $head"; fi
}

check_private_ref() {
  require_args 3 "$@"
  local repo="$1" ref="$2" want="$3" info name sha symref
  local field path="" index=0 head="" branch="" bare=false complete=false
  require_sha "$want"
  [[ "$ref" =~ ^refs/agent-skills/[^/]+/[0-9]+/[^/]+$ ]] ||
    blocked "not a refs/agent-skills/<skill>/<number>/<run-id> ref: $ref"
  info="$(git -C "$repo" for-each-ref --format='%(refname) %(objectname) %(symref)' "$ref")" ||
    inconclusive "cannot read $ref"
  read -r name sha symref <<<"$info"
  [ "$name" = "$ref" ] || inconclusive "the ref does not exist or cannot be read: $ref"
  [ -z "$symref" ] || blocked "a symbolic ref to $symref: $ref"
  [ "$sha" = "$want" ] || blocked "the ref is at $sha, not $want"

  while IFS= read -r -d '' field; do
    complete=false
    case "$field" in
      "$COMPLETE") complete=true ;;
      "worktree "*) index=$((index + 1)); path="${field#worktree }"; head=""; branch=""; bare=false ;;
      "HEAD "*) head="${field#HEAD }" ;;
      "branch "*) branch="${field#branch }" ;;
      bare) bare=true ;;
      '') "$bare" || check_head_reachable "$repo" "$ref" "$path" "$head" "$branch" ;; # end of an entry
    esac
  done < <(list_worktrees "$repo")
  "$complete" || inconclusive "cannot list the worktrees"
  require_all_listed "$repo" "$index"
  passed "every worktree HEAD stays reachable without $ref"
}

# Prints true if paths that differ only in case name the same file in this checkout
ignores_case() {
  local value rc
  value="$(git -C "$1" config --type=bool --get core.ignorecase)"
  rc=$?
  # 1 means the setting is absent
  [ "$rc" -le 1 ] || return 1
  # The setting can be wrong, e.g. after a move to another filesystem, so also try the filesystem itself
  if [ "$1/.GIT" -ef "$1/.git" ]; then value=true; fi
  printf '%s\n' "${value:-false}"
}

check_ignored_paths() {
  require_args 2 "$@"
  local main sha="$2" found fold
  require_sha "$sha"
  # ls-files lists only the current directory, so start at the root
  main="$(git_path "$1" --show-toplevel)" || inconclusive "not a checkout: $1"
  fold="$(ignores_case "$main")" || inconclusive "cannot read core.ignorecase"

  # tr makes one line per path; a newline in a path becomes \001. Git's messages go to the result, because Git
  # exits with 0 after warning about a directory it cannot read.
  found="$(
    {
      {
        git -C "$main" ls-files --others --ignored --exclude-standard -z && printf '%s\0' "$COMPLETE" &&
          git -C "$main" ls-tree -r --full-tree --name-only -z "$sha" && printf '%s\0' "$COMPLETE"
      } 2>&3 | tr '\n\0' '\001\n' | awk -v complete="$COMPLETE" -v fold="$fold" '
        # Paths are compared by key. Without case sensitivity, the key is in lowercase.
        function key(path) { return fold == "true" ? tolower(path) : path }
        # tolower handles only ASCII here. The vague key is the same for all names that a filesystem might treat as
        # equal, so equal vague keys show a possible collision, not a proven one. "//" keeps them apart from keys.
        function vague_key(path) {
          path = key(path)
          if (path ~ /[\200-\377]/) {
            path = ascii_equivalent(path)
            # A name that still has other characters can equal only another such name
            gsub(/[^\/]*[\200-\377][^\/]*/, "\200", path)
          }
          return "//" path
        }
        # Replace every character that can fold or normalize to ASCII, given as UTF-8 bytes
        function ascii_equivalent(path) {
          # Characters that some filesystems ignore in names (Unicode Default_Ignorable_Code_Point)
          gsub(/\302\255|\315\217|\330\234|\341\205[\237\240]|\341\236[\264\265]|\341\240[\213-\217]/, "", path)
          gsub(/\342\200[\213-\217\252-\256]|\342\201[\240-\257]|\343\205\244|\357\270[\200-\217]/, "", path)
          gsub(/\357\273\277|\357\276\240|\357\277[\260-\270]|\360\233\262[\240-\243]/, "", path)
          gsub(/\360\235\205[\263-\272]|\363\240[\200-\277][\200-\277]/, "", path)
          gsub(/\342\204\252/, "k", path)                    # U+212A Kelvin sign
          gsub(/\305\277/, "s", path)                        # U+017F long s
          gsub(/\304[\260\261]|i\314\207/, "i", path)        # U+0130, U+0131, and U+0130 decomposed
          gsub(/\303\237|\341\272\236/, "ss", path)          # U+00DF, U+1E9E sharp s
          gsub(/\357\254\200/, "ff", path)                   # U+FB00 to U+FB06 ligatures
          gsub(/\357\254\201/, "fi", path)
          gsub(/\357\254\202/, "fl", path)
          gsub(/\357\254\203/, "ffi", path)
          gsub(/\357\254\204/, "ffl", path)
          gsub(/\357\254[\205\206]/, "st", path)
          gsub(/\315\276/, ";", path)                        # U+037E Greek question mark
          gsub(/\341\277\257/, "`", path)                    # U+1FEF Greek varia
          return path
        }
        function add(path, original) {
          ignored[path] = original
          while (sub(/\/[^\/]*$/, "", path)) inside[path] = original
        }
        # The ignored path that collides with an incoming path, or ""
        function find(path) {
          if (path in ignored) return ignored[path]
          if (path in inside) return inside[path]
          while (sub(/\/[^\/]*$/, "", path)) if (path in ignored) return ignored[path]
          return ""
        }
        $0 == complete { listings++; next }
        listings == 0 {
          sub(/\/$/, "")   # a nested repository is listed as one directory
          add(key($0), $0)
          if (fold == "true") add(vague_key($0), $0)
          next
        }
        collision != "" { next }
        {
          hit = find(key($0))
          if (hit != "") { collision = hit (hit == $0 ? "" : " (incoming " $0 ")"); next }
          if (fold == "true" && unsure == "") {
            hit = find(vague_key($0))
            if (hit != "") unsure = hit " and incoming " $0
          }
        }
        END {
          if (listings != 2) print "a listing is incomplete"
          else if (collision != "") print "collision: " collision
          else if (unsure != "") print "these may be the same file on this filesystem: " unsure
          else print "clear"
        }'
    } 3>&1
  )" || inconclusive "the comparison failed: $found"
  case "$found" in
    clear) passed "no ignored path collides with $sha" ;;
    "collision: "*) blocked "the pull would overwrite an ignored path: ${found#collision: }" ;;
    *) inconclusive "cannot compare the ignored paths: $found" ;;
  esac
}

command="${1:-}"
[ $# -eq 0 ] || shift
case "$command" in
  acquire-guard) acquire_guard "$@" ;;
  release-guard) release_guard "$@" ;;
  worktree) check_worktree "$@" ;;
  private-ref) check_private_ref "$@" ;;
  ignored-paths) check_ignored_paths "$@" ;;
  *) inconclusive "unknown command '$command'; see the usage in the script header" ;;
esac
