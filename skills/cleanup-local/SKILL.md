---
name: cleanup-local
description: Clean up after GitHub PRs merge by pruning remote-tracking refs, removing merged worktrees and branches and stale agent fetch refs, and optionally fast-forwarding the main checkout. Use review-pr for merging.
---

# cleanup-local

Run when the user requests local cleanup or as the final step of a requested merge in `orchestrate-issue`.

## Arguments

- Optional `OWNER/REPO`, otherwise the repository of the current checkout.
- Optional `--pull` to fast-forward the main checkout.

## 1. Confirm the target and prune

Read [the commands and GitHub REST lookups](references/commands.md) before running cleanup. Run the guard, worktree, private ref and ignored path checks below with `scripts/safety_check.sh`, not hand-written commands, because a mistake there could delete something still needed. Continue only on exit status 0 (passed). Keep on 1 (blocked), 2 (inconclusive) or any other status, and report the printed reason.

1. Verify which remote points to the target GitHub repository and find its default branch and the main checkout. Ask if the target or remote is unclear, because PR numbers and branch names can repeat across repositories.
2. Capture the invoking directory before changing directories. Record the main checkout's branch and HEAD before cleanup.
3. Run the branch-only `git fetch --prune` in the reference against the verified remote. Record the pruned remote-tracking refs and their previous SHAs. Stop if the fetch fails, because upstream state is then unverified. Keep tags and remote branches outside this cleanup.
4. Obtain the remote default branch SHA and count how far the main checkout is behind.

## 2. Clean up merged worktrees

Keep the main worktree, any worktree containing the invoking session or another registered worktree, and every locked worktree because another session may be using it. Keep worktrees with nonempty `git status --porcelain --untracked-files=all`, a rebase or a bisect because they may hold unfinished work. Keep the checkout if any required check is inconclusive. Report each skip reason.

| Checkout | Required evidence before teardown |
|---|---|
| Attached | The branch passes the upstream and merged PR checks in step 3 and the worktree HEAD equals the checked branch SHA. |
| Detached | HEAD exactly matches a merged PR's head SHA in the target repository. An ancestor or a closed but unmerged PR is insufficient. |

### Teardown and removal

1. Read the repository's `AGENTS.md` and `CLAUDE.md` as described in the reference. Keep the checkout if the applicable teardown cannot be established.
2. Acquire the shared guard (`acquire-guard`) to coordinate with agent startup. If unavailable, keep and report the checkout. Hold it through the following checks, teardown and removal. Release only your own guard (`release-guard` with its token) on every exit, including skips and failures.
3. Run the `worktree` check with the checked HEAD and branch or detached state. For a fork PR, keep the checkout if teardown inputs cannot be verified against trusted content. Run documented teardown from the candidate. On failure, report it and keep the checkout so its resources can still be found.
4. Repeat the `worktree` check and recheck attached branch eligibility. Run `git worktree remove` from outside the candidate. Never use `--force`, unlock or detach to bypass Git's refusal. On failure, report what remains and keep the branch.

Ignored files go with a removed worktree, even if they exist only there. The merged work is recorded in Git, and keeping worktrees because they contain ignored files would leave ordinary dependency installs behind.

## Delete each ref safely in steps 3 and 4

For each eligible ref use `git update-ref --no-deref -d <ref> <checked SHA>`. Keep a ref if its SHA changed or any required check is inconclusive, and report the reason. Use full ref names and direct refs so the command deletes only the ref you checked.

## 3. Clean up local branches

**Upstream and merged PR checks** apply both to attached worktrees and to branch deletion.

- After pruning, the upstream must be marked `[gone]` and its source branch must be absent from the verified remote. Keep branches without an upstream or whose upstream is on a different remote.
- GitHub must confirm a merged PR in the target repository with the same head branch name and the target repository as the head repository. The local SHA must equal that PR's head SHA, because a branch can receive more commits after its PR merges. Use the PR state and head SHA for merge, squash and rebase merges.

**Before deletion**, confirm removal succeeded for any worktree that held the branch and repeat the branch checks. Immediately before deleting, verify the branch is outside every worktree, including the invoking checkout and detached worktrees using it for rebase or bisect. Git can guard the SHA atomically, but another session can still check out the branch between the check and deletion.

## 4. Clean up private fetch refs

Consider only exact `refs/agent-skills/<skill>/<number>/<run-id>` refs attributable to the target repository.

1. Require GitHub confirmation that issue or PR `<number>` is closed.
2. Run the `private-ref` check anew right before each deletion. Keep the ref unless every worktree HEAD it keeps reachable is also reachable from another independent current ref. Two candidates may protect the same worktree and the last one must be kept.

## 5. Check the main checkout

- Without `--pull`, leave the checkout untouched and report how many commits its HEAD is behind the remote default branch.
- With `--pull`, run `git pull --ff-only` for the checked SHA only when the `ignored-paths` check shows that the incoming tree preserves ignored local files, `git status --porcelain --untracked-files=all` succeeds with empty output and the main checkout is on the default branch. This preserves the user's work in a shared checkout. If a check fails or the pull cannot fast-forward, report the reason.

## Report

- Each removed worktree by path and HEAD SHA, and each retained worktree by path and reason, including any failed teardown or removal.
- Each deleted ref by name and SHA, and each retained branch or private ref with the reason.
- The main checkout's branch (or detached state), HEAD and behind count before and after, including the pull result or why it was skipped. Report unknown values and any failed checks.
