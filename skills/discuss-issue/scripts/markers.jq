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
# session appends, is allowed. The contents of fenced code blocks (``` or ~~~, closed or running to
# the end as Markdown renders them) are removed first, so a pasted example of a block does not count
# either.
# A backtick fence has no backtick after its opening run, so a line starting with inline code (```x```)
# opens none; a tilde fence may have both characters there.
# A closing fence uses only the opening character, at least as many times as the opening.
# A fence may open right after list markers (- ``` or 1. ```). Its closing fence is then indented to the
# item's text, and the block also ends at the first line indented less, because the list item ends there.
# With several blocks, the last one counts. kind, round and session are null when there is no block;
# a session of "unknown" stays "unknown".

# Expand tabs to 4-column stops, so that indentation can be compared by length.
def expand_tabs:
  until(contains("\t") | not; sub("^(?<p>[^\t]*)\t"; .p + " " * (4 - (.p | length) % 4)));

# .fence is null outside a block, else its character, length and the column its list item's text
# starts at (0 outside a list). The opening line stays, so text around a block is never joined.
def without_fences:
  reduce split("\n")[] as $raw ({fence: null, out: []};
    ($raw | rtrimstr("\r") | expand_tabs) as $line
    | if .fence then
        .fence as $f
        | if $line | test("[^ ]") and (test("^ {\($f.indent)}") | not) then .fence = null else . end
      else . end
    | if .fence then
        .fence as $f
        | if $line | test("^ {\($f.indent),\($f.indent + 3)}\($f.char){\($f.length),} *$") then .fence = null else . end
      else
        .out += [$raw]
        | .fence = (
            [ $line
              | capture("^(?:(?<item> {0,3}(?:(?:[-+*]|[0-9]{1,9}[.)]) {1,4})+)| {0,3})(?<run>`{3,}(?=[^`]*$)|~{3,})")
              | {char: .run[:1], length: (.run | length), indent: (.item // "" | length)} ]
            | first)
      end)
  | .out | join("\n");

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
