# Opening and updating the PR

Read this when opening the PR (step 4 in SKILL.md) and after pushing fixes for review comments (step 5).

## Opening the PR

- **Do not open it as a draft**; publish it directly.
- Use the repository's PR template (e.g. `.github/pull_request_template.md`) if there is one; keep its headings as they are. Otherwise use `assets/pr-template.md` with its headings kept in English. Write the body following "Language" in SKILL.md.
- Choose the link for each issue in "Related issue" from the current requirements and the work delivered, even if nobody posted an investigation.
  - Use `Closes #123` for a complete fix eligible for automatic closure.
  - Use `Refs #123` for a partial fix, instructions to keep the issue open or required post-merge verification. Say what remains (for example, the owner must verify the fix in a later run). Remove every closing keyword for that issue throughout the body, including template placeholders and qualified references, so the PR body cannot trigger premature closure.
  - For each `Refs` issue, check the PR's commit messages for closing keywords targeting it. If found, do not rewrite history. Warn in chat and in "Review focus" or "Notes" using the commit SHA and issue link without quoting the closing phrase. Explain that the issue can still close if the commit or its message reaches the default branch. Ask the merger to choose a method and message that omit the trigger, such as a squash with an edited message.
- Without an issue, use the template's no-issue convention or write "None" in the PR language. Remove unused closing placeholders and omit optional issue sections when the template allows it. If the repository requires a real issue, explain and ask how to proceed.
- Check only the testing boxes you actually did.
- In "Review focus", honestly list the parts you are unsure about and the design decisions, so the reviewer spends time there.
- For sections that do not apply (e.g. screenshots with no UI change), write "None" or delete them.
- End the body with the signature from `scripts/signature.sh` ("Signature" in `review-protocol.md`), also when the repository has its own template: append the signature file to the body file just before creating the PR ("Creating the PR" in `github-commands.md`), never by hand, so the body has exactly one signature. The PR body carries no marker.

After creating it, post the PR URL in chat.

## Updating the title and body after fixes

After pushing fixes, **check that the PR title and body still match the implementation, and update them if not.** Reviewers and future readers rely on the PR as the record of what changed. A mismatch can mislead them and lead to another review round.

- Check the title and every section of the body.
- Fetch the current title and body from the PR and edit that, not the local file used at creation: it may be stale, or someone may have edited it on GitHub.
- Recheck each issue link against the rules above. Preserve `Refs` and keep closing keywords for that issue out of the entire body while any condition remains, even after review fixes. Repeat the commit check and keep any warning while the risk remains. Preserve eligible closing links and unrelated issue references.
- Rewrite only the parts that disagree, so they describe the final implementation. Leave content unrelated to describing the implementation (HTML comments, content added by others or by tools) as is.
- Do not append a change history of which commit fixed what; the thread replies and commits already record it.
- Keep the signature as the last lines. If you rewrote the body, replace it with this run's signature, since this run now wrote it.
- On a PR this skill did not open, keep the body's own structure: do not convert it to the template or add `Closes`. If it has no signature, add this run's only when you change the body.
- Update at the same time as the push, like the thread replies, so the body matches when the reviewer looks next.
