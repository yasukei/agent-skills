#!/usr/bin/env bash
# Tests for skills/review-pr/scripts/review_threads.sh.
# A fake gh (tests/fake-bin/gh) goes first in PATH and serves GraphQL pages and REST responses from files.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$ROOT/skills/review-pr/scripts/review_threads.sh"
# shellcheck source=tests/lib.sh
. "$ROOT/tests/lib.sh"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

export PATH="$ROOT/tests/fake-bin:$PATH"
export FAKE_GRAPHQL="$WORK/graphql.json"
export FAKE_REST_DIR="$WORK/rest"
export FAKE_GH_LOG="$WORK/gh.log"
mkdir "$FAKE_REST_DIR"
CCR="$FAKE_REST_DIR/repos_o_r_pulls_1_ccr_review_threads.json"
REST_COMMENTS="$FAKE_REST_DIR/repos_o_r_pulls_1_comments.json"
GRAPHQL_403='gh: GitHub GraphQL is not available from Claude Code sessions; use the REST API. (HTTP 403)'

run() {
  : >"$FAKE_GH_LOG"
  OUT="$("$SCRIPT" "$@" 2>"$WORK/err")"
  RC=$?
  ERR="$(cat "$WORK/err")"
}

query() {
  jq -c "$1" <<<"$OUT"
}

assert_incomplete() {
  # assert_incomplete <expected part of problems>
  assert_eq 3 "$RC" "exit status"
  assert_eq false "$(query .complete)" "complete"
  assert_contains "$(query .problems)" "$1" "problems"
  assert_contains "$ERR" "incomplete" "stderr"
}

# shellcheck disable=SC2016
JQ_LIB='
  def info($next): {hasNextPage: ($next != null), endCursor: $next};
  def comment($id; $body): {databaseId: $id, body: $body, createdAt: "2026-01-01T00:00:00Z", url: "u\($id)",
                            author: {login: "alice"}};
  def thread($n; $next): {id: "T\($n)", isResolved: true, isOutdated: false, path: "a.sh", line: $n,
    comments: {pageInfo: info($next), nodes: [comment($n * 1000; "finding\n<!-- pr-review -->")]}};
  def threads($next; $nodes): {data: {repository: {pullRequest: {reviewThreads:
    {pageInfo: info($next), nodes: $nodes}}}}};
  def replies($next; $nodes): {data: {node: {comments: {pageInfo: info($next), nodes: $nodes}}}};'

# 101 threads on two pages. Thread 101 is unresolved, and the author's reply is on its second page of comments.
two_pages() {
  rm -f "$FAKE_GRAPHQL"*
  jq -n "$JQ_LIB"'threads("P2"; [range(1; 101) | thread(.; null)])' >"$FAKE_GRAPHQL"
  jq -n "$JQ_LIB"'threads(null; [thread(101; "C2") | .isResolved = false])' >"$FAKE_GRAPHQL..P2"
  jq -n "$JQ_LIB"'replies(null; [comment(101001; "Fixed.\n<!-- issue-to-pr -->")])' >"$FAKE_GRAPHQL.T101.C2"
}

t "more than 100 threads, with a reply on the second page of comments"
two_pages
run o/r 1
assert_eq 0 "$RC" "exit status ($ERR)"
assert_eq '["graphql",true,[],101]' "$(query '[.source, .complete, .problems, (.threads | length)]')" "summary"
assert_eq '[["T101",[101000,101001],true]]' \
  "$(query '[.threads[] | select(.resolved | not) | [.id, [.comments[].id], .authorRepliedLast]]')" "unresolved thread"
assert_eq 3 "$(grep -c '^api graphql' "$FAKE_GH_LOG")" "requests"

t "three pages of comments, ending with the reviewer"
jq -n "$JQ_LIB"'replies("C3"; [comment(101001; "Fixed.")])' >"$FAKE_GRAPHQL.T101.C2"
jq -n "$JQ_LIB"'replies(null; [comment(101002; "Confirmed.\n<!-- pr-review -->")])' >"$FAKE_GRAPHQL.T101.C3"
run o/r 1
assert_eq 0 "$RC" "exit status ($ERR)"
assert_eq '[[101000,101001,101002],false]' "$(query '.threads[100] | [[.comments[].id], .authorRepliedLast]')" "comments"

t "a failed last page of threads"
two_pages
echo 'gh: Bad Gateway (HTTP 502)' >"$FAKE_GRAPHQL..P2.err"
run o/r 1
assert_incomplete "later page of threads: gh: Bad Gateway"
assert_eq 100 "$(query '.threads | length')" "threads already read"

t "HTTP 403 on a later page does not start the fallback"
echo 'gh: You have exceeded a secondary rate limit (HTTP 403)' >"$FAKE_GRAPHQL..P2.err"
run o/r 1
assert_incomplete "secondary rate limit"
assert_eq '"graphql"' "$(query .source)" "source"
assert_eq 0 "$(grep -c ccr "$FAKE_GH_LOG")" "requests to the CCR route"

t "a failed last page of comments"
two_pages
echo 'gh: Bad Gateway (HTTP 502)' >"$FAKE_GRAPHQL.T101.C2.err"
run o/r 1
assert_incomplete "comments of thread T101"
assert_eq '[101,null]' "$(query '[(.threads | length), .threads[100].authorRepliedLast]')" "last reply is unknown"

t "malformed pages"
for bad in '{"data":{"repository":{"pullRequest":null}}}' '{"data":{}}' '' 'not JSON' \
  "$(jq -n "$JQ_LIB"'threads("P2"; [])')" \
  "$(jq -n "$JQ_LIB"'threads(null; [null])')" \
  "$(jq -n "$JQ_LIB"'threads(null; []) | del(.. | .pageInfo?)')" \
  "$(jq -n "$JQ_LIB"'threads(null; []) + {errors: [{message: "x"}]}')"; do
  two_pages
  printf '%s' "$bad" >"$FAKE_GRAPHQL..P2"
  run o/r 1
  assert_incomplete "Invalid page of threads"
  assert_eq 100 "$(query '.threads | length')" "threads already read for '$bad'"
done
two_pages
jq -n "$JQ_LIB"'replies("C2"; [comment(101001; "x")])' >"$FAKE_GRAPHQL.T101.C2"
run o/r 1
assert_incomplete "Invalid page of comments of thread T101"

t "missing or invalid fields in a GraphQL thread or comment"
# The first case changes nothing, to show that the others fail because of their change
for change in . 'del(.isResolved)' 'del(.isOutdated)' '.isOutdated = null' 'del(.path)' 'del(.line)' '.line = "1"' \
  'del(.comments)' 'del(.comments.nodes[0].databaseId)' 'del(.comments.nodes[0].body)' \
  '.comments.nodes[0].createdAt = null' 'del(.comments.nodes[0].url)' 'del(.comments.nodes[0].author)' \
  '.comments.nodes[0].author = {}'; do
  two_pages
  jq -n "$JQ_LIB"'threads(null; [thread(101; null) | '"$change"'])' >"$FAKE_GRAPHQL..P2"
  run o/r 1
  if [ "$change" = . ]; then
    assert_eq 0 "$RC" "exit status without a change ($ERR)"
  else
    assert_incomplete "Invalid page of threads"
    assert_eq 100 "$(query '.threads | length')" "valid threads for '$change'"
  fi
done
two_pages
jq -n "$JQ_LIB"'replies(null; [comment(101001; "x") | del(.body)])' >"$FAKE_GRAPHQL.T101.C2"
run o/r 1
assert_incomplete "Invalid page of comments of thread T101"
assert_eq null "$(query '.threads[100].authorRepliedLast')" "last reply is unknown"

t "null is valid for the author of a deleted account"
jq -n "$JQ_LIB"'threads(null; [thread(1; null) | .comments.nodes[0].author = null])' >"$FAKE_GRAPHQL"
run o/r 1
assert_eq 0 "$RC" "exit status ($ERR)"
assert_eq '"ghost"' "$(query '.threads[0].comments[0].author')" "author"

t "no threads"
jq -n "$JQ_LIB"'threads(null; [])' >"$FAKE_GRAPHQL"
run o/r 1
assert_eq 0 "$RC" "exit status ($ERR)"
assert_eq '{"source":"graphql","complete":true,"problems":[],"threads":[]}' "$(query .)" "output"

# The same threads for GraphQL and for the CCR route: a signed finding with two signatures (the last one counts),
# a finding without a signature that has only the root, and another reviewer's thread with a reply
# shellcheck disable=SC2016
FIELDS='
  def sign($s): "<!-- agent-signature v=1 agent=codex model=m effort=high session=\($s) -->\n";
  [ {id: "A", isResolved: false, isOutdated: true, path: "a.sh", line: null, bodies: [
      "Quote \(sign("old"))\(sign("s1"))<!-- pr-review -->", "Done.\n<!-- issue-to-pr -->"]},
    {id: "B", isResolved: false, isOutdated: false, path: "b.sh", line: 5, bodies: ["x\n<!-- pr-review -->"]},
    {id: "C", isResolved: true, isOutdated: false, path: "c.sh", line: 6, bodies: ["plain", "reply"]} ]
  | to_entries | map(.key as $n | .value | .comments = [.bodies | to_entries[] | comment($n * 10 + .key; .value)])'
expected='[["a.sh",null,false,true,0,true,{"agent":"codex","model":"m","effort":"high","session":"s1"},true],
  ["b.sh",5,false,false,10,true,null,false],["c.sh",6,true,false,20,false,null,true]]'
summary='[.threads[] | [.path, .line, .resolved, .outdated, .rootCommentId, .prReview, .signature, .authorRepliedLast]]'

t "every field with GraphQL"
jq -n "$JQ_LIB$FIELDS"' | threads(null; map(.comments |= {pageInfo: info(null), nodes: .}))' >"$FAKE_GRAPHQL"
run o/r 1
assert_eq 0 "$RC" "exit status ($ERR)"
assert_eq "$(jq -c . <<<"$expected")" "$(query "$summary")" "fields"
assert_eq '["A","B","C"]' "$(query '[.threads[].id]')" "thread IDs"
assert_eq '{"id":1,"author":"alice","createdAt":"2026-01-01T00:00:00Z","url":"u1","body":"Done.\n<!-- issue-to-pr -->"}' \
  "$(query '.threads[0].comments[1]')" "comment"
COMMENTS="$(query '[.threads[].comments]')"

t "HTTP 403 falls back to the CCR route, with the same fields"
export FAKE_GRAPHQL_RC=1 FAKE_GRAPHQL_ERR="$GRAPHQL_403"
write_ccr() {
  jq -n "$JQ_LIB$FIELDS"' | map({resolved: .isResolved, outdated: .isOutdated, path, line,
    comment_ids: [.comments[].databaseId]})' >"$CCR"
  # Two pages, as gh api --paginate prints them
  jq -n "$JQ_LIB$FIELDS"' | [.[].comments | .[0].databaseId as $root | .[] | {id: .databaseId, body,
    created_at: .createdAt, html_url: .url, user: {login: .author.login}}
    + if .databaseId == $root then {} else {in_reply_to_id: $root} end] | .[:3], .[3:]' >"$REST_COMMENTS"
  rm -f "$CCR.err" "$REST_COMMENTS.err"
}
write_ccr
run o/r 1
assert_eq 0 "$RC" "exit status ($ERR)"
assert_eq '["ccr",true,[]]' "$(query '[.source, .complete, .problems]')" "summary"
assert_eq "$(jq -c . <<<"$expected")" "$(query "$summary")" "fields"
assert_eq '[null,null,null]' "$(query '[.threads[].id]')" "thread IDs"
assert_eq "$COMMENTS" "$(query '[.threads[].comments]')" "comments"

t "fallback: the last page of comments is missing"
jq -s '.[0]' "$REST_COMMENTS" >"$WORK/first" && mv "$WORK/first" "$REST_COMMENTS"
run o/r 1
assert_incomplete "Comments are missing or invalid in the thread at c.sh:6"
assert_eq '[true,false,null]' "$(query '[.threads[].authorRepliedLast]')" "last replies"
assert_eq '[null,20]' "$(query '.threads[2] | [.prReview, .rootCommentId]')" "unread root"

# rest_comments <jq filter>: replace the REST comments with the filter's result on the complete list
rest_comments() {
  write_ccr
  jq -s "add | $1" "$REST_COMMENTS" >"$WORK/changed" && mv "$WORK/changed" "$REST_COMMENTS"
}

t "fallback: a thread opened after the thread list was read"
rest_comments '. + [.[0] + {id: 99}]'
run o/r 1
assert_incomplete "run the script again: 99"
assert_eq '[true,false,true]' "$(query '[.threads[].authorRepliedLast]')" "other threads keep their state"
echo '[]' >"$CCR"
run o/r 1
assert_incomplete "run the script again: 0, 1, 10, 20, 21, 99"

t "fallback: a reply posted after the thread list was read"
rest_comments '. + [.[0] + {id: 99, in_reply_to_id: 10}]'
run o/r 1
assert_incomplete "run the script again: 99"
assert_eq '[true,null,true]' "$(query '[.threads[].authorRepliedLast]')" "last reply is unknown"

t "fallback: a comments response that is not a list"
for bad in '' '{"message":"x"}'; do
  write_ccr
  echo '[]' >"$CCR"
  printf '%s' "$bad" >"$REST_COMMENTS"
  run o/r 1
  assert_incomplete "Invalid list of review comments"
done

t "fallback: failed or malformed requests"
write_ccr
echo 'gh: Bad Gateway (HTTP 502)' >"$REST_COMMENTS.err"
run o/r 1
assert_incomplete "Could not read all review comments"
assert_eq 3 "$(query '.threads | length')" "threads are still listed"
rm "$CCR"
run o/r 1
assert_incomplete "CCR route: gh: Not Found (HTTP 404)"
assert_contains "$(query .problems)" "GraphQL is not available" "reason for the fallback"
for bad in '' '{}' '[null]'; do
  write_ccr
  printf '%s' "$bad" >"$CCR"
  run o/r 1
  assert_incomplete "Invalid response from the CCR route"
done

t "fallback: missing or invalid fields in a thread"
for change in 'del(.resolved)' 'del(.outdated)' 'del(.path)' '.line = "5"' 'del(.comment_ids)' '.comment_ids = []' \
  '.comment_ids = [null]'; do
  write_ccr
  jq ".[1] |= ($change)" "$CCR" >"$WORK/changed" && mv "$WORK/changed" "$CCR"
  run o/r 1
  assert_incomplete "Invalid response from the CCR route"
done

t "fallback: missing or invalid fields in a comment"
for change in 'del(.body)' '.body = null' 'del(.created_at)' 'del(.html_url)' 'del(.user)' '.user = {}'; do
  # The reply in the first thread
  rest_comments "map(if .id == 1 then $change else . end)"
  run o/r 1
  assert_incomplete "Comments are missing or invalid in the thread at a.sh:-"
  assert_eq '[null,false,true]' "$(query '[.threads[].authorRepliedLast]')" "last reply is unknown for '$change'"
  assert_eq '[true,"s1"]' "$(query '.threads[0] | [.prReview, .signature.session]')" "the root is still read"
done
rest_comments 'map(if .id == 0 then del(.body) else . end)'
run o/r 1
assert_incomplete "Comments are missing or invalid in the thread at a.sh:-"
assert_eq '[null,null,null]' "$(query '.threads[0] | [.prReview, .signature, .authorRepliedLast]')" "unread root"
rest_comments 'map(if .id == 1 then del(.id) else . end)'
run o/r 1
assert_incomplete "Invalid list of review comments"
rest_comments 'map(.user = null)'
run o/r 1
assert_eq 0 "$RC" "exit status for a deleted account ($ERR)"
assert_eq '"ghost"' "$(query '.threads[0].comments[0].author')" "author of a deleted account"

t "other errors do not fall back"
write_ccr
for error in 'gh: Bad Gateway (HTTP 502)' 'gh: Not Found (HTTP 404)' 'error connecting to api.github.com' \
  'gh: upstream said HTTP 403 (HTTP 502)' "gh: Could not resolve to a PullRequest with the number of 403."; do
  FAKE_GRAPHQL_ERR="$error" run o/r 1
  assert_incomplete "$error"
  assert_eq '["graphql",0]' "$(query '[.source, (.threads | length)]')" "source and threads"
  assert_eq 1 "$(grep -c '^api ' "$FAKE_GH_LOG")" "requests"
done

t "usage errors make no request"
for args in "" "o/r" "o 1" "o/r/x 1" "o/r x" "o/r 0" "o/r 1 2"; do
  # shellcheck disable=SC2086
  run $args
  assert_eq 2 "$RC" "exit status for '$args'"
  assert_contains "$ERR" "usage:" "stderr for '$args'"
done
assert_eq "" "$(cat "$FAKE_GH_LOG")" "requests"

done_testing
