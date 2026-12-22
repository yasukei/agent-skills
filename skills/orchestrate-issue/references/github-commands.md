# GitHub commands for the orchestrator

Read when you check an issue's dependencies, look for an existing PR, wait for CI, check for a conflict, confirm a merge, find or create the observations recording issue, or post the observations comment. Agents do their own GitHub work; apart from the recording issue and its comments, these commands are only for your reads. `gh` subcommands such as `gh pr checks` use GraphQL, which some environments reject with HTTP 403. The REST forms (`gh api repos/...`) work there too.

## Issue and dependencies

```bash
# Body (read "Depends on" and similar sections)
gh api "repos/${repo:?}/issues/${issue:?}" --jq '{number, title, state, body}'
# Sub-issues
gh api "repos/${repo:?}/issues/${issue:?}/sub_issues" --jq '.[] | {number, title, state}'
# Issues this one is blocked by
gh api "repos/${repo:?}/issues/${issue:?}/dependencies/blocked_by" --jq '.[] | {number, title, state}'
```

## Existing PR for an issue

Candidates are open PRs in the same repository that the issue's timeline lists as cross-references. A PR in another repository can mention the issue too, and its number means nothing in this repository, so drop it:

```bash
gh api --paginate "repos/${repo:?}/issues/${issue:?}/timeline" | jq -s --arg repo "${repo:?}" '
  [.[][] | select(.event == "cross-referenced") | .source.issue
   | select(.pull_request != null and .state == "open"
            and (.repository_url | ascii_downcase) == ("https://api.github.com/repos/" + $repo | ascii_downcase))
   | {number, title, html_url}] | unique_by(.number)'
```

Keep a timeline candidate only if its body links the implementation with `Refs #<issue>` or a closing keyword (`Closes`, `Fixes`, `Resolves`). Accept `OWNER/REPO#<issue>` for the same repository too. Ignore incidental mentions. Confirm the PR is still open and check its head:

```bash
gh api "repos/${repo:?}/pulls/${pr:?}" | jq --arg repo "${repo:?}" --arg issue "${issue:?}" '
  {number, state, merged, draft, head_sha: .head.sha, head_ref: .head.ref,
   matches_issue: (.body // "" | test("(?i)\\b(refs|close[sd]?|fix(e[sd])?|resolve[sd]?):?\\s+(" + ($repo | split(".") | join("\\.")) + ")?#" + $issue + "\\b"))}'
```

Continue the sole open match, including a `Refs` PR, to avoid starting a second implementation. If no candidate matches, treat the issue as having no PR. If more than one does, ask the user which one to continue.

## Waiting for CI

Run `scripts/wait_ci.sh` once in the background. It loops by itself, so wait for the command to exit. It reads check runs and commit statuses through REST, so it works where GraphQL returns HTTP 403, and it covers CI that reports only commit statuses. If the check-runs request returns HTTP 403, it reads jobs from the latest attempt of each GitHub Actions workflow run for that head SHA and still reads commit statuses. It checks mergeability during the wait and again when CI finishes. It returns as soon as GitHub reports a conflict because a conflicting PR may register no CI.

```bash
"${skill_dir:?}/scripts/wait_ci.sh" "${pr:?}" "${repo:?}"
```

`skill_dir` is this skill's absolute directory. The script prints one JSON line with the head `sha`, `state`, `mergeable`, `failing` checks, and `checks_source` (`check-runs`, `actions`, or `null` if CI was never queried). When `checks_source` is `actions`, mention in the final report that the check covered Actions jobs and commit statuses and could not see check runs from other GitHub Apps.

| `state` | Exit | Meaning | Next |
|---|---|---|---|
| `success` | 0 | Every check run or Actions job read, and every commit status, passed | Continue |
| `failure` | 1 | `failing` lists each failed check's name and URL | Pass them to the implementer |
| `none` | 0 | Nothing was registered within 5 minutes; the repository may have no CI | Continue, and mention it in the final report |
| `timeout` | 3 | Still running after 60 minutes | Ask the user |
| `conflicting` | 4 | `mergeable` is `false`, regardless of CI | Follow `conflicts.md` |
| `mergeability_timeout` | 3 | `mergeable` is still `null` after retries | Stop and ask the user |

Exit 2 means a usage error, a GitHub API error, or a change to the PR head since the wait began. On a usage or API error, report the error and stop with CI and mergeability undetermined. Only explicit results can establish "no CI" or "no conflict". For a changed head, start a fresh wait to get CI and mergeability for the same commit.

The script waits for the PR's head when it starts. Start it after the implementer has pushed, not while the implementer is still working.

## Checking for a conflict

Use this mode at the checkpoints in `conflicts.md` that do not need a CI wait. Run it in the background and wait as above.

```bash
"${skill_dir:?}/scripts/wait_ci.sh" "${pr:?}" "${repo:?}" --mergeability-only
```

The script reads `gh api "repos/${repo:?}/pulls/${pr:?}"`. Only `mergeable: false` indicates a conflict, typically with `mergeable_state: dirty`. States such as `behind` and `blocked` do not indicate a conflict. GitHub returns `mergeable: null` while computing it, so the script retries up to five total reads, two seconds apart by default. If it stays `null`, the result is `mergeability_timeout`.

This mode returns `no_conflict` with exit 0 when `mergeable` is `true`. The `conflicting`, `mergeability_timeout`, and exit 2 outcomes are as above. Use this result only for mergeability. The mode does not query CI.

## PR state

Read the current head and base for parallel reviews. Use the same query to confirm the merge before running `cleanup-local` (`cleanup.md`) and to state the PR's state in the observations comment (`observations.md`).

```bash
gh api "repos/${repo:?}/pulls/${pr:?}" --jq '{number, state, head_sha: .head.sha, base_sha: .base.sha, merged, merge_commit_sha}'
```

## Finding the recording issue

At the start of the run, list open issues with the label and keep those whose body carries the marker (`observations.md`). The endpoint also returns PRs; drop them. An empty result means there is none:

```bash
gh api --paginate "repos/${repo:?}/issues?state=open&labels=observations&per_page=100" \
  --jq '.[] | select(.pull_request == null) | select(.body // "" | contains("<!-- orchestrate-issue:observations-log -->")) | {number, title, html_url}'
```

## Creating the recording issue

Only after the user approved it (`observations.md`). Create the label if it is missing; a 404 from the first command means it is. If creating the label fails, stop here (`observations.md`):

```bash
gh api "repos/${repo:?}/labels/observations" --jq .name
gh api "repos/${repo:?}/labels" -X POST -f name=observations -f color=c5def5 \
  -f description='Observations recorded by orchestrate-issue'
```

Write a short body in the repository's language to `BODY_FILE`, saying that `orchestrate-issue` posts each PR's observations here as comments. Append the signature (see "Posting the observations comment" for `SIG_FILE`) and the marker, then create the issue:

```bash
{ echo; cat SIG_FILE; echo '<!-- orchestrate-issue:observations-log -->'; } >> BODY_FILE
gh api "repos/${repo:?}/issues" -X POST -f title=TITLE -F body=@BODY_FILE \
  -f 'labels[]=observations' --jq '{number, html_url, labels: [.labels[].name]}'
```

Use a title such as "Observations" in the repository's language. If `labels` in the response lacks `observations`, GitHub dropped it: do not use the issue (`observations.md`).

## Finding a posted comment

Before retrying a failed post, look for a comment carrying that post's ID line (`POST_ID` from "Posting the observations comment"). An empty result means it was not posted:

```bash
gh api --paginate "repos/${repo:?}/issues/${log:?}/comments" \
  --jq '.[] | select(.body // "" | contains("<!-- orchestrate-issue:observations-post POST_ID -->")) | {html_url, created_at}'
```

## Posting the observations comment

Generate the signature once into `SIG_FILE`, a file outside the repository (e.g. from `mktemp`). Set `orchestrator` to your own agent (`codex` or `claude-code`) so the signature identifies the author. For Codex, the script prefers the current thread's latest `turn_context` for model and effort, falling back per field to the arguments and then `unknown`. Pass `--model` only with the model ID your own instructions state. Add `--effort` only when the script prints `unknown` for the effort and your instructions state it. Never guess:

```bash
"${skill_dir:?}/scripts/signature.sh" --agent "${orchestrator:?}" --model MODEL_ID > SIG_FILE
```

Generate a post ID once per comment you intend to post, from the PR number and a random part, and write it down: reuse it for that comment's retries, and generate a new one for a later comment on the same PR (`observations.md`). Replace `POST_ID` below with it:

```bash
echo "${pr:?}-$(od -An -N6 -tx1 /dev/urandom | tr -d ' \n')"
```

Write the body to `BODY_FILE` with a quoted heredoc, so backticks and `$` in it stay as they are. Append a blank line, the signature, the post ID line and the marker, and post it through REST, which works where GraphQL returns HTTP 403:

```bash
cat > BODY_FILE <<'EOF'
## PR #123 (issue #45) — merged

### At 1a2b3c4
...
EOF
{ echo; cat SIG_FILE; echo '<!-- orchestrate-issue:observations-post POST_ID -->'
  echo '<!-- orchestrate-issue:observations -->'; } >> BODY_FILE
gh api "repos/${repo:?}/issues/${log:?}/comments" -X POST -F body=@BODY_FILE --jq .html_url
```

Read `SIG_FILE` in the post rather than a shell variable: variables do not survive between tool calls, and an empty one posts an unsigned comment without any error.
