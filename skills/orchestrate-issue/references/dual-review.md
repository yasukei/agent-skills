# Reviewing with both agents

Use this procedure for `--reviewers both` throughout the batch. In the ordinary workflow, including existing PRs and conflict recovery, apply reviewer instructions to both agents until the merge handoff.

## Start and track each review

- After CI, give Claude Code and Codex the same PR and the head SHA from the CI wait. Launch both before waiting for either. Keep the implementer and both reviewers in separate sessions even when two roles use the same CLI. Record IDs, worktree paths, checked SHAs, findings, review URLs, observations and verdicts by PR and role so a resume reaches the right agent.
- Use each reviewer's own detached worktree. If a shared path is specified, clarify separate destinations before launching so the agents cannot change each other's checkout.
- Wait for both reports before requesting fixes or deciding readiness. If either run fails or cannot resume, stop the batch and report the missing review and any partial results. Never substitute the implementer's status or a single GitHub approval for the pair.

## Combine the results

1. Compare both checked SHAs with the CI head and the current PR head ("PR state" in `github-commands.md`). If the SHAs differ, discard stale verdicts, retain outstanding thread links, repeat the CI wait and have both check the current head. Ask for a missing SHA before relying on a verdict.
2. A reviewer may ask about the other reviewer's unresolved threads before that reviewer finishes. Match the URLs to the partner's recorded findings for this PR, including earlier rounds. For those threads, tell the asking reviewer to leave them to their owner and report its own result. This is procedural (type C). Relay unrelated blockers and ownership questions under the usual rules in `decisions.md`.
3. Send all outstanding findings and questions together after the conflict check. Group duplicates so one fix can cover both, retaining each priority and link for separate replies. Ask the user about contradictory requests before sending fixes. Each reviewer resolves only its own threads.
4. After fixes, wait for CI and resume both sessions, even if one was clear before. Include reply-only responses and conflict resolutions. Apply the ordinary three-round limit to the pair, including the existing exceptions for CI and conflict recovery.

## Confirm readiness

If both have cleared their own findings on the current head but one reported a blocker solely because the other's threads were still open, resume each affected reviewer once after resolution. Ask it to repeat only the merge decision on that SHA, including any required approval. This adds no review round because the code and findings have not changed. If a blocker persists, report it and follow the ordinary stop or recovery rules.

Require both ready verdicts on the current head. For `--merge` or later approval, check for conflicts and send only Claude Code the merge handoff. If the head changes, return to CI and both reviewers before retrying. Include both reviewers' results in the final report and keep both sets of observations under the existing `reviewer` source in the single observations comment after merge.
