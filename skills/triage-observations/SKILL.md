---
name: triage-observations
description: Triage open items in a collect-observations log, file issues and comments, update statuses and close completed logs. Use --dry-run for a short preview (e.g. 「観察ログを仕分けして」「ログのobservationを検討して」「observationをissueにして」). Use collect-observations to build a log and create-issue to file standalone issues.
---

# triage-observations

Decide and record selected open observations automatically.

## Arguments

- A log issue as `#<n>`, `OWNER/REPO#<n>` or a GitHub issue URL. A bare issue number uses the current repository.
- Optionally, item IDs such as `#40-1 #41-2` to limit the run. Report requested IDs that are absent or already decided.
- `--dry-run`: read only. Never write to GitHub, including repairs, parent links or closure. Keep all output within the preview limits, even on early exits.

## Rules

- Proceed without confirmation by default. Check evidence and duplicates before publication because posts can notify others.
- Write in the log's repository. Create issues, add comments to existing issues, and update only the Status cells of selected open rows. Leave all other rows and the rest of the log intact. Close the log as completed only when every row is decided.
- Sign each new issue and fold comment with `scripts/signature.sh` before its retry marker. Read "Signature" in `references/issue-format.md` even for a comment-only run so attribution is consistent. Preserve existing signatures when updating the log or recovering posts.
- Link each issue and fold comment to its log items and include their retry marker. Never edit a fold target's body or comment on, edit or react to the source PRs.
- Follow the target repository's language for issue and comment prose, else the user's language. Use the user's language in chat. Preserve IDs, SHAs, URLs and marker syntax.

## Workflow

1. **Read.** Resolve the log host, repository and number and run `scripts/read-log.py OWNER/REPO ISSUE --hostname HOST`. See `references/github-commands.md` for GitHub reads and writes, including REST alternatives. Work from rows with status `open` and the items in their linked log comments. Stop if the log cannot be read. If no selected rows are open, report and stop for an item filter or a closed log. For an unfiltered open log with all rows decided, skip decisions and posting. Read the preview limits in `references/formats.md` for dry runs. Go straight to the closure check (step 4 for a preview, step 6 otherwise), even for manually decided rows.
2. **Decide.** Read `references/decisions.md`. For each item, inspect the cited code at its recorded SHA, look up its Related field, and search open and closed issues in the log repository. Check for earlier posts with the retry marker before drafting. Choose one of new issue, fold into an open issue, drop, or keep open, with a one-line reason. Group items only when one issue can cover all their acceptance criteria.
3. **Plan and self-check.** Read `references/formats.md` for previews and posts and `references/issue-format.md` before drafting an issue. Keep drafts internal. Verify that:
   - Each selected open item has one decision and a valid Status value. Leave uncertain items `open` with a reason in the report.
   - Each new issue has verifiable acceptance criteria and duplicates neither an existing issue nor another draft.
   - To close the log or predict closure in a preview, require an open log with a nonempty table, all rows decided (including unselected rows) and no `missing_rows`. Missing rows mean copied observations still need triage. Report them for `collect-observations` to repair. `moved to <next log>` counts as decided.
4. **Preview only with `--dry-run`.** Summarize counts by decision, highlight dropped and unresolved items with brief reasons and say whether the log would close. Apply the same closure checks to the projected statuses using the full read from step 1. Show no drafts. Follow the size limits in `references/formats.md`. Stop without posting or asking for approval.
5. **Execute.** Recheck that rows are still open and posts still match the items and targets. Apply the retry checks in `references/github-commands.md`. File dependencies first and link parent issues as described in the issue format. Use actual issue numbers from successful or recovered posts. Read the log body again immediately before writing and change only selected Status cells whose rows are still open and match the plan. Report rows that changed. Skip the body update if nothing needs changing.
6. **Close when complete.** After verifying issues, fold comments and Status updates, reread the full log immediately before closing ("Close the log" in `references/github-commands.md`). Repeat the checks in step 3 on this fresh full read. If the read or any check fails, skip closure and report why. Otherwise close only this log as completed unless the user requested it stay open.
7. **Report.** Give the log URL, decisions, brief reasons and resulting statuses by item ID, the new or reused issue and comment URLs, and any failures or rows still open. Highlight dropped and unresolved items. Say whether the log was closed, kept open at the user's request, or left open for another reason. On failure, stop and say which effects were verified and which remain uncertain. If an attempted closure leaves the log open or its state remains uncertain, tell the user that any further action to close it is theirs. A retry uses the markers to recover posts before deciding for rows that are still open.
