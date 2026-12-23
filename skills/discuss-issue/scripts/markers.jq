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
# In a list item, a fence may open right after the markers (- ``` or 1. ```) or on a later line. Its closing
# fence is indented to the item's text, and the block also ends at the first line indented less, because the
# list item ends there.
# A numbered line other than 1 inside a paragraph is paragraph text, not a list item, so it opens no fence.
# With several blocks, the last one counts. kind, round and session are null when there is no block;
# a session of "unknown" stays "unknown".

# Expand tabs to 4-column stops, so that indentation can be compared by length.
def expand_tabs:
  until(contains("\t") | not; sub("^(?<p>[^\t]*)\t"; .p + " " * (4 - (.p | length) % 4)));

# The list markers that start a line and the text after them, or null if the line starts no list item.
# $in_paragraph: the line continues a paragraph, which only a bullet or the number 1 with something after it
# can interrupt.
def list_item($in_paragraph):
  [ select(test("^ {0,3}(?:\\*(?: *\\*){2,}|-(?: *-){2,})$") | not)
    | capture("^(?<markers> {0,3}(?:(?:[-+*]|[0-9]{1,9}[.)])(?: {1,4}(?! )| (?= {4})|$))+)(?<text>.*)$")
    | select($in_paragraph and ((.markers + .text | test("^ *[^ ]+$")) or (.markers | test("^ *0*1[.)]|^ *[-+*]") | not)) | not) ]
  | first;

# The columns at which the text of each nested item in .markers starts
def item_columns:
  (if .text == "" then .markers + " " else .markers end)
  | [match("[^ ]+ +"; "g") | .offset + .length];

# A heading, rule, HTML comment or quote, which ends a paragraph
def ends_paragraph:
  test("^ {0,3}(?:#{1,6}(?: |$)|<!--|>|(?:\\*(?: *\\*){2,}|-(?: *-){2,}|_(?: *_){2,})$)");

# The column of the paragraph that this text starts in an item whose text starts at $column, or null if
# it starts none. No line is indented enough to be inside a quoted paragraph.
def paragraph($column):
  if test("^ {0,3}>") then sub("^ {0,3}> ?"; "") | paragraph(infinite)
  elif . == "" or test("^ {4}") or ends_paragraph then null
  else $column end;

# .fence is null outside a block, else its character, length and the column its list item's text
# starts at (0 outside a list). .items has the columns of the open list items, .empty_item is true
# right after an item without text, which a blank line ends, and .paragraph is the column of the open
# paragraph or null. The opening line stays, so text around a block is never joined.
def without_fences:
  reduce split("\n")[] as $raw ({fence: null, items: [], empty_item: false, paragraph: null, out: []};
    ($raw | rtrimstr("\r") | expand_tabs | sub(" +$"; "")) as $line
    | ($line | match("^ *").length) as $indent
    | if .fence and $line != "" and $indent < .fence.indent then .fence = null else . end
    | if .fence then
        .fence as $f
        | if $line | test("^ {\($f.indent),\($f.indent + 3)}\($f.char){\($f.length),}$") then .fence = null else . end
      elif $line == "" then
        .out += [$raw] | .paragraph = null
        | if .empty_item then .items |= .[:-1] | .empty_item = false else . end
      else
        .out += [$raw]
        | (.paragraph != null and $indent >= .paragraph) as $in_paragraph
        | (.items | map(select(. <= $indent))) as $open
        | ($open | last // 0) as $start
        | $line[$start:] as $rest
        | ($rest | list_item($in_paragraph)) as $item
        | ($open + ($item | if . then item_columns | map(. + $start) else [] end)) as $items
        | ($items | last // 0) as $column
        | ($item.text // $rest) as $text
        | ([$text | capture("^ {0,3}(?<run>`{3,}(?=[^`]*$)|~{3,})").run] | first) as $run
        | .empty_item = ($item != null and $text == "")
        | if $run then
            .fence = {char: $run[:1], length: ($run | length), indent: $column}
            | .items = $items | .paragraph = null
          elif $in_paragraph and ($text | test("^ {0,3}(?:=+|-+)$")) then .paragraph = null
          elif .paragraph == null or $item or ($text | ends_paragraph) then
            .items = $items | .paragraph = ($text | paragraph($column))
          else . end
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
