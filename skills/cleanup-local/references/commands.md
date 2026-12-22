# Commands and GitHub REST lookups

Identify the canonical GitHub repository and verify the remote's **fetch** URL with `git remote -v`. Resolve an omitted target from the checkout's GitHub remote. Use the main entry from `git worktree list --porcelain -z` for the main checkout path. A bare main entry has no working directory to pull.

## Safety check script

Set `check` to the absolute path of this skill's `scripts/safety_check.sh`, because cleanup runs from other directories. Never run a copy from the candidate or a PR checkout, because it may hold unreviewed changes. The guard commands come from `scripts/worktree_guard.sh` beside it, which is shared with `author-pr` and `review-pr`. `repo_dir` is the main checkout's path (the repository itself if the main entry is bare).

```bash
"$check" acquire-guard "$repo_dir" "$worktree"      # prints guard=<path> and token=<token>
"$check" worktree "$repo_dir" "$invoking_dir" "$worktree" "$head_sha" "$branch"   # refs/heads/<name> or detached
"$check" release-guard "$guard" "$token"
"$check" private-ref "$repo_dir" "$ref" "$checked_sha"
"$check" ignored-paths "$main" "$default_sha"
```

The first output line is `passed`, `blocked` or `inconclusive` with a reason, and the exit status is 0, 1 or 2. Treat every nonzero status as keep, including a script that cannot run. If `release-guard` returns a nonzero status, the guard was not released: leave it in place and report it. A pass describes only the moment of the check, so run it right before the step it protects.

## Prune branch tracking refs

Snapshot `git for-each-ref --format='%(refname) %(objectname)' "refs/remotes/$remote/"` before fetching. Use the fetch's deletion entries to identify the pruned refs and the snapshot to report their SHAs.

Read `git config --get-all "remote.$remote.fetch"` and build the Bash array `branch_refspecs`. Keep positive mappings from `refs/heads/` into `refs/remotes/$remote/`, including aliases, and keep negative refspecs. Use the configured mappings so an existing upstream's tracking alias cannot be mistaken for a deleted branch. Limiting positive mappings to branch-tracking refs keeps tags and other local refs outside the operation.

If no positive mapping fits, report that no supported branch-tracking mapping could be pruned and keep the local branches.

```bash
git fetch --prune --no-tags --no-prune-tags --no-write-fetch-head \
  --no-recurse-submodules --refmap= "$remote" "${branch_refspecs[@]}"
```

### Record the default SHA and initial behind count

After pruning, obtain `default_sha` from the exact `refs/heads/$default` entry in `git ls-remote --exit-code --refs "$remote" "refs/heads/$default"`. If its commit is missing locally, fetch it by SHA with `git fetch --no-tags --no-prune-tags --no-write-fetch-head --no-recurse-submodules --refmap= "$remote" "$default_sha"`. Use `git rev-list --count "<main HEAD>..$default_sha"` before and after to count the commits the checkout is behind, independent of its upstream.

## Check and remove a worktree

The `worktree` check needs no guard, so also use it to skip candidates early.

For a detached checkout, compare the full HEAD SHA with the `head_sha` values of merged PRs from the paginated target-repository lookup below.

### Identify the applicable teardown

Read both `AGENTS.md` and `CLAUDE.md` and any worktree instructions they reference. Use trusted target-repository instructions that apply to the candidate. Check the matched PR's historical merge tree (`merge_commit_sha` below) as well as the default branch, because teardown may have changed since an older checkout was set up.

### Hold the guard through teardown and removal

Record the printed `guard` and `token` for this candidate, because shell variables may not survive between tool calls and the worktree is gone after removal. Never remove a guard another way, because another run may own it. Report any guard left behind by a crash.

Before running teardown in a fork PR checkout, verify its checkout-local scripts and configuration against trusted target-repository content, because the fork head can differ from the merged tree.

Remove the checkout with `git worktree remove -- "$path"`.

If teardown fails, report the command and its result. If removal fails, report Git's error.

### Ignored files in a removed worktree

Files ignored by `.gitignore` are removed with the worktree, including any that exist only there and cannot be recreated (e.g. local settings or data an agent created or edited in the worktree). This data loss is accepted by design; do not check for or keep ignored files. After the merge, everything the repository needs has been committed, reviewed and merged, and ignored files are outside the repository by definition. An ignored file that should have been committed is an implementation or review miss, to be caught before the merge, not by keeping worktrees. Keeping every worktree with ignored files would also stop cleanup in any repository with installed dependencies.

## Check a local branch

### Upstream and merged PR checks for attached worktrees and branches

Use `LC_ALL=C git for-each-ref` over `refs/heads/` to get the full ref name, object ID, symbolic target, upstream remote, source ref and status (`%(refname)`, `%(objectname)`, `%(symref)`, `%(upstream:remotename)`, `%(upstream:remoteref)`, `%(upstream:track)`).

For each direct branch with a gone upstream on the verified remote, confirm the source ref itself is gone with `git ls-remote --exit-code --refs "$remote" "$upstream_source"`. Only exit status 2 establishes absence. This distinguishes deletion from a missing tracking ref caused by fetch configuration.

Look up closed PRs by the target owner's head branch. A qualifying PR has a non-null `merged_at`, `.head.repo.full_name` equal to the target repository, `.head.ref` equal to the local branch name and `.head.sha` equal to the checked local SHA.

### Final check for branch use before deletion

Immediately before deletion, check the invoking checkout's symbolic `HEAD` and the `branch` fields in `git worktree list --porcelain -z` for the full local branch ref.

A rebase or bisect can detach HEAD while still using a branch. In each detached worktree, locate `rebase-merge/head-name`, `rebase-apply/head-name` and `BISECT_START` with `git -C "$path" rev-parse --path-format=absolute --git-path <file>`. Keep the branch if a rebase file names its full ref or `BISECT_START` names its short branch. If a worktree's use of the branch cannot be determined, keep it and report why.

## Check a private fetch ref

### Establish repository and closure

List direct refs and their IDs under `refs/agent-skills/`. Match exactly three nonempty path components beneath it, with a numeric middle component. The ref name carries no repository identity. In a checkout with remotes for different GitHub repositories, keep refs whose target repository cannot be established from run records, because the same number in another repository may still be open.

Look up the number for an attributable ref in the target repository's issues endpoint, which covers issues, merged PRs and PRs closed without merging. Require `closed`, even when the number identifies an unmerged PR.

### Check reachability

The `private-ref` check blocks if the candidate is the only independent ref containing the HEAD of any worktree, attached or detached, including locked worktrees. A symbolic ref does not count as independent. The check is inconclusive if a worktree HEAD can't be inspected, apart from a bare checkout or an unborn branch with no commit.

## Main checkout

With `--pull`, use the default SHA recorded after pruning.

Only with `--pull`, run the `ignored-paths` check, because a pull can overwrite ignored files even with clean status. It blocks on equal paths and file/directory prefix collisions between ignored local files and the incoming tree. If the checkout ignores case, names that differ only in case count as equal, and names that might be equal through Unicode folding or normalization are inconclusive.

Pull the checked SHA so an upstream change cannot invalidate this check. Disable autostash so the pull cannot hide work that appears after the status check.

```bash
if "$check" ignored-paths "$main" "$default_sha" &&
  status=$(git -C "$main" status --porcelain --untracked-files=all) &&
  [ -z "$status" ] &&
  [ "$(git -C "$main" symbolic-ref --quiet HEAD)" = "refs/heads/$default" ]; then
  git -C "$main" pull --ff-only --no-rebase --no-squash --no-autostash \
    --no-tags --no-prune --no-recurse-submodules --refmap= "$remote" "$default_sha"
fi
```

Record the final branch or detached state and HEAD. Repeat the behind count against the same default SHA.

## GitHub REST forms

Use these REST commands directly, including when GitHub's GraphQL API returns HTTP 403. Set `repo` to the verified canonical `OWNER/REPO`, `owner` to its owner, and `branch` to the local branch name without `refs/heads/`. Treat a failed lookup or missing required data as inconclusive.

```bash
gh api "repos/$repo" --jq '{full_name, default_branch}'
gh api --paginate --method GET "repos/$repo/pulls" \
  -f state=closed -f "head=$owner:$branch" -F per_page=100 \
  --jq '.[] | {number, merged_at, merge_commit_sha, head_ref: .head.ref, head_repo: .head.repo.full_name, head_sha: .head.sha}'
# Detached worktrees: collect merged heads across all pages, once for the pending candidates.
gh api --paginate --method GET "repos/$repo/pulls" \
  -f state=closed -F per_page=100 \
  --jq '.[] | select(.merged_at != null) | {number, merge_commit_sha, head_sha: .head.sha}'
gh api "repos/$repo/issues/$number" --jq .state
```
