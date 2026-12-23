---
name: check-agent-skills
description: Check whether the active yasukei/agent-skills plugin matches the latest upstream skills. Read-only. For setting up a cloned project use setup-dev-env.
---

# Check agent-skills

Compare the plugin backing this session with the current default branch of
`yasukei/agent-skills`. Do not upgrade, sync or reload it during the check, since
that could replace the copy the user wants to inspect.

## Identify the loaded copy

Start with the absolute path of this invocation's SKILL.md or its supplied
skill base directory. For `<root>/skills/check-agent-skills/SKILL.md`, use
`<root>`. If running these instructions from a checkout to diagnose an older
installation, use the session path of another loaded `agent-skills:` skill instead.

- **Codex** — Use the path in the current session's skill listing. The marketplace
  checkout, working directory and highest cache version can all differ from it.
- **Claude Code** — Use the skill base directory shown on invocation. Cross-check
  with `claude plugin list --json` if available. Look for the enabled
  `agent-skills@yasukei-agent-skills` or `agent-skills@synced` entry and its
  `installPath`. Several generations can coexist and the version can be unknown.
  The CLI may describe a newer installation than the running session.
- **Antigravity CLI** — Use the `path` of the enabled `agent-skills` entry in
  `agy plugin list --json`. Cross-check it with the path this skill was loaded
  from. Skill names have no `agent-skills:` prefix. The copy may have been
  replaced since the session started.
- **Other hosts** — Use a session-provided plugin path if accessible.

If only an individual skill is available, paths conflict, or there is no
evidence tying a directory to this session, report the loaded version as
**unverified** and explain what evidence is missing. An installed candidate
can be checked separately if clearly labeled. Never infer a match from its name.

## Compare and report

Run `bash "<this skill directory>/scripts/check.sh" "<root>"` using absolute
paths. The helper needs Git and network access. It clones the upstream tip
into a temporary directory and compares the complete `skills/` trees, including
references, scripts and executable bits. It never runs downloaded skills.

Report the loaded path, upstream commit link and result in the user's language.

- Final `MATCH` (exit 0) means the skill files on disk match. This does not
  establish identical repository history, plugin metadata or instructions
  already cached in memory.
- Final `DIFFERENT` (exit 1) means the files differ. Summarize affected skills
  and paths. A is extra locally, D is missing locally, M is modified and T is
  a type change. Local edits can also cause differences, so avoid assuming age.
- Without a completed comparison, report **unverified** with the error.
  An offline or stale local branch cannot establish the latest upstream state.
