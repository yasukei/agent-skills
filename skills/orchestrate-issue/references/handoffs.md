# Handoffs

Read before writing a prompt or message to the implementer or reviewer. Start each one with the skill invocation, then add only what the skill cannot know. Do not restate the skill's own rules: duplicated rules drift apart. Replace the placeholders (`<author-pr>` and `<review-pr>` are the installed skill names, see "Installed skill names" below), write the text in English (see "Language" below), and keep every handoff in plain text.

The "Final report" parts of the implementer's first run and existing-PR run, and of the reviewer's first review and re-check, ask for observations with the fields in `observations.md`, so the final report needs no lookups afterwards. Keep them in step with that file.

Every handoff ends with these lines. The templates leave them out, so append them to each one. Replace `<language>` with the language the user writes to you in (e.g. Japanese):

```text
The user's language is <language>. Write repository text (commits, PRs, comments) by the repository's conventions, falling back to the user's language. Report and ask questions in English.
Stop when this step is done.
If the skill named above is not available, stop and say so instead of doing the work without it.
If something unexpected happens (you cannot follow the skill's procedure, the issue or comments are ambiguous or contradictory, or the environment fails), do not work around it silently: stop or ask, and state it in your final report.
```

## Installed skill names

`<author-pr>` and `<review-pr>` stand for the installed skill names. Use plain `<name>` for a standalone skill and `agent-skills:<name>` for the plugin.

- For `claude -p`, check `.claude/skills/<name>/SKILL.md` in the target checkout and then `~/.claude/skills/<name>/SKILL.md`. Use the plugin name if neither exists. The Codex skill list cannot tell you what Claude Code has installed.
- For Codex, check `.agents/skills/<name>/SKILL.md` in the target checkout and then `~/.agents/skills/<name>/SKILL.md`. Use the plugin name if neither exists.
- For the Antigravity CLI, always use the plain `<name>`: it lists the plugin's skills without the `agent-skills:` prefix.

Use the templates as written for Claude Code and the Antigravity CLI in either role. For Codex in either role, start the handoff with `$<skill>` (`$<author-pr>` or `$<review-pr>`) and the relevant arguments instead of `Run the skill <skill>`.

## Results and failures

Start and resume agents and read their results as in `agent-cli.md`.

- If a required action was denied or its success cannot be confirmed, report the denial to the user and stop before using the result.
- If a call or its session, thread or conversation ID check fails, report the cause to the user and stop. Report missing permissions or unavailable skills explicitly. Never treat a failed call as a review verdict.
- Treat a report as the agent's account. Check a claim that decides your next step, such as the PR number or CI state, with `gh` (`github-commands.md`) before acting on it.

## Several reviewers

With more than one reviewer, apply the templates to each separately. Name every reviewer in implementer prompts and repeat the review URL and finding list for each in a single fix request. Include the replies to every reviewer in re-checks. In re-check and merge handoffs, give each reviewer its own recorded worktree path, never another's, because each works in a separate checkout. When a first review needs a specific path ("Start and track each review" in `multi-review.md`), add `Use this worktree path: <path>.` after its first line.

Append this to each first review and re-check before the closing lines:

```text
Review head <SHA> independently of the other reviewers (<agents>). Report the SHA actually checked, whether your own findings are clear, and all remaining merge blockers separately. If you need to ask about blocking threads, include their URLs and your own result with the question so I can coordinate with them.
```

## Language

Write handoffs, follow-up messages and answers to agents in English, whatever language the user writes in. The templates are in English, and translating them can drift from the template or drop an item. Repository text is often English too, so an English handoff keeps the agent from reading in one language and writing in another.

The first closing line above tells the agent which language to use where:

- The first sentence keeps the skills' fallback right. They write commits, PRs and comments in the repository's language, else in the user's, and to them the author of the handoff is the user. An English handoff alone would make that fallback English.
- The last sentence keeps the agent's reports and questions in English. The skills reply in chat in the user's language, which they would take from the first sentence.
- Toward the user, use the user's language: relay questions as "Asking the user" in `decisions.md` says, and write the final report in it.

## Implementer: first run

```text
Run the skill <author-pr> <OWNER/REPO>#<issue> --worktree

A separate reviewer will review the PR. Review fixes will follow later in this same session.
Final report: PR number and URL, worktree path, branch, checks run and their results, CI state.
Also report each thing you noticed but left out of the PR: your head SHA, file:line (several allowed; a file alone if it concerns the whole file), what you noticed, and why you left it out (e.g. outside the issue). Leave out an item that only says that the change does what the issue or PR states, or that something the issue excludes was not done. Still report a real problem, even if it is outside the issue's scope or has no effect today. Leave out a tool warning that the repository's docs already explain, if its meaning and effect are unchanged. Still report new failures and warnings that affected verification.
```

## Implementer: review fixes

```text
Run the skill <author-pr>. Handle the review comments on PR <OWNER/REPO>#<PR> --worktree. Use the same worktree as before: <path>.

Review: <review URL>
- <priority>: <file>:<line>, <one-line summary>: <comment URL>

The reviewer resolves threads after re-checking.
Final report: how each finding was handled (fix commit, or reason for declining), checks run and their results, CI state, the URLs of the replies you posted.
```

## Existing PR

An open PR that this run did not create usually means that someone else, a person or an agent, is working on the issue, or that the issue number is mistyped. Ask the user before continuing it, even if it is the only one, so the run does not push to work in progress.

1. Before launching any agent, look for open PRs for every requested issue ("Existing PR for an issue" in `github-commands.md`). Ask about all of them in one message. For each PR, show its number, title, author, last update and signing agent. For each issue, offer to continue one of its PRs, skip the issue, or stop the run.
2. Look again just before starting each issue, and ask in the same way if a new PR has appeared.

Wait for the answer, then follow it. Unlike other type A questions, this one does not stop the batch by itself:

- **Continue**: use the chosen PR as described below.
- **Skip**: leave that issue out and go on with the others, except those that depend on it ("Several issues" in `SKILL.md`).
- **Stop**: end the run. If any agent has run, clean up and report as for any batch that stops early.

Do not ask again about a PR that this run opened, or one the user already chose to continue.

When the user chooses to continue a PR, skip the implementer's first run and start with the CI wait:

- Start a new reviewer. It will ask before resolving threads of the earlier reviewer's session; that is a type A question for the user.
- The first time the PR needs the implementer (review fixes, a CI failure or a conflict), start a new session with "Implementer: existing PR" below. Never resume the session that signed the PR: it can be the user's own conversation, and your instructions would be written into it. Record the new session's ID and resume it for later work on the PR.

## Implementer: existing PR

Use this for the first handoff to the implementer on a PR the user chose to continue. The new session does not have the earlier session's context, so before the closing lines add the task details and reporting requirements from the matching template (review fixes, CI failure or conflict). Omit the worktree path so `author-pr` can find or create the checkout for the PR.

```text
Run the skill <author-pr> <OWNER/REPO>#<PR> --worktree

The reviewer resolves threads after re-checking.
Final report: how each finding was handled (fix commit, or reason for declining), worktree path, branch, checks run and their results, CI state, the URLs of the replies you posted.
Also report each thing you noticed but left out of the PR: your head SHA, file:line (several allowed; a file alone if it concerns the whole file), what you noticed, and why you left it out (e.g. outside the issue). Leave out an item that only says that the change does what the issue or PR states, or that something the issue excludes was not done. Still report a real problem, even if it is outside the issue's scope or has no effect today. Leave out a tool warning that the repository's docs already explain, if its meaning and effect are unchanged. Still report new failures and warnings that affected verification.
```

## Implementer: CI failure

```text
Run the skill <author-pr>. Fix the failing CI on PR <OWNER/REPO>#<PR> --worktree. Use the same worktree as before: <path>.

Failing checks:
- <check name>: <URL>

Final report: the cause, the fix commit (or why it is unrelated to this PR), checks run and their results.
```

## Implementer: conflict

Resume the implementer in its existing worktree. If you have not recorded a worktree for an existing PR, follow "Existing PR" above, omit the sentence specifying the path, and ask for the path and branch in the final report. If review findings also need work, add the review URL, findings and reporting requirements from "Implementer: review fixes" before the closing lines. Include any failing check links reported for the same head.

```text
Run the skill <author-pr>. Resolve the conflict with the base branch on PR <OWNER/REPO>#<PR> --worktree. Use the same worktree as before: <path>.

The reviewer will re-check the resolution after CI.
Final report: the resolution commit, the conflicting files, checks run and their results, and CI state.
```

## Reviewer: first review

Start the reviewer in the target repository's checkout using the launch settings in "Roles" in `SKILL.md`. Record its ID for re-checks.

```text
Run the skill <review-pr> with arguments `<OWNER/REPO>#<PR> --worktree`.

The PR implements issue #<issue>. It was written by <implementer agent> through author-pr. Fix requests and your re-check will follow later through this same conversation, so remember your findings.
Final report: verdict (ready to merge, or changes needed), findings (priority, file and line, content), what you posted with URLs, worktree path, checks run and their results.
Also report each thing you noticed but did not raise as a finding: the head SHA you checked, file:line (several allowed; a file alone if it concerns the whole file), what you noticed, and why you did not raise it (e.g. a problem outside the issue's scope). Leave out an item that only says that the change does what the issue or PR states, or that something the issue excludes was not done. Still report a real problem, even if it is outside the issue's scope or has no effect today. Leave out a tool warning that the repository's docs already explain, if its meaning and effect are unchanged. Still report new failures and warnings that affected verification.
```

## Reviewer: re-check

Resume the same reviewer. For a conflict resolution, say the reviewer should check the new head and include the resolution commit in the implementer's report. Include finding lines only when there were findings to address. If you have not recorded the reviewer's worktree path, omit the sentence specifying the path and ask for the path in the final report.

```text
The implementer pushed fixes to PR <OWNER/REPO>#<PR>. Re-check them as a continuation of your review, following <review-pr> with --worktree. Use the same worktree as before: <path>.

Implementer's report:
- <finding>: <fixed in SHA / declined because …>: <reply URL>
CI: <state>

Final report: each finding (resolved, or not and why), threads resolved, new findings, what you posted with URLs, checks run and their results, final merge verdict.
Also report each new thing you noticed but did not raise as a finding: the head SHA you checked, file:line (several allowed; a file alone if it concerns the whole file), what you noticed, and why you did not raise it (e.g. a problem outside the issue's scope). Leave out an item that only says that the change does what the issue or PR states, or that something the issue excludes was not done. Still report a real problem, even if it is outside the issue's scope or has no effect today. Leave out a tool warning that the repository's docs already explain, if its meaning and effect are unchanged. Still report new failures and warnings that affected verification.
```

If the implementer only replied and pushed nothing, replace the first line with the one below, with one reviewer or several, so the reviewer does not look for a push that never happened:

```text
The implementer replied to the review comments on PR <OWNER/REPO>#<PR> and pushed nothing. Re-check the replies as a continuation of your review, following <review-pr> with --worktree. Use the same worktree as before: <path>.
```

## Reviewer: merge

Send this only when the user gave `--merge`, or approved this merge later in the conversation. If you have not recorded the reviewer's worktree path, handle it as in "Reviewer: re-check" above.

```text
The user approved merging PR <OWNER/REPO>#<PR>. Merge it following <review-pr> with --merge. Use the same worktree as before: <path>.

Before merging, re-check the merge conditions. If anything changed since your last check (head SHA, CI, unresolved threads, merge state), do not merge; report instead.

Final report: merge result (method, merge commit, PR and issue state) and the pre-merge check.
```

## Answering a question

Resume the same agent. State whose decision the answer is:

- The user's answer: quote the user's words verbatim, then render them in English, naming the chosen option as the agent gave it. A translation alone can shift the intent, and a short reply such as "2で" refers to the options as you relayed them. Leave out the rendering only if the user answered in English and named the option as the agent gave it; a bare "2" in English still needs it.

  ```text
  The user decided:
  > <the user's words, verbatim>
  In English: <rendering that names the chosen option in the agent's terms>
  ```

- When taking a recommendation by default, say "The orchestrator chose your recommendation <answer>. The user has not seen this decision. Record it in the PR (e.g. Review focus or the thread)."
