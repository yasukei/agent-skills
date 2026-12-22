#!/usr/bin/env bash
# List every review thread of a PR, with every comment, as one JSON object.
#
#   review_threads.sh <OWNER/REPO> <PR number>
#
# Tries GraphQL first. Only if GraphQL returns HTTP 403 (Claude Code on the web), it uses the CCR route for the
# threads and REST for their comments. The CCR route exists only there, and returns 404 elsewhere.
# Requires: gh (authenticated), jq
#
# Output: {"source": "graphql"|"ccr", "complete": true|false, "problems": ["..."], "threads": [{
#            "id", "resolved", "outdated", "path", "line", "rootCommentId", "prReview", "signature",
#            "authorRepliedLast", "comments": [{"id", "author", "createdAt", "url", "body"}]}]}
#   complete           false if anything could not be read. Threads or comments are then missing from the list, so
#                      the PR is not ready to merge. Each entry in problems says what failed.
#   id                 the GraphQL thread ID. null with ccr: reply and resolve by rootCommentId there
#   line               null for a file-level comment, and can be null on an outdated thread
#   prReview           whether the root comment carries the review-pr marker. null if the root could not be read
#   signature          {agent, model, effort, session} of the root comment. null if it has none or prReview is null
#   authorRepliedLast  whether the last comment is a reply without the review-pr marker. null if comments are missing
#                      or invalid.
#                      The marker cannot tell the author from a third person, so check the comment's author too.
# Exit status: 0 with the complete list, 2 for a usage error, 3 with an incomplete one (complete is false).
set -euo pipefail

if [ $# -ne 2 ] || ! [[ "$1" =~ ^[^/[:space:]]+/[^/[:space:]]+$ ]] || ! [[ "$2" =~ ^[1-9][0-9]*$ ]]; then
  echo "usage: $0 <OWNER/REPO> <PR number>" >&2
  exit 2
fi
OWNER="${1%%/*}"
NAME="${1##*/}"
PR="$2"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
echo '[]' >"$TMP/threads"
: >"$TMP/problems"

# problem <what failed>: record it as one line, with the last error message
problem() {
  printf '%s: %s\n' "$1" "$(tr '\n' ' ' <"$TMP/error")" | tee -a "$TMP/problems" >&2
}

# Print the HTTP status gh reports for the failed request. gh ends its message with it, as in
# "gh: <message> (HTTP 403)". The message itself may name another status.
error_status() {
  sed -nE 's/^(.*[ (])?HTTP ([0-9]{3})\)?$/\2/p' "$TMP/error" | tail -n 1
}

COMMENTS='pageInfo { hasNextPage endCursor }
  nodes { databaseId body createdAt url author { login } }'
# shellcheck disable=SC2016
THREADS_QUERY='query($owner: String!, $name: String!, $pr: Int!, $cursor: String) {
  repository(owner: $owner, name: $name) { pullRequest(number: $pr) {
    reviewThreads(first: 100, after: $cursor) {
      pageInfo { hasNextPage endCursor }
      nodes { id isResolved isOutdated path line comments(first: 50) { '"$COMMENTS"' } }
    }
  } }
}'
# shellcheck disable=SC2016
COMMENTS_QUERY='query($id: ID!, $cursor: String!) {
  node(id: $id) { ... on PullRequestReviewThread { comments(first: 100, after: $cursor) { '"$COMMENTS"' } } }
}'

# Every field the output uses must be present and valid. A default would turn an unread field into a wrong answer,
# such as an unread reply into one without the marker. null is valid only where GitHub uses it: the line of a
# file-level or outdated thread, and the author of a comment whose account was deleted. The CCR route may omit the
# line, because how it reports a file-level thread is not known.
VALID_JQ='
  def validLine: .line | type | . == "number" or . == "null";
  def validThread:
    type == "object" and (.isResolved | type) == "boolean" and (.isOutdated | type) == "boolean"
    and (.path | type) == "string" and validLine;
  def validComment:
    type == "object" and (.databaseId | type) == "number"
    and all(.body, .createdAt, .url; type == "string")
    and has("author") and (.author == null or (.author | type == "object" and (.login | type) == "string"));'

# Reject anything but a full page, so a malformed response cannot silently end the paging
# shellcheck disable=SC2016
PAGE_JQ="$VALID_JQ"'
  def page($cursor):
    if (.nodes | type) != "array" or (.pageInfo.hasNextPage | type) != "boolean" then error("invalid GraphQL page")
    elif .pageInfo.hasNextPage and (.pageInfo.endCursor | . == null or . == "" or . == $cursor)
    then error("GraphQL cursor did not advance")
    else . end;
  def comments($cursor):
    page($cursor) | if all(.nodes[]; validComment) then .
                    else error("invalid comment") end;
  def response: if (.errors // [] | length) > 0 then error("GraphQL returned errors") else .data end;'

# Read every page of threads. The first request decides whether GraphQL is available, so its failure returns 1
# without recording a problem. A later failure is recorded.
graphql_threads() {
  local cursor="" args
  while true; do
    args=(-f owner="$OWNER" -f name="$NAME" -F pr="$PR")
    [ -z "$cursor" ] || args+=(-f cursor="$cursor")
    if ! gh api graphql -f query="$THREADS_QUERY" "${args[@]}" >"$TMP/response" 2>"$TMP/error"; then
      [ -n "$cursor" ] || return 1
      problem "Could not read a later page of threads"
      return 0
    fi
    if ! jq -s --arg cursor "$cursor" "$PAGE_JQ"'
      if length != 1 then error("expected one GraphQL response") else .[0] end
      | response.repository.pullRequest.reviewThreads | page($cursor)
      | if all(.nodes[]; validThread and has("line") and (.id | type) == "string") then .
        else error("invalid thread") end
      | .nodes[].comments |= comments("")' "$TMP/response" >"$TMP/page" 2>"$TMP/error"; then
      problem "Invalid page of threads"
      return 0
    fi
    jq -s '.[0] + .[1].nodes' "$TMP/threads" "$TMP/page" >"$TMP/merged"
    mv "$TMP/merged" "$TMP/threads"
    cursor="$(jq -r 'if .pageInfo.hasNextPage then .pageInfo.endCursor else "" end' "$TMP/page")"
    [ -n "$cursor" ] || return 0
  done
}

# Read the remaining comments of threads that have more than one page
graphql_comments() {
  local next id cursor
  while true; do
    next="$(jq -r 'first(.[] | select(.comments.pageInfo.hasNextPage) | [.id, .comments.pageInfo.endCursor] | @tsv)' \
      "$TMP/threads")"
    [ -n "$next" ] || return 0
    IFS=$'\t' read -r id cursor <<<"$next"
    if ! gh api graphql -f query="$COMMENTS_QUERY" -f id="$id" -f cursor="$cursor" >"$TMP/response" 2>"$TMP/error"; then
      problem "Could not read all comments of thread $id"
      return 0
    fi
    if ! jq -s --arg cursor "$cursor" "$PAGE_JQ"'
      if length != 1 then error("expected one GraphQL response") else .[0] end
      | response.node.comments | comments($cursor)' "$TMP/response" >"$TMP/page" 2>"$TMP/error"; then
      problem "Invalid page of comments of thread $id"
      return 0
    fi
    jq --arg id "$id" --slurpfile page "$TMP/page" '
      (.[] | select(.id == $id) | .comments) |= $page[0] + {nodes: (.nodes + $page[0].nodes)}' \
      "$TMP/threads" >"$TMP/merged"
    mv "$TMP/merged" "$TMP/threads"
  done
}

# The CCR route returns {resolved, outdated, path, line, comment_ids} per thread, in one response without paging.
# Convert it to the GraphQL shape, looking the comments up by ID in the REST list. Read the threads first, so a
# comment posted between the two requests shows up as one that no thread lists.
ccr_threads() {
  local base="repos/$OWNER/$NAME/pulls/$PR" failed=false
  if ! gh api "$base/ccr/review_threads" >"$TMP/response" 2>"$TMP/error"; then
    problem "Could not read the threads through the CCR route"
    return 0
  fi
  if ! jq -s "$VALID_JQ"'
    if length == 1 and (.[0] | type) == "array" and all(.[0][]; type == "object") then .[0]
    else error("expected a list of threads") end
    | map({isResolved: .resolved, isOutdated: .outdated, path, line, comment_ids})
    | if all(.[]; validThread and (.comment_ids | type == "array" and length > 0 and all(.[]; type == "number")))
      then . else error("invalid thread") end' "$TMP/response" >"$TMP/ccr" 2>"$TMP/error"; then
    problem "Invalid response from the CCR route"
    return 0
  fi
  if ! gh api --paginate "$base/comments?per_page=100" >"$TMP/response" 2>"$TMP/error"; then
    failed=true
    problem "Could not read all review comments"
  fi
  # On a failure, keep the pages already read. The others leave gaps, which the output reports.
  if ! jq -s --argjson failed "$failed" "$VALID_JQ"'
    if $failed or (length > 0 and all(.[]; type == "array")) then [.[] | arrays[]]
    else error("expected a list of comments") end
    | if all(.[]; type == "object" and (.id | type) == "number") then . else error("comment without an ID") end
    | map({databaseId: .id, replyTo: .in_reply_to_id, body, createdAt: .created_at, url: .html_url}
          + if has("user") then {author: .user} else {} end
          | if validComment then . else {databaseId, replyTo, missing: true} end)' "$TMP/response" >"$TMP/comments" 2>"$TMP/error"; then
    problem "Invalid list of review comments"
    echo '[]' >"$TMP/comments"
  fi
  jq --slurpfile comments "$TMP/comments" '
    ($comments[0] | map({key: (.databaseId | tostring), value: .}) | from_entries) as $byId
    | ([.[].comment_ids[] | {key: tostring, value: true}] | from_entries) as $listed
    | [$comments[0][] | select($listed[.databaseId | tostring] | not)] as $unlisted
    | {unlisted: [$unlisted[].databaseId],
       threads: [.[] | .comment_ids[0] as $root | {
         id: null, isResolved, isOutdated, path, line,
         unlistedReply: any($unlisted[]; .replyTo == $root),
         comments: {pageInfo: {hasNextPage: false},
                    nodes: [.comment_ids[] | $byId[tostring] // {databaseId: ., missing: true}]}}]}' \
    "$TMP/ccr" >"$TMP/joined"
  jq .threads "$TMP/joined" >"$TMP/threads"
  jq -r '.unlisted | map(tostring) | join(", ")' "$TMP/joined" >"$TMP/error"
  if [ "$(jq '.unlisted | length' "$TMP/joined")" -gt 0 ]; then
    problem "The thread list lacks these review comments, probably posted while it was read, so run the script again"
  fi
}

SOURCE=graphql
if graphql_threads; then
  graphql_comments
elif [ "$(error_status)" = 403 ]; then
  SOURCE=ccr
  # Keep the reason for the fallback, because a 403 can have other causes (SAML SSO, rate limit)
  cp "$TMP/error" "$TMP/graphql-error"
  ccr_threads
  if [ -s "$TMP/problems" ]; then
    cp "$TMP/graphql-error" "$TMP/error"
    problem "GraphQL was rejected before the fallback"
  fi
else
  problem "Could not read the threads through GraphQL"
fi

jq --arg source "$SOURCE" --rawfile problems "$TMP/problems" '
  def signature:
    [match("<!-- agent-signature v=1 agent=(\\S+) model=(\\S+) effort=(\\S+) session=(\\S+) -->"; "g")] | last
    | if . == null then null
      else [.captures[].string] | {agent: .[0], model: .[1], effort: .[2], session: .[3]} end;
  def marked: contains("<!-- pr-review -->");
  [.[] | .comments.nodes as $all
    | ($all[0] // {missing: true}) as $root
    | (.comments.pageInfo.hasNextPage or $all == [] or any($all[]; .missing) or .unlistedReply == true) as $gap
    | {gap: $gap, thread: {
        id, resolved: .isResolved, outdated: .isOutdated, path, line,
        rootCommentId: $root.databaseId,
        prReview: (if $root.missing then null else $root.body | marked end),
        signature: (if $root.missing then null else $root.body | signature end),
        authorRepliedLast: (if $gap then null else ($all | length) > 1 and ($all[-1].body | marked | not) end),
        comments: [$all[] | select(.missing | not)
                   | {id: .databaseId, author: (.author.login // "ghost"), createdAt, url, body}]}}] as $threads
  | (($problems | split("\n") | map(select(. != "")))
     + [$threads[] | select(.gap) | .thread
        | "Comments are missing or invalid in the thread at \(.path):\(.line // "-") (root comment \(.rootCommentId))"]) as $problems
  | {source: $source, complete: ($problems == []), problems: $problems, threads: [$threads[].thread]}' \
  "$TMP/threads" >"$TMP/result"
cat "$TMP/result"
jq -e .complete "$TMP/result" >/dev/null || {
  echo "review_threads.sh: the thread list is incomplete" >&2
  exit 3
}
