#!/usr/bin/env python3
"""Validate skills/*/SKILL.md (frontmatter, referenced files, size), links in references/ and the files shared between skills.

  scripts/validate-skills.py               validate the repository's skills/
  scripts/validate-skills.py <skills_dir>  validate the given directory (for tests)
  scripts/validate-skills.py --summary [skills_dir]  print Markdown size tables

On problems, prints which file and field to stderr and exits with status 1.
The limits on name and description follow the Agent Skills spec (https://agentskills.io/specification).
"""

import os
import re
import stat
import sys
from html import escape
from urllib.parse import unquote

try:
    import yaml
except ImportError:
    print(
        "PyYAML not found. Run `uv run scripts/validate-skills.py` from the repository root.",
        file=sys.stderr,
    )
    sys.exit(2)

NAME_MAX = 64
DESCRIPTION_MAX = 1024
# Lowercase letters and digits joined by hyphens. No leading, trailing or consecutive hyphens
NAME_RE = re.compile(r"^[a-z0-9]+(-[a-z0-9]+)*$")

# Size budget of SKILL.md, because agents load the whole file into context and Codex inserts only its first 8,000 bytes.
# Bytes and lines stand in for tokens
SKILL_MAX_LINES = 200
SKILL_MAX_BYTES = 7000

# Files a first review-pr review reads through posting, relative to skills/. Update it when review-pr/SKILL.md
# changes what that path reads. Left out: worktrees.md (only for linked checkouts), monitoring.md (re-checks and
# lookups from an issue) and merging.md and merge-commands.md (after posting)
FIRST_REVIEW_FILES = [
    "review-pr/SKILL.md",
    "review-pr/references/review-guidelines.md",
    "review-pr/references/review-protocol.md",
    "review-pr/references/comment-format.md",
    "review-pr/references/github-commands.md",
]

# Groups of files, relative to skills/, that must stay byte-identical. Each skill is installed on its own,
# so a file used by several skills is copied into each of them.
# A group is skipped when none of its skills exists (e.g. a skills directory created by the tests)
SHARED_FILES = [
    ("author-pr/references/review-protocol.md", "review-pr/references/review-protocol.md"),
    (
        "author-pr/scripts/signature.sh",
        "review-pr/scripts/signature.sh",
        "orchestrate-issue/scripts/signature.sh",
        "create-issue/scripts/signature.sh",
        "investigate-issue/scripts/signature.sh",
        "review-issue/scripts/signature.sh",
        "discuss-issue/scripts/signature.sh",
    ),
    (
        "author-pr/scripts/ci_checks.sh",
        "review-pr/scripts/ci_checks.sh",
        "orchestrate-issue/scripts/ci_checks.sh",
    ),
    (
        "author-pr/scripts/worktree_guard.sh",
        "review-pr/scripts/worktree_guard.sh",
        "cleanup-local/scripts/worktree_guard.sh",
    ),
    ("orchestrate-issue/references/agent-cli.md", "discuss-issue/references/agent-cli.md"),
]

# Pick up references/... scripts/... assets/... in the body.
# Matches preceded by an ASCII letter, digit, dot, slash or hyphen (skills/x/scripts/..., .github/scripts/..., etc.)
# are not relative paths inside the skill, so they are skipped.
# Matches right after non-ASCII text such as Japanese should count, so the lookbehind uses ASCII, not \w
DIR_REF_RE = re.compile(r"(?<![A-Za-z0-9_./-])((?:references|scripts|assets)/[A-Za-z0-9._/-]*)")
# Markdown links [text](target) and images ![alt](target), with an optional title.
# The target is either <in angle brackets>, where spaces are allowed, or plain with balanced parentheses.
# CommonMark requires support for at least three levels of parentheses
_CHAR = r"(?:\\\S|[^\s()\\])"
_NESTED = _CHAR
for _ in range(3):
    _NESTED = rf"(?:{_CHAR}|\({_NESTED}*\))"
LINK_RE = re.compile(
    rf"\]\(\s*(?:<((?:\\.|[^<>\\\n])*)>|(?!<)({_NESTED}+))"
    r"""(?:\s+(?:"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|\((?:\\.|[^()\\])*\)))?\s*\)""",
    re.DOTALL,
)
# Backslash escapes of ASCII punctuation
ESCAPE_RE = re.compile(r"\\([!-/:-@\[-`{-~])")
URL_SCHEME_RE = re.compile(r"^[A-Za-z][A-Za-z0-9+.-]*:")
# Opening line of a fenced code block, after any blockquote and list markers
FENCE_RE = re.compile(r"^((?:[ \t]*(?:>|(?:[-*+]|\d+[.)])[ \t]))*)[ \t]*(`{3,}(?=[^`]*$)|~{3,})")
# Code span: closed by a backtick run of the same length, within one paragraph
CODE_SPAN_RE = re.compile(r"(?<![`\\])(`+)(?!`)(?:(?!\n[ \t]*\n).)+?(?<!`)\1(?!`)", re.DOTALL)


def split_frontmatter(text):
    """Return (frontmatter string, body), or None if the text does not start with a frontmatter"""
    lines = text.splitlines(keepends=True)
    if not lines or lines[0].rstrip("\r\n") != "---":
        return None
    for i in range(1, len(lines)):
        if lines[i].rstrip("\r\n") == "---":
            return "".join(lines[1:i]), "".join(lines[i + 1:])
    return None


def check_frontmatter(skill, rel, front, errors):
    try:
        data = yaml.safe_load(front)
    except yaml.YAMLError as e:
        errors.append(f"{rel}: cannot parse the frontmatter as YAML: {e}")
        return
    if not isinstance(data, dict):
        errors.append(f"{rel}: the frontmatter is not a mapping of keys and values")
        return

    if "name" not in data:
        errors.append(f"{rel}: name: missing")
    else:
        name = data["name"]
        if not isinstance(name, str):
            errors.append(f"{rel}: name: not a string: {name!r}")
        else:
            if not NAME_RE.fullmatch(name):
                errors.append(
                    f"{rel}: name: use only lowercase letters, digits and hyphens, with no leading, "
                    f"trailing or consecutive hyphens: {name!r}"
                )
            if len(name) > NAME_MAX:
                errors.append(f"{rel}: name: longer than {NAME_MAX} characters ({len(name)})")
            if name != skill:
                errors.append(f"{rel}: name: does not match the directory name {skill!r}: {name!r}")

    if "description" not in data:
        errors.append(f"{rel}: description: missing")
    else:
        desc = data["description"]
        if not isinstance(desc, str):
            errors.append(f"{rel}: description: not a string: {desc!r}")
        elif not desc.strip():
            errors.append(f"{rel}: description: empty")
        elif len(desc) > DESCRIPTION_MAX:
            errors.append(
                f"{rel}: description: longer than {DESCRIPTION_MAX} characters ({len(desc)})"
            )


def without_code(text):
    """Return the Markdown text without fenced code blocks and code spans.

    Indented code blocks stay, because telling them from list content needs a full Markdown parser.
    """
    kept = []
    fence = None
    quote_re = None
    for line in text.splitlines():
        if fence is not None:
            quote = quote_re.match(line)
            if quote:
                # Remove only the quote markers of the opening line. Any further ">" is part of the code
                closing = line[quote.end():].strip()
                if len(closing) >= len(fence) and not closing.strip(fence[0]):
                    fence = None
                continue
            # The blockquote around the fence ended, and the code block with it
            fence = None
        m = FENCE_RE.match(line)
        if m:
            fence = m.group(2)
            quote_re = re.compile(r"(?:[ \t]*>){%d}" % m.group(1).count(">"))
        # A blank line in place of the fence keeps a code span from reaching across the block
        kept.append("" if m else line)
    return CODE_SPAN_RE.sub("", "\n".join(kept))


def link_targets(text):
    """Return the relative targets of the Markdown links, without query and fragment"""
    found = []
    for m in LINK_RE.finditer(text):
        target = ESCAPE_RE.sub(r"\1", m.group(1) or m.group(2) or "")
        if URL_SCHEME_RE.match(target) or target.startswith(("#", "/")):
            continue
        target = unquote(re.split(r"[#?]", target, maxsplit=1)[0])
        if target:
            found.append(target)
    return found


def referenced_paths(body):
    """Return the relative paths inside the skill that the body references, in order of appearance, without duplicates"""
    found = []
    for m in DIR_REF_RE.finditer(body):
        # Do not include a trailing period in the path
        found.append(m.group(1).rstrip("."))
    found.extend(link_targets(body))
    return list(dict.fromkeys(found))


def is_inside(path, directory):
    return os.path.relpath(path, directory).split(os.sep)[0] != ".."


def check_paths(skill_dir, from_dir, rel, refs, errors):
    """Check that the paths, relative to from_dir, exist inside the skill directory"""
    for ref in refs:
        resolved = os.path.normpath(os.path.join(from_dir, ref))
        if not is_inside(resolved, skill_dir):
            errors.append(f"{rel}: reference {ref}: points outside the skill directory")
        elif not os.path.exists(resolved):
            errors.append(f"{rel}: reference {ref}: file not found")
        elif not is_inside(os.path.realpath(resolved), os.path.realpath(skill_dir)):
            errors.append(f"{rel}: reference {ref}: points outside the skill directory through a symlink")


def reference_files(skill_dir):
    found = []
    for root, dirs, files in os.walk(os.path.join(skill_dir, "references")):
        dirs.sort()
        found.extend(os.path.join(root, f) for f in sorted(files) if os.path.isfile(os.path.join(root, f)))
    return found


def check_reference_links(skills_dir, skill_dir, errors):
    for path in reference_files(skill_dir):
        if not path.endswith(".md"):
            continue
        with open(path, encoding="utf-8-sig") as fp:
            text = fp.read()
        rel = os.path.relpath(path, os.path.dirname(skills_dir))
        targets = dict.fromkeys(link_targets(without_code(text)))
        check_paths(skill_dir, os.path.dirname(path), rel, targets, errors)


def size_violations(size, lines):
    errors = []
    if lines > SKILL_MAX_LINES:
        errors.append(f"longer than {SKILL_MAX_LINES} lines ({lines})")
    if size > SKILL_MAX_BYTES:
        errors.append(f"larger than {SKILL_MAX_BYTES} bytes ({size})")
    return errors


def check_shared_files(skills_dir, errors):
    base = os.path.dirname(skills_dir)
    for group in SHARED_FILES:
        if not any(os.path.isdir(os.path.join(skills_dir, f.split("/")[0])) for f in group):
            continue
        contents = {}
        for f in group:
            path = os.path.join(skills_dir, f)
            rel = os.path.relpath(path, base)
            if not os.path.isfile(path):
                errors.append(f"{rel}: shared file not found")
                continue
            with open(path, "rb") as fp:
                contents[rel] = fp.read()
        rels = list(contents)
        for rel in rels[1:]:
            if contents[rel] != contents[rels[0]]:
                errors.append(f"{rels[0]} and {rel}: shared files differ (they must be byte-identical)")


def check_scripts(skills_dir, skill_dir, errors):
    scripts_dir = os.path.join(skill_dir, "scripts")
    for root, dirs, files in os.walk(scripts_dir):
        dirs.sort()
        for f in sorted(files):
            path = os.path.join(root, f)
            if not os.path.isfile(path):
                continue
            if not os.stat(path).st_mode & stat.S_IXUSR:
                rel = os.path.relpath(path, os.path.dirname(skills_dir))
                errors.append(f"{rel}: not executable")


def skill_names(skills_dir):
    return sorted(
        d for d in os.listdir(skills_dir)
        if not d.startswith(".") and os.path.isdir(os.path.join(skills_dir, d))
    )


def print_size_summary(skills_dir):
    print("These are file sizes, not what an agent actually reads in a run.")
    print()
    print("| Skill | SKILL.md bytes | Bytes left | Lines | references/ bytes |")
    print("| --- | ---: | ---: | ---: | ---: |")
    for skill in skill_names(skills_dir):
        path = os.path.join(skills_dir, skill, "SKILL.md")
        name = escape(skill).replace("|", "&#124;").replace("\r", "&#13;").replace("\n", "&#10;")
        references = sum(os.path.getsize(f) for f in reference_files(os.path.join(skills_dir, skill)))
        if not os.path.isfile(path):
            print(f"| {name} (missing SKILL.md) | — | — | — | {references:,} |")
            continue
        with open(path, "rb") as fp:
            data = fp.read()
        size = len(data)
        lines = data.count(b"\n")
        validation_lines = len(data.splitlines())
        mark = " **Over limit**" if size_violations(size, validation_lines) else ""
        line_count = f"{lines:,} / {SKILL_MAX_LINES:,}"
        # wc -l counts newline bytes, but validation also counts a final unterminated line.
        if lines <= SKILL_MAX_LINES < validation_lines:
            line_count += f" ({validation_lines:,} counted by validation)"
        print(
            f"| {name}{mark} | {size:,} / {SKILL_MAX_BYTES:,} | {SKILL_MAX_BYTES - size:,} | {line_count} "
            f"| {references:,} |"
        )
    if os.path.isdir(os.path.join(skills_dir, "review-pr")):
        print_first_review_estimate(skills_dir)


def print_first_review_estimate(skills_dir):
    print()
    print("Estimate for a first `review-pr` review through posting, if each file is read once in full:")
    print()
    print("| File | Bytes |")
    print("| --- | ---: |")
    total = 0
    for f in FIRST_REVIEW_FILES:
        path = os.path.join(skills_dir, f)
        if not os.path.isfile(path):
            print(f"| {f} (missing) | — |")
            continue
        size = os.path.getsize(path)
        total += size
        print(f"| {f} | {size:,} |")
    print(f"| **Total** | {total:,} |")


def validate(skills_dir):
    errors = []
    skills = skill_names(skills_dir)
    if not skills:
        errors.append(f"{skills_dir}: no skill directories")
    base = os.path.dirname(skills_dir)
    for skill in skills:
        skill_dir = os.path.join(skills_dir, skill)
        path = os.path.join(skill_dir, "SKILL.md")
        rel = os.path.relpath(path, base)
        if not os.path.isfile(path):
            errors.append(f"{rel}: not found")
            continue
        with open(path, "rb") as fp:
            data = fp.read()
        errors.extend(f"{rel}: {error}" for error in size_violations(len(data), len(data.splitlines())))
        parts = split_frontmatter(data.decode("utf-8-sig"))
        if parts is None:
            errors.append(f"{rel}: does not start with a YAML frontmatter enclosed in '---'")
        else:
            front, body = parts
            check_frontmatter(skill, rel, front, errors)
            check_paths(skill_dir, skill_dir, rel, referenced_paths(body), errors)
        check_reference_links(skills_dir, skill_dir, errors)
        check_scripts(skills_dir, skill_dir, errors)
    check_shared_files(skills_dir, errors)
    return skills, errors


def main(argv):
    summary = "--summary" in argv[1:]
    args = [arg for arg in argv[1:] if arg != "--summary"]
    if len(args) > 1:
        option = " [--summary]" if summary else ""
        print(f"usage: {argv[0]}{option} [skills_dir]", file=sys.stderr)
        return 1
    if args:
        skills_dir = args[0]
    else:
        skills_dir = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "skills")
    skills_dir = os.path.normpath(os.path.abspath(skills_dir))
    if not os.path.isdir(skills_dir):
        print(f"{skills_dir}: directory not found", file=sys.stderr)
        return 1

    if summary:
        print_size_summary(skills_dir)
        return 0

    skills, errors = validate(skills_dir)
    for e in errors:
        print(e, file=sys.stderr)
    if errors:
        print(f"{len(errors)} problem(s) found", file=sys.stderr)
        return 1
    print(f"{len(skills)} skills ok: {', '.join(skills)}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
