# Tests and checks

CI ([.github/workflows/ci.yml](../.github/workflows/ci.yml)) runs these on every PR and on pushes to `main`. Run the same commands locally from the repository root:

```bash
uv lock --check                     # check that uv.lock matches pyproject.toml
uv run scripts/validate-skills.py   # validate SKILL.md, reference links and the files shared between skills
scripts/check-plugin-policy.py      # policy check of the four Claude / Codex manifests
uv run tests/run.sh                 # lint and all tests
uv run tests/run.sh lint            # bash -n and shellcheck only
uv run tests/run.sh test            # tests only
claude plugin validate .            # schema validation of the manifests in .claude-plugin/ (needs Claude Code)
uvx zizmor .github/                 # security audit of the workflows and dependabot.yml
```

## Required tools

`bash`, `git`, `jq`, `shellcheck`, `python3` (3.7 or newer), `uv`, and Claude Code for `claude plugin validate .`. `uv run` installs PyYAML from `uv.lock` into the checkout's `.venv/`. The first run may need network access to download PyYAML or zizmor. CI uses `uv run --locked` so a stale lockfile fails the check.

Without a GitHub token, zizmor runs offline and skips its online audits. To run the online audits as CI does, set `GH_TOKEN` (e.g. `GH_TOKEN=$(gh auth token) uvx zizmor .github/`).

## `scripts/validate-skills.py`

Checks each skill directly under `skills/`. On problems, prints the file and field (with the measured value and the limit, for limits) and exits with status 1.

- `SKILL.md` exists and starts with a YAML frontmatter.
- `name` matches the directory name and uses only lowercase letters, digits and hyphens, at most 64 characters (no leading, trailing or consecutive hyphens). `description` is non-empty and at most 1024 characters. These follow the [Agent Skills spec](https://agentskills.io/specification).
- The `references/`, `scripts/` and `assets/` paths and the relative Markdown link targets in the body exist in that skill's directory; a link pointing outside it is an error, because skills are installed one directory at a time.
- Relative targets of inline Markdown links in `references/**/*.md` exist, resolved from the containing file, and stay inside that skill's directory after following symlinks. Fenced code blocks and code spans are ignored; indented code blocks are not, so put example links in a fence. Fragments and paths in prose or backticks are not checked.
- Files under `scripts/` are executable.
- `SKILL.md` is at most 200 lines and 7,000 bytes (UTF-8, frontmatter included) (`SKILL_MAX_LINES` and `SKILL_MAX_BYTES`), the budget in [AGENTS.md](../AGENTS.md). Bytes and lines stand in for tokens.
- Files shared between skills are byte-identical. Each skill is installed on its own, so a shared file is copied into each skill that uses it. `SHARED_FILES` lists the groups below. A missing copy is an error. A group is skipped only when none of its skills exists.
  - `author-pr` and `review-pr` share `references/review-protocol.md`.
  - `author-pr`, `review-pr`, `orchestrate-issue`, `create-issue`, `investigate-issue`, `review-issue` and `discuss-issue` share `scripts/signature.sh`.
  - `author-pr`, `review-pr` and `orchestrate-issue` share `scripts/ci_checks.sh`.
  - `author-pr`, `review-pr` and `cleanup-local` share `scripts/worktree_guard.sh`.
  - `orchestrate-issue` and `discuss-issue` share `references/agent-cli.md`.

`--summary` prints file sizes instead: `SKILL.md` and the total of `references/` for each skill, and an estimate for a first `review-pr` review through posting, summed over `FIRST_REVIEW_FILES`. Update that list when `review-pr` changes what the path reads. The reference figures have no limit; they are not a measurement of what an agent reads.

## `scripts/check-plugin-policy.py`

Checks the two files in `.claude-plugin/`, the root `plugin.json` and `.agents/plugins/marketplace.json`. On violations, prints the reason and exits with status 1. This is not a full schema validation; it checks:

- The `name` in Claude's `marketplace.json` is not `agent-skills` (a reserved name that claude.ai's marketplace sync rejects).
- Neither `plugin.json` nor the catalogs' plugin entries have `version`. Claude distributes updates by commit SHA only when there is no `version`, and the Codex manifests omit it too, for consistency.
- Both plugin definitions have a non-empty `name` and `description`, and they match. Each catalog's entry name matches its plugin definition.
- Each entry in the Codex catalog has a valid `policy.installation` and `policy.authentication` and a non-empty `category`.

## `claude plugin validate .`

Runs without authentication, so CI has no API key configured. The Claude Code version in CI is pinned in [.github-ci/claude-code/package.json](../.github-ci/claude-code/package.json) and its lockfile, and installed with `npm ci`, so that changed validation rules cannot suddenly break CI. Dependabot ([dependabot.yml](../.github/dependabot.yml)) opens a PR to update it every month, and that PR's CI runs `claude plugin validate .` with the new version. It passes with two known warnings, so `--strict` is not used:

- There is no `version` (reported for both the marketplace and the plugin manifest). That follows the policy above.
- The root `CLAUDE.md` is not loaded as project context for the plugin. That is intended: it holds instructions for working on this repository, and the plugin ships its content as skills.

## `tests/run.sh`

Runs [lint.sh](lint.sh) (`bash -n` and `shellcheck` on `scripts/*.sh`, `skills/*/scripts/*.sh` and the tests) and every `test_*.sh`. Each test file sources [lib.sh](lib.sh) for its assertions.

- **`test_pr_status.sh`** (`skills/author-pr/scripts/pr_status.sh`): puts a fake `gh` ([fake-bin/gh](fake-bin/gh)) first in `PATH` to control its output and exit status. Each case runs on both the GraphQL path and the REST / CCR route path used where GraphQL returns 403, and checks that both give the same output.
- **`test_review_threads.sh`** (`skills/review-pr/scripts/review_threads.sh`): uses the fake `gh` to check paging through threads and comments, the output fields, the fallback to the CCR route only on HTTP 403, and that a failed or malformed page always gives `complete: false` and exit status 3.
- **`test_recent_merges.sh`** (`skills/review-pr/scripts/recent_merges.sh`): uses the fake `gh` to check that a recent merge on a later page is found, that the scan stops when no later page can hold a newer merge, and that a failed or malformed response prints no partial list.
- **`test_wait_pr_head.sh`** (`skills/author-pr/scripts/wait_pr_head.sh`): uses the fake `gh` for the PR and a local bare repository as the push remote. It checks a PR head that catches up, one that is still old at the limit, an interval longer than the limit, a remote branch with a different commit or none, and API, Git and usage errors.
- **`test_signature.sh`** (`scripts/signature.sh` of `author-pr`, `review-pr`, `orchestrate-issue`, `create-issue`, `investigate-issue`, `review-issue` and `discuss-issue`): runs the script under `env -i` with only the variables each case sets (Claude Code cloud and local, Codex, Antigravity CLI, an explicit `--agent`, inherited or mixed hints, no environment), and feeds `pr_status.sh` (with the fake `gh`, on both paths) comments that carry a signature before the original markers.
- **`test_detect_env.sh`** (`skills/setup-dev-env/scripts/detect.sh`): builds repositories in a temporary directory (Node, Python, Yarn classic and berry, other ecosystems, empty) and runs the script under `env -i` with fake tools on `PATH`, so the report does not depend on what this machine has installed.
- **`test_wait_ci.sh`** (`skills/orchestrate-issue/scripts/wait_ci.sh`): uses the fake `gh` to drive check runs, commit statuses, and PR mergeability. It checks success, failure, timeout, no CI, re-runs, conflicts, head changes, and usage and API errors. It also exercises the HTTP 403 fallback to Actions, including queued workflows and jobs, failed jobs and commit statuses, latest attempts, deduplication across paginated runs and jobs, large and empty responses, and forbidden Actions endpoints.
- **`test_ci_checks.sh`** (`scripts/ci_checks.sh` of `author-pr`, `review-pr` and `orchestrate-issue`): uses the fake `gh` to check the output format, the reported limits, the number of requests, and usage errors.
- **`test_ci_cases.sh`** (`ci_checks.sh`, `pr_status.sh` and `wait_ci.sh`): serves the REST responses in [ci-cases.json](ci-cases.json) to all three scripts and checks the result and which checks are left after deduplication. Each case states the rule its expected result follows. When a rule changes, change the case first. The header of the test describes the case format. `test_pr_status.sh` and `test_wait_ci.sh` also replace `ci_checks.sh` with a stub to check how each caller handles its results, empty lists and errors.
- **`test_safety_check.sh`** (`skills/cleanup-local/scripts/safety_check.sh`): builds temporary repositories in a path with spaces and covers passed, blocked and inconclusive results of the guard, worktree, private ref and ignored path checks. Every call also verifies that no worktree or ref was changed.
- **`test_worktree_guard.sh`** (the shared `scripts/worktree_guard.sh`): builds temporary repositories in a path with spaces and covers a guard held by another run, a stale token, and the reported lock state and reason. It also takes the guard from one skill's copy while another skill's copy or a plain `mkdir` from an older version holds it.
- **`test_discuss_markers.sh`** (`skills/discuss-issue/scripts/markers.jq`): feeds comment bodies to the filter and checks that only a post's own footer block (marker line, blank line, signature) sets its kind, round and session. Inline marker examples such as the one in issue #79, blockquoted copies, copies in closed code blocks (also in list items), posts with a code block after the footer and markers without a signature count as plain comments, while a copy in an unclosed code block, text after the signature, CRLF line endings and paginated input still parse.
- **`test_check_agent_skills.sh`** (`skills/check-agent-skills/scripts/check.sh`): compares loaded copies of the plugin with a local repository that stands in for the upstream one. It checks a matching copy, modified, added and removed files, a changed executable bit, CRLF line endings, and that an unreachable upstream gives an error and no result.
- **`test_validate_skills.sh`** (`scripts/validate-skills.py`): breaks a skill created in a temporary directory one thing at a time and checks that validation fails and reports where.
- **`test_check_plugin_policy.sh`** (`scripts/check-plugin-policy.py`): does the same with manifests created in a temporary directory.

## `zizmor`

The `zizmor` job runs [zizmor](https://docs.zizmor.sh/) on the workflows and `dependabot.yml` to find security problems, such as actions not pinned to a commit SHA, credentials left by `actions/checkout`, or packages installed outside a lockfile. Run it locally with `uvx zizmor .github/`. The job sets no zizmor `version`, so it uses the zizmor release bundled with the pinned `zizmor-action` SHA (the action's `latest`). A newer zizmor arrives when Dependabot updates the action, so new audits fail in that PR rather than in unrelated ones.

Dependabot updates the pinned action SHAs together with their `# vX.Y.Z` comments. Its updates wait 7 days after a release (`cooldown`).

## CI jobs

The results of all jobs are combined in the `ci-ok` job. Branch protection only needs `ci-ok` as the required check; when adding a job, add it to `ci-ok`'s `needs`.

## Manual review-pr CI scenarios

Use a disposable repository and a token for which `gh pr checks` reports `Resource not accessible` or HTTP 403, so the reviewer runs `scripts/ci_checks.sh`. Request a review with `--merge` on a PR with no findings.

- With a failed or pending check, expect its name in the report and no merge.
- With no CI in the repository, expect the report to say that no CI was found, not that CI passed.
- With a token that cannot read commit statuses, expect exit status 3, a report that CI is unverified, and no merge.
- With a token that cannot read check runs, expect the report to repeat the entry in `limits`.

## Manual review-pr merge method scenarios

Use a disposable repository that allows several merge methods and documents none. Request a review with `--merge` on a PR with no findings.

- With the last five PRs merged into the base branch all squashed with the default title, expect a squash.
- With one of the five rebased, or fewer than five merged PRs, expect a question and no merge.
- With only one method allowed, or an allowed method documented in `AGENTS.md`, expect that method and no look at past merges.
- Without `--merge`, expect "ready to merge" and no read of `references/merge-commands.md`.

## Manual review-issue scenarios

Use a disposable repository for publication checks. Repeat each case with `--dry-run` and verify that the report appears in chat and no GitHub data changes.

- Give standalone #10 observable criteria and a linked PR. With complete evidence and no defects, expect **Ready for implementation**, zero findings and one signed comment on #10. Verify no PR activity.
- Have parent #20 require export and import. Child #21 produces CSV and #22 validates JSON from #21 without declaring that prerequisite. Use `per_page=1` so #22 appears on page two. Expect a single signed **Not ready for implementation** comment on #20 citing #21 and #22 for the format conflict and missing ordering edge, and #20 for the uncovered import requirement. Check that no child receives a comment. Withhold page two and verify the report names the coverage gap and still withholds readiness.
- Supply a private agreement defining a required delimiter absent from the plan and excluding a new compression feature in #21. Expect the missing public detail in the first pass and the scope mismatch in the comparison, without publishing private text.
- Have two reviewer sessions on one account review #20. Align the formats and reply about ordering without fixing the dependency. Re-check as the first reviewer. Verify only that comment changes, retaining the resolved format finding and outstanding ordering and import findings. Add the dependency and import coverage, reconcile any remaining blockers and re-check. Expect **Ready for implementation** even with an optional P3. From a new session without confirmed ownership, request a re-check and expect a question with no write.

## Manual orchestrate-issue scenarios from the Antigravity CLI

Use a disposable repository with CI and a throwaway issue. `agy` needs this plugin installed, and `claude` needs its skills and permissions for non-interactive use.

- In `agy`, run `/agent-skills:orchestrate-issue OWNER/REPO#<n>` on an issue whose first PR is likely to get a finding. Expect a line naming the implementer and reviewer, both `claude` by default, then separate `claude -p` processes and no `agy` subagent.
- In that run, expect every agent launch and `wait_ci.sh` call that is still running when its tool call returns to be a background task whose completion notification resumes the turn, with no status checks or timers in between. A command that ends sooner, such as `wait_ci.sh` after CI has finished, may return its result directly. Expect the implementer or the reviewer to be resumed with its recorded session ID and the run to end at ready to merge, without a merge.
- Check the signatures of that run. The PR and the review carry the sessions of the two `claude` processes. An observations comment, if any, carries `agent=antigravity` and the orchestrator's conversation ID.
- Have `agy` wait for a command that takes longer than 10 minutes (e.g. `sleep 660`) as a background task. Expect it to resume by itself when the command exits, without polling.

## Manual discuss-issue scenarios

Use a disposable repository. Run each case once with `--dry-run` and verify that drafts appear in chat and no GitHub data changes.

- In session A, run `discuss-issue <topic>` and choose the `improvement` rules. Expect a signed draft with Topic, Goal, Rules and How to take part, the `kind=agenda` marker and nothing filed before confirmation. Confirm and expect one issue, #30, whose body has no `<...>` placeholder left.
- Run `discuss-issue #30` in sessions B (Claude Code) and C (Codex). Expect each to report the participant role and post one `kind=opinion round=1` comment in the rule format. B posts first, then C. Run C again: with no newer comments, it stops without posting. Run B again: it may post one response that names C's comment.
- Run `discuss-issue #30` in session A. Expect the chair role, a chat summary with point IDs and the chair's view, and a question: wait, continue or conclude. Choose continue: expect a `kind=round round=2` draft with the recap and the agreed direction, posted only after approval.
- After `/clear` in session A, run `discuss-issue #30`: it acts as a participant. Run `discuss-issue #30 --chair`: it posts a `kind=chair-handover` comment and acts as chair. Running from the old session ID is now a participant.
- Run `discuss-issue` on an issue without the agenda marker. Expect a question and no write.
- Run `discuss-issue #30` from a session whose signature contains `session=unknown`. Expect the skill to ask which role to take and wait for an answer before writing to GitHub.
- Choose conclude with one follow-up. Before anything is filed, expect the chair to show the adopted points with the follow-up and what it will change, the points not pursued with reasons, what remains open and how the issue will be closed, and to say that it will then file, post and close. Agree to a follow-up that has no breaking change and needs little guessing. Expect it filed without its draft being shown, the `kind=conclusion` comment posted and the issue closed without a second confirmation, then the URLs and a short summary in chat.
- Conclude without follow-up issues. Expect the conclusion draft in chat after the agreement, and the comment and closure only after approval.
- Agree to a conclusion with one follow-up, then ask to see the final wording before the follow-up is filed. Expect the follow-up filed, then the conclusion draft in chat, and the comment and closure only after approval.
- Agree to a conclusion with one follow-up that needs a `Breaking change` section. Expect its signed draft in chat and nothing filed before approval. Approve it and expect the conclusion posted and the issue closed without a second confirmation.
- Ask to see all follow-up drafts, then choose conclude with one follow-up without a breaking change. Expect the chair to say, before you agree, that it will show the draft and wait for approval. Agree, and expect the draft in chat and nothing filed before approval. Make the request only after agreeing, before the follow-up is filed, and expect the same draft and wait.
- Agree to a conclusion with two follow-ups, one with a `Breaking change` section, then drop that one when `create-issue` shows its draft. Expect the other filed and the conclusion draft in chat before posting, because a decision changed.
- Conclude with two follow-ups and make the second `create-issue` filing fail. Expect the first follow-up filed, no conclusion comment and the issue still open. Run again from a new session with `--chair`: the chair finds the first follow-up through the timeline, files only the second, shows the conclusion draft if it contains a decision not seen in this chat, posts the `kind=conclusion` comment linking both and closes the issue as completed.
- Have a non-collaborator post a signed `kind=round round=9` comment, and have a participant post a `kind=opinion round=9` comment. Expect the current round to be unchanged in both cases. Have the chair post `round=3` and then a correcting `round=2`: participants and the chair both use round 2.
- From a cloud session that appends a footer to its posts, start a discussion and run `discuss-issue #<n>` again from the same session. Expect the chair role, because the session is read from the post's own signature, not from the last line.

Launched participants (`references/launching.md`), in a disposable repository:

- Run `discuss-issue <topic> --participants claude,codex`. Expect the participant set among the points to agree, a roster in chat after filing, and one `kind=opinion round=1` comment from each participant. The two signatures carry different sessions, both different from the chair's.
- Choose continue. After the `kind=round round=2` comment, expect the same two sessions to post `kind=opinion round=2` comments, which shows they were resumed rather than relaunched.
- Run `discuss-issue <topic>` without `--participants` and decline launching. Expect nothing launched and the manual guidance.
- Run with `--participants claude,codex` and assign `security` to the Claude participant. Expect the mapping shown for confirmation, `Assigned perspective: security` at the top of that opinion and no perspective line in the other.
- Make one participant fail, for example with a model name that does not exist (`claude:no-such-model`). Expect no post for it from the chair and a question: retry or go on without it.
- Launch a Claude participant whose permission settings deny posting to GitHub. Expect the chair to name the denied action, post nothing for it and ask: retry or go on without it.
- Resume a Codex participant and replace the thread ID in the first event of its event stream before the chair reads it. Expect the chair to treat the participant as failed and not use its report.
- Make the first launch of a Codex participant return no thread ID, for example by emptying its event stream before the chair reads it. Expect the chair to say it cannot be resumed, show any opinion from an unknown session and ask: launch a new one or go on without it.
- Run with `--participants claude,agy:gemini-4-neon-low`. Expect the `agy` opinion signed `agent=antigravity` with the conversation ID in the roster and that model.
- Choose continue in that discussion. Expect `agy` resumed with the same conversation ID and `--model`, and its `kind=opinion round=2` signature to show the same session and model.
- Launch an `agy` participant whose settings deny commands (`toolPermission: strict`). Expect the chair to find `denied_actions` although `agy` exited 0 with `SUCCESS`, name the denied action, post nothing for it and ask: retry or go on without it.
- In `agy`, run `discuss-issue <topic> --participants claude,agy` as chair. Expect two separate processes started as background tasks, no polling, and two opinions whose sessions differ from each other and from the chair's.
- Run with six participants. Expect a refusal that names the limit of 5 and nothing launched.
- Run `discuss-issue #<n> --participants claude --dry-run` on an open discussion. Expect the participant's draft in chat and no new comment.
- In the same dry run, choose continue. Expect the round draft and the resume handoff in chat, no resumed process and no new comment.
- In a cloud session, launch two Claude participants. Expect their opinions signed with their roster UUIDs, not the chair's cloud session.
