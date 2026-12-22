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
# blockquoted copy (> <!-- ... -->) does not count. Text after the block, such as a footer a cloud
# session appends, is allowed. Fenced code blocks (``` or ~~~, closed or running to the end as
# Markdown renders them) are removed first, so a pasted example of a block does not count either.
# A backtick fence has no backtick after its opening run, so a line starting with inline code (```x```)
# opens none; a tilde fence may have both characters there.
# A closing fence uses only the opening character, at least as many times as the opening.
# With several blocks, the last one counts. kind, round and session are null when there is no block;
# a session of "unknown" stays "unknown".

def without_fences:
  gsub("(?:\\A|\\n) {0,3}(?<f>(?<c>[`~])\\k<c>{2,})(?:(?<=~)[^\\n]*|(?<=`)[^`\\n]*)(?:\\n[\\s\\S]*?)??(?:\\n {0,3}\\k<f>\\k<c>*[ \\t]*\\r?(?=\\n|\\z)|\\z)"; "\n");

def footer:
  [ (.body // "") | without_fences
    | capture("(?:\\A|\\n)<!-- discuss-issue v=1 kind=(?<kind>[a-z-]+)(?: round=(?<round>[0-9]+))? -->\\r?\\n\\r?\\n---\\r?\\n<sub>[^\\n]*</sub>\\r?\\n<!-- agent-signature v=1 (?<attrs>[^\\n]*?) -->(?=\\r?\\n|\\r?\\z)"; "g") ]
  | last
  | if . == null then {kind: null, round: null, session: null}
    else {kind, round: (.round | if . == null then null else tonumber end),
          session: ([.attrs | capture("(?:\\A| )session=(?<s>[^ ]+)(?: |\\z)")] | last | .s?)}
    end;

(if type == "array" then .[] else . end)
| {id, html_url, author: .user.login, created_at} + footer + {body}
