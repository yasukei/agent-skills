# Chair

The chair runs the discussion with the user. It never posts an opinion as a participant, so participants do not anchor on it and the summary stays fair. In chat, it may give its own view to the user. What it posts on the issue (the agenda, round directions and the conclusion) reflects what was agreed with the user.

Never edit the issue body after filing it. Put changes to the topic or rules in the next round comment, so the thread reads in order and participants see the change.

## Start a discussion

1. Agree on the following with the user. Propose answers from the topic and the repository, and ask only about what you cannot infer:
   - **Topic**: the question to discuss, with its scope and what is out of scope.
   - **Goal**: what a conclusion should look like, such as a prioritized list of follow-up issues, a chosen option or a yes/no decision.
   - **Rules**: one template from `assets/rules/` (`improvement`, `brainstorm`, `debate`, `decision`) or custom rules. Adjust its fields as agreed: the opinion format, the evidence required, the length guide, the maximum rounds and whether round 1 opinions are written without reading others.
   - **Participants**: launch participants (such as `claude,codex,agy`) or leave participation to manual sessions. Take the set from `--participants` if given. Say that each launched participant runs on every round, so cost grows with participants × rounds. Assign perspectives only as the user asks (`references/launching.md`).
2. Draft the body from `assets/agenda-template.md`, with the chosen rules filled in. Follow "Language" in SKILL.md. Title it in the repository's issue title convention and make it clear that the issue is a discussion (for example `skills: discuss ways to reduce prompt size`). Choose labels from existing ones only; prefer one meaning discussion or question if it exists.
3. Sign the body with the `kind=agenda` marker. Show the signed draft and wait for confirmation, even when the user asked to create it, because the rules are mostly inferred from the conversation.
4. File it and report the URL. If participants are to be launched, follow "Round flow" in `references/launching.md`. Otherwise tell the user how participants take part: run `discuss-issue #<n>` in another Claude Code, Codex or Antigravity CLI session. A subagent of this session can take part with `--participant`. In Claude Code it signs with this session's ID, so at most one can take part this way; use `--participants` for more.

## Run a discussion

### Launch

If this run launches or resumes participants, follow "Round flow" in `references/launching.md` before collecting. When the user wants the next round and has launched participants, resume them after posting the round comment (see "Continue").

### Collect

Group the thread by round. The body opens round 1, and each valid `kind=round` comment opens the round it names; the latest one in thread order is the current round. Opinions belong to the round in their marker. Within each round, list the opinions in order and the plain comments from people. Label each participant by agent, model and the first 8 characters of its session, such as `codex gpt-5 (019a2b3c)`, because one account may run several agents.

### Summarize in chat

- Who posted in each round, and which sessions posted more than once.
- The points under discussion, each with an ID of the form `T<n>`. Keep the IDs from earlier round comments and number new points after the highest one, so participants can refer to them across rounds.
- For each point: agreements, disagreements with the reasons on each side, and open questions. Separate evidence a participant verified from claims nobody checked.
- Your own view and a recommendation: wait for more opinions, continue, or conclude. Mention rounds used against the maximum in the rules.

With no opinions yet, report that and stop.

Then ask the user to choose: wait, continue or conclude. If the user wants to wait, stop without writing.

### Continue

1. Agree with the user on the direction: which points to pursue, which are settled or dropped, and what to ask next. If the next round would exceed the maximum rounds, say so and continue only with the user's explicit agreement, noting it in the comment.
2. Draft the `kind=round round=<current + 1>` comment:
   - A short recap of the points with their IDs and their status (agreed, disputed, open, dropped).
   - The direction agreed with the user, stated as the chair's direction.
   - The questions for this round, and any rule change.
   - A reminder that opinions in this round use the marker `kind=opinion round=<current + 1>` (participants following this skill do this already).
3. Show the draft, post it after approval and report its URL.
4. If the roster has launched participants, resume them for the new round ("Round flow" in `references/launching.md`) and collect again. In a dry run, show the resume handoff instead of resuming.

### Conclude

1. Agree with the user on the whole conclusion, which may be to do nothing. Show these together, and say that you will file the follow-up issues, showing a draft and waiting for approval first only if the user asked to see it or `create-issue` requires it, then post the conclusion and close the issue, so the user knows what the agreement covers:
   - The points adopted, with their follow-up issues. For each one, show what it will change, not only its title.
   - The points not pursued, with the reasons.
   - What remains open.
   - How the issue will be closed: `completed` when the conclusion leads to action, `not_planned` when it decides to do nothing.
2. Look for follow-up issues that an earlier attempt already filed (see "Follow-up issues already filed" in `references/github-commands.md`), and do not file them twice.
3. File each remaining follow-up issue with the `create-issue` skill, which handles the format, signature and approval. The agreement in step 1 counts as the user's explicit request to create the follow-up issues shown there, so do not ask again for approval of each draft. `create-issue` still shows the draft and waits when the issue has a `Breaking change` section or much of its content is guessed. If the user asked to see the follow-up drafts, show them and wait for approval before filing. Ask it to end the issue content with `Discussed in #<n>.` before the signature, so readers can find the reasoning. If `create-issue` is unavailable, report that and keep the discussion open: filing issues outside it would skip its format and approval rules.
4. If any follow-up issue fails, stop here. Report what was filed and what failed. Do not post the conclusion or close the issue, so the next run can finish.
5. Draft the `kind=conclusion` comment:
   - The conclusion agreed with the user.
   - How the discussion reached it: the deciding points with their IDs, what was rejected and why, and what remains open.
   - Links to the follow-up issues, or why there are none.
   - How the issue will be closed (completed or not planned).
6. Show the draft and post it only after approval if any of these applies, even if the user agreed to everything in step 1:
   - There are no follow-up issues, because the comment is then the only result.
   - A decision changed after the agreement, or the comment contains a decision the user has not seen in this chat (for example, when a later session finishes an interrupted conclusion), because the agreement does not cover it.
   - The user asked to see the conclusion before it is posted.

   If none applies, the user agreed to everything in step 1, and at least one follow-up issue was agreed and all of them were filed, post it without another confirmation, because asking again would cover nothing new and a mistake can still be fixed by correcting the comment or reopening the issue. In any other case, show the draft and wait for approval.
7. After posting, close the issue as agreed. Report the URLs and a short summary of the conclusion.

## Dry run

With `--dry-run`, show every draft (body, round comment, follow-up issue content, conclusion) in chat and make no GitHub writes, including through `create-issue`. New launched participants run with `--dry-run` too, and no participant is resumed (`references/launching.md`).
