# Opening and updating the PR

Read this when opening the PR (step 4 in SKILL.md) and after pushing fixes for review comments (step 5).

## Opening the PR

- **Do not open it as a draft**; publish it directly.
- Use the repository's PR template (e.g. `.github/pull_request_template.md`) if there is one; keep its headings as they are. Otherwise use `assets/pr-template.md` with its headings kept in English. Write the body following "Language" in SKILL.md.
- For an issue, set "Related issue" to `Closes #<number>`. Without one, use the template's no-issue convention or write "None" in the PR language. Remove unused closing placeholders and omit optional issue sections when the template allows it. If the repository requires a real issue, explain and ask how to proceed.
- Check only the testing boxes you actually did.
- In "Review focus", honestly list the parts you are unsure about and the design decisions, so the reviewer spends time there.
- For sections that do not apply (e.g. screenshots with no UI change), write "None" or delete them.
- End the body with the signature from `scripts/signature.sh` ("Signature" in `review-protocol.md`), also when the repository has its own template: append the signature file to the body file just before creating the PR ("Creating the PR" in `github-commands.md`), never by hand, so the body has exactly one signature. The PR body carries no marker.

After creating it, post the PR URL in chat.

## Updating the title and body after fixes

After pushing fixes, **check that the PR title and body still match the implementation, and update them if not.** Reviewers and future readers rely on the PR as the record of what changed. A mismatch can mislead them and lead to another review round.

- Check the title and every section of the body.
- Fetch the current title and body from the PR and edit that, not the local file used at creation: it may be stale, or someone may have edited it on GitHub.
- Rewrite only the parts that disagree, so they describe the final implementation. Leave content unrelated to describing the implementation (HTML comments, content added by others or by tools) as is.
- Do not append a change history of which commit fixed what; the thread replies and commits already record it.
- Keep the signature as the last lines. If you rewrote the body, replace it with this run's signature, since this run now wrote it.
- On a PR this skill did not open, keep the body's own structure: do not convert it to the template or add `Closes`. If it has no signature, add this run's only when you change the body.
- Update at the same time as the push, like the thread replies, so the body matches when the reviewer looks next.
