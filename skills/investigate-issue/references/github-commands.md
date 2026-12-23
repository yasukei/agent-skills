# GitHub commands

These REST commands work when GitHub blocks GraphQL. Set `repo` to the verified owner and repository and `number` to the numeric issue ID. Check the remote for a bare number. Confirm the returned `html_url` matches the target and reject a non-null `pull_request`.

```bash
git remote -v
gh api "repos/${repo:?}/issues/${number:?}" --jq '{html_url,pull_request,title,body,state,comments}'
gh api --paginate "repos/${repo:?}/issues/${number:?}/comments?per_page=100" \
  --jq '.[] | {html_url,author:.user.login,updated_at,body}'
```

For version comparisons and related work, use a short, non-sensitive search term in `topic`. Verify promising matches in their own threads. A search may miss related work.

```bash
branch=$(gh api "repos/${repo:?}" --jq .default_branch)
gh api -X GET "repos/${repo:?}/commits" -f sha="${branch:?}" -f per_page=1 --jq '.[0].sha'
gh api --paginate -X GET search/issues -f q="repo:${repo:?} ${topic:?}" --jq '.items[] | {html_url,title}'
gh api "repos/${repo:?}/pulls/${pr:?}" --jq '{html_url,merged_at,merge_commit_sha,body}'
```

If search is blocked or incomplete, run `gh api --paginate "repos/${repo:?}/issues?state=all&per_page=100"`. This includes open and closed issues and PRs. Match titles and bodies locally against symptoms and affected paths, then cross-check with `git log` at the default branch SHA above when available. Report any gaps in coverage before drawing conclusions about existing fixes.

## Sign and post

Only for a material comment after the final thread check, never in dry runs. Set `skill_dir` to the absolute installed skill directory. Use a private temporary directory outside the repository for `draft`, `signature` and `signed` (three distinct file paths). Save the redacted findings as plain Markdown in `draft`.

Replace AGENT with your own agent (`claude-code`, `codex` or `antigravity`). Add `--model MODEL_ID` only if your instructions state the model. Add `--effort` only when the script prints `unknown` for the effort and your instructions state it. Codex prefers the current thread's latest `turn_context` for each value, then the argument, then `unknown`.

```bash
"${skill_dir:?}/scripts/signature.sh" --agent AGENT > "${signature:?}" &&
  test -s "$signature" && test -s "${draft:?}" &&
  { cat "$draft" && printf '\n\n' && cat "$signature"; } > "${signed:?}" &&
  gh api "repos/${repo:?}/issues/${number:?}/comments" -X POST -F body=@"$signed" --jq .html_url
```

Before retrying, return to step 4 to refresh the issue and all comments. If the post is absent, reuse the signed file only if the findings and next steps are still current and material. If new evidence such as owner verification changes the draft, revise the unsigned findings and sign the revision once. Skip the post if nothing new remains.
