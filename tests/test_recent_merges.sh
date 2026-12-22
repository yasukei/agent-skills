#!/usr/bin/env bash
# Tests for skills/review-pr/scripts/recent_merges.sh.
# A fake gh (tests/fake-bin/gh) goes first in PATH and serves REST responses from files.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$ROOT/skills/review-pr/scripts/recent_merges.sh"
# shellcheck source=tests/lib.sh
. "$ROOT/tests/lib.sh"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

export PATH="$ROOT/tests/fake-bin:$PATH"
export FAKE_REST_DIR="$WORK/rest"
export FAKE_GH_LOG="$WORK/gh.log"
PULLS="$FAKE_REST_DIR/repos_o_r_pulls.json"

run() {
  : >"$FAKE_GH_LOG"
  OUT="$("$SCRIPT" "$@" 2>"$WORK/err")"
  RC=$?
  ERR="$(cat "$WORK/err")"
}

reset() {
  rm -rf "$FAKE_REST_DIR"
  mkdir "$FAKE_REST_DIR"
}

# pulls <jq expression>: a page of PRs. pr(number; merged; updated) takes minutes, and a null merged means closed unmerged.
pulls() {
  jq -n 'def time: if . == null then null else 1767225600 + . * 60 | todate end;
    def pr($n; $merged; $updated): {number: $n, merged_at: ($merged | time), updated_at: ($updated | time),
      merge_commit_sha: "c\($n)"};
    '"$1"
}

# commit <PR number> <number of parents>
commit() {
  jq -n --arg n "$1" --argjson parents "$2" \
    '{parents: [range($parents) | {sha: "p\(.)"}], commit: {message: "Change \($n) (#\($n))\n\nBody"}}' \
    >"$FAKE_REST_DIR/repos_o_r_commits_c$1.json"
}

requests() {
  grep -c 'repos/o/r/pulls?' "$FAKE_GH_LOG"
}

t "a conflicting merge hidden on page two by a bulk update"
# PR n was merged at minute n. PRs 1-96 were updated later, so page one lacks PR 97, which used a merge commit.
reset
pulls '[range(1; 97) | pr(.; .; 1000)] + [range(101; 97; -1) | pr(.; .; .)]' >"$PULLS"
# Page two ends with an old unmerged PR, which shows that no later page matters.
pulls '[pr(97; 97; 97), pr(102; null; 50)]' >"$PULLS.next"
commit 97 2
for n in 96 98 99 100 101; do commit "$n" 1; done
run o/r main
assert_eq 0 "$RC" "exit status ($ERR)"
assert_eq "#97 parents=2 Change 97 (#97)
#98 parents=1 Change 98 (#98)
#99 parents=1 Change 99 (#99)
#100 parents=1 Change 100 (#100)
#101 parents=1 Change 101 (#101)" "$OUT" "last five"
assert_eq 2 "$(requests)" "pages read"

t "stops after one page when no later page can hold a newer merge"
reset
pulls '[pr(20; null; 20)] + [range(9; 0; -1) | pr(.; .; .)]' >"$PULLS"
for n in 5 6 7 8 9; do commit "$n" 1; done
run o/r release/1.0
assert_eq 0 "$RC" "exit status ($ERR)"
assert_eq "#5 #6 #7 #8 #9" "$(cut -d' ' -f1 <<<"$OUT" | paste -sd' ' -)" "last five, unmerged PRs left out"
assert_eq 1 "$(requests)" "pages read"
assert_contains "$(cat "$FAKE_GH_LOG")" "base=release%2F1.0&" "base branch is encoded"

t "a PR repeated on the next page counts once"
reset
pulls '[range(4; 0; -1) | pr(.; .; .)]' >"$PULLS"
pulls '[pr(1; 1; 1)]' >"$PULLS.next"
# Two different pages, then an empty one
cat >"$WORK/gh" <<'GH'
#!/usr/bin/env bash
case "$2" in
  *"&page=1") cat "$FAKE_REST_DIR/repos_o_r_pulls.json" ;;
  *"&page=2") cat "$FAKE_REST_DIR/repos_o_r_pulls.json.next" ;;
  *"&page="*) echo '[]' ;;
  *) cat "$FAKE_REST_DIR/$(tr / _ <<<"$2").json" ;;
esac
GH
chmod +x "$WORK/gh"
for n in 1 2 3 4; do commit "$n" 1; done
PATH="$WORK:$PATH" run o/r main
assert_eq 0 "$RC" "exit status ($ERR)"
assert_eq "#1 #2 #3 #4" "$(cut -d' ' -f1 <<<"$OUT" | paste -sd' ' -)" "fewer than five"

t "no merged PRs"
reset
echo '[]' >"$PULLS"
run o/r main
assert_eq 0 "$RC" "exit status ($ERR)"
assert_eq "" "$OUT" "output"

t "a failed or malformed response prints no partial list"
reset
run o/r main
assert_eq "3 " "$RC $OUT" "failed page"
echo '{"message": "error"}' >"$PULLS"
run o/r main
assert_eq "3 " "$RC $OUT" "malformed page"
pulls '[range(9; 0; -1) | pr(.; .; .)]' >"$PULLS"
for n in 5 6 7 8; do commit "$n" 1; done
run o/r main
assert_eq "3 " "$RC $OUT" "failed commit"
assert_contains "$ERR" "#9" "stderr names the PR"

t "usage errors"
for args in "" "o/r" "o main" "o/r main extra"; do
  # shellcheck disable=SC2086
  run $args
  assert_eq 2 "$RC" "exit status for '$args'"
done

done_testing
