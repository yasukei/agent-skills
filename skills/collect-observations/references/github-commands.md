# GitHub commands

Read when you resolve the targets to PRs, look for existing logs, create the log, post a log comment or update the log body. Every command here except the first one under "Merged PRs of an issue" uses REST (`gh api repos/...`), which works where GitHub GraphQL returns HTTP 403 (e.g. Claude Code on the web); that one has a REST fallback. `gh issue create`, `gh issue list` and `gh issue edit` use GraphQL; do not use them.

`repo` is `OWNER/REPO`. The issues endpoints also return PRs; `.pull_request != null` marks a PR. GitHub accepts any letter case in `OWNER/REPO` but returns its own casing in `repository_url` and `nameWithOwner`, so compare repository names in lowercase (`ascii_downcase` in jq).

## Resolving the targets

### Is a number a PR or an issue?

```bash
gh api "repos/${repo:?}/issues/${n:?}" --jq '{number, title, state, is_pr: (.pull_request != null)}'
```

### Merged PRs of an issue

Use GitHub's own closing relationship first. It covers both closing keywords in a PR body and a PR linked in the issue's Development sidebar, which has no keyword. Keep the merged PRs in the same repository; a PR in another repository has a number that means nothing here:

```bash
gh api graphql -f owner="${repo%%/*}" -f name="${repo#*/}" -F n="${issue:?}" -f query='
  query($owner: String!, $name: String!, $n: Int!) {
    repository(owner: $owner, name: $name) { issue(number: $n) {
      closedByPullRequestsReferences(first: 50, includeClosedPrs: true) {
        nodes { number merged repository { nameWithOwner } } } } } }' |
  jq --arg repo "${repo:?}" '[.data.repository.issue.closedByPullRequestsReferences.nodes[]
    | select(.merged and (.repository.nameWithOwner | ascii_downcase) == ($repo | ascii_downcase)) | .number]'
```

Always check the timeline too, since GraphQL closing relationships omit `Refs` PRs even when the query succeeds. On GraphQL HTTP 403, use the timeline alone. Candidates are PRs in the same repository that the issue's timeline lists as cross-references:

```bash
gh api --paginate "repos/${repo:?}/issues/${issue:?}/timeline?per_page=100" | jq -s --arg repo "${repo:?}" '
  [.[][] | select(.event == "cross-referenced") | .source.issue
   | select(.pull_request != null
            and (.repository_url | ascii_downcase) == ("https://api.github.com/repos/" + $repo | ascii_downcase))
   | .number] | unique'
```

Keep a timeline candidate only if its body links the implementation with `Refs #<issue>` or a closing keyword (`Closes`, `Fixes`, `Resolves`). Accept `OWNER/REPO#<issue>` for the same repository too. Ignore incidental mentions. Confirm the PR is merged:

```bash
gh api "repos/${repo:?}/pulls/${pr:?}" | jq --arg repo "${repo:?}" --arg issue "${issue:?}" '
  {number, merged,
   matches_issue: (.body // "" | test("(?i)\\b(refs|close[sd]?|fix(e[sd])?|resolve[sd]?):?\\s+(" + ($repo | split(".") | join("\\.")) + ")?#" + $issue + "\\b"))}'
```

Combine merged timeline matches with the merged GraphQL results and deduplicate by PR number. If using REST alone, report that the fallback cannot see a PR linked only in the Development sidebar. An issue with no PR found goes into the report as "no merged PR found", with the merged candidates that only mention it, so the user can add one by number.

### Sub-issues

```bash
gh api --paginate "repos/${repo:?}/issues/${issue:?}/sub_issues?per_page=100" \
  --jq '.[] | {number, title, state, repo: (.repository_url | sub("^https://api.github.com/repos/"; ""))}'
```

A sub-issue can be in another repository, and its number means nothing in `repo`. Keep only sub-issues whose `repo` equals `repo` (in lowercase), and list the others in the report as skipped: they need a log in their own repository. Repeat for each kept sub-issue, so sub-issues of sub-issues are included. Keep a set of the numbers you visited, so a loop cannot repeat.

### Milestone

Find the milestone's number from its title, then list its issues and PRs:

```bash
gh api --paginate "repos/${repo:?}/milestones?state=all&per_page=100" --jq '.[] | {number, title, state}'
gh api --paginate "repos/${repo:?}/issues?milestone=${milestone:?}&state=all&per_page=100" \
  --jq '.[] | {number, title, is_pr: (.pull_request != null)}'
```

Take the PRs as they are, and resolve each issue to its merged PRs as above. Remove duplicates.

## Scanning

```bash
"${skill_dir:?}/scripts/scan.sh" "${repo:?}" [--log "${log:?}"] PR...
```

`skill_dir` is this skill's absolute directory. The script prints one JSON line per PR; the fields and statuses are in its header comment and in SKILL.md. Exit status 2 is a usage or GitHub API error: report it, and do not read it as "nothing collected".

## Existing logs

List marked log issues in both states. Before automatic selection, require the marker alone on the final line after trimming trailing whitespace. Inline examples and quoted markers can occur in ordinary issues. Match the scope using the milestone, parent or scope named in the log. An explicit `--log` takes precedence. Otherwise append to the only open marked log for that scope so repeated runs stay together. Create a log only if none match and there is new work. If several match, ask which to use before writing. In a dry run report the ambiguity without asking or choosing. Pass the chosen issue to `scan.sh --log` even if selected after the initial scan, so missing cross-references cannot hide collected items. Name matching closed logs as predecessors of a new log.

```bash
gh api --paginate "repos/${repo:?}/issues?state=all&per_page=100" | jq -s '
  [.[][] | select(.pull_request == null and (.body // "" | test("(^|\\n)<!-- collect-observations:log -->\\s*\\z")))
   | {number, title, html_url, state, milestone: .milestone.number}]'
```

Read the body of a candidate if its title and milestone do not establish the scope. Read the explicit `--log` issue directly, since a log written by hand may lack the marker. If unmarked, confirm the issue number and title before the first write unless the title clearly identifies an observations log or the body contains the Item / Summary / Status table. Only flag the ambiguity in a preview.

## Reading the log

```bash
gh api "repos/${repo:?}/issues/${log:?}" --jq '{number, title, state, body}'
gh api --paginate "repos/${repo:?}/issues/${log:?}/comments?per_page=100" --jq '.[] | {id, html_url, body}'
```

The observations comment of a PR is the `body` of the comment that `scan.sh` lists under `observations`:

```bash
gh api "repos/${repo:?}/issues/comments/${comment_id:?}" --jq .body
```

## Reopening a log

Repairs belong to the log that holds the copied comments. If a repair would write to a closed log, ask the user whether to reopen that log or leave the repair pending. Choosing a new log for new observations leaves the closed log and its repairs as they are, unless reopening it for repairs was also approved.

Before appending or repairing, check the destination's current state. If it has closed since the scan, ask before writing or reopening. Reopen only the specific log the user agreed to reopen, for the agreed work:

```bash
gh api "repos/${repo:?}/issues/${log:?}" -X PATCH -f state=open --jq '{html_url, state}'
```

Verify the issue is open before posting comments or updating its body. If reopening fails or cannot be verified, report it and skip writes to that log.

## Labels, milestones and parent

```bash
gh api --paginate "repos/${repo:?}/labels?per_page=100" --jq '.[].name'
# A parent issue's id (not its number) is needed to add the log as a sub-issue
gh api "repos/${repo:?}/issues/${n:?}" --jq .id
```

## Signing new posts

Generate the signature once into `SIG_FILE`, a file outside the repository (e.g. from `mktemp`). For Codex, the script prefers the current thread's latest `turn_context` for model and effort, falling back per field to the arguments and then `unknown`. Pass `--model` only with the model ID your own instructions state, and `--effort` only if they state one; never guess:

```bash
"${skill_dir:?}/scripts/signature.sh" --agent claude-code --model MODEL_ID > SIG_FILE
```

Use `--agent codex` or `--agent chatgpt` when you are that agent. Use this file for the new log body and each new log comment.

## Creating the log

Write the body to `BODY_FILE` with a quoted heredoc, so backticks and `$` stay as they are. Replace the signature placeholder with the contents of `SIG_FILE` before the final log marker. Use `-f` for strings and `-F` for numbers and files:

```bash
gh api "repos/${repo:?}/issues" -X POST -f title="TITLE" -F body=@BODY_FILE \
  -f 'labels[]=LABEL' -F milestone=MILESTONE_NUMBER --jq '{number, html_url, id}'
```

Drop `labels[]` or `milestone` when there is none. To link the log under a parent issue:

```bash
gh api "repos/${repo:?}/issues/${parent:?}/sub_issues" -X POST -F sub_issue_id=LOG_ID
```

If linking fails, `Part of #<parent>.` in the body is enough; mention it in the final report.

## Posting a log comment

Append a blank line, the signature and the source markers to the comment body, then post it:

```bash
{ echo; cat SIG_FILE; cat MARKERS_FILE; } >> COMMENT_FILE
gh api "repos/${repo:?}/issues/${log:?}/comments" -X POST -F body=@COMMENT_FILE --jq '{id, html_url}'
```

Read `SIG_FILE` in the post rather than a shell variable: variables do not survive between tool calls, and an empty one posts an unsigned comment without any error.

A post can succeed even when its response is lost. Before retrying a failed post, read the log's comments again and look for its source markers.

## Updating the log body

Read the body again right before you write it, so an edit someone made in the meantime is kept, then:

```bash
gh api "repos/${repo:?}/issues/${log:?}" -X PATCH -F body=@BODY_FILE --jq .html_url
```

An issue body and a comment can each hold at most 65,536 characters (`wc -m`).
