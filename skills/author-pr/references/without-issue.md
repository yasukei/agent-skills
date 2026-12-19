# Opening a PR without an issue

Use the request as the specification. For a linked checkout, complete guarded startup before relying on its contents (see `worktrees.md`). Check repository instructions and templates first. If an issue is mandatory, explain the requirement and ask how to proceed before starting work.

## Inspect the source

Identify the base repository and fetch its latest default branch. Record the base SHA and the original HEAD. Inspect the branch, upstream and working tree before switching branches. For example, with `base_sha` set to the fetched commit:

```bash
git status --short --branch --untracked-files=all
git log --oneline "${base_sha:?}..HEAD"
git diff "${base_sha:?}...HEAD"
git diff --cached
git diff
```

Inspect relevant untracked files separately. Check the intended head repository and branch for an open PR before using them and again before pushing (`github-commands.md`). A failed lookup leaves the target unknown. Resolve it before publishing.

## Choose the changes

- **Implement a request** (e.g. `author-pr Fix the typo in the README`). Check the original branch for an open PR before preparing a checkout. For example, if `feat/x` has PR #20 and the user asks to add a test, tell them you will update #20 and follow the existing PR workflow. Ask if the change may be unrelated. Start a fresh topic branch at the fetched base only after confirming there is no open PR or the user wants a separate one. Leave unrelated commits and edits out. If switching would disturb local work, use a separate checkout or ask how to proceed.
- **Publish existing changes** (e.g. `author-pr Open a PR for my current changes`). Use the requested commits and edits as they are. Check the source branch for an open PR before copying work to another branch. Reuse a dedicated topic branch when its entire history above the base belongs in the PR. Preserve existing commits and skip committing if everything is already committed.
- On the default branch, a shared branch or detached HEAD, create a topic branch before committing. Start at the original HEAD if all commits above the base are requested, otherwise transfer only the requested changes onto the fetched base. Never push directly to the default branch.
- With `--worktree`, use a fresh branch in the dedicated checkout (`worktrees.md`). To carry over selected edits, apply a scoped binary diff against the recorded HEAD to a matching checkout and copy requested untracked files separately. Check the result against the source. Leave the original index, files and branch intact.

Ask if scope or ownership is unclear, if changes cannot be separated safely, or if a transfer conflicts. Preserve unrelated staged and unstaged work. Never stash, reset or discard it to prepare the PR. Stage and commit only the requested changes. Check the actual commit contents, since a plain commit includes previously staged files.

## Verify before publishing

Review the entire outgoing commit range and three-dot diff against the fetched base. Stop and report if there is no PR diff. Check for unrelated files and secrets before pushing. Return to steps 3–4 for checks and publication. Describe the request and resulting changes directly so reviewers need no issue for context.
