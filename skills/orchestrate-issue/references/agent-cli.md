# Running agents with `claude -p` and `codex exec`

Read before starting or resuming a Claude Code or Codex agent, and when reading its result. This file is byte-identical in every skill that launches agents. The calling skill says which agents and models to run, what to write in the prompt, and what to do about a failure or a permission denial.

Both CLIs run non-interactively. Run them from the target repository's checkout in the background and wait for exit.

Use the user's settings for permissions, model and effort, unless the calling skill names a model. Never bypass permission checks or add allowed-tool lists. A non-interactive call cannot ask for approval, so a missing permission shows up as a denial or a failure.

## Files

Keep each run's files in a private scratch directory outside the repository, so they are never committed:

- the prompt
- the result: the JSON output for Claude Code, or the JSONL event stream (`--json`) and the final message (`-o`) for Codex
- stderr

Use new file names for every start and resume, so a resume cannot overwrite the first run's record. Write the prompt with a file editor or a quoted heredoc, because prompts contain apostrophes and `$`, which break quoted strings or get expanded by the shell.

## Claude Code

Unset `CLAUDE_CODE_REMOTE_SESSION_ID` for the child on every call. In a cloud session the child inherits it, and `scripts/signature.sh` prefers it over the child's own ID, so the child would sign with the parent's session.

### First run

Generate and record a fresh session ID before starting, so it is known before the process ends.

```bash
session_id=$(cat /proc/sys/kernel/random/uuid 2>/dev/null || uuidgen | tr 'A-Z' 'a-z')
```

```bash
cd "${repo_checkout:?}" && env -u CLAUDE_CODE_REMOTE_SESSION_ID \
  claude -p --session-id "${session_id:?}" --output-format json \
  < "${prompt_file:?}" > "${result_file:?}" 2> "${stderr_file:?}"
```

When the calling skill names a model, add `--model MODEL`.

### Resume

Use the recorded ID in the same checkout. Continuing the latest session could pick another task. `--resume` keeps the session ID.

```bash
cd "${repo_checkout:?}" && env -u CLAUDE_CODE_REMOTE_SESSION_ID \
  claude -p --resume "${session_id:?}" --output-format json \
  < "${prompt_file:?}" > "${result_file:?}" 2> "${stderr_file:?}"
```

### Reading the result

After a first run or a resume, check the exit status and inspect permission denials in the result, even if the process exited successfully and `is_error` is false:

```bash
jq -ce '.permission_denials // [] | arrays' "${result_file:?}"
```

For each denial affecting a required action, verify the outcome, such as checking GitHub for a post the agent says it made. If a required action was blocked or its success cannot be confirmed, handle the denial as the calling skill says before using the result.

Once the call and permission checks pass, verify that the returned session ID matches the recorded ID and read the report:

```bash
jq -er --arg session_id "${session_id:?}" \
  'select(.is_error == false and .session_id == $session_id) | .result | select(length > 0)' "${result_file:?}"
```

If any check fails, inspect stderr and the result for the cause.

## Codex

### First run

```bash
cd "${repo_checkout:?}" && codex exec --json -o "${last_message:?}" - \
  < "${prompt_file:?}" > "${events:?}" 2> "${stderr_file:?}"
```

`-` reads the prompt from stdin, which is the prompt file. Do not leave stdin unredirected: on a stdin that is not a terminal, `codex exec` waits for more input. When the calling skill names a model, add `-m MODEL` before `-`.

After exit, read the thread ID from the first event and record it. The command fails if the ID is missing or empty:

```bash
head -1 "${events:?}" | jq -er 'select(.type == "thread.started") | .thread_id | strings | select(length > 0)'
```

### Resume

```bash
cd "${repo_checkout:?}" && codex exec resume --json -o "${last_message:?}" "${thread_id:?}" - \
  < "${prompt_file:?}" > "${events:?}" 2> "${stderr_file:?}"
```

Always pass the recorded ID. `--last` picks the most recent session, which may belong to another task.

After exit, verify that the returned thread ID matches the recorded ID:

```bash
head -1 "${events:?}" | jq -er --arg thread_id "${thread_id:?}" \
  'select(.type == "thread.started" and .thread_id == $thread_id) | .thread_id'
```

### Reading the result

- Check the exit status and the thread ID as above before using the report. If the ID is missing or differs, treat the call as failed, because the report may come from another task.
- The final report is the `-o` file.
- If a check failed or the file is empty, read the end of stderr and the last events; `turn.completed` carries token usage.
- Look for blocked actions in the report, the events and stderr, even if the run succeeded. Verify the outcome of each blocked required action, and handle it as the calling skill says before using the result.
