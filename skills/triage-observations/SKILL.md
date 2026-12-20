---
name: triage-observations
description: Triage open items in a collect-observations log, file issues and comments, update statuses and close completed logs. Use --dry-run for a short preview (e.g. 「観察ログを仕分けして」「ログのobservationを検討して」「observationをissueにして」). Use collect-observations to build a log and create-issue to file standalone issues.
---

# triage-observations

Decide and record selected open observations automatically.

## Arguments

- A log issue as `#<n>`, `OWNER/REPO#<n>` or a GitHub issue URL. A bare issue number uses the current repository.
- Optionally, item IDs such as `#40-1 #41-2` to limit the run. Report requested IDs that are absent or already decided.
- `--dry-run`: read only. Never write to GitHub, including repairs, parent links or closure. Read the preview limits in `references/formats.md` before starting. Apply them even on early exits.

## Rules

- Proceed without confirmation by default. Check evidence and duplicates before publication because posts can notify others.
- Write in the log's repository. Create issues, add comments to existing issues, and update only the Status cells of selected open rows. Leave all other rows and the rest of the log intact. Close the log as completed only when every row is decided.
- Sign each new issue and fold comment with `scripts/signature.sh` before its retry marker. Read "Signature" in `references/issue-format.md` even for a comment-only run so attribution is consistent. Preserve existing signatures when updating the log or recovering posts.
- Link each issue and fold comment to its log items and include their retry marker. Never edit a fold target's body or comment on, edit or react to the source PRs.
- Follow the target repository's language for issue and comment prose, else the user's language. Use the user's language in chat. Preserve IDs, SHAs, URLs and marker syntax.

## 1. Select open rows

Resolve the log host, repository and number. Use `references/github-commands.md` for GitHub reads and writes, including REST alternatives. Run `scripts/read-log.py OWNER/REPO ISSUE --hostname HOST` for the full log. Stop if the read fails.

Check log state before filtering. A closed log means finished work, even with open rows. Report all open rows and any `missing_rows` (summarize within `--dry-run` limits), tell the user to reopen the log to resume triage, and stop without writing. See the closed-log scenarios in `references/formats.md`.

For an open log, filter `open` rows by the requested IDs, if any. Keep the full read for preview. Reread before closing.

| Selection | Next step |
|---|---|
| Selected open rows | Plan from their linked log comments. |
| None selected, filtered | Report and stop. |
| None open, unfiltered | Skip planning, posting and Status updates, even for manual decisions. Go to preview (3) or closure (6). |

## 2. Recover posts and plan

Read `references/decisions.md` and the post formats in `references/formats.md`. Keep drafts internal. Make no writes while planning.

Keep the IDs in `missing_rows` from step 1 for the report. Even if execution fails before the closure check, flag those IDs for `collect-observations` to repair because they have no rows to appear in the open-row report.

1. For each selected open item, inspect the cited code at its recorded SHA, check Related and search open and closed issues in the log repository.
2. Before drafting, check retry markers as in `references/github-commands.md`. Reuse verified posts by item ID even if grouping changed. Recheck uncovered items for duplicates. Check recovered parent links without repairing them yet.
3. Give each item one decision, a valid Status and a one-line reason. Choose among a new issue, a fold into an open issue, drop and keep open. Leave uncertain or conflicting items `open` and explain why in the report.
4. Read `references/issue-format.md` before drafting an issue. Group items only if one issue can cover all their acceptance criteria. Check that each draft has testable acceptance criteria and duplicates neither an existing issue nor another draft.

## 3. Preview and stop with `--dry-run`

Apply the closure checks in step 6 to projected statuses using the full read from step 1. Say whether the log would close.

Follow `references/formats.md` (at most ten short lines and three examples). Count decisions and highlight dropped and unresolved items with brief reasons. Show no drafts. Stop without writing or asking for approval.

## 4. Publish and link

- Recheck that rows are still open and posts still match the items and targets. Refresh retry markers before posting or retrying, including after a failed or uncertain POST. If the lookup fails, stop and report the uncertainty.
- Publish new issues and fold comments, filing dependencies first. Use actual issue numbers from verified new or recovered posts. Link parents and restore missing links before recording statuses, following the issue format and the retry checks in `references/github-commands.md`.

## 5. Update Status cells

1. Immediately before writing, reread the log body. Match selected rows by ID and comment link. Preserve and report missing or changed rows. Start from a fresh read after a delay or concurrent edit.
2. Change only Status cells of still-open rows matching the plan. Require a verified post for issue and fold statuses. Check the diff and skip the update if nothing changed.
3. Verify the resulting statuses. If the update fails, leave posts in place so a retry can recover them by marker.

## 6. Check the entire log for closure

For execution, verify issues, fold comments and Status updates, then reread the full log immediately before closing ("Close the log" in `references/github-commands.md`). Decide whether to close using only this fresh read. Never use `--rows-only` because it skips comments.

Predict or perform closure only when all three conditions hold.

- The log is open and its table is nonempty.
- Every row is decided, including unselected rows. `moved to <next log>` counts as decided.
- `missing_rows` is empty. Report missing rows for `collect-observations` to repair because copied items still need triage.

If the read or any check fails, skip closure and report why. If all checks pass during execution, close only this log as completed unless the user requested it stay open. Verify the outcome.

## 7. Report execution results

- Give the log URL and each item's ID, decision, brief reason, resulting status and new or reused issue and comment URLs. Highlight dropped and unresolved items. Report failures and rows still open.
- Say whether the log was closed, kept open at the user's request or left open for another reason. If attempted closure leaves it open or uncertain, tell the user any further action to close it is theirs.
- On failure, stop and distinguish verified effects from uncertain ones. On retry, recover posts before deciding for still-open rows.
