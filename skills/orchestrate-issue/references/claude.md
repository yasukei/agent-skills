# Running Claude Code agents

Run from the target checkout. For each call, save the handoff with a file editor or quoted heredoc in a scratch directory outside the repository. Use fresh prompt, result and stderr files to preserve the record. Run in the background and wait for exit.

Use the user's settings for permissions, model and effort. Unset `CLAUDE_CODE_REMOTE_SESSION_ID` for the child on every call so its GitHub signature uses its own session ID.

## First run

Generate and record a fresh session ID for the role before starting Claude Code.

```bash
session_id=$(cat /proc/sys/kernel/random/uuid 2>/dev/null || uuidgen | tr 'A-Z' 'a-z')
```

```bash
cd "${repo_checkout:?}" && env -u CLAUDE_CODE_REMOTE_SESSION_ID \
  claude -p --session-id "${session_id:?}" --output-format json \
  < "${prompt_file:?}" > "${result_file:?}" 2> "${stderr_file:?}"
```

## Resume

Use the recorded ID in the same checkout. Continuing the latest session could pick another task.

```bash
cd "${repo_checkout:?}" && env -u CLAUDE_CODE_REMOTE_SESSION_ID \
  claude -p --resume "${session_id:?}" --output-format json \
  < "${prompt_file:?}" > "${result_file:?}" 2> "${stderr_file:?}"
```

## Reading either result

Check the exit status and inspect permission denials in the result, even if the process exited successfully and `is_error` is false:

```bash
jq -ce '.permission_denials // [] | arrays' "${result_file:?}"
```

For each denial affecting a required action, verify the outcome, such as checking GitHub for a review the agent says it posted. If a required action was blocked or its success cannot be confirmed, report the denial to the user and stop before using the result.

Once the call and permission checks pass, verify that the returned session ID matches the recorded ID and read the report:

```bash
jq -er --arg session_id "${session_id:?}" \
  'select(.is_error == false and .session_id == $session_id) | .result | select(length > 0)' "${result_file:?}"
```

On failure, inspect stderr and the result, report the cause to the user and stop. Report missing permissions or unavailable skills explicitly because a non-interactive call cannot ask for approval. Never bypass permission checks, add allowed-tool lists or treat a failed call as a review verdict.
