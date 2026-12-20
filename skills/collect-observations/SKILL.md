---
name: collect-observations
description: Collect the observations comments that orchestrate-issue posted on merged PRs into one log issue (a status table plus copied items), or preview counts with --dry-run. Targets are PR or issue numbers, an issue's sub-issues or a milestone (e.g. 「observationをまとめて」「M2のobservationをログにして」「#40〜#45のobservationを#32に追記して」). Use triage-observations to decide or file log items and orchestrate-issue to post a PR's observations.
---

# collect-observations

Copy missing observations comments to the selected log. Repair missing body entries in the log that already holds each copy.

Commands, with REST forms that work where GraphQL returns HTTP 403, are in `references/github-commands.md`. The log's comments, body and markers are in `references/log-format.md`; read it before writing anything.

## Arguments

- Targets, one or more of: PR numbers, issue numbers (their merged PRs), sub-issues of an issue, a milestone. Optionally `OWNER/REPO`; else the current repository.
- `--log <issue>`: select a log to append to. Otherwise reuse the sole matching open marked log, create one if none match, or ask which of several to use.
- `--dry-run`: read only. Never write to GitHub or ask for approval in this mode.

## Rules

- Write only to the log issue: create it, post comments on it, update its body. Never comment on, edit or react to the PRs or their comments. The cross-reference GitHub adds when a log comment mentions a PR already links the PR to the log.
- Copy items as they are ("Log comment" in `references/log-format.md`). Never rewrite, merge or drop an item, and never fill in a field the source left empty.
- Every new status row is `open`. Never decide an item or change an existing row: decisions belong to `triage-observations`.
- The log lives in the same repository as the PRs, because `#<PR>` references and item IDs only mean something there. Targets in several repositories need one log each.
- Write by default. Ask before reopening a closed log because it may represent completed work.
- If `--log` lacks the marker and neither its title nor an Item / Summary / Status table identifies a log, confirm before any write to avoid editing an unrelated issue. In dry runs only flag ambiguities.

## 1–2. Resolve and scan

1. **Resolve the targets to PRs** ("Resolving the targets" in `references/github-commands.md`). Track PR numbers and issues without a merged PR.
2. **Scan.** Check "Existing logs" in `references/github-commands.md`. Run `scripts/scan.sh` with the PRs and pass the selected destination as `--log` if known. It reports each PR's `status`:

   | `status` | Meaning | Action |
   |---|---|---|
   | `uncollected` | Merged, with an observations comment not in any log | Copy all sources |
   | `partial` | Some of its observations comments are in a log | Copy missing sources |
   | `collected` | Every observations comment is in a log (`collected` says where) | Skip copying |
   | `no-comment` | Merged, but no observations comment: not run through `orchestrate-issue`, or posted before it recorded observations | Skip and report |
   | `not-merged` | Not merged; `orchestrate-issue` posts only after the merge | Skip and report |

   `unmarked_mentions` lists issues without a log marker. Most are ordinary issues. If one looks like an older or handwritten log and may duplicate the collection, clarify the destination before posting. In dry runs only flag the risk.

   Check the selected log and every log under `collected` for leftovers ("Leftovers" in `references/log-format.md`). Compare marked comments with the body even for `collected` PRs. A previous run may have posted comments but failed to add rows or record PRs with no observations.

## 3. Plan internally

Count items per PR. Choose the new log's title, labels, milestone and parent, or check whether the append target needs a marker. Group repairs by the log holding each copy.

- **No work** — Report skips (counts only in dry runs) and stop.
- **`--dry-run`** — Stop after at most ten short lines covering destination, PR and item counts, skips by status, repairs and ambiguities. Group large sets, show at most three examples and omit drafts and copied items.
- **New sources** — Proceed to steps 4–5, then include any repairs in step 6.
- **Repairs only** — Skip steps 4–5. Create no log and post no comments.

Before writing, follow "Reopening a log" in `references/github-commands.md`. If new sources target a closed log, ask whether to reopen it or create a new log. Separately ask whether to reopen each closed log for repairs or leave them pending. Reopen only for approved work. If a log closed since the scan, ask before writing or reopening. Verify each log is open before writing. If reopening or verification fails, report it and skip writes to that log.

## 4–5. Collect new sources

4. **Prepare the destination.** Create a new log when needed from `assets/log-template.md` with only the status table's header rows. Insert the signature from `scripts/signature.sh` before the final log marker. Note the log number and URL.
5. **Post signed comments** ("Log comment" in `references/log-format.md`). Before posting and before each retry, reread the destination's comments. Skip only sources whose marker matches both the PR number and the source comment ID. Post the remaining sources. A lost response can hide a successful post.

If a post fails, stop and report what was posted and the error. A later run uses the markers to skip posted sources and repair missing entries.

## 6. Update each log body

Read each body again immediately before writing. Follow "Log body", "Status rows" and "Leftovers" in `references/log-format.md`.

- In the destination, add rows for new items linking to their log comments and list new PRs with recorded no-observations messages.
- In each log holding leftovers, restore missing rows and no-observations entries there, even if the destination is elsewhere.
- Preserve each body's original signature or lack of one to retain attribution.

## Language

- The log's prose (the template text, Summary cells, the no-observations line) follows the target repository's language (its existing issues, PRs and comments), else the user's language. Section headings stay in English.
- Copied items stay in the language they were posted in. Keep the markers, item IDs, paths and SHAs as they are, so they still match.
- The preview and the final report are in the user's language.

## Final report

- The log URL, why it was selected and whether it was created, reopened or appended to.
- Each log comment's URL and the PRs and number of items in it.
- The skipped PRs by status, issues with no merged PR, existing logs for the scope, repairs by log, and anything that failed, with the error.
- A reminder that every new row is `open`, ready for triage.
