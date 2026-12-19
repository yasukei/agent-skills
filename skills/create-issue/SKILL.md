---
name: "create-issue"
description: Write and create GitHub issues in a fixed format (task and bug templates, title, labels, dependencies). Use when asked to create or draft an issue (e.g. 「issueを作って」「これをissueにしておいて」「バグ報告を書いて」「タスクを分割してissueにして」). A repository's own issue template takes precedence. Not for implementing an issue (use author-pr) or reviewing a PR (use review-pr).
---

# create-issue

Write self-contained issues in a consistent format. Implementers and reviewers use the acceptance criteria as written to decide when the work is complete, so make them verifiable.

For GitHub commands, see `references/github-commands.md`. If HTTP 403 says GraphQL is unavailable, use the REST alternatives there.

## 1. Prepare the draft

Before writing the body, read `references/issue-format.md` for template precedence, format, metadata and filing order.

Sign each body once with `scripts/signature.sh` after any parent line so readers can identify the author. Follow "Signature" in the issue format. Save the signed draft in a temporary file to avoid shell quoting errors.

## 2. Decide whether to publish

- If the user asked only for a draft or you guessed much of the content, show the signed draft and wait for confirmation before creating the issue.
- Otherwise, if the user explicitly asked to create the issue, proceed.

## 3. File the issue

Pass the signed file with `--body-file` or the REST equivalent. Reuse it unchanged for retries. Follow the filing order and parent linking rules in the issue format. After creation, post the issue URL.
