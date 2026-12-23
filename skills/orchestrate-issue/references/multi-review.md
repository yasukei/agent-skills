# Reviewing with several agents

Use this procedure for two or three reviewers throughout the batch. In the ordinary workflow, including existing PRs and conflict recovery, apply reviewer instructions to every reviewer until the merge handoff.

## Start and track each review

- After CI, give every reviewer the same PR and the head SHA from the CI wait. Launch all of them before waiting for any. Keep the implementer and every reviewer in separate sessions even when two roles use the same CLI. Record IDs, worktree paths, checked SHAs, findings, review URLs, observations and verdicts by PR and role so a resume reaches the right agent.
- Before launching any reviewer, determine each detached worktree destination from the user's path, then the repository convention at the PR's base SHA, then the agent's default. Keep distinct destinations. If any coincide, as the defaults of Claude Code and the Antigravity CLI do, specify separate sibling paths in the handoffs (e.g. append `-claude`, `-codex` and `-agy` to the directory name) so the agents cannot race to create or lock the same checkout. If a mandatory path prevents this, ask for separate destinations before launching. Reuse each reviewer's recorded path on resume.
- Wait for every report before requesting fixes or deciding readiness. If any run fails or cannot resume, stop the batch and report the missing reviews and any partial results. Never substitute the implementer's status or a single GitHub approval for a missing review.

## Combine the results

1. Compare every checked SHA with the CI head and the current PR head ("PR state" in `github-commands.md`). If the SHAs differ, discard stale verdicts, retain outstanding thread links, repeat the CI wait and have all reviewers check the current head. A stale verdict adds no round by itself. Count the repeated pass with the "Review rounds" table in `SKILL.md`, by what changed the head since the stale SHA: review fixes add one round, and only CI fixes or conflict resolutions add zero. If an earlier pass already counted those review fixes, do not count them again. Ask for a missing SHA before relying on a verdict.
2. A reviewer may ask about another reviewer's unresolved threads before that reviewer finishes. Match the URLs to the other reviewers' recorded findings for this PR, including earlier rounds. For those threads, tell the asking reviewer to leave them to their owner and report its own result. This is procedural (type C). Relay unrelated blockers and ownership questions under the usual rules in `decisions.md`.
3. Send all outstanding findings and questions together after the conflict check. Group duplicates so one fix can cover both, retaining each priority and link for separate replies. Ask the user about contradictory requests before sending fixes. Each reviewer resolves only its own threads.
4. After replies, fixes or conflict resolution, wait for CI and resume every reviewer's session, even one that was clear before. One pass of all reviewers counts as one round toward the three-round limit. As with one reviewer, a reply-only re-check adds one round, even on the same SHA. Replies mixed with fixes also add one round. CI or conflict recovery alone adds zero.

For example, with one reviewer or several, the first review counts as round 1. A re-check after replies and fixes brings the total to 2. A reply-only re-check brings it to 3. If a finding remains open, stop and ask the user before another response.

## Confirm readiness

Once all reviewers have cleared their own findings on the current head, check for stale verdicts. If the only blockers were other reviewers' open threads or a missing required approval, resume the affected reviewer once after the others resolve those threads or post the approval on that SHA. This applies even when no reviewer opened a thread. Ask it to repeat only the merge decision on the unchanged SHA, including any required approval, and verify branch protection again. This adds no review round because the code and findings have not changed. If a blocker persists, report it and follow the ordinary stop or recovery rules.

Require a ready verdict from every reviewer on the current head. For `--merge` or later approval, check for conflicts and send the merge handoff to only one reviewer: Claude Code if it is in the list, else the first agent in the list. If the head changes, return to CI and all reviewers before retrying. Include every reviewer's results in the final report and record all their observations in the PR's single observations comment, with each reviewer's own Source value (`observations.md`).
