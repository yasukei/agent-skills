# Issue format

## 1. Check the repository's templates first

A template in the repository is that repository's rule and takes precedence over this skill's templates. Look in:

- `*.md` and `*.yml` / `*.yaml` under `.github/ISSUE_TEMPLATE/` (`config.yml` is configuration, not a template)
- `.github/ISSUE_TEMPLATE.md`, `ISSUE_TEMPLATE.md` at the root, `docs/ISSUE_TEMPLATE.md`
- If none of these exist, the same places in the owner's shared repository `<owner>/.github`

Read the files directly if there is a local clone; otherwise fetch them with `gh api` (see `references/github-commands.md`).

When a template is found:

- Pick the one that fits the kind of issue (task or bug) from its file name, `name`, `about` and `labels`.
- Follow its headings exactly and do not mix in this skill's headings. Only important information with nowhere to go, such as dependencies, is added briefly at the end.
- For a YAML issue form, GitHub stores the submitted form as a body with each field's `attributes.label` as a `### <label>` heading. Build the body the same way and fill every field with `required: true`.
- Apply the `title` (prefix), `labels` and `assignees` from the template's frontmatter or form definition.

If no template fits the kind (e.g. there is a bug template but none for tasks), use this skill's template for that kind only.

## 2. Decide the kind

- **Task**: a new feature, improvement, refactoring, documentation, CI, investigation: "something to do". → `assets/task-template.md`
- **Bug**: fixing something that does not work as expected. → `assets/bug-template.md`

When unsure, ask "does the current behavior violate the spec?" If it does, it is a bug.

## 3. Task template

Use `assets/task-template.md` (Goal / Scope / Out of scope / Breaking change / Acceptance criteria / Depends on). Guidelines:

- **Goal** says why as well as what, so later readers can follow the priority and the reasoning behind decisions.
- **Scope** is specific enough that the implementer does not hesitate: name types, commands and files. Put items carried over from an earlier review, etc. under their own subheading.
- **Out of scope** states what is not included this time, to stop the scope from growing. If there really is nothing, write `- None` and keep the section, so it reads as "nothing" rather than "forgotten".
- **Breaking change** uses the fixed heading `## Breaking change`. State exactly what changes for existing invocations and how to get the old behavior. Before omitting the section, check whether the target repository's instructions (such as `AGENTS.md` or `CONTRIBUTING.md`) define a breaking change, and compare each scope item with that definition, because it may be broader than usual. Without such a definition, judge by whether existing invocations change. Omit the entire section when there is no breaking change. Implementers use this section to identify what the user approved.
- **Acceptance criteria** are checkable by a third party: not "X is implemented" but "tests for X exist and pass" or "CI runs X and it succeeds".
- **Depends on** lists the issues that must be finished first as `- #<number>` (GitHub shows them with their titles). If none, `- None`.
- For a task split from a parent issue, end the issue content with `Part of #<number>.` before the signature
- Add `## Notes` after Acceptance criteria only when there is background material, reference links or open questions. Do not force it.

## 4. Bug template

Draft from the available facts. Leave investigation and reproduction attempts to the investigator. Do not ask questions just to fill optional fields. Follow the repository template first (section 1), using `assets/bug-template.md` only when none fits.

- Summarize the symptom briefly and describe what actually happened. Include expected behavior and all known environment details. Use `Unknown` where information is missing.
- Always include reproduction information. Give confirmed steps when available. Otherwise describe the circumstances, so a single observation does not imply reliable reproduction.
- Record frequency (e.g. `Observed once`, `Intermittent`, `Consistent`, `Unknown`) separately from deliberate retries. Several errors in one run still count as one observed run.
- Preserve known counts for both. Count only deliberate retries in results such as `Reproduced (2/10)` or `Not reproduced (0/5)`. Use `Not attempted` only when someone explicitly says there were no retries. If the retry history is missing, use `Unknown`.
- Redact credentials and personal data from evidence regardless of which template you use.

In the fallback template, omit empty Impact, Evidence, Workaround, Verification and Notes sections. Keep hypotheses in Notes, clearly separate from observations.

Include known ways to verify the outcome. Always preserve explicit owner confirmation and closure requirements, including instructions to keep the issue open after a fix merges. Avoid promising a regression test or a particular fix before investigation. Record any approach already decided in Notes.

## 5. Title, labels and metadata

- Title: `<area>: <summary>` (e.g. `core: data types, tree IR, and UI–runtime protocol`). Match the area to the repository's existing divisions, such as the corresponding `area:*` label. For a bug, describe the symptom, not the fix (e.g. `runtime: TON timer does not fire after coldReset`).
- Labels: choose from existing ones. Besides area labels, add `bug` to a bug if it exists. Do not create labels that do not exist.
- Set the milestone and parent issue if known.
- Language: the title and body follow the language of the repository's existing issues and PRs. If there are none, use the user's language.
- Section headings (Goal, Scope, Summary, Reproduction, etc.) stay in English even when the body is in another language. When using the repository's template, keep that template's headings as they are.

Look up labels, recent issues and recent PRs in the target repository with the commands in `references/github-commands.md`.

## Link parent issues and file dependencies

- If there is a parent issue, link it as a GitHub sub-issue as well as writing `Part of #N.` in the body (`sub_issue_id` is the child issue's `id`, not its number). If the API is unavailable, the line in the body is enough.
- When splitting into several issues, create the ones others depend on first, so that Depends on contains real numbers.

## Signature

Sign each new issue body once, including when using a repository template. If showing an exact draft for approval, include the signature so the user sees what will be posted. Use this skill's absolute directory for `skill_dir` and a temporary file outside the repository for `SIG_FILE`.

```bash
"${skill_dir:?}/scripts/signature.sh" --agent AGENT --model MODEL_ID > SIG_FILE
```

Use your own agent (`claude-code`, `codex` or `antigravity`). Pass `--model` only when your instructions state the model. Add `--effort` only when the script prints `unknown` for the effort and your instructions state it. This keeps guesses out of the signature. For Codex the script prefers each value from the current thread's latest `turn_context`, then its argument, then `unknown`.

After the content, including any parent line, insert a blank line and the complete contents of `SIG_FILE`. Reuse the signed draft unchanged for publication and retries so the signature cannot be duplicated or change between attempts.
