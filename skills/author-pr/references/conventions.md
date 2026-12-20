# Branch name and commit message conventions

## Language

Commit messages and PRs follow the language of the repository's existing commits and PRs. If there are none, use the user's language.

Check it with `git log --oneline -20` and `gh pr list --state all --limit 10`.

## Branch name

`<type>/<issue number>-<summary>` for an issue. Without an issue, use `<type>/<summary>` (e.g. `docs/fix-readme-typo`) for a new branch. Keep the summary short, in lowercase ASCII letters and hyphens.

Examples:

```
feat/123-user-login
fix/456-null-pointer
```

## Types

| type | Use |
|---|---|
| feat | New feature |
| fix | Bug fix |
| docs | Documentation only |
| style | Formatting that does not affect behavior (whitespace, semicolons, etc.) |
| refactor | Code improvement without a new feature or bug fix |
| perf | Performance improvement |
| test | Adding or fixing tests |
| build / ci | Build or CI configuration |
| chore | Other maintenance (dependency updates, etc.) |
| revert | Reverting a commit |

Another word may be used if it fits better.

## Commit message

```
<type>(<scope>): <subject>

<body>

<footer>
```

- The scope is optional.
- Keep the subject to about 50 characters, without a trailing period.
- In English, use the imperative mood ("add", not "added").
- The body explains why rather than what. The diff shows what; the why is lost unless written down.
- Without a related issue, omit issue footers, including on follow-up commits. Match the link in "Opening the PR" in `opening-the-pr.md`. Use `Refs #123` throughout a commit for a partial fix or outstanding closure condition, since commit messages can also close issues. Additional commits for review comments may use `Refs #123`.

Example of a complete fix eligible for automatic closure:

```
feat(auth): add two-factor authentication at login

Supports both SMS and TOTP apps.
Existing users can enable it from the settings page.

Closes #123
```

Example of an additional commit for a review comment:

```
fix(auth): stop returning null when the token has expired

A review pointed out that callers may miss the null check,
so it throws an exception instead.

Refs #123
```
