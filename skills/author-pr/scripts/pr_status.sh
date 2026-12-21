#!/usr/bin/env bash
# Print the state of a PR (CI, reviews, review threads, PR comments) as one JSON object.
# Usage: pr_status.sh <PR number> [owner/repo]
#   Without owner/repo, the repository of the current directory is used.
# Requires: gh (authenticated), jq
#
# Normally uses GraphQL and gh pr checks. Where GraphQL is rejected with 403
# (Claude Code on the web, etc.), it switches to the REST API and the CCR route for review threads
# (GET /repos/{owner}/{repo}/pulls/{n}/ccr/review_threads).
# If gh pr checks lacks --json or cannot access checks, only CI switches to REST.
# The JSON has the same shape on both paths, except that on the REST path
# reviewDecision is always null and threads[].id (the GraphQL thread ID) is null.
set -euo pipefail

if [ $# -lt 1 ]; then
  echo "usage: $0 <PR number> [owner/repo]" >&2
  exit 1
fi

PR="$1"
# gh repo view uses GraphQL, so resolve the current repository through REST
# shellcheck disable=SC2016
REPO="${2:-$(gh api 'repos/{owner}/{repo}' --jq .full_name)}"
OWNER="${REPO%%/*}"
NAME="${REPO##*/}"

TMP="$(mktemp -d)"
API=graphql
CHECKS_SOURCE=gh
# When the REST path fails, also print the GraphQL error that triggered the switch,
# so the cause can be traced when the 403 was not a GraphQL rejection (SAML SSO, etc.)
on_exit() {
  local rc=$?
  if [ "$rc" -ne 0 ] && [ "$API" = rest ]; then
    echo "Failed to fetch through REST. The GraphQL error before switching to REST:" >&2
    cat "$TMP/graphql.err" >&2
  fi
  rm -rf "$TMP"
}
trap on_exit EXIT

# Share selections between the first request and each independent continuation.
REVIEWS='pageInfo { hasPreviousPage startCursor }
  nodes { id author { login __typename } state submittedAt body commit { oid } }'
COMMENTS='pageInfo { hasPreviousPage startCursor }
  nodes { databaseId author { login __typename } body createdAt url }'
REPLIES='pageInfo { hasNextPage endCursor }
  nodes { databaseId author { login __typename } body createdAt url pullRequestReview { id } }'
THREADS="pageInfo { hasNextPage endCursor }
  nodes {
    id isResolved isOutdated path line
    comments(first: 50) { $REPLIES }
  }"

# shellcheck disable=SC2016
QUERY='
query($owner: String!, $name: String!, $pr: Int!) {
  repository(owner: $owner, name: $name) {
    pullRequest(number: $pr) {
      id url state isDraft mergeable reviewDecision
      author { login }
      headRefName headRefOid baseRefName
      reviews(last: 50) { '"$REVIEWS"' }
      reviewThreads(first: 100) { '"$THREADS"' }
      comments(last: 50) { '"$COMMENTS"' }
    }
  }
}'

# Return the next outstanding connection, including comments on newly fetched threads.
# Validate even terminal pages so a missing connection cannot silently end pagination.
next_page() {
  jq -er '
    def cursor($more; $key):
      if (.nodes | type) != "array" or (.pageInfo[$more] | type) != "boolean"
      then error("Invalid GraphQL connection")
      elif .pageInfo[$more] == false then empty
      elif (.pageInfo[$key] | type) == "string" and (.pageInfo[$key] | length) > 0
      then .pageInfo[$key]
      else error("Missing GraphQL cursor") end;
    def earlier: cursor("hasPreviousPage"; "startCursor");
    def later: cursor("hasNextPage"; "endCursor");
    first(
      ((.reviews | earlier) as $c | ["reviews", .id, $c]),
      ((.comments | earlier) as $c | ["comments", .id, $c]),
      ((.reviewThreads | later) as $c | ["reviewThreads", .id, $c]),
      (.reviewThreads.nodes[] | (.comments | later) as $c | ["replies", .id, $c])
    ) // ["done"] | @tsv' "$TMP/pr.json"
}

graphql_pages() {
  local page kind id cursor type field args selection query
  jq -e '.data.repository.pullRequest' "$TMP/graphql.json" >"$TMP/pr.json"
  while true; do
    page="$(next_page)"
    IFS=$'\t' read -r kind id cursor <<<"$page"
    [ "$kind" != "done" ] || break
    type=PullRequest
    field="$kind"
    # shellcheck disable=SC2016
    case "$kind" in
      reviews) args='last: 50, before: $cursor' selection="$REVIEWS" ;;
      comments) args='last: 50, before: $cursor' selection="$COMMENTS" ;;
      reviewThreads) args='first: 100, after: $cursor' selection="$THREADS" ;;
      replies) type=PullRequestReviewThread field=comments args='first: 50, after: $cursor' selection="$REPLIES" ;;
    esac
    query="query(\$id: ID!, \$cursor: String!) {
      node(id: \$id) { ... on $type { $field($args) { $selection } } }
    }"
    gh api graphql -f query="$query" -f id="$id" -f cursor="$cursor" >"$TMP/page.json"
    jq -e --slurpfile response "$TMP/page.json" --arg field "$field" --arg id "$id" \
      --arg kind "$kind" --arg cursor "$cursor" '
      $response[0].data.node[$field] as $page
      | def mergePage:
          if ($response[0].errors | length) > 0 or ($page.nodes | type) != "array"
          then error("Failed to fetch GraphQL page")
          elif $page.pageInfo.startCursor == $cursor or $page.pageInfo.endCursor == $cursor
          then error("GraphQL cursor did not advance")
          elif .pageInfo.hasPreviousPage then $page + {nodes: ($page.nodes + .nodes)}
          else $page + {nodes: (.nodes + $page.nodes)} end;
      if $kind == "replies" then
        (.reviewThreads.nodes[] | select(.id == $id) | .comments) |= mergePage
      else .[$field] |= mergePage end' "$TMP/pr.json" >"$TMP/merged.json"
    mv "$TMP/merged.json" "$TMP/pr.json"
  done
}

# Convert the REST responses into the same shape as GraphQL's pullRequest and print it.
# Arguments: files with the JSON of the PR, reviews, review comments, PR comments and the CCR route's threads
rest_pr_json() {
  jq -n --slurpfile pr "$1" --slurpfile reviews "$2" --slurpfile comments "$3" \
    --slurpfile issueComments "$4" --slurpfile threads "$5" '
    $pr[0] as $pr
    | def author: { login: (.user.login // "ghost"), __typename: (if .user.type == "Bot" then "Bot" else "User" end) };
      def node: { databaseId: .id, author: author, body: (.body // ""), createdAt: .created_at, url: .html_url };
    ($comments[0] | map({
      key: (.id | tostring), value: (node + { pullRequestReview: { id: .pull_request_review_id } })
    }) | from_entries) as $byId
    | {
        url: $pr.html_url,
        state: (if $pr.merged then "MERGED" elif $pr.state == "closed" then "CLOSED" else "OPEN" end),
        isDraft: $pr.draft,
        mergeable: (if $pr.mergeable == true then "MERGEABLE"
                    elif $pr.mergeable == false then "CONFLICTING"
                    else "UNKNOWN" end),
        reviewDecision: null,
        author: { login: $pr.user.login },
        headRefName: $pr.head.ref,
        headRefOid: $pr.head.sha,
        baseRefName: $pr.base.ref,
        reviews: { nodes: [ $reviews[0][] | {
          id, author: author, state, submittedAt: .submitted_at, body: (.body // ""),
          commit: (if .commit_id then { oid: .commit_id } else null end)
        } ] },
        # The CCR route returns only comment IDs per thread, so look up bodies etc. in the review comment list.
        # Drop comments missing from the list (e.g. from a pending review), and threads left with no comments
        reviewThreads: { nodes: [ $threads[0][] | {
          id: null, isResolved: .resolved, isOutdated: .outdated, path, line,
          comments: { nodes: [ .comment_ids[] | tostring | $byId[.] | select(. != null) ] }
        } | select(.comments.nodes | length > 0) ] },
        comments: { nodes: [ $issueComments[0][] | node ] }
      }'
}

# Convert the REST checks (check runs or Actions jobs, plus commit statuses) into the same shape as
# gh pr checks --json name,state,bucket,link,workflow and print them. Bucketing and deduplication follow gh pr checks.
# Arguments: files with the JSON of the check runs, commit statuses and workflow runs
rest_checks_json() {
  jq -n --slurpfile runs "$1" --slurpfile statuses "$2" --slurpfile workflowRuns "$3" '
    # GitHub can publish a conclusion while status still says in_progress.
    def bucket($state):
      if .conclusion == null and .status != "completed" then "pending"
      elif $state == "CANCELLED" then "cancel"
      elif $state == "SUCCESS" then "pass"
      elif ($state | IN("NEUTRAL", "SKIPPED")) then "skipping"
      else "fail" end;
    ($workflowRuns[0] | map({ key: (.check_suite_id | tostring), value: { name, event } }) | from_entries) as $workflow
    # When a workflow is re-run on the same commit, check-runs also returns same-named checks from the old check suite.
    # Like gh pr checks, keep only the most recently started one per check name, workflow name and event.
    # A check suite whose workflow run is unknown (fetch failure, an app other than Actions, etc.) is treated as
    # separate checks per check suite, so it does not hide failures in another workflow
    | [ $runs[0] | to_entries[]
        | .key as $i | .value
        | (.check_suite.id | tostring) as $suite
        | (.workflow // $workflow[$suite]) as $wf
        | ((.conclusion // .status // "") | ascii_upcase) as $state
        | { i: $i,
            key: (if .workflowRun then [.id] elif $wf then [.name, $wf.name, $wf.event] else [.name, "", "", $suite] end),
            startedAt: (.started_at // ""),
            check: { name, state: $state, bucket: bucket($state),
                     link: (.details_url // .html_url // ""),
                     workflow: ($wf.name // "") } } ]
    | group_by(.key) | map(max_by([.startedAt, -.i])) | sort_by(.i) | map(.check)
    # Commit statuses come back with only the latest per context
    + [ $statuses[0][]
        | (.state | ascii_upcase) as $state
        | { name: .context, state: $state,
            bucket: (if $state == "SUCCESS" then "pass" elif $state == "PENDING" then "pending" else "fail" end),
            link: (.target_url // ""), workflow: "" } ]'
}

# gh api --paginate prints the JSON of each page concatenated. Join the arrays at <field> (the whole page if omitted)
# of each page into one array
paginate() {
  local field="$1"
  shift
  gh api --paginate "$@" | jq -s --arg f "$field" '
    if $f == "" then add // []
    elif length > 0 and all(.[]; (.[$f] | type) == "array") then [.[][$f][]]
    else error("expected an array in " + $f) end'
}

# Skills install independently. Keep this in sync with action_job_entries in orchestrate-issue/scripts/wait_ci.sh.
# Attach workflow metadata so jobs use the same deduplication and buckets as check runs.
action_jobs() {
  local base="$1" workflow id
  jq -c '
    # Compare all head runs before reading jobs. A replacement can have jobs of its own.
    def workflow: [(.workflow_id // .name), .event];
    def order: [(.created_at // .run_started_at // ""), .id];
    . as $runs | .[] | . as $run
    | .superseded = (.conclusion == "cancelled" and
        any($runs[]; workflow == ($run | workflow) and order > ($run | order)))' "$TMP/workflow-runs.json" >"$TMP/workflows.jsonl"
  while IFS= read -r workflow; do
    id="$(jq -er '.id | numbers' <<<"$workflow")"
    paginate jobs "$base/actions/runs/$id/jobs?filter=latest&per_page=100" >"$TMP/jobs.json"
    jq -c --argjson wf "$workflow" '
      if length == 0 and $wf.superseded then empty
      elif length == 0 then
        # A run can fail before creating jobs. Keep its result separate from job names.
        $wf | {id, name, status, conclusion, html_url, workflowRun: true, workflow: {name, event}}
      else
        .[] | .workflow = ($wf | {name, event})
        | .started_at //= ($wf.run_started_at // $wf.created_at)
      end' "$TMP/jobs.json"
  done <"$TMP/workflows.jsonl" >"$TMP/jobs.jsonl"
  jq -s . "$TMP/jobs.jsonl" >"$TMP/check-runs.json"
}

# Call directly so a required fetch failure stops the script.
rest_checks() {
  local base="$1" sha="$2" workflows="$1/actions/runs?head_sha=$2&per_page=100"
  if paginate check_runs "$base/commits/$sha/check-runs?per_page=100" >"$TMP/check-runs.json" 2>"$TMP/runs.err"; then
    CHECKS_SOURCE=check-runs
    # Workflow metadata is optional when the checks themselves are available.
    paginate workflow_runs "$workflows" >"$TMP/workflow-runs.json" 2>/dev/null || echo '[]' >"$TMP/workflow-runs.json"
  elif grep -Eq 'HTTP 403([^0-9]|$)' "$TMP/runs.err"; then
    CHECKS_SOURCE=actions
    paginate workflow_runs "$workflows" >"$TMP/workflow-runs.json"
    action_jobs "$base"
  else
    cat "$TMP/runs.err" >&2
    exit 1
  fi
  paginate statuses "$base/commits/$sha/status?per_page=100" >"$TMP/statuses.json"
  rest_checks_json "$TMP/check-runs.json" "$TMP/statuses.json" "$TMP/workflow-runs.json" >"$TMP/checks.json"
}

# Try GraphQL first, and switch to REST when it is rejected with 403
if gh api graphql -f query="$QUERY" -F owner="$OWNER" -F name="$NAME" -F pr="$PR" \
  >"$TMP/graphql.json" 2>"$TMP/graphql.err"; then
  graphql_pages

  # CI. gh pr checks exits with 1 on failure and 8 on pending, but prints JSON in both cases, so
  # decide by the output, not the exit status. Treat only "no checks at all" as an empty array
  CHECKS_RC=0
  CHECKS_JSON="$(gh pr checks "$PR" --repo "$REPO" --json name,state,bucket,link,workflow 2>"$TMP/checks.err")" || CHECKS_RC=$?
  if [ -n "$CHECKS_JSON" ] && jq -e 'type == "array"' >/dev/null 2>&1 <<<"$CHECKS_JSON"; then
    :
  elif grep -q "no checks reported" "$TMP/checks.err"; then
    CHECKS_JSON='[]'
  elif grep -Eq "unknown flag: --json|Resource not accessible|HTTP 403" "$TMP/checks.err"; then
    # Preserve the GraphQL PR and review data when only checks are unavailable.
    rest_checks "repos/$OWNER/$NAME" "$(jq -r '.headRefOid' "$TMP/pr.json")"
    CHECKS_JSON="$(cat "$TMP/checks.json")"
  else
    echo "gh pr checks failed (exit status $CHECKS_RC):" >&2
    cat "$TMP/checks.err" >&2
    exit 1
  fi
elif grep -Eq 'HTTP 403|GraphQL is not available' "$TMP/graphql.err"; then
  API=rest
  BASE="repos/$OWNER/$NAME"
  gh api "$BASE/pulls/$PR" >"$TMP/rest-pr.json"
  paginate "" "$BASE/pulls/$PR/reviews?per_page=100" >"$TMP/reviews.json"
  paginate "" "$BASE/pulls/$PR/comments?per_page=100" >"$TMP/comments.json"
  paginate "" "$BASE/issues/$PR/comments?per_page=100" >"$TMP/issue-comments.json"
  # One call is enough because this route does not page: it ignores per_page and page, sends no Link
  # header, and returned all 300 threads of a test PR in one response (Claude Code on the web, 2026-12-21).
  gh api "$BASE/pulls/$PR/ccr/review_threads" >"$TMP/threads.json"
  rest_pr_json "$TMP/rest-pr.json" "$TMP/reviews.json" "$TMP/comments.json" \
    "$TMP/issue-comments.json" "$TMP/threads.json" >"$TMP/pr.json"

  rest_checks "$BASE" "$(jq -r '.headRefOid' "$TMP/pr.json")"
  CHECKS_JSON="$(cat "$TMP/checks.json")"
else
  echo "Failed to fetch the PR through GraphQL:" >&2
  cat "$TMP/graphql.err" >&2
  exit 1
fi

# Marker on comments this skill posts, so the author and reviewer can be told apart even on the same account
MARKER='<!-- issue-to-pr -->'
# Marker by which the reviewer states "review finished with no findings" (the completion signal on the same account)
COMPLETE_MARKER='<!-- review-complete -->'

jq --argjson checks "$CHECKS_JSON" --arg source "$CHECKS_SOURCE" \
  --arg marker "$MARKER" --arg complete "$COMPLETE_MARKER" '
  . as $pr
  | def failed: .bucket == "fail" or .bucket == "cancel";
  def ciSummary:
    if length == 0 then "none"
    elif any(.[]; failed) then "failing"
    elif any(.[]; .bucket == "pending") then "pending"
    else "passing" end;

  # Bots (Copilot, coverage reports, etc.) never Approve or signal completion, so they do not count as reviewers.
  def human: (.author.__typename // "User") != "Bot" and (.author.login // "" | endswith("[bot]") | not);
  def notMine: .body // "" | contains($marker) | not;
  def onHead: ($pr.headRefOid // "") != "" and .commit.oid == $pr.headRefOid;

  # Approval history uses all human non-author decisions, independently of the reply marker.
  def latestOtherReviews:
    [ $pr.reviews.nodes[] | select(human and .author.login != $pr.author.login and .state != "COMMENTED") ]
    | group_by(.author.login) | map(max_by(.submittedAt));

  # Exclude bots, marked replies and the PR body from activity.
  # GitHub creates empty COMMENTED reviews for replies. Keep one only if it opened a reviewer thread.
  def reviewerActivity:
    [ $pr.reviewThreads.nodes[] | select(.comments.nodes[0] | human and notMine) ] as $reviewerThreads
    | [ $reviewerThreads[].comments.nodes[0].pullRequestReview.id | select(. != null) ] as $findingReviewIds
    | [ $pr.reviews.nodes[]
        | .id as $id
        | select(human and notMine and ((.body // "") != "" or .state != "COMMENTED" or ($findingReviewIds | index($id)) != null))
        | . + { at: .submittedAt } ] as $reviewerReviews
    | [ $pr.reviewThreads.nodes[].comments.nodes[] | select(human and notMine) | . + { at: .createdAt } ] as $reviewerThreadComments
    | [ $pr.comments.nodes[] | select(human and notMine) | . + { at: .createdAt } ] as $reviewerIssueComments
    | ($reviewerReviews + $reviewerThreadComments + $reviewerIssueComments) as $reviewerActivity
    | ($reviewerReviews | map(select(.at != null)) | max_by(.at)) as $latestReviewerReview
    # A completion marker must be in a review of the head, with no later reviewer activity
    | ([ $reviewerReviews[] | select(onHead and (.body // "" | contains($complete))) | .at ] | max) as $completedAt
    | {
        activity: (($reviewerActivity | length) > 0),
        hasOther: any($reviewerActivity[]; .author.login != $pr.author.login),
        latestOthers: latestOtherReviews,
        threadCount: ($reviewerThreads | length),
        unresolved: ([ $reviewerThreads[] | select(.isResolved | not) ] | length),
        latestReview: $latestReviewerReview,
        explicit: ($completedAt != null and all($reviewerActivity[]; .at <= $completedAt))
      };

  def verdict($ci; $review):
    if $pr.state == "MERGED" then ["merged", "The PR was merged"]
    elif $pr.state == "CLOSED" then ["closed", "The PR was closed"]
    elif $ci == "failing" then ["ci_failing", "CI is failing"]
    elif $ci == "pending" then ["ci_pending", "CI is running"]
    elif $pr.mergeable == "CONFLICTING" then ["conflicting", "The PR conflicts with the base branch"]
    elif $pr.mergeable != "MERGEABLE" then ["mergeable_unknown", "GitHub is still computing whether the PR can be merged"]
    elif ($review.activity | not) then ["waiting_for_review", "No reviewer activity yet"]
    elif $review.hasOther then
      (if ($review.latestOthers | length) > 0 and all($review.latestOthers[]; .state == "APPROVED" and onHead)
       then ["ready", "The latest non-author approvals are for the current head"]
       elif any($review.latestOthers[]; .state == "APPROVED" and (.commit.oid // "") != "" and (onHead | not))
       then ["review_in_progress", "An Approve is for an older commit. Waiting for Approve on the current head"]
       else ["review_in_progress", "Waiting for Approve from a non-author account on the current head"] end)
    elif $review.unresolved > 0 then ["review_in_progress", "There are unresolved review threads"]
    elif $review.threadCount > 0 then
      (if ($review.latestReview | onHead) then ["ready", "All review threads are resolved and the latest review is for the current head"]
       else ["review_in_progress", "All review threads are resolved. Waiting for a review of the current head"] end)
    elif $review.explicit then ["ready", "The reviewer signaled review complete with no findings"]
    else ["review_in_progress", "No review completion signal for the current head yet"] end;

  ($checks | ciSummary) as $ci
  | reviewerActivity as $review
  | verdict($ci; $review) as $v
  | {
      url: $pr.url,
      state: $pr.state,
      mergeable: $pr.mergeable,
      reviewDecision: $pr.reviewDecision,
      author: $pr.author.login,
      head: $pr.headRefName,
      base: $pr.baseRefName,
      # PR verdict (see references/exit-conditions.md)
      verdict: { status: $v[0], done: ($v[0] | IN("ready", "merged", "closed")), reason: $v[1] },
      checks_source: $source,
      ci: {
        summary: $ci,
        failing: [ $checks[] | select(failed) ],
        pending: [ $checks[] | select(.bucket == "pending") | .name ]
      },
      review: {
        # Whether there is a review, thread comment or PR comment without the marker. false means "waiting for review"
        activity: $review.activity,
        # Whether a non-author account is reviewing (used by the exit decision)
        mode: (if $review.hasOther then "other_account" elif $review.activity then "same_account" else "none" end),
        explicitCompletion: $review.explicit,
        reviewerThreadCount: $review.threadCount,
        unresolvedReviewerThreadCount: $review.unresolved
      },
      hasOtherReviewer: $review.hasOther,
      latestReviewByOthers: ($review.latestOthers | map(del(.id))),
      reviews: ($pr.reviews.nodes | map(del(.id))),
      unresolvedThreadCount: ([ $pr.reviewThreads.nodes[] | select(.isResolved | not) ] | length),
      threads: [
        $pr.reviewThreads.nodes[] | {
          id, isResolved, isOutdated, path, line,
          rootCommentId: .comments.nodes[0].databaseId,
          comments: (.comments.nodes | map(del(.pullRequestReview))),
          # If the last comment has no marker, a reviewer comment may still be unanswered
          lastCommentByMe: (.comments.nodes[-1].body | contains($marker))
        }
      ],
      issueComments: [ $pr.comments.nodes[] | . + { byMe: (.body | contains($marker)) } ]
    }
' "$TMP/pr.json"
