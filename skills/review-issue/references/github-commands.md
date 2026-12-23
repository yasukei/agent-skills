# GitHub commands

Use REST directly, including when GraphQL returns HTTP 403. Set `repo` and `number` to the requested owner/repository and issue number. Preserve them as the only publication target. For a bare number check `git remote -v` first.

## Read the plan

Set `item` to `$repo/issues/$number` initially. For each child use its own repository and number from its returned URL. Confirm each `html_url` and reject a non-null `pull_request`. Check each command's exit status even if it printed results. Compare distinct children with `sub_issues_summary.total` and comments with `comments` when available.

For each issue, count distinct issue URLs across all pages of each dependency endpoint separately. Compare `blocked_by` with `issue_dependencies_summary.total_blocked_by` and `blocking` with `issue_dependencies_summary.total_blocking` when available. Relationships can change between reads, so refresh the issue and its listings on a mismatch. If counts still disagree, report the coverage gap and withhold readiness.

```bash
gh api "repos/${item:?}" --jq '{html_url,pull_request,title,body,state,comments,sub_issues_summary,issue_dependencies_summary,updated_at}'
gh api --paginate "repos/${item:?}/comments?per_page=100" \
  --jq '.[] | {id,html_url,issue_url,author:.user.login,updated_at,body}'
gh api --paginate "repos/${item:?}/sub_issues?per_page=100" --jq '.[].html_url'
gh api --paginate "repos/${item:?}/dependencies/blocked_by?per_page=100" --jq '.[].html_url'
gh api --paginate "repos/${item:?}/dependencies/blocking?per_page=100" --jq '.[].html_url'
```

For repository context verify the local revision or inspect files at the default branch SHA. Set `path` to a relevant file in that repository.

```bash
branch=$(gh api "repos/${repo:?}" --jq .default_branch)
sha=$(gh api -X GET "repos/${repo:?}/commits" -f sha="${branch:?}" -f per_page=1 --jq '.[0].sha')
gh api -X GET "repos/${repo:?}/contents/${path:?}" -f ref="${sha:?}" -H 'Accept: application/vnd.github.raw+json'
```

## Sign and publish

Skip this section for dry runs. Use distinct files outside the checkout in a private temporary directory. Set `skill_dir` to this installed skill's absolute path. Replace AGENT with `claude-code`, `codex` or `antigravity`. Supply `--model MODEL_ID` only if your instructions state the model. Add `--effort` only when the script prints `unknown` for the effort and your instructions state it. Codex prefers recorded turn metadata.

```bash
gh api user --jq .login
"${skill_dir:?}/scripts/signature.sh" --agent AGENT > "${signature:?}"
```

Check the target's comments for the standalone marker below and the trailing generated signature. Compare the authenticated login, agent and session as described in step 4. An unknown session cannot establish identity. For an update, set `comment_id` to the verified numeric comment ID and re-read it immediately before writing.

```bash
gh api "repos/${repo:?}/issues/comments/${comment_id:?}" \
  --jq '{id,html_url,issue_url,author:.user.login,updated_at,body}'
```

Verify the issue URL, ownership and unchanged content again. Reconcile concurrent edits before continuing. Build `signed` from the complete unsigned `draft` with no old marker or signature.

```bash
test -s "${draft:?}" && test -s "${signature:?}" &&
  { cat "$draft" && printf '\n\n<!-- review-issue -->\n\n' && cat "$signature"; } > "${signed:?}"
```

Only after success, choose **one** command. For a first review use

```bash
gh api "repos/${repo:?}/issues/${number:?}/comments" -X POST -F body=@"${signed:?}" --jq .html_url
```

For a verified re-check use

```bash
gh api "repos/${repo:?}/issues/comments/${comment_id:?}" -X PATCH -F body=@"${signed:?}" --jq .html_url
```
