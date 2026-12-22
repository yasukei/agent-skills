# Cloud environments

Notes on using these skills in cloud environments (Claude Code on the web, Codex Cloud). Verified findings carry their date, because the environments change.

## Claude Code on the web and plugins

Whether Claude Code on the web loads the plugin synced from claude.ai (`agent-skills@synced`) decides whether the plugin is enough there.

Result: **it is loaded** (verified on 2026-10-17). Claude can rely on the plugin alone on the web too.

- The plugin registered on claude.ai is synced to `~/.claude/plugins/synced/<organization ID>_<ID>/agent-skills/`.
- The three skills available at the time were `agent-skills:create-issue`, `agent-skills:issue-to-pr` (now `agent-skills:author-pr`) and `agent-skills:pr-review` (now `agent-skills:review-pr`).
- The synced `skills/` matched the latest `main`.
- The sync target of skills imported into claude.ai by hand (`~/.claude/skills/synced/`) had no skills with the same names, so nothing was duplicated.

## GitHub GraphQL is not available

In Claude Code on the web sessions, the GitHub GraphQL API is rejected with `HTTP 403: GitHub GraphQL is not available from Claude Code sessions` (verified on 2026-10-20). Besides `gh api graphql`, `gh` commands that use GraphQL internally fail too, such as `gh pr view`, `gh pr checks`, `gh pr list`, `gh issue view` and `gh repo view`. REST (`gh api repos/...`) and the CCR route for review threads (`gh api repos/{owner}/{repo}/pulls/{n}/ccr/review_threads`, etc.) work.

- `skills/author-pr/scripts/pr_status.sh` and `skills/review-pr/scripts/review_threads.sh` switch to REST and the CCR route automatically when GraphQL returns 403.
- Each skill documents the replacement commands: [create-issue](../skills/create-issue/SKILL.md), [author-pr](../skills/author-pr/references/github-commands.md), [review-pr](../skills/review-pr/references/github-commands.md).

## Signatures can show an unknown model

In Claude Code on the web, the `model` in a skill's signature can be `unknown` (verified on 2026-12-21). This comes from the environment's system instructions, not from a bug in `signature.sh`.

- `ANTHROPIC_MODEL` is not set there, so the script knows the model only if the agent passes `--model`.
- The system instructions tell the agent to keep model identifiers out of artifacts pushed to a repository. An agent may apply that to issues and comments too and leave `--model` out, so the result can differ between sessions.
- The signature still records the session ID, which the session's owner can use to look up the model.
