---
name: "create-issue"
description: Write and create GitHub issues in a fixed format (task and bug templates, title, labels, dependencies). Use when asked to create or draft an issue (e.g. 「issueを作って」「これをissueにしておいて」「バグ報告を書いて」「タスクを分割してissueにして」). A repository's own issue template takes precedence. Not for implementing an issue (use author-pr) or reviewing a PR (use review-pr).
---

# create-issue

Write self-contained issues in a consistent format. Implementers and reviewers use the acceptance criteria as written to decide when the work is complete, so make them verifiable.

For GitHub commands, see `references/github-commands.md`. If HTTP 403 says GraphQL is unavailable, use the REST alternatives there.

## 1. Prepare the draft

Before writing the body, read `references/issue-format.md` for template precedence, format, metadata and filing order.

For several issues, repeat steps 1–3 in dependency order. Keep a dependent draft unsigned until all its prerequisites have real issue numbers. For example, if B depends on A, file A through steps 2–3 first. If GitHub assigns A #123, put `- #123` under B's `Depends on` before signing B. While awaiting approval for A, you can show B as an unsigned preview.

Sign each body once with `scripts/signature.sh` after any parent line so readers can identify the author. Follow "Signature" in the issue format. Save the signed draft in a separate temporary file for each issue to avoid shell quoting errors.

## 2. Decide whether to publish

- If the body has a `Breaking change` section, always show the signed draft and wait for confirmation before filing, even on an explicit creation request. Implementers may rely on that section as approval.
- For other issues, proceed directly to step 3 if the user explicitly asked to create this issue and you did not guess much of its content.
- Otherwise, show the signed draft and wait for confirmation before step 3. This covers draft-only requests, unspecified publication intent and substantial guesses even when the user requested creation.

## 3. File the issue

Pass the signed file with `--body-file` or the REST equivalent. Reuse it unchanged for retries. Follow the filing order and parent linking rules in the issue format. After creation, post the issue URL.
