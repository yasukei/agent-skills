#!/usr/bin/env bash
# Tests for scripts/validate-skills.py.
# Create a valid skill in a temporary directory, break one thing at a time, and check that validation fails and reports where.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$ROOT/scripts/validate-skills.py"
# shellcheck source=tests/lib.sh
. "$ROOT/tests/lib.sh"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# Recreate $WORK/skills as a skills directory with a single valid skill.
# The argument is the content of the SKILL.md frontmatter (default: a valid one)
make_skill() {
  local front="${1:-name: my-skill
description: A skill for tests.}"
  rm -rf "$WORK/skills"
  mkdir -p "$WORK/skills/my-skill/references" "$WORK/skills/my-skill/scripts" "$WORK/skills/my-skill/assets"
  cat >"$WORK/skills/my-skill/SKILL.md" <<EOF
---
$front
---

# my-skill

See \`references/guide.md\`. The template is [here](assets/template.md#usage).
Run \`scripts/run.sh\`. The external [spec](https://agentskills.io/specification) and the [heading](#my-skill) are not checked.
EOF
  echo guide >"$WORK/skills/my-skill/references/guide.md"
  echo template >"$WORK/skills/my-skill/assets/template.md"
  printf '#!/bin/sh\n' >"$WORK/skills/my-skill/scripts/run.sh"
  chmod +x "$WORK/skills/my-skill/scripts/run.sh"
}

# Build a matching set of shared files for all signing skills.
add_shared_skills() {
  local skill
  for skill in author-pr review-pr orchestrate-issue create-issue investigate-issue review-issue discuss-issue cleanup-local; do
    cp -r "$WORK/skills/my-skill" "$WORK/skills/$skill"
    sed -i "s/^name: my-skill\$/name: $skill/" "$WORK/skills/$skill/SKILL.md"
    printf '#!/bin/sh\n' >"$WORK/skills/$skill/scripts/signature.sh"
    chmod +x "$WORK/skills/$skill/scripts/signature.sh"
  done
  for skill in author-pr review-pr orchestrate-issue; do
    cp "$WORK/skills/$skill/scripts/signature.sh" "$WORK/skills/$skill/scripts/ci_checks.sh"
  done
  for skill in author-pr review-pr cleanup-local; do
    cp "$WORK/skills/$skill/scripts/signature.sh" "$WORK/skills/$skill/scripts/worktree_guard.sh"
  done
  rm "$WORK/skills/cleanup-local/scripts/signature.sh"
  for skill in author-pr review-pr; do
    echo protocol >"$WORK/skills/$skill/references/review-protocol.md"
  done
  for skill in orchestrate-issue discuss-issue; do
    echo launch >"$WORK/skills/$skill/references/agent-cli.md"
  done
}

# Run the validator with the given arguments (default: $WORK/skills) and capture its results.
run_validate() {
  if [ "$#" -eq 0 ]; then
    set -- "$WORK/skills"
  fi
  RC=0
  "$SCRIPT" "$@" >"$WORK/out" 2>"$WORK/err" || RC=$?
  OUT="$(cat "$WORK/out")"
  ERR="$(cat "$WORK/err")"
}

# Check that validation fails and stderr contains the expected string
assert_fails_with() {
  assert_eq 1 "$RC" "exit status"
  assert_contains "$ERR" "$1" "stderr"
}

# ---------------------------------------------------------------------------
t "this repository's skills"
run_validate "$ROOT/skills"
assert_eq 0 "$RC" "exit status ($ERR)"
assert_contains "$OUT" "author-pr, check-agent-skills, cleanup-local, create-issue, discuss-issue, investigate-issue, orchestrate-issue, review-issue, review-pr, setup-dev-env" "validated skills"

# ---------------------------------------------------------------------------
t "valid skill"
make_skill
run_validate
assert_eq 0 "$RC" "exit status ($ERR)"
assert_contains "$OUT" "1 skills ok: my-skill" "stdout"

# ---------------------------------------------------------------------------
t "validates the repository's skills/ when given no argument"
RC=0
(cd "$WORK" && "$SCRIPT") >"$WORK/out" 2>"$WORK/err" || RC=$?
assert_eq 0 "$RC" "exit status"
assert_contains "$(cat "$WORK/out")" "author-pr, check-agent-skills, cleanup-local, create-issue, discuss-issue, investigate-issue, orchestrate-issue, review-issue, review-pr, setup-dev-env" "validated skills"

# ---------------------------------------------------------------------------
t "name is quoted"
make_skill 'name: "my-skill"
description: A skill for tests.'
run_validate
assert_eq 0 "$RC" "exit status ($ERR)"

# ---------------------------------------------------------------------------
t "description is missing"
make_skill 'name: my-skill'
run_validate
assert_fails_with "skills/my-skill/SKILL.md: description: missing"

# ---------------------------------------------------------------------------
t "description is empty"
make_skill 'name: my-skill
description: ""'
run_validate
assert_fails_with "skills/my-skill/SKILL.md: description: empty"

# ---------------------------------------------------------------------------
t "description is longer than 1024 characters"
make_skill "name: my-skill
description: $(printf 'a%.0s' $(seq 1025))"
run_validate
assert_fails_with "skills/my-skill/SKILL.md: description: longer than 1024 characters (1025)"

# ---------------------------------------------------------------------------
t "name is missing"
make_skill 'description: A skill for tests.'
run_validate
assert_fails_with "skills/my-skill/SKILL.md: name: missing"

# ---------------------------------------------------------------------------
t "name does not match the directory name"
make_skill 'name: other-skill
description: A skill for tests.'
run_validate
assert_fails_with "skills/my-skill/SKILL.md: name: does not match the directory name 'my-skill': 'other-skill'"

# ---------------------------------------------------------------------------
t "name has an invalid format"
for bad in My-Skill my_skill -my-skill my-skill- my--skill; do
  make_skill "name: \"$bad\"
description: A skill for tests."
  run_validate
  assert_fails_with "name: use only lowercase letters, digits and hyphens"
  assert_contains "$ERR" "'$bad'" "shows the invalid name"
done

# ---------------------------------------------------------------------------
t "name is longer than 64 characters"
long="$(printf 'a%.0s' $(seq 65))"
make_skill "name: $long
description: A skill for tests."
mv "$WORK/skills/my-skill" "$WORK/skills/$long"
run_validate
assert_fails_with "name: longer than 64 characters (65)"

# ---------------------------------------------------------------------------
t "does not start with a frontmatter"
make_skill
sed -i '1d' "$WORK/skills/my-skill/SKILL.md"
run_validate
assert_fails_with "skills/my-skill/SKILL.md: does not start with a YAML frontmatter enclosed in '---'"

# ---------------------------------------------------------------------------
t "frontmatter cannot be parsed as YAML"
make_skill 'name: [my-skill
description: A skill for tests.'
run_validate
assert_fails_with "skills/my-skill/SKILL.md: cannot parse the frontmatter as YAML"

# ---------------------------------------------------------------------------
t "SKILL.md is missing"
make_skill
mkdir "$WORK/skills/empty-skill"
run_validate
assert_fails_with "skills/empty-skill/SKILL.md: not found"

# ---------------------------------------------------------------------------
t "file under references/ does not exist"
make_skill
rm "$WORK/skills/my-skill/references/guide.md"
run_validate
assert_fails_with "skills/my-skill/SKILL.md: reference references/guide.md: file not found"

# ---------------------------------------------------------------------------
t "checks a reference right after Japanese text"
make_skill
# Japanese text ("see references/missing.md") written as UTF-8 escapes, so the source stays ASCII
printf '\xe8\xa9\xb3\xe7\xb4\xb0\xe3\x81\xafreferences/missing.md\xe3\x82\x92\xe8\xaa\xad\xe3\x82\x80\xe3\x80\x82\n' >>"$WORK/skills/my-skill/SKILL.md"
run_validate
assert_fails_with "skills/my-skill/SKILL.md: reference references/missing.md: file not found"

# ---------------------------------------------------------------------------
t "Markdown link target does not exist"
make_skill
rm "$WORK/skills/my-skill/assets/template.md"
run_validate
assert_fails_with "skills/my-skill/SKILL.md: reference assets/template.md: file not found"

# ---------------------------------------------------------------------------
t "link target is outside the skill directory"
make_skill
echo '[README](../../README.md)' >>"$WORK/skills/my-skill/SKILL.md"
run_validate
assert_fails_with "skills/my-skill/SKILL.md: reference ../../README.md: points outside the skill directory"

# ---------------------------------------------------------------------------
t "valid links in a reference file resolve from that file"
make_skill
mkdir "$WORK/skills/my-skill/references/sub"
echo '[guide](../guide.md) [template](../../assets/template.md "Title")' >"$WORK/skills/my-skill/references/sub/nested.md"
echo '[nested](sub/nested.md) [web](https://example.com/x.md) [heading](#here)' >"$WORK/skills/my-skill/references/guide.md"
run_validate
assert_eq 0 "$RC" "exit status ($ERR)"

# ---------------------------------------------------------------------------
t "broken link in a reference file"
make_skill
# The path exists from the skill directory, but not from the file that contains the link
echo '[template](assets/template.md)' >"$WORK/skills/my-skill/references/guide.md"
run_validate
assert_fails_with "skills/my-skill/references/guide.md: reference assets/template.md: file not found"
assert_contains "$ERR" "1 problem(s) found" "count"

# ---------------------------------------------------------------------------
t "link with a fragment in a reference file"
make_skill
echo '[usage](../assets/template.md#usage)' >"$WORK/skills/my-skill/references/guide.md"
run_validate
assert_eq 0 "$RC" "exit status ($ERR)"
echo '[usage](missing.md#usage)' >"$WORK/skills/my-skill/references/guide.md"
run_validate
assert_fails_with "skills/my-skill/references/guide.md: reference missing.md: file not found"

# ---------------------------------------------------------------------------
t "link in a reference file leaves the skill directory"
make_skill
# The target exists, so only the boundary check can fail
echo readme >"$WORK/skills/README.md"
echo '[README](../../README.md)' >"$WORK/skills/my-skill/references/guide.md"
run_validate
assert_fails_with "skills/my-skill/references/guide.md: reference ../../README.md: points outside the skill directory"

# ---------------------------------------------------------------------------
t "examples inside code in a reference file are ignored"
make_skill
cat >"$WORK/skills/my-skill/references/guide.md" <<'EOF'
````markdown
[example](missing-1.md)
```
[example](missing-2.md)
```
[example](missing-3.md)
````

- In a list:

  ~~~
  [example](missing-4.md)
  ~~~

Write `[text](missing-5.md)` or ``[`text`](missing-6.md)``.
EOF
run_validate
assert_eq 0 "$RC" "exit status ($ERR)"

# ---------------------------------------------------------------------------
t "links around code in a reference file are still checked"
make_skill
cat >"$WORK/skills/my-skill/references/guide.md" <<'EOF'
A stray ` backtick.

```
code
```

[`code`](missing-1.md)

Another ` backtick, then ```inline``` and [text](missing-2.md).
EOF
run_validate
assert_fails_with "reference missing-1.md: file not found"
assert_contains "$ERR" "reference missing-2.md: file not found" "stderr"

# ---------------------------------------------------------------------------
t "a code block in a reference file ends only at its own quote depth"
make_skill
cat >"$WORK/skills/my-skill/references/guide.md" <<'EOF'
```md
> ```
[example](example-1.md)
```
[real](broken-1.md)

> ```md
> > ```
> [example](example-2.md)
> ```
> [real](broken-2.md)

> ```md
> [example](example-3.md)

[real](broken-3.md)

- > ```md
  > [example](example-4.md)
  > ```

[real](broken-4.md)
EOF
run_validate
assert_eq "broken-1.md broken-2.md broken-3.md broken-4.md" "$(grep -oE '(example|broken)-[0-9]\.md' <<<"$ERR" | xargs)" "reported links"

# ---------------------------------------------------------------------------
t "link targets with parentheses, spaces and titles in a reference file"
make_skill
for f in 'guide(v2).md' 'a(b(c(d))).md' 'half(.md' 'with space.md' 'titled.md'; do
  echo x >"$WORK/skills/my-skill/references/$f"
done
cat >"$WORK/skills/my-skill/references/guide.md" <<'EOF'
[a](guide(v2).md) [b](a(b(c(d))).md#part) [c](half\(.md) [d](<with space.md>) [e](with%20space.md)
[f](titled.md "Title (1)") [g](titled.md 'Title') [h](<titled.md> (Title)) ([i](titled.md))
EOF
run_validate
assert_eq 0 "$RC" "exit status ($ERR)"
cat >"$WORK/skills/my-skill/references/guide.md" <<'EOF'
[a](missing(v2).md) [b](<missing guide.md>) [c](missing-3.md "Title (1)")
EOF
run_validate
assert_fails_with "reference missing(v2).md: file not found"
assert_contains "$ERR" "reference missing guide.md: file not found" "angle brackets"
assert_contains "$ERR" "reference missing-3.md: file not found" "title"
assert_contains "$ERR" "3 problem(s) found" "count"

# ---------------------------------------------------------------------------
t "symlink in a reference path leaves the skill directory"
make_skill
mkdir "$WORK/skills/shared"
echo outside >"$WORK/skills/shared/outside.md"
ln -s ../../shared/outside.md "$WORK/skills/my-skill/references/alias.md"
ln -s ../../shared "$WORK/skills/my-skill/references/dir"
ln -s ../assets/template.md "$WORK/skills/my-skill/references/inside.md"
echo '[file](alias.md) [parent](dir/outside.md) [inside](inside.md)' >"$WORK/skills/my-skill/references/guide.md"
run_validate
assert_fails_with "skills/my-skill/references/guide.md: reference alias.md: points outside the skill directory through a symlink"
assert_contains "$ERR" "reference dir/outside.md: points outside the skill directory through a symlink" "symlinked parent"
assert_eq "" "$(grep 'inside.md:' <<<"$ERR")" "symlink inside the skill"
# A skills directory that is itself reached through a symlink is fine
rm "$WORK/skills/my-skill/references/alias.md" "$WORK/skills/my-skill/references/dir"
rm -r "$WORK/skills/shared"
echo '[inside](inside.md)' >"$WORK/skills/my-skill/references/guide.md"
ln -s skills "$WORK/linked"
run_validate "$WORK/linked"
assert_eq 0 "$RC" "exit status ($ERR)"

# ---------------------------------------------------------------------------
t "file under scripts/ is not executable"
make_skill
chmod -x "$WORK/skills/my-skill/scripts/run.sh"
run_validate
assert_fails_with "skills/my-skill/scripts/run.sh: not executable"

# ---------------------------------------------------------------------------
t "SKILL.md at exactly the line and byte limits"
make_skill
lines="$(wc -l <"$WORK/skills/my-skill/SKILL.md")"
for _ in $(seq $((200 - lines - 1))); do echo >>"$WORK/skills/my-skill/SKILL.md"; done
bytes="$(wc -c <"$WORK/skills/my-skill/SKILL.md")"
printf '%*s\n' $((7000 - bytes - 1)) '' | tr ' ' a >>"$WORK/skills/my-skill/SKILL.md"
assert_eq "200 7000" "$(wc -l <"$WORK/skills/my-skill/SKILL.md") $(wc -c <"$WORK/skills/my-skill/SKILL.md")" "lines and bytes"
run_validate
assert_eq 0 "$RC" "exit status ($ERR)"

# ---------------------------------------------------------------------------
t "SKILL.md is longer than 200 lines"
make_skill
lines="$(wc -l <"$WORK/skills/my-skill/SKILL.md")"
for _ in $(seq $((201 - lines))); do echo >>"$WORK/skills/my-skill/SKILL.md"; done
run_validate
assert_fails_with "skills/my-skill/SKILL.md: longer than 200 lines (201)"
assert_eq "" "$(grep bytes <<<"$ERR")" "byte limit is not reported"

# ---------------------------------------------------------------------------
t "SKILL.md is larger than 7000 bytes"
make_skill
bytes="$(wc -c <"$WORK/skills/my-skill/SKILL.md")"
printf '%*s\n' $((7001 - bytes - 1)) '' | tr ' ' a >>"$WORK/skills/my-skill/SKILL.md"
run_validate
assert_fails_with "skills/my-skill/SKILL.md: larger than 7000 bytes (7001)"
assert_eq "" "$(grep lines <<<"$ERR")" "line limit is not reported"

# ---------------------------------------------------------------------------
t "summary reports raw file sizes and succeeds when either limit is exceeded"
make_skill
printf '%s\n' '---' 'name: my-skill' 'description: Example' '---' >"$WORK/skills/my-skill/SKILL.md"
printf '\xe3\x81\x82' >>"$WORK/skills/my-skill/SKILL.md"
mkdir "$WORK/skills/over-bytes" "$WORK/skills/over-lines" "$WORK/skills/unterminated"
mkdir "$WORK/skills/invalid|"$'\n'"name"
printf '%7000s\n' '' >"$WORK/skills/over-bytes/SKILL.md"
for _ in $(seq 201); do echo; done >"$WORK/skills/over-lines/SKILL.md"
for _ in $(seq 200); do echo; done >"$WORK/skills/unterminated/SKILL.md"
printf x >>"$WORK/skills/unterminated/SKILL.md"
mkdir -p "$WORK/skills/over-bytes/references/sub"
printf '%1500s' '' >"$WORK/skills/over-bytes/references/a.md"
printf '\xe3\x81\x82' >"$WORK/skills/over-bytes/references/sub/b.txt"
run_validate --summary "$WORK/skills"
assert_eq 0 "$RC" "exit status"
assert_eq "" "$ERR" "stderr"
expected="$(cat <<'EOF'
These are file sizes, not what an agent actually reads in a run.

| Skill | SKILL.md bytes | Bytes left | Lines | references/ bytes |
| --- | ---: | ---: | ---: | ---: |
| invalid&#124;&#10;name (missing SKILL.md) | — | — | — | 0 |
| my-skill | 47 / 7,000 | 6,953 | 4 / 200 | 6 |
| over-bytes **Over limit** | 7,001 / 7,000 | -1 | 1 / 200 | 1,503 |
| over-lines **Over limit** | 201 / 7,000 | 6,799 | 201 / 200 | 0 |
| unterminated **Over limit** | 201 / 7,000 | 6,799 | 200 / 200 (201 counted by validation) | 0 |
EOF
)"
assert_eq "$expected" "$OUT" "summary table"

# ---------------------------------------------------------------------------
t "summary estimates a first review-pr review"
make_skill
mv "$WORK/skills/my-skill" "$WORK/skills/review-pr"
printf '%1000s' '' >"$WORK/skills/review-pr/SKILL.md"
for f in review-guidelines review-protocol comment-format; do
  printf '%200s' '' >"$WORK/skills/review-pr/references/$f.md"
done
run_validate --summary "$WORK/skills"
assert_eq 0 "$RC" "exit status ($ERR)"
expected="$(cat <<'EOF'
Estimate for a first `review-pr` review through posting, if each file is read once in full:

| File | Bytes |
| --- | ---: |
| review-pr/SKILL.md | 1,000 |
| review-pr/references/review-guidelines.md | 200 |
| review-pr/references/review-protocol.md | 200 |
| review-pr/references/comment-format.md | 200 |
| review-pr/references/github-commands.md (missing) | — |
| **Total** | 1,600 |
EOF
)"
assert_contains "$OUT" "$expected" "estimate"

# ---------------------------------------------------------------------------
t "the files of the review-pr estimate exist in this repository"
run_validate --summary
assert_eq 0 "$RC" "exit status ($ERR)"
assert_contains "$OUT" "| **Total** |" "estimate"
assert_eq "" "$(grep missing <<<"$OUT")" "missing files"

# ---------------------------------------------------------------------------
t "identical shared files"
make_skill
add_shared_skills
run_validate
assert_eq 0 "$RC" "exit status ($ERR)"
assert_contains "$OUT" "9 skills ok: author-pr, cleanup-local, create-issue, discuss-issue, investigate-issue, my-skill, orchestrate-issue, review-issue, review-pr" "stdout"

# ---------------------------------------------------------------------------
t "shared files differ"
make_skill
add_shared_skills
echo protocoL >"$WORK/skills/review-pr/references/review-protocol.md"
run_validate
assert_fails_with "skills/author-pr/references/review-protocol.md and skills/review-pr/references/review-protocol.md: shared files differ"

# ---------------------------------------------------------------------------
t "shared file is missing"
make_skill
add_shared_skills
rm "$WORK/skills/author-pr/references/review-protocol.md"
run_validate
assert_fails_with "skills/author-pr/references/review-protocol.md: shared file not found"

# ---------------------------------------------------------------------------
t "shared agent launch references differ"
make_skill
add_shared_skills
echo changed >>"$WORK/skills/discuss-issue/references/agent-cli.md"
run_validate
assert_fails_with "skills/orchestrate-issue/references/agent-cli.md and skills/discuss-issue/references/agent-cli.md: shared files differ"

# ---------------------------------------------------------------------------
t "shared signature scripts differ"
make_skill
add_shared_skills
echo 'echo changed' >>"$WORK/skills/review-pr/scripts/signature.sh"
run_validate
assert_fails_with "skills/author-pr/scripts/signature.sh and skills/review-pr/scripts/signature.sh: shared files differ"

# ---------------------------------------------------------------------------
t "shared signature script is missing"
make_skill
add_shared_skills
rm "$WORK/skills/review-pr/scripts/signature.sh"
run_validate
assert_fails_with "skills/review-pr/scripts/signature.sh: shared file not found"

# ---------------------------------------------------------------------------
t "orchestrate-issue's signature script differs"
make_skill
add_shared_skills
echo 'echo changed' >>"$WORK/skills/orchestrate-issue/scripts/signature.sh"
run_validate
assert_fails_with "skills/author-pr/scripts/signature.sh and skills/orchestrate-issue/scripts/signature.sh: shared files differ"

# ---------------------------------------------------------------------------
t "orchestrate-issue's signature script is missing"
make_skill
add_shared_skills
rm "$WORK/skills/orchestrate-issue/scripts/signature.sh"
run_validate
assert_fails_with "skills/orchestrate-issue/scripts/signature.sh: shared file not found"

# ---------------------------------------------------------------------------
for skill in create-issue investigate-issue review-issue discuss-issue; do
  t "$skill signature script differs"
  make_skill
  add_shared_skills
  echo 'echo changed' >>"$WORK/skills/$skill/scripts/signature.sh"
  run_validate
  assert_fails_with "skills/author-pr/scripts/signature.sh and skills/$skill/scripts/signature.sh: shared files differ"
done

# ---------------------------------------------------------------------------
for skill in review-pr orchestrate-issue; do
  t "$skill CI script differs"
  make_skill
  add_shared_skills
  echo 'echo changed' >>"$WORK/skills/$skill/scripts/ci_checks.sh"
  run_validate
  assert_fails_with "skills/author-pr/scripts/ci_checks.sh and skills/$skill/scripts/ci_checks.sh: shared files differ"

  t "$skill CI script is missing"
  rm "$WORK/skills/$skill/scripts/ci_checks.sh"
  run_validate
  assert_fails_with "skills/$skill/scripts/ci_checks.sh: shared file not found"
done

# ---------------------------------------------------------------------------
for skill in review-pr cleanup-local; do
  t "$skill worktree guard script differs"
  make_skill
  add_shared_skills
  echo 'echo changed' >>"$WORK/skills/$skill/scripts/worktree_guard.sh"
  run_validate
  assert_fails_with "skills/author-pr/scripts/worktree_guard.sh and skills/$skill/scripts/worktree_guard.sh: shared files differ"

  t "$skill worktree guard script is missing"
  rm "$WORK/skills/$skill/scripts/worktree_guard.sh"
  run_validate
  assert_fails_with "skills/$skill/scripts/worktree_guard.sh: shared file not found"
done

# ---------------------------------------------------------------------------
t "reports every problem when there are several"
make_skill 'name: other-skill'
chmod -x "$WORK/skills/my-skill/scripts/run.sh"
run_validate
assert_fails_with "name: does not match the directory name 'my-skill'"
assert_contains "$ERR" "description: missing" "description"
assert_contains "$ERR" "scripts/run.sh: not executable" "executable bit"
assert_contains "$ERR" "3 problem(s) found" "count"

# ---------------------------------------------------------------------------
t "invalid argument"
run_validate "$WORK/no-such-dir"
assert_fails_with "directory not found"

done_testing
