# Deciding whether the PR can be merged, and merging

Read this when deciding whether the PR can be merged (step 5 in SKILL.md), before posting an Approve, and before merging. The commands for an authorized merge are in `merge-commands.md`.

## Merge authorization

Only `--merge` or an explicit request to merge authorizes a merge. A readiness question gives no permission to merge. When in doubt, leave the PR open because merging is hard to undo.

## Merge conditions

Check readiness on every pass, even without merge authorization. List the threads for conditions 1 and 2 with `scripts/review_threads.sh` ("Listing, replying to and resolving threads" in `github-commands.md`). If it exits with status 3 or prints `complete: false`, both are unmet, because an unresolved thread may be missing from the list. The PR is ready when all of these hold:

1. Every finding thread this skill opened is resolved (deferred ones too, after checking the issue). That includes threads from another or unknown session ("Thread ownership" in `review-protocol.md`): while the user has not answered whether to resolve one, it stays open and the PR cannot be merged.
2. No other reviewer's thread is unresolved and no Request changes remains. Another agent's `review-pr` thread (a different `agent` in the root comment's signature) is another reviewer's thread, even with the `<!-- pr-review -->` marker. If one remains, do not merge; ask the user.
3. All CI checks pass. Pending checks leave this condition unmet.
4. No conflicts.
5. Branch protection rules (required approvals, etc.) are met. An Approve may satisfy a required approval.
6. The PR is not a draft.
7. **The PR description matches the implementation.** The PR is the lasting record that readers consult to understand the change, including after review fixes. If the description contradicts the implementation, post a new finding (usually P2, or P1 if it misleads about behavior or compatibility).
8. The head SHA at merge time is the last one you checked, so unchecked commits are never merged. In a new session, that is the SHA you checked in this pass ("On new commits" in `monitoring.md`).

## Approve

When the PR author and the account running this skill differ, post an Approve review with the signature and the marker once every merge condition except branch protection (condition 5) is met, **whether or not `--merge` was given**. Because `author-pr` uses Approve as its completion signal, post it only after any conflicts are resolved and you have checked the resolution. When a re-check clears a new head, post a new Approve pinned to that SHA because the previous approval applies to the earlier commit.

On the same account, the completion signal is a review pinned to the current head with all finding threads resolved, or a no-findings review with the completion marker when there are no threads. Post a fresh no-findings review with the marker when a re-check clears a new head.

## Decide after checking readiness and approval

- If any condition is unmet, report all unmet conditions and end, even with merge authorization.
- If ready without authorization, report "ready to merge" and stop. Leave the PR and branch intact.
- If ready and authorized, proceed below.

## With `--merge`

Use the same procedure for an explicit request to merge.

Read `merge-commands.md`, then choose the merge method with the first step that gives one:

1. The only method the repository allows.
2. An allowed method documented in the repository's instructions, read at the PR's base SHA.
3. The method of the last five PRs merged into the same base branch, if all five agree and it is allowed. Two parents mean merge. One parent and a subject ending in `(#<PR number>)`, with that PR's number, mean squash. Anything else is unclear, including fewer than five PRs. Never infer rebase, because a squash with an edited title looks the same.
4. Otherwise, ask the user which allowed method to use, and do not merge until they answer.

Before merging, leave a short PR comment (with the signature and the marker) that all conditions are met, so the history can be followed later. Merge pinned to the checked head SHA, then delete the branch (or leave it to the repository's automatic deletion). If the merge fails (branch protection, missing approvals, etc.), do not work around it; report to the user.
