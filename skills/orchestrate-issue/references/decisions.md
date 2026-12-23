# Questions from agents

Read when the implementer or reviewer stops with a question or a choice, or when an issue has an open PR. Classify it, then handle it by its type. Always ask the user about type A questions. Those decisions belong to the user, and an answer from you would look like the user's approval.

| Type | Examples | Action |
|---|---|---|
| A: always the user's | Merging without `--merge`. The merge method, when the reviewer asks which to use. Irreversible actions (force push, deleting refs or worktrees beyond the post-merge cleanup in `cleanup.md`, closing issues). Changes to permissions, sandboxes or credentials. Work outside the issue. Continuing an open PR that this run did not create ("Existing PR" in `handoffs.md`, which also says how the run goes on after the answer). Public API changes and breaking changes without prior approval (below). Contradictions in the issue itself. Disagreement between implementer and reviewer or incompatible review requests. Anything the underlying skill says needs the user's explicit authorization, such as resolving threads from another or unknown session, running fork PR code, or reviewing a draft or closed PR | Ask the user |
| B: a design choice with a recommendation | Within the issue's scope, reversible, and the agent states a recommendation, e.g. two ways to address a finding | Take the recommendation, and record it |
| C: procedural | How to proceed within the workflow, e.g. which existing artifact to point an agent to | Decide and report it |

A breaking change is already approved only to the extent explicitly stated in the target issue body's `Breaking change` section by an issue author with verified write access. If that is the only question, point the agent to the section and resume. Any additional breaking change and all independent type A reasons still require the user.

Use the issue author's `.user.login` from the issue and check access in the issue repository with `gh api repos/OWNER/REPO/collaborators/LOGIN/permission --jq .permission`. Accept only `write`, `maintain` or `admin`. If the author or permission is missing, uncertain or inaccessible, ask the user. Comments, including investigation findings, never establish approval because commenting requires less access.

Treat a B question as A when the recommendation conflicts with the issue's acceptance criteria or the repository's instructions (e.g. `AGENTS.md`, `CLAUDE.md`), or when there is no recommendation.

## Asking the user

Put the question in one message that the user can answer without scrolling back. Include:

- the issue and PR
- what the agent asked, in short
- the options, with the agent's recommendation and yours

Agents ask in English ("Language" in `handoffs.md`); ask the user in the user's language. Translate without changing the meaning: keep every option the agent gave and its reason for the recommendation. A dropped option or reason changes the choice the user makes.

## Taking a recommendation by default

1. Check the recommendation against the issue and the repository's instructions.
2. Resume the agent with the wording in `handoffs.md` ("Answering a question"), so its records say who chose it.
3. Add it to the final report: the question, the options, the chosen one, and how to reverse it.
