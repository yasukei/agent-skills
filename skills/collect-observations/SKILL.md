---
name: collect-observations
description: Collect the observations comments that orchestrate-issue posted on merged PRs into one log issue (a status table plus copied items), or preview counts with --dry-run. Targets are PR or issue numbers, an issue's sub-issues or a milestone (e.g. 「observationをまとめて」「M2のobservationをログにして」「#40〜#45のobservationを#32に追記して」). Use triage-observations to decide or file log items and orchestrate-issue to post a PR's observations.
---

# collect-observations

Gather the observations that `orchestrate-issue` recorded on PRs into one log issue, so they can be decided on in one place. Each run copies only PRs that are not collected yet, so the same item never appears twice in a log.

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

## Workflow

1. **Resolve the targets to PRs** ("Resolving the targets" in `references/github-commands.md`). Track PR numbers and issues without a merged PR.
2. **Scan.** Check "Existing logs" in `references/github-commands.md`. Run `scripts/scan.sh` with the PRs and pass the selected destination as `--log` if known. It reports each PR's `status`:

   | `status` | Meaning | Next |
   |---|---|---|
   | `uncollected` | Merged, with an observations comment not in any log | Collect |
   | `partial` | Some of its observations comments are in a log | Collect the rest |
   | `collected` | Every observations comment is in a log (`collected` says where) | Skip |
   | `no-comment` | Merged, but no observations comment: not run through `orchestrate-issue`, or posted before it recorded observations | Skip and report |
   | `not-merged` | Not merged; `orchestrate-issue` posts only after the merge | Skip and report |

   A PR in `unmarked_mentions` is mentioned by an issue without the log marker. Most are ordinary issues; one that looks like a log (e.g. its title says "observations log") was written by hand or before this skill, and may already hold the PR's items. If it may duplicate the collection, clarify the destination before posting. In dry runs flag the risk only.

   Then check for leftovers of an earlier run: in the selected log and in every log `scan.sh` names under `collected`, compare the marked comments with the body ("Leftovers" in `references/log-format.md`). A run that posted comments but failed to update the body leaves its PRs `collected` with no rows, and only this check finds them.
3. **Plan internally.** Choose the new log's title, labels, milestone and parent, or check whether the append target needs a log marker. Count items per PR and group repairs by the log holding each leftover, even outside the append target. With only repairs, skip creation and posting. With no work, report skips (counts only in dry runs) and stop.
   - With `--dry-run`, summarize in at most ten short lines and stop. Include the destination, PR and item counts, skips by status, repairs and any ambiguity. Group large sets and show at most three examples. Omit drafts and copied items.
   - Otherwise proceed directly. If new observations target a closed log, ask whether to reopen it or create a new log for new observations. Handle closed-log repairs separately ("Reopening a log").
4. **Prepare the log.** For a new log with PRs to collect, create it from `assets/log-template.md` with only the status table's header rows. Insert the signature from `scripts/signature.sh` before the final log marker. Preserve existing bodies' signatures on updates and repairs so attribution stays with the creator. Note its number and URL. Reopen a closed log only if the user approved reopening that issue. See "Reopening a log" for closed logs, including repairs.
5. **Post the log comments** ("Log comment" in `references/log-format.md`). Before posting, and before retrying a failed post, read the log's comments for the source markers you are about to post; skip a PR whose marker is already there. A lost response can hide a post that succeeded.
6. **Update the body** with a row for each new item, linking the comment that holds it, the new PRs with no observations, and the leftovers ("Log body", "Status rows" and "Leftovers" in `references/log-format.md`). Write each repair into the body of the log that holds it. A repair-only run skips log creation and comment posting. Read the body again right before you write it.

If a post fails, stop and report what was posted, with the error. A later run picks up from the markers: a PR whose comment was posted is skipped, and its missing rows are found as leftovers.

## Language

- The log's prose (the template text, Summary cells, the no-observations line) follows the target repository's language (its existing issues, PRs and comments), else the user's language. Section headings stay in English.
- Copied items stay in the language they were posted in. Keep the markers, item IDs, paths and SHAs as they are, so they still match.
- The preview and the final report are in the user's language.

## Final report

- The log URL, why it was selected and whether it was created, reopened or appended to.
- Each log comment's URL and the PRs and number of items in it.
- The skipped PRs by status, issues with no merged PR, existing logs for the scope, repairs by log, and anything that failed, with the error.
- A reminder that every new row is `open`, ready for triage.
