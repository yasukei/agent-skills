# AGENTS.md

Agent skills shared by Claude Code, Codex and the Antigravity CLI (`agy`). Most work here is editing a skill in `skills/` or adding a new one.

## Language

- Write everything in this repository in English: skills, references, docs, scripts, tests, commits, PRs and issues.
- Do not hard-code a natural language for repository output or chat with the user. What a skill writes (commits, PRs, issues, comments) follows the target repository's existing language, else the user's language. Chat replies use the user's language.
- Handoffs between agents may use a fixed language if they pass the user's language separately, so the receiving agent can still apply the rule above.

## Skill layout

- `skills/<name>/SKILL.md` with YAML frontmatter; `name` matches the directory.
- A skill references only files in its own directory (`references/`, `scripts/`, `assets/`), because skills are installed one directory at a time. Files in `scripts/` are executable.
- To add a skill, also add it to the skill table in `README.md`. The plugin manifests pick it up automatically.

## Writing skills

- Add a rule only for a failure that has happened, or one that would lose work or data or act without the user's approval. Otherwise leave it out, and prefer replacing a rule to adding one.
- SKILL.md: at most 200 lines and 7,000 bytes, because Codex inserts only the first 8,000 bytes of a skill. The whole file counts, frontmatter included, in UTF-8 bytes (`wc -c < SKILL.md`).
- Keep these in SKILL.md and preserve their meaning when shortening them:
  - The workflow and instructions needed on every run, because moving them saves no context and adds a file read every time.
  - Prohibitions, exit and stop conditions, and when the skill must ask the user. Preserve each of these rules' short reason clauses so agents can handle edge cases.
  - Markers, labels and completion signals shared by `author-pr` and `review-pr` because another skill relies on them.
  - A one-line pointer for each reference file that says when to read it, so the agent can load it when the workflow reaches that point.
- Move conditional workflow details first, such as handling an alternate target, resuming earlier work or using an optional mode. Put supporting commands, tables, examples and templates in `references/` or `assets/`.
- Move text word for word before editing it in the reference if needed, so the move can be checked for missing rules. Leave a one-line pointer in SKILL.md that says when to read the reference.
- `description`: what the skill does, when to use it, and when not to (name the neighboring skill). Keep it short.
- State the reason for each rule in a short clause; agents handle edge cases better when they know why.
- Skills that call `gh` must also work when GitHub GraphQL returns HTTP 403 (cloud sessions). Use REST (`gh api repos/...`) alone where it does the job, and document GraphQL only where REST cannot. Apply this when commands are next edited, not to all skills at once.
- CI fallback, deduplication and completion rules live only in `scripts/ci_checks.sh`, copied byte-identical into `author-pr`, `review-pr` and `orchestrate-issue` because skills install independently. Change every copy and `tests/ci-cases.json` in the same PR, and do not copy the rules into a caller or reference, so they cannot drift apart.
- `author-pr` and `review-pr` interoperate through comment markers, priority labels and completion signals. Change both in the same PR.
- The worktree guard's path, worktree ID rule and token-checked release live only in `scripts/worktree_guard.sh`, copied byte-identical into `author-pr`, `review-pr` and `cleanup-local`. The script reports a Git lock as facts. What a lock means, how long the guard is held and the Git lock reason format stay in each skill's text. Update all three skills in the same PR when changing this contract, so cleanup and agent startup stay coordinated, and keep it compatible with older copies, because skills install independently.

## Before pushing

Commits use Conventional Commits with the skill name as scope (e.g. `feat(review-pr): ...`).

Mark changes to what an existing skill invocation does so readers can find when its behavior changed. Examples include removing or renaming an argument, changing a default, making a different decision without asking the user, and changing a format or marker another skill or later run reads. Bug fixes that restore documented behavior, new optional arguments, and wording-only changes are exempt.

Put `!` after the scope in the PR title, for example `feat(orchestrate-issue)!: delegate design questions by default`. The PR title becomes the squash commit title. Add a `BREAKING CHANGE: <what changed, and how to get the old behavior>` line at the end of the PR body, before the signature.

Find marked commits with the command below. The `(#<number>)` suffix in the squash commit title points to the PR for details.

```bash
git log -E --grep='^[a-z]+(\([^)]+\))?!: '
```

Run these checks. If you change `.github/`, also run zizmor (see `tests/README.md`):

```bash
uv lock --check
uv run scripts/validate-skills.py
scripts/check-plugin-policy.py
uv run tests/run.sh
claude plugin validate .
```
