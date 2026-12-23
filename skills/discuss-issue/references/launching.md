# Launching participants

Read before the chair launches or resumes participant agents. The chair starts each participant as a separate process, waits for all of them, checks what they posted and then continues the usual chair flow with the user. The commands to start and resume an agent and read its result are in `agent-cli.md`; read it too.

## When to launch

- Launch only when the run has `--participants <list>` or the user agreed to a participant set while starting the discussion, because every participant spends the user's budget on every round. Otherwise give the manual guidance in `chair.md`.
- `<list>` is comma-separated `claude`, `codex` or `agy` entries, each optionally `agent:model` (for example `claude,codex,agy,claude:sonnet`). A repeated entry launches that many instances. Refuse more than 5 participants and say why: cost grows with participants × rounds. Ask about any other entry instead of guessing.
- Pass a perspective (`--perspective "<text>"`) only when the user assigned it. Never propose perspectives yourself, because the chair would steer the discussion. Before launching, show the user which participant gets which perspective and wait for confirmation.
- If you cannot run the CLI of a requested agent, report it and give the manual guidance instead.

Launch participants **only as separate processes** (`claude -p`, `codex exec`, `agy`), never as subagents of your own session (Claude Code's Agent tool or `agy`'s own subagents). An Agent tool subagent signs with its parent's session ID, so several would share your session and no participant could tell its own opinions apart. An `agy` subagent has its own ID, but the result checks and resume commands in `agent-cli.md` work only for separate processes.

Respect the user's setup: name a model for `agent-cli.md` only when the participant was given as `agent:model`, and never add permission-bypassing flags or allowed-tool lists.

## Roster

Keep a roster in this run: for each participant its agent, model (or `default`), perspective (or none), and session, thread or conversation ID. Show it in chat after each launch, so the IDs survive a long conversation. Resume participants only from this roster.

When you are a new chair (after `/clear`, a restart or `--chair`), you do not have the old roster, and the issue does not record which sessions were launched. Ask the user which participant sessions to resume, or whether to launch new ones, instead of inferring them from the thread.

## Round flow

1. Post the agenda or the `kind=round` comment first, so participants read the current round.
2. Launch new participants, or resume every participant in the roster, in parallel in the background. Run from a checkout of the target repository, else ask the user where to run. Wait for every process to exit: in Claude Code, wait for the background notifications; in the Antigravity CLI, start each command as a background task and let its completion notification resume the turn; in Codex, block on each command session. Do not poll, because each poll costs a turn. If one runs far longer than the others, report it and ask the user whether to keep waiting. Then read each result as in `agent-cli.md`, including the permission denials and the returned session, thread or conversation ID.
3. Read the thread again through `scripts/markers.jq` and check that each roster session has a `kind=opinion` comment for the current round. Trust the thread, not the participant's report. An opinion a participant reports under a session that is not in the roster counts as a failure for step 4, because later rounds could not tell it apart.
4. For a participant that failed, timed out, returned a missing or different session, thread or conversation ID, or posted nothing, including because of a permission denial, **never post for it**: the opinion would carry your signature. Report its error or the denied action and ask the user whether to retry it (resume the same ID) or go on without it. If its first launch gave no ID to record, it cannot be resumed: say so, and offer a new launch in its place instead of the resume. First check the thread for a current-round opinion from a session you do not know, and show it to the user, because the failed participant may have posted it and a new launch would duplicate it.
5. Continue with "Collect" in `chair.md`.

Do not launch participants for the conclusion. Manual participants may take part alongside launched ones; collect their posts the same way.

With `--dry-run`, launch new participants with `--dry-run` too, so nothing is posted, show each participant's draft from its report in chat, and skip step 3. When the issue does not exist yet, show the handoff instead of launching.

**Never resume a participant in a dry run.** Show the resume handoff instead. The round comment was not posted, so a resumed participant would read the previous round, and the resume handoff has no `--dry-run`, so it would post for real. Participants launched in a dry run posted nothing: in a later live run, launch new participants instead of resuming them.

## Handoff

Write handoffs in English, so they match these templates; the language line keeps posts in the repository's language. Start with the skill invocation and add only what the skill cannot know. Do not restate the skill's rules, because a copy would drift from the skill.

Use the installed skill name: plain `discuss-issue` for a standalone skill, `agent-skills:discuss-issue` for the plugin. For `claude -p`, check `.claude/skills/discuss-issue/SKILL.md` in the checkout, then `~/.claude/skills/discuss-issue/SKILL.md`; for Codex, `.agents/skills/discuss-issue/SKILL.md`, then `~/.agents/skills/discuss-issue/SKILL.md`. Use the plugin name if neither exists. For the Antigravity CLI, always use plain `discuss-issue`: it lists the plugin's skills without the prefix. Name the skill as `Run the skill <name>` in a Claude Code or Antigravity CLI handoff and as `$<name>` in a Codex handoff, in the first launch and in every resume.

First launch:

```text
Run the skill <name> with arguments: <OWNER/REPO>#<number> --participant [--perspective "<perspective>"] [--dry-run]

The user's language is <language>. Write repository text by the repository's conventions, falling back to the user's language. Report in English.

The discussion's chair launched you. Do not launch other agents. Do not modify the working tree, create branches or commit: other participants share this checkout.
Final report: the URL of the opinion you posted (or the draft, for a dry run), or why you posted nothing.
Stop when this step is done.
If the skill named above is not available, stop and say so instead of doing the work without it.
If something unexpected happens (you cannot follow the skill's procedure, the issue or comments are ambiguous or contradictory, or the environment fails), do not work around it silently: stop and state it in your final report.
```

Resume for a new round (live runs only, see the dry-run rule above):

```text
The chair opened round <n>: <round comment URL>. Run the skill <name> again with these arguments: <OWNER/REPO>#<number> --participant [--perspective "<perspective>"]
Final report: the URL of the opinion you posted, or why you posted nothing.
Stop when this step is done.
```
