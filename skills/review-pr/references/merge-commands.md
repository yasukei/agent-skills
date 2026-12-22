# Merge commands

Read this only when the PR is ready and a merge is authorized ("Merge authorization" in `merging.md`). Replace `OWNER`, `REPO`, `NUMBER`, `PR_URL`, `BASE_BRANCH`, `HEAD_BRANCH` and `HEAD_SHA` with the target PR's values.

## Choosing the merge method

Commands for the steps in "With `--merge`" in `merging.md`. They use REST, so they also work when GraphQL returns HTTP 403.

Read the allowed methods and automatic branch deletion:

```bash
gh api repos/OWNER/REPO \
  --jq '{allow_merge_commit, allow_squash_merge, allow_rebase_merge, delete_branch_on_merge}'
```

Only if step 3 is reached, read the last five PRs merged into the base branch. Each line shows the PR number, the number of parents of its merge commit and the commit's subject:

```bash
gh api --method GET repos/OWNER/REPO/pulls -f state=closed -f base=BASE_BRANCH \
  -f sort=updated -f direction=desc -F per_page=100 \
  --jq '[.[] | select(.merged_at)] | sort_by(.merged_at) | .[-5:][] | "\(.number) \(.merge_commit_sha)"' |
while read -r number sha; do
  printf '#%s ' "$number"
  gh api "repos/OWNER/REPO/commits/$sha" \
    --jq '"parents=\(.parents | length) \(.commit.message | split("\n")[0])"'
done
```

## Merging

```bash
gh pr merge PR_URL --squash --delete-branch --match-head-commit HEAD_SHA
# one of --merge / --squash / --rebase
```

- With `--match-head-commit`, the merge fails if the head changed since the SHA you checked, so unchecked commits are never merged.
- For squash and merge, do not pass `--subject` or `--body` so the repository's settings determine the commit message.
- If the repository deletes branches automatically, `--delete-branch` is unnecessary but harmless.

Without GraphQL (`gh pr merge` fails with HTTP 403):

```bash
gh api repos/OWNER/REPO/pulls/NUMBER/merge -X PUT -f merge_method=squash -f sha=HEAD_SHA
# merge_method is one of merge / squash / rebase
# If automatic deletion is off, delete the branch after merging
gh api repos/OWNER/REPO/git/refs/heads/HEAD_BRANCH -X DELETE
```

- With `sha`, the merge fails if the head changed since the SHA you checked (same as `--match-head-commit`).
- Do not set `commit_title` or `commit_message` (leave the repository's default message).
