# agent-skills

Agent skills shared by Claude Code, ChatGPT and Codex.

## Skills

| Skill | Purpose |
|---|---|
| [create-issue](skills/create-issue/SKILL.md) | Write GitHub issues in a fixed format (task and bug templates) |
| [investigate-issue](skills/investigate-issue/SKILL.md) | Investigate a reported GitHub bug and post signed findings. Use `--dry-run` for chat only and `--feedback` for private feedback on the skill. Investigation is optional before implementation. |
| [review-issue](skills/review-issue/SKILL.md) | Check whether an issue or parent plan is ready for implementation. Post one signed review on the target and update it on re-check. Use `--dry-run` for chat only and `--feedback` for private skill feedback. |
| [discuss-issue](skills/discuss-issue/SKILL.md) | Hold a discussion on an issue. As chair, open it with a topic and rules agreed with the user, summarize each round with the user, post the next round or the conclusion, file follow-ups through `create-issue` and close it. As participant, post opinions in the issue's format. The role comes from the body's signature session; `--chair` takes over and `--participant` forces the participant role. `--participants claude,codex` makes the chair launch participant agents and resume them each round; `--perspective` gives a participant a user-assigned focus. `--dry-run` shows drafts only. |
| [author-pr](skills/author-pr/SKILL.md) | Open a PR from an issue, a direct request or existing changes. Handle CI failures and review comments on any of your PRs (`author-pr #<PR>`); `--worktree` isolates the work (never merges) |
| [review-pr](skills/review-pr/SKILL.md) | Review a PR with prioritized comments (P0–P3, Question), check responses and decide merge readiness; `--worktree` isolates local review, `--merge` merges |
| [orchestrate-issue](skills/orchestrate-issue/SKILL.md) | Invoke explicitly in Claude Code or Codex. Orchestrate an implementer (Codex, `author-pr`) and a reviewer (Claude Code, `review-pr`) until each PR is ready to merge. Choose `--reviewers claude` (default), `codex` or `both` for parallel reviews. Take agents' recommendations on eligible design questions by default, or use `--no-delegate` to ask the user. `--merge` merges through the reviewer and runs `cleanup-local --pull`. Pass `--keep-worktrees` to preserve worktrees. Records each PR's observations (what agents noticed but left out) as one comment on an observations issue, asking before creating that issue; it does not act on them later. |
| [cleanup-local](skills/cleanup-local/SKILL.md) | Prune remote-tracking refs, remove merged worktrees and branches, and delete stale agent fetch refs. Use `--keep-worktrees` to preserve worktrees and `--pull` to fast-forward the main checkout. |
| [setup-dev-env](skills/setup-dev-env/SKILL.md) | Set up a freshly cloned repository (sbx sandbox, host PC or cloud): pinned runtime versions, devtools, frozen dependency install and a run of the existing tests, ending with a summary of what was set up |
| [check-agent-skills](skills/check-agent-skills/SKILL.md) | Compare the active plugin’s `skills/` files with the latest default branch of `yasukei/agent-skills` without updating the plugin |

To open a PR without an issue, try `author-pr Fix the typo in the README` or `author-pr Open a PR for my current changes`. If the current branch already has an open PR, direct implementation requests update it by default. Ask for a separate PR to start fresh.

`orchestrate-issue` runs in the session's effort. To use a different one, set `/effort` before invoking. Skill frontmatter can change effort only for the current turn, and the orchestrator works across many turns.

`create-issue` signs new issue bodies. `investigate-issue` and `review-issue` sign their issue comments. `discuss-issue` signs the discussion issue and every comment it posts there, and uses the signature's session to tell the chair from participants. `author-pr` and `review-pr` sign their PR posts. `orchestrate-issue` signs the observations issue it creates and its comments there. In Codex, the signature script uses `jq` to read the latest `turn_context` from the current thread's local session log. For each of model and effort, it prefers the recorded value, then the script argument, then `unknown`.

Each skill lives in `skills/<name>/SKILL.md`.

## Installation

### As a Claude / Claude Code plugin

This repository is also a Claude plugin marketplace (`yasukei-agent-skills`).
The whole repository is one plugin, `agent-skills`, and the skills are available as `agent-skills:<skill name>` (e.g. `agent-skills:author-pr`).

`.claude-plugin/plugin.json` has no `version`, so the version is the commit SHA and every commit to `main` is distributed as an update.

#### Claude Code

```text
/plugin marketplace add yasukei/agent-skills
/plugin install agent-skills@yasukei-agent-skills
```

#### claude.ai

A plugin registered on claude.ai is also synced to Claude Code (CLI and web) signed in with the same claude.ai account, and loaded as `agent-skills@synced`.
For what was verified on Claude Code on the web, see [Cloud environments](docs/cloud-environments.md#claude-code-on-the-web-and-plugins).

1. On claude.ai, open Customize → Plugins → Add marketplace
2. Enter the repository URL (`https://github.com/yasukei/agent-skills`)
3. Press Sync

After registering, delete any copies of the skills you imported into claude.ai by hand earlier (e.g. `create-issue`).
Otherwise two skills with the same description are listed, and the old one may be used.

### As a ChatGPT / Codex plugin

[plugin.json](plugin.json) at the root is the plugin definition in the Agent Plugins 1.0 format, and
[.agents/plugins/marketplace.json](.agents/plugins/marketplace.json) is the distribution catalog.
The whole repository is registered as one plugin, `agent-skills`, distributing the same skills in `skills/` as for Claude. With Codex as orchestrator, `orchestrate-issue` defaults to `codex exec` for implementation and `claude -p` for review. Both CLIs need their respective skills and permissions for non-interactive use.
`version` is omitted (it is optional in the [official schema](https://agent-plugins.org/schemas/1.0.0/plugin.schema.json)).

#### Register the marketplace in Codex

```bash
codex plugin marketplace add yasukei/agent-skills
```

Then, in the ChatGPT desktop app's plugin list, choose `Yasukei Agent Skills` as the source and install `agent-skills`.
See the [official packaging and local installation guide](https://developers.openai.com/plugins/build/plugins) for details.

#### Update the Codex plugin

To update the installed plugin to the latest version, run:

```bash
codex plugin marketplace upgrade yasukei-agent-skills
```

#### Import into a ChatGPT workspace

A workspace admin opens Admin → Plugins → Add → Import marketplace and enters:

- Source: `https://github.com/yasukei/agent-skills`
- Path: empty (the repository root)
- Branch, tag, or commit: `main`

After importing, set the plugin's installation policy. Updates come with the daily sync, or with `Sync now`.
See the [official import and sync guide](https://help.openai.com/en/articles/20001504-importing-and-syncing-plugin-marketplaces-from-github) for details.

Running the skills needs an environment that can work on the target repository, commands such as `git` and `gh`, and GitHub authentication.

## Development

Rules for editing and adding skills are in [AGENTS.md](AGENTS.md). CI runs the same checks on every PR; run them locally before pushing:

```bash
uv lock --check                     # check that uv.lock matches pyproject.toml
uv run scripts/validate-skills.py   # validate SKILL.md (frontmatter, references, size) and shared files
scripts/check-plugin-policy.py      # check the four manifests against the repository's policy
uv run tests/run.sh                 # lint and all tests
claude plugin validate .            # validate the Claude manifests (needs Claude Code)
```

What each check covers, how the tests work and the tools they need are in [tests/README.md](tests/README.md).
Notes on cloud environments (Claude Code on the web, GitHub GraphQL being unavailable) are in [docs/cloud-environments.md](docs/cloud-environments.md).

## License

[MIT](LICENSE)
