# agent-skills

Agent skills shared by Claude Code, Codex and the Antigravity CLI (`agy`).

## Skills

| Skill | Purpose |
|---|---|
| [create-issue](skills/create-issue/SKILL.md) | Write GitHub issues in a fixed format (task and bug templates) |
| [investigate-issue](skills/investigate-issue/SKILL.md) | Investigate a reported GitHub bug and post signed findings. Use `--dry-run` for chat only. Investigation is optional before implementation. |
| [review-issue](skills/review-issue/SKILL.md) | Check whether an issue or parent plan is ready for implementation. Post one signed review on the target and update it on re-check. Use `--dry-run` for chat only. |
| [discuss-issue](skills/discuss-issue/SKILL.md) | Hold a discussion on an issue as chair (open it, summarize rounds with you, conclude and file follow-ups) or as participant (post an opinion). Use `--dry-run` for drafts only. |
| [author-pr](skills/author-pr/SKILL.md) | Open a PR from an issue, a direct request or existing changes. Handle CI failures and review comments on any of your PRs (`author-pr #<PR>`); `--worktree` isolates the work (never merges) |
| [review-pr](skills/review-pr/SKILL.md) | Review a PR with prioritized comments (P0–P3, Question), check responses and decide merge readiness; `--worktree` isolates local review, `--merge` merges |
| [orchestrate-issue](skills/orchestrate-issue/SKILL.md) | Invoke explicitly to run separate agents for implementation (`--implementer`, default `claude`) and review (`--reviewers`, one to three of `claude`, `codex` and `agy`, or `all`; default `claude`) until each PR is ready to merge. `--merge` also merges it and cleans up. |
| [cleanup-local](skills/cleanup-local/SKILL.md) | Prune remote-tracking refs, remove merged worktrees and branches, and delete stale agent fetch refs. Use `git worktree lock <path>` to keep a worktree and its branch. Use `--pull` to fast-forward the main checkout. |
| [setup-dev-env](skills/setup-dev-env/SKILL.md) | Set up a freshly cloned repository (sbx sandbox, host PC or cloud): pinned runtime versions, devtools, frozen dependency install and a run of the existing tests, ending with a summary of what was set up |
| [check-agent-skills](skills/check-agent-skills/SKILL.md) | Compare the active plugin’s `skills/` files with the latest default branch of `yasukei/agent-skills` without updating the plugin |

To open a PR without an issue, try `author-pr Fix the typo in the README` or `author-pr Open a PR for my current changes`. If the current branch already has an open PR, direct implementation requests update it by default. Ask for a separate PR to start fresh.

`orchestrate-issue` runs in the session's effort. To use a different one, set `/effort` before invoking. Skill frontmatter can change effort only for the current turn, and the orchestrator works across many turns.

Skills sign what they post to GitHub with the agent, model, effort and session. Values that cannot be determined appear as `unknown`.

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

### As a Codex plugin

[plugin.json](plugin.json) at the root is the plugin definition in the Agent Plugins 1.0 format, and
[.agents/plugins/marketplace.json](.agents/plugins/marketplace.json) is the distribution catalog.
The whole repository is registered as one plugin, `agent-skills`, distributing the same skills in `skills/` as for Claude. `orchestrate-issue` defaults to `claude -p` for both implementation and review, whether the orchestrator runs in Claude Code, Codex or the Antigravity CLI, so the defaults need only Claude Code. Codex or `agy` and its skills are needed only when it is selected for a role. Each CLI used needs its skills and permissions for non-interactive use.
`version` is omitted (it is optional in the [official schema](https://agent-plugins.org/schemas/1.0.0/plugin.schema.json)).

#### Register the marketplace in Codex

```bash
codex plugin marketplace add yasukei/agent-skills
```

To install the plugin for Codex in the ChatGPT desktop app, open the app's plugin list, choose `Yasukei Agent Skills` as the source, and install `agent-skills`.
See the [official packaging and local installation guide](https://developers.openai.com/plugins/build/plugins) for details.

#### Update the Codex plugin

To update the installed plugin to the latest version, run:

```bash
codex plugin marketplace upgrade yasukei-agent-skills
```

### As an Antigravity CLI plugin

```bash
agy plugin install https://github.com/yasukei/agent-skills
```

The skills are listed under their plain names (e.g. `author-pr`), without an `agent-skills:` prefix.
To run `orchestrate-issue`, invoke it explicitly with the prefix, because `agy` does not expand `/orchestrate-issue`:

```text
/agent-skills:orchestrate-issue OWNER/REPO#123
```

It starts Claude Code for both roles by default, as in the other hosts, so `claude` must be installed with these skills and permissions for non-interactive use.

From any host, `orchestrate-issue` can start `agy` as an implementer or reviewer (`--implementer agy`, `--reviewers claude,agy`), and `discuss-issue` as a participant (`--participants claude,agy`). `agy` then needs this plugin installed, a signed-in account and permissions for non-interactive use.

#### Update the Antigravity CLI plugin

`agy plugin` has no update command. Run the install command again: it downloads the latest version and replaces the installed copy, including any local edits to it. Then start a new `agy` session.

### Requirements

Running the skills needs an environment that can work on the target repository, commands such as `git` and `gh`, and GitHub authentication.

## Development

Rules for editing and adding skills are in [AGENTS.md](AGENTS.md). CI runs the same checks on every PR; run them locally before pushing:

```bash
uv lock --check                     # check that uv.lock matches pyproject.toml
uv run scripts/validate-skills.py   # validate SKILL.md (frontmatter, references, size), reference links and shared files
scripts/check-plugin-policy.py      # check the four manifests against the repository's policy
uv run tests/run.sh                 # lint and all tests
claude plugin validate .            # validate the Claude manifests (needs Claude Code)
```

If you change `.github/`, also run zizmor (see [tests/README.md](tests/README.md)).

What each check covers, how the tests work and the tools they need are in [tests/README.md](tests/README.md).
Notes on cloud environments (Claude Code on the web, GitHub GraphQL being unavailable) are in [docs/cloud-environments.md](docs/cloud-environments.md).

## License

[MIT](LICENSE)
