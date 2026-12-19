# Running Claude Code from Codex

Run from the target checkout. For each call, save the handoff with a file editor or quoted heredoc in a scratch directory outside the repository. Use fresh prompt, result and stderr files to preserve the record. Run in the background and wait for exit.

For a reviewer, use high effort on every call. For an implementer, omit `--effort high` to preserve the user's settings.

## First run

```bash
cd "${repo_checkout:?}" && claude -p --output-format json --effort high \
  < "${prompt_file:?}" > "${result_file:?}" 2> "${stderr_file:?}"
```

Record the session ID for this role from the result file:

```bash
jq -er '.session_id | select(length > 0)' "${result_file:?}"
```

## Resume

Use the recorded ID in the same checkout. Continuing the latest session could pick another task.

```bash
cd "${repo_checkout:?}" && claude -p --resume "${session_id:?}" --output-format json --effort high \
  < "${prompt_file:?}" > "${result_file:?}" 2> "${stderr_file:?}"
```

## Reading either result

Check the exit status and read the report:

```bash
jq -er 'select(.is_error == false) | .result | select(length > 0)' "${result_file:?}"
```

On failure, inspect stderr and the result. Report missing permissions or unavailable skills to the user. Never bypass permission checks or treat a failed call as a review verdict.
