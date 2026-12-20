# Preview and comment formats

## Dry-run summary

Use at most ten short lines. Identify the log and filter, give counts by decision and the projected log state, and flag recovered posts or missing parent links. Include up to three examples with IDs and brief reasons, prioritizing dropped and unresolved items. Use short issue topics or target numbers. Summarize any remainder by count. Omit issue bodies, comments, signatures and markers.

Missing IDs and invalid Status values are diagnostics, separate from decision examples. Group them compactly and include the repair instructions even on early exits.

## Missing rows before selection

For example, the table has only `#40-1` with `issue #70`, and a copied comment also contains `#40-2`. In execution and preview, report `#40-2` for `collect-observations` to repair before taking any of these paths. None writes anything.

| State | Filter | Outcome |
|---|---|---|
| Open | `#40-1` | Report the requested item as decided and stop. |
| Open | None | Skip planning. The missing row blocks closure. |
| Closed | `#40-1` or none | Report zero open rows and advise reopening to resume. Stop. |

## Closed-log scenarios

Closure takes precedence over the ID filter. Report any missing rows and any absent or already decided requested IDs in every case. In preview, use the summary limits above.

| Open rows | ID filter | Open rows to report | Execution writes | `--dry-run` writes |
|---|---|---|---|---|
| Some | None | All | None | None |
| Some | Supplied | All, even if no ID matches | None | None |
| None | None | Report zero | None | None |
| None | Supplied | Report zero | None | None |

Stop before planning. Do not post issues or comments, add or repair parent links, update Status cells, reopen or close the log. Once the user reopens it, normal selection and closure checks apply.

## Preparing posts

Several items folded into the same issue can share a comment. Follow `references/issue-format.md` for issue titles, bodies, metadata and filing order. Use the matching `assets/task-template.md` or `assets/bug-template.md` when no repository template fits.

If a dependency or parent will be filed in this run, use its verified number before posting dependent issues. In a preview, describe the dependency without inventing a number.

## Fold comment and backlinks

A fold comment briefly explains how the observation fits the existing issue and adds the relevant evidence. Include the same backlinks in new issues. Each item gets a line with its own log comment URL and item ID, even when the items share a comment.

For the built-in templates, put backlinks under `## Notes`. In a task, place that section after `## Depends on`. When using a repository template, put the backlinks in its notes or references section if it has one. Otherwise, append the backlinks without adding a heading. In a task with a parent, place `Part of #N.` on its own line after the backlinks. Insert the generated signature before the retry marker in every new issue and fold comment, replacing the placeholder below.

```markdown
- From [the observation log comment](https://github.com/OWNER/REPO/issues/50#issuecomment-123), item `#40-1`.
- From [the observation log comment](https://github.com/OWNER/REPO/issues/50#issuecomment-456), item `#41-2`.

<contents of SIG_FILE>
<!-- triage-observations:log=OWNER/REPO#50 items=#40-1,#41-2 -->
```

End each new issue body and fold comment with exactly one retry marker on its own line. Use the log repository and issue number, then every item covered by that post, comma-separated without spaces in log row order. The log and full item IDs identify posts even when the grouping changes.
