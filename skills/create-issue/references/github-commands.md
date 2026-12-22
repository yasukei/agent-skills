# GitHub commands

Use REST through `gh api`, which also works when GraphQL returns HTTP 403 (for example in Claude Code on the web, where `gh issue create`, `gh issue list`, `gh pr list` and `gh label list` fail).

## Labels and recent titles

The issues endpoint mixes in PRs, so skip entries with `pull_request`.

```bash
gh api --paginate "repos/<owner>/<repo>/labels?per_page=100" --jq '.[].name'     # existing labels
gh api "repos/<owner>/<repo>/issues?state=all&per_page=100" \
  --jq '[.[] | select(.pull_request == null) | .title][:10][]'                   # recent issues
gh api "repos/<owner>/<repo>/pulls?state=all&per_page=10" --jq '.[].title'       # recent PRs
```

## Finding issue templates

When there is no local clone:

```bash
gh api repos/<owner>/<repo>/contents/.github/ISSUE_TEMPLATE --jq '.[].name'         # list the templates
gh api -H 'Accept: application/vnd.github.raw' repos/<owner>/<repo>/contents/<path>  # read one file
```

The same calls work for the other locations in `references/issue-format.md` (`.github/ISSUE_TEMPLATE.md`, `ISSUE_TEMPLATE.md`, `docs/ISSUE_TEMPLATE.md`) and for the owner's shared repository `<owner>/.github`. A 404 means the path does not exist.

## Creating the issue

`BODY_FILE` is this issue's own signed draft, a separate temporary file for each issue. Omit the label or milestone line if there is none.

```bash
gh api repos/<owner>/<repo>/issues -X POST \
  -f title="<title>" -F body=@BODY_FILE \
  -f 'labels[]=<label>' \
  -F milestone=<milestone number> \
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
