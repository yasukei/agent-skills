#!/usr/bin/env -S jq -f
# Read the discuss-issue marker and signature session of an issue or its comments.
#   gh api "repos/OWNER/REPO/issues/N" | scripts/markers.jq
#   gh api --paginate "repos/OWNER/REPO/issues/N/comments?per_page=100" | scripts/markers.jq
#
# Input: one issue or comment object, or arrays of them (one per page).
# Output: one object per item: {id, html_url, author, created_at, kind, round, session, body}.
#
# A post counts only through its own footer block, written by discuss-issue as:
#   <!-- discuss-issue v=1 kind=K[ round=N] -->
#   (blank line)
#   ---
#   <sub>...</sub>
#   <!-- agent-signature v=1 ... session=S -->
# Each line of the block must start a line, so an inline example (`<!-- ... -->` in text) or a
# blockquoted copy (> <!-- ... -->) does not count.
#
# Only the last block in the body can count, because discuss-issue writes it at the end of the post. It is
# taken as a quoted example, and the post as a plain comment, if a later line has only a code fence (three
# or more ` or ~, at any indentation), which would close a code block around it. This replaces parsing
# Markdown, so note what follows from it:
# - Text after the block, such as a footer a cloud session appends, is allowed, but a post with a code
#   block after its own block counts as a plain comment.
# - A block quoted in a code block that is never closed counts.
#
# kind, round and session are null when no block counts; a session of "unknown" stays "unknown".

def footer:
  [ (.body // "")
    | capture("(?:\\A|\\n)<!-- discuss-issue v=1 kind=(?<kind>[a-z-]+)(?: round=(?<round>[0-9]+))? -->\\r?\\n\\r?\\n---\\r?\\n<sub>[^\\n]*</sub>\\r?\\n<!-- agent-signature v=1 (?<attrs>[^\\n]*?) -->(?=\\r?(?:\\n|\\z))(?=(?<after>[\\s\\S]*))"; "g") ]
  | last
  | if . == null or (.after | test("\\n[ \\t]*(?:`{3,}|~{3,})[ \\t]*\\r?(?:\\n|\\z)"))
    then {kind: null, round: null, session: null}
    else {kind, round: (.round | if . == null then null else tonumber end),
          session: ([.attrs | capture("(?:\\A| )session=(?<s>[^ ]+)(?: |\\z)")] | last | .s?)}
    end;

(if type == "array" then .[] else . end)
| {id, html_url, author: .user.login, created_at} + footer + {body}
