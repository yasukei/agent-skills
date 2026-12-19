# GitHub commands

## When GraphQL is not available

In some environments, such as Claude Code on the web, the GitHub GraphQL API is rejected with `HTTP 403: GitHub GraphQL is not available ...`. Every `gh` command that uses GraphQL internally then fails: `gh issue create`, `gh issue list`, `gh pr list` and `gh label list`. Replace them with REST calls through `gh api` (`gh api repos/...` still works).

| Purpose | Normal | Without GraphQL |
|---|---|---|
| List labels | `gh label list` | `gh api --paginate "repos/<owner>/<repo>/labels?per_page=100" --jq '.[].name'` |
| Recent issues | `gh issue list --repo <owner>/<repo> --state all --limit 10` | See "Recent issues without GraphQL" below |
| Recent PRs | `gh pr list --repo <owner>/<repo> --state all --limit 10` | `gh api "repos/<owner>/<repo>/pulls?state=all&per_page=10" --jq '.[].title'` |
| Create an issue | `gh issue create ...` | See "Creating the issue" below |

### Recent issues without GraphQL

The issues endpoint mixes PRs with issues. Read pages newest first and count only issues toward the ten-title sample.

```bash
(
  set -e
  issues='[]'
  for ((page = 1; ; page++)); do
    rows=$(gh api "repos/<owner>/<repo>/issues?state=all&sort=created&direction=desc&per_page=100&page=$page")
    issues=$(jq --argjson previous "$issues" \
      '($previous + [.[] | select(.pull_request == null) | .title])[:10]' <<< "$rows")
    if jq -e 'length == 10' <<< "$issues" >/dev/null || jq -e 'length < 100' <<< "$rows" >/dev/null; then
      break
    fi
  done
  jq -r '.[]' <<< "$issues"
)
```

## Finding issue templates

When there is no local clone:

```bash
gh api repos/<owner>/<repo>/contents/.github/ISSUE_TEMPLATE --jq '.[].name'         # list the templates
gh api -H 'Accept: application/vnd.github.raw' repos/<owner>/<repo>/contents/<path>  # read one file
```

The same calls work for the other locations in `references/issue-format.md` (`.github/ISSUE_TEMPLATE.md`, `ISSUE_TEMPLATE.md`, `docs/ISSUE_TEMPLATE.md`) and for the owner's shared repository `<owner>/.github`. A 404 means the path does not exist.

## Creating the issue

Both commands below use `/tmp/issue-body.md` as the signed draft.

```bash
gh issue create --repo <owner>/<repo> \
  --title "<title>" --body-file /tmp/issue-body.md \
  --label "<label>" --milestone "<milestone>"
```

Without GraphQL:

```bash
gh api repos/<owner>/<repo>/issues -X POST \
  -f title="<title>" -F body=@/tmp/issue-body.md \
  -f 'labels[]=<label>' -F milestone=<milestone number> \
  --jq '{number, id, url: .html_url}'
```

- `-F body=@<file>` uses the file's contents as the body.
- The milestone is given by number, not name (`gh api repos/<owner>/<repo>/milestones --jq '.[] | {number, title}'`).
- The `id` in the output is what `sub_issue_id` needs when linking a sub-issue.

## Linking a sub-issue

```bash
gh api repos/<owner>/<repo>/issues/<parent number>/sub_issues -X POST -F sub_issue_id=<child id>
```

`sub_issue_id` is the child issue's `id`, not its number (`gh api repos/<owner>/<repo>/issues/<child number> --jq .id`).
