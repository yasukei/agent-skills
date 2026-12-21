# Launching participants

Read before the chair launches or resumes participant agents. The chair starts each participant as a separate process, waits for all of them, checks what they posted and then continues the usual chair flow with the user.

## When to launch

- Launch only when the run has `--participants <list>` or the user agreed to a participant set while starting the discussion, because every participant spends the user's budget on every round. Otherwise give the manual guidance in `chair.md`.
- `<list>` is comma-separated `claude` or `codex` entries, each optionally `agent:model` (for example `claude,codex,claude:sonnet`). A repeated entry launches that many instances. Refuse more than 5 participants and say why: cost grows with participants × rounds. Ask about any other entry instead of guessing.
- Pass a perspective (`--perspective "<text>"`) only when the user assigned it. Never propose perspectives yourself, because the chair would steer the discussion. Before launching, show the user which participant gets which perspective and wait for confirmation.
- ChatGPT cannot launch processes. If you cannot run `claude` or `codex` either, report it and give the manual guidance instead.

Launch participants **only as separate processes** (`claude -p`, `codex exec`), never as Claude Code Agent tool subagents. A subagent signs with its parent's session ID, so several subagents would share your session and no participant could tell its own opinions apart.

Respect the user's setup: keep their permissions, model and effort, except a model given as `agent:model`. Never add permission-bypassing flags or allowed-tool lists. If a participant fails for lack of permission, report that to the user.

## Roster

Keep a roster in this run: for each participant its agent, model (or `default`), perspective (or none), and session or thread ID. Show it in chat after each launch, so the IDs survive a long conversation. Resume participants only from this roster.

When you are a new chair (after `/clear`, a restart or `--chair`), you do not have the old roster, and the issue does not record which sessions were launched. Ask the user which participant sessions to resume, or whether to launch new ones, instead of inferring them from the thread.

## Round flow

1. Post the agenda or the `kind=round` comment first, so participants read the current round.
2. Launch new participants, or resume every participant in the roster, in parallel in the background. Run from a checkout of the target repository, else ask the user where to run. Wait for every process to exit: in Claude Code, wait for the background notifications; in Codex, block on each command session. Avoid short polls, because each costs a turn. If one runs far longer than the others, report it and ask the user whether to keep waiting.
3. Read the thread again through `scripts/markers.jq` and check that each roster session has a `kind=opinion` comment for the current round. Trust the thread, not the participant's report. An opinion a participant reports under a session that is not in the roster counts as a failure for step 4, because later rounds could not tell it apart.
4. For a participant that failed, timed out or posted nothing, **never post for it**: the opinion would carry your signature. Report its error and ask the user whether to retry it (resume the same ID) or go on without it.
5. Continue with "Collect" in `chair.md`.

Do not launch participants for the conclusion. Manual participants may take part alongside launched ones; collect their posts the same way.

With `--dry-run`, launch new participants with `--dry-run` too, so nothing is posted, show each participant's draft from its report in chat, and skip step 3. When the issue does not exist yet, show the handoff instead of launching.

**Never resume a participant in a dry run.** Show the resume handoff instead. The round comment was not posted, so a resumed participant would read the previous round, and the resume handoff has no `--dry-run`, so it would post for real. Participants launched in a dry run posted nothing: in a later live run, launch new participants instead of resuming them.

## Files

Keep each run's files in a private scratch directory outside the checkout, so they are never committed. Use new file names for every launch and resume, so a resume cannot overwrite the first record. Write each prompt with a file editor or a quoted heredoc, because handoffs contain apostrophes and `$`.

## Claude Code participant

Generate the session ID yourself, so the roster has it before the process ends. Unset `CLAUDE_CODE_REMOTE_SESSION_ID` for the child only, in launch and resume alike: in a cloud session the child inherits it, and `scripts/signature.sh` prefers it over the child's own ID, so every participant would sign with the chair's cloud session.

```bash
session_id=$(cat /proc/sys/kernel/random/uuid 2>/dev/null || uuidgen | tr 'A-Z' 'a-z')
cd "${repo_checkout:?}" && env -u CLAUDE_CODE_REMOTE_SESSION_ID \
  claude -p --session-id "${session_id:?}" --output-format json \
  < "${prompt_file:?}" > "${result_file:?}" 2> "${stderr_file:?}"
```

Add `--model MODEL` only for `claude:MODEL`. Resume with the recorded ID; `--resume` keeps the session ID, so the participant still finds its earlier opinions:

```bash
cd "${repo_checkout:?}" && env -u CLAUDE_CODE_REMOTE_SESSION_ID \
  claude -p --resume "${session_id:?}" --output-format json \
  < "${prompt_file:?}" > "${result_file:?}" 2> "${stderr_file:?}"
```

Read the report and check the exit status:

```bash
jq -er 'select(.is_error == false) | .result | select(length > 0)' "${result_file:?}"
```

## Codex participant

```bash
cd "${repo_checkout:?}" && codex exec --json -o "${last_message:?}" - \
  < "${prompt_file:?}" > "${events:?}" 2> "${stderr_file:?}"
head -1 "${events:?}" | jq -r 'select(.type == "thread.started") | .thread_id'
```

Add `-m MODEL` before `-` only for `codex:MODEL`. `-` reads the prompt from the prompt file; an unredirected stdin makes `codex exec` wait for input. Resume with the recorded ID, never `--last`, which may pick another task:

```bash
cd "${repo_checkout:?}" && codex exec resume --json -o "${last_message:?}" "${thread_id:?}" - \
  < "${prompt_file:?}" > "${events:?}" 2> "${stderr_file:?}"
```

The report is the `-o` file. If the run failed or the file is empty, read the end of stderr and the last events.

## Handoff

Write handoffs in English, so they match these templates; the language line keeps posts in the repository's language. Start with the skill invocation and add only what the skill cannot know. Do not restate the skill's rules, because a copy would drift from the skill.

Use the installed skill name: plain `discuss-issue` for a standalone skill, `agent-skills:discuss-issue` for the plugin. For `claude -p`, check `.claude/skills/discuss-issue/SKILL.md` in the checkout, then `~/.claude/skills/discuss-issue/SKILL.md`; for Codex, `.agents/skills/discuss-issue/SKILL.md`, then `~/.agents/skills/discuss-issue/SKILL.md`. Use the plugin name if neither exists. Name the skill as `Run the skill <name>` in a Claude Code handoff and as `$<name>` in a Codex handoff, in the first launch and in every resume.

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
