# Reviewing with both agents

Use this procedure for `--reviewers both` throughout the batch. In the ordinary workflow, including existing PRs and conflict recovery, apply reviewer instructions to both agents until the merge handoff.

## Start and track each review

- After CI, give Claude Code and Codex the same PR and the head SHA from the CI wait. Launch both before waiting for either. Keep the implementer and both reviewers in separate sessions even when two roles use the same CLI. Record IDs, worktree paths, checked SHAs, findings, review URLs, observations and verdicts by PR and role so a resume reaches the right agent.
- Before launching either reviewer, determine each detached worktree destination from the user's path, then the repository convention at the PR's base SHA, then the agent's default. Keep distinct destinations. If they coincide, specify separate sibling paths in the handoffs (e.g. append `-claude` and `-codex` to the directory name) so the agents cannot race to create or lock the same checkout. If a mandatory path prevents this, ask for separate destinations before launching. Reuse each reviewer's recorded path on resume.
- Wait for both reports before requesting fixes or deciding readiness. If either run fails or cannot resume, stop the batch and report the missing review and any partial results. Never substitute the implementer's status or a single GitHub approval for the pair.

## Combine the results

1. Compare both checked SHAs with the CI head and the current PR head ("PR state" in `github-commands.md`). If the SHAs differ, discard stale verdicts, retain outstanding thread links, repeat the CI wait and have both check the current head. A stale verdict adds no round by itself. Count the repeated pass with the "Review rounds" table in `SKILL.md`, by what changed the head since the stale SHA: review fixes add one round, and only CI fixes or conflict resolutions add zero. If an earlier pass already counted those review fixes, do not count them again. Ask for a missing SHA before relying on a verdict.
2. A reviewer may ask about the other reviewer's unresolved threads before that reviewer finishes. Match the URLs to the partner's recorded findings for this PR, including earlier rounds. For those threads, tell the asking reviewer to leave them to their owner and report its own result. This is procedural (type C). Relay unrelated blockers and ownership questions under the usual rules in `decisions.md`.
3. Send all outstanding findings and questions together after the conflict check. Group duplicates so one fix can cover both, retaining each priority and link for separate replies. Ask the user about contradictory requests before sending fixes. Each reviewer resolves only its own threads.
4. After replies, fixes or conflict resolution, wait for CI and resume both sessions, even if one reviewer was clear before. Apply the three-round limit once per pair. As with one reviewer, a reply-only re-check adds one round, even on the same SHA. Replies mixed with fixes also add one round. CI or conflict recovery alone adds zero.

For example, with one reviewer or both, the first review counts as round 1. A re-check after replies and fixes brings the total to 2. A reply-only re-check brings it to 3. If a finding remains open, stop and ask the user before another response.

## Confirm readiness

Once both reviewers have cleared their own findings on the current head, check for stale verdicts. If the only blockers were the partner's open threads or a missing required approval, resume the affected reviewer once after the partner resolves those threads or posts the approval on that SHA. This applies even when neither reviewer opened a thread. Ask it to repeat only the merge decision on the unchanged SHA, including any required approval, and verify branch protection again. This adds no review round because the code and findings have not changed. If a blocker persists, report it and follow the ordinary stop or recovery rules.

Require both ready verdicts on the current head. For `--merge` or later approval, check for conflicts and send only Claude Code the merge handoff. If the head changes, return to CI and both reviewers before retrying. Include both reviewers' results in the final report and record both sets of observations in the PR's single observations comment, with each reviewer's own Source value (`observations.md`).
