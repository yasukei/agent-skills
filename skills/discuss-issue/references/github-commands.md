# GitHub commands

Use REST through `gh api`, which also works when GraphQL returns HTTP 403 (for example in Claude Code on the web, where `gh issue create`, `gh issue list` and `gh label list` fail). Set `repo` to `OWNER/REPO` and `number` to the issue number. For a bare number, check `git remote -v` first and keep the named repository even in a fork. Check each command's exit status even if it printed results.

## Read the discussion

```bash
gh api "repos/${repo:?}/issues/${number:?}" \
  --jq '{html_url,pull_request,state,state_reason,title,comments,author:.user.login,body}'
```

Reject a non-null `pull_request`. Compare the number of comments you read with `comments`; if they differ, read again, and report a gap if they still differ.

List every comment with its marker and the session of its trailing signature. A comment without a marker is a plain comment; read it as input from a person.

```bash
gh api --paginate "repos/${repo:?}/issues/${number:?}/comments?per_page=100" --jq '.[] | {
  id, html_url, author: .user.login, created_at, body,
  marker: ([.body | capture("<!-- discuss-issue v=1 kind=(?<kind>[a-z-]+)(?: round=(?<round>[0-9]+))? -->"; "g")] | last),
  session: ([.body | capture("<!-- agent-signature v=1 [^>]*?session=(?<s>[^ >]+) -->\\s*\\z")] | last | .s?)}'
```

Read the issue body's session the same way from its `body`. Drop `body` from the output when you only need markers and sessions, for example to find your own round 1 opinion without reading the others.

### Write access for chair markers

Count a `kind=agenda`, `kind=round`, `kind=conclusion` or `kind=chair-handover` marker only when its author has write access. Accept only `write`, `maintain` or `admin`. If the permission is missing, uncertain or inaccessible, ask the user instead of guessing.

```bash
gh api "repos/${repo:?}/collaborators/${login:?}/permission" --jq .permission
```

### Follow-up issues already filed

An earlier attempt to conclude may have filed some follow-up issues. List issues that refer back to this discussion before filing more:

```bash
gh api --paginate "repos/${repo:?}/issues/${number:?}/timeline?per_page=100" \
  --jq '.[] | select(.event == "cross-referenced") | .source.issue | {html_url, title, state}'
```

## Signature and your session

Use distinct files outside the checkout in a private temporary directory. Set `skill_dir` to this installed skill's absolute path. Replace AGENT with `claude-code`, `codex` or `chatgpt`. Supply `--model MODEL_ID` and `--effort EFFORT` only for values your instructions state, so the signature never relies on a guess. Codex prefers recorded turn metadata.

```bash
"${skill_dir:?}/scripts/signature.sh" --agent AGENT > "${signature:?}"
sed -n 's/.*session=\([^ ]*\) -->.*/\1/p' "${signature:?}"   # your session
```

Generate the signature once per run and reuse the file, so every post of the run carries the same session.

## Publish

Skip this section for dry runs. Build `signed` from the complete unsigned `draft` and the marker for the post (see the table in SKILL.md):

```bash
test -s "${draft:?}" && test -s "${signature:?}" &&
  { cat "$draft" && printf '\n\n%s\n\n' "${marker:?}" && cat "$signature"; } > "${signed:?}"
```

Post a comment:

```bash
gh api "repos/${repo:?}/issues/${number:?}/comments" -X POST -F body=@"${signed:?}" --jq .html_url
```

Create the discussion issue (chair only). List labels first and use only existing ones.

```bash
gh api --paginate "repos/${repo:?}/labels?per_page=100" --jq '.[].name'
gh api "repos/${repo:?}/issues" -X POST -f title="${title:?}" -F body=@"${signed:?}" \
  -f 'labels[]=<label>' --jq .html_url
```

Close the discussion issue after the conclusion comment (chair only). Use `completed` when the conclusion leads to action and `not_planned` when it decides to do nothing.

```bash
gh api "repos/${repo:?}/issues/${number:?}" -X PATCH -f state=closed -f state_reason=completed --jq .html_url
```

If a write fails or its result is unclear, read the thread again and check whether it landed before retrying, to avoid duplicate posts. Reuse the same `signed` file for the retry.

## Repository language

Posts follow the language of the repository's recent issues. The issues endpoint mixes in PRs; skip entries with `pull_request`.

```bash
gh api "repos/${repo:?}/issues?state=all&per_page=20" \
  --jq '.[] | select(.pull_request == null) | .title' | head -10
```
