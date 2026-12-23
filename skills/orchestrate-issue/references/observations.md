# Observations

Read at the start of the run, before posting the observations comment, and before writing the final report. Observations are what an agent noticed but did not raise as a finding or include in the PR, and what you noticed yourself during the run ("Your own observations"). Record them as one comment per PR on the target repository's recording issue, so they are not lost in agent or final reports. Recording is all this skill does with them: it tracks no status and never decides, files or acts on an item, because what to do with them is decided later and outside this skill.

## Recording issue

The recording issue is an open issue in the target repository with the `observations` label and the marker `<!-- orchestrate-issue:observations-log -->` in its body. It collects the comments of many runs, so a new one is needed only rarely, for example after the previous one was closed.

Find it at the start of the run, before launching any agent ("Finding the recording issue" in `github-commands.md`), so any question about it comes before the loop rather than blocking an unattended run at the end:

| Found | What to do |
|---|---|
| One | Use it for every issue in the run |
| Several | Ask the user which one to use |
| None | Ask the user whether to create one. Create it only after approval ("Creating the recording issue" in `github-commands.md`), because a stray issue splits the record. If the user declines, report the items in the final report instead of posting |

GitHub can create an issue but silently drop its labels when the account may not set labels. Check that the created issue has the `observations` label before using it. If it is missing, or the label cannot be created, do not create another issue: a later run could not find it either, and the record would split. Report the issue's URL, if any, ask the user to apply the label, and until then report the items in the final report instead of posting.

The label and marker are only for finding the issue; issues without them are never used.

## When to post

Post the comment yourself; together with creating the recording issue, it is the only GitHub write this skill makes. The recording issue is not the PR, so the comment does not disturb the agents' loop, but post once per PR, when its issue's processing ends, so each PR gets one comment:

| Case | What to do |
|---|---|
| Merged, ready to merge (no `--merge`), or stopped with an open PR | Post every item from this session in one comment, with the PR's state in its heading |
| No agent reported an observation and you have none to post | Do not post. Say so in the final report |
| No PR was opened (the implementer found none was needed) | Do not post. Report the items in the final report |
| No recording issue (the user declined to create one) | Do not post. Report the items in the final report |
| The post fails | Report the items in the final report with the error |

Post before running `cleanup-local` (`cleanup.md`). In a batch that stops early, post for the stopping issue too.

If work on the PR resumes after you posted (e.g. the user answers the question it stopped on, or approves the merge later), post only the items reported or noticed since then, in a new comment when it ends again. A later session that continues the same PR likewise posts only its own items. Earlier items are already in their own comments, so do not repeat or look them up.

A post can succeed even when its response is lost. Give each comment you intend to post a new post ID, and keep it for that comment's retries ("Posting the observations comment" in `github-commands.md`). A comment posted after a resume gets a new ID. Before retrying a failed post, look for a comment with that ID on the recording issue ("Finding a posted comment" in `github-commands.md`); if it is there, report its URL and do not post again. The ID, unlike the PR heading or the time, cannot match an earlier comment for the same PR.

## Your own observations

Record what you noticed while running the workflow, even when no agent reported anything. Do not go looking for items: examining the code is the reviewers' job.

- Record an item with the PR you were processing when you noticed it.
- Leave out an item that only says that the change does what the issue or PR states, or that something the issue excludes was not done, because nobody can act on it and it hides useful items. Still record a real problem, even if it is outside the issue's scope or has no effect today. The handoffs give the agents the same rule.
- Leave out a tool warning that the repository's docs already explain, if its meaning and effect are unchanged, because repeats bury useful items. Still record new failures and warnings that affected verification. The handoffs give the agents the same rule.
- Post a problem with the skills themselves only when the target repository hosts them (it contains `skills/orchestrate-issue/SKILL.md`). Otherwise put it in the final report only, because it is unrelated to the target project.
- Put an item you notice after posting, such as during cleanup, in the final report only, unless work on the PR resumes and ends in another comment.
- Keep reporting irregularities that need the user's attention in the final report, even when you also record them here, because the user may not read the comment.

## Fields

| Field | Content |
|---|---|
| SHA | The head the reporting agent had checked when it reported the item: the reviewer's head at that review or re-check, or the implementer's head when it reported. For your own item, the PR head when you noticed it, or the PR's first head if there was no PR yet. The line numbers refer to this SHA |
| `file:line` | One or more locations. A file without a line when the observation is about the whole file. For your own item, the affected file, or `none` if no file applies |
| Observation | What was noticed, with any related issue the agent named. Not a mere confirmation that the PR does what was asked ("Your own observations" above) |
| Not raised because | Why it was not a finding or part of the PR, e.g. a problem outside the issue's scope |
| Source | Who noticed it: `implementer (Claude Code)`, `implementer (Codex)`, `implementer (Antigravity CLI)`, `reviewer (Claude Code)`, `reviewer (Codex)`, `reviewer (Antigravity CLI)`, or `orchestrator` for your own items. Always name the implementer's or reviewer's agent, even with one reviewer, so the format does not depend on the options |

The handoffs ask the agents for these fields ("Final report" lines in `handoffs.md`). Write any field an agent did not report as `not reported`. Do not look it up or guess it: a filled-in value looks like the agent's report, and a guessed reason can lead a reader to drop an item for a reason nobody gave.

## Grouping

Group the items by SHA under the PR heading, so the SHA is not repeated in every item. Items reported at different SHAs go into separate groups. This is the normal case for a PR with fixes: the first review and each re-check usually see different heads. The implementer's first report and the first review often share a head; their items share a group, and Source tells them apart.

## Language

- The comment and the recording issue follow the target repository's language (its existing issues, PRs and comments), else the user's language, like everything the agents write there.
- The final report is in the user's language.

Translate field names, the state and the agents' English prose without changing their meaning. Keep paths, identifiers, SHAs, issue and PR references, the signature and the marker as they are, so they still link, match the code and can be found later.

## Comment

The state is `merged`, `ready to merge`, or `stopped: <short reason>`. End the comment with the signature, the post ID line `<!-- orchestrate-issue:observations-post <ID> -->` and the marker `<!-- orchestrate-issue:observations -->`, on lines of their own, so these comments can be found later. "Posting the observations comment" in `github-commands.md` has the commands.

```markdown
## PR #<PR> (issue #<issue>) — <state>

### At <SHA>

**`<file>:<line>`, `<file>` (or `none` for your own item)**
- Observation: <what was noticed>
- Not raised because: <reason, or "not reported">
- Source: <implementer (Claude Code), implementer (Codex), implementer (Antigravity CLI), reviewer (Claude Code), reviewer (Codex), reviewer (Antigravity CLI), or orchestrator>

**`<file>:<line>`**
- ...

### At <later SHA>

**...**

---
<sub>Generated by Claude Code · ...</sub>
<!-- agent-signature v=1 ... -->
<!-- orchestrate-issue:observations-post 123-9f3a1c2b7d4e -->
<!-- orchestrate-issue:observations -->
```

## Final report

For a posted comment, report its URL and the number of items, then any items of your own that you did not post. Otherwise report the items in the format above and why they were not posted. Report a recording issue created in this run with its URL.
