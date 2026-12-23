---
name: orchestrate-issue
description: Resolve GitHub issues by orchestrating an implementer (author-pr) and one or both reviewers (review-pr) until each PR is ready to merge, or merged with --merge. Invoke explicitly in Claude Code or Codex. Not for implementing an issue yourself (use author-pr) or reviewing a PR (use review-pr).
disable-model-invocation: true
---

# orchestrate-issue

Act as the orchestrator. Hand implementation and review to separate agents and drive the loop between them. **Do not implement, review or post to GitHub yourself**, except recording observations. That keeps each role's judgment separate.

Run only on explicit request. Stop and report any missing capability if you cannot launch and resume separate agents or wait for jobs to finish.

## Roles

- Read "Installed skill names" in `references/handoffs.md` before launch so each agent uses its skill.
- Keep each role in its own session, even when one agent has both.
- At the start of every run, announce the selected implementer and reviewers in one line, so the user can spot a forgotten option early. Proceed without confirmation.
- Read `references/agent-cli.md` before starting or resuming any agent, and when reading its result.
- Always start Codex via `codex exec`. The plugin companion overrides sandbox settings for writes.
- Always start Claude Code agents via `claude -p`, never as Agent tool subagents: those sign with this session's ID.
- Record each role's thread or session ID and resume it for follow-ups to preserve context.
- Respect the user's setup. Never change permissions, model or effort.

## Arguments

- One or more issue numbers, optionally with `OWNER/REPO`.
- `--implementer claude|codex` (default `claude`): the agent that runs `author-pr`.
- `--reviewers claude|codex|both` (default `claude`): the agents that run `review-pr`. For `both`, read `references/dual-review.md` before handoffs. Run independent reviewers in parallel. Stop if either fails. Require both to clear the same current head before reporting ready or requesting a merge. Only Claude Code gets the merge handoff to avoid competing merges.
- `--merge`: when a PR is ready, ask the reviewer to merge it with `--merge`. Without it, stop at ready to merge. If the user approves a merge later, send it to the same reviewer as `--merge`.

## Rules

- Pass `--worktree` to both skills without a path, unless the user gave one or parallel reviewers need distinct paths to avoid a collision. Record the absolute paths the agents report.
- Run agents and CI waits in the background. Wait for completion notifications or, in Codex, block on the command session until exit. Avoid short polls because each costs a turn.
- Use only `cleanup-local` for post-merge worktree removal, so it can run repository teardown (`references/cleanup.md`).
- Merge only through the reviewer with `--merge`, never yourself.
- Write to agents in English ("Language" in `references/handoffs.md`). Talk to the user in their language.
- Before launching any agent, so asking cannot block an unattended run:
  - Look for open PRs for every requested issue. Even for a single PR, ask whether to continue it, skip the issue or stop ("Existing PR" in `references/handoffs.md`). Someone may be working on it, or the number may be wrong.
  - Find the observations recording issue (`references/observations.md`). Ask if several match, or before creating one.
- For your own GitHub calls, use `references/github-commands.md` (REST fallbacks for GraphQL HTTP 403).

## Workflow for one issue

Read `references/handoffs.md` before handoffs.

1. **Implement.** Look for open PRs again and ask about new ones. If continuing a PR, go to step 2. Otherwise start the implementer. If it finds no PR is needed, relay why and what verification remains, then stop. Record its PR URL, worktree, branch, checks and CI state. Confirm the PR number with `gh`.
2. **Wait for CI and check for conflicts.** Run `scripts/wait_ci.sh` in the background before the first review and each re-check ("Waiting for CI" in `references/github-commands.md`). If CI fails, resume the implementer with the failing checks, then wait again. If the implementer cannot fix it, or reports it as unrelated to the PR, stop and ask the user.
3. **Review.** Start the reviewer on that PR. Record its verdict, findings, posts and worktree.
4. **Respond and re-check.** For findings or questions, resume the implementer with the review URL and relevant links. After replies or fixes, wait for CI (step 2) and resume the reviewer.
5. **Check the round limit** below before another response.
6. **Finish.** When the reviewer reports ready to merge, check for conflicts before the `--merge` handoff. Without `--merge`, stop and report. Run `cleanup-local --pull` as scheduled in `references/cleanup.md`.

Read `references/conflicts.md` when a check detects a conflict, before handing off review fixes or a merge, or when a conflict or changed merge state blocks the reviewer. Send the conflict to the implementer, wait for CI, and have the reviewer check the new head. If the implementer cannot resolve the conflict or asks about a large one, stop and ask the user.

Collect the observations agents report that are not findings, and your own (`references/observations.md`). Do not pass them to the implementer: acting on them would widen the PR. Post them when the issue ends, in any state. When an agent stops with a question, classify and handle it as `references/decisions.md` says. Relay an irregularity it reports to the user unless you can handle it as type C.

### Review rounds

| Event | Rounds added |
|---|---|
| First review | 1 |
| Re-check after replies to reviewers, review fixes or both, even with conflict resolution | 1 |
| Re-check after only CI fixes, conflict resolutions or both | 0 |

Count once per pass for one reviewer or a pair. A CI failure raised as a finding belongs to that review.

After the **3rd counted check**, if only a conflict blocks readiness, follow the conflict procedure and run an uncounted re-check. If the latest result falls short of ready to merge, stop and ask the user so agents cannot loop forever.

## Several issues

- Work on one issue at a time.
- If the issues show dependencies (e.g. "Depends on", sub-issues), announce the order at the start.
- Stop before an issue that depends on an unmerged one (no `--merge`, or skipped), and ask the user to merge first. Its branch must start from a default branch that contains the dependency.
- On a type A question other than "Existing PR", unfixable CI, or the round limit, stop the batch because later issues may depend on it. Clean up (`references/cleanup.md`) before reporting.

## Final report

For each issue, report:

- PR URL and state: merged, ready to merge, skipped, or stopped and why.
- Recommendations taken by default, with the alternatives.
- Observations (`references/observations.md`).
- Local cleanup results (`references/cleanup.md`).
- Irregularities and how they were handled.
