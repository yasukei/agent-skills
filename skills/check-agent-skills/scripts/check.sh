#!/usr/bin/env bash
# Compare a session's plugin against a fresh snapshot, independent of the caller's checkout.
set -euo pipefail

if [[ $# != 1 || ! -d "$1/skills" || ( ! -f "$1/plugin.json" && ! -f "$1/.claude-plugin/plugin.json" ) ]]; then
  echo "Expected the loaded agent-skills plugin root with a manifest and skills directory" >&2
  exit 2
fi
loaded=$(cd "$1" && pwd -P)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export GIT_TERMINAL_PROMPT=0
# Use the same line-ending settings as a local Git installation of the plugin.
git clone --quiet --depth 1 --no-tags \
  https://github.com/yasukei/agent-skills.git "$tmp/upstream"
revision=$(git -C "$tmp/upstream" rev-parse HEAD)
printf 'Loaded: %s\nUpstream: https://github.com/yasukei/agent-skills/tree/%s/skills\n' "$loaded" "$revision"

# Compare from upstream to loaded, so A means extra locally and D means missing.
cd "$tmp/upstream"
if git diff --no-index --no-ext-diff --no-textconv --no-renames --name-status -- skills "$loaded/skills"; then
  echo MATCH
else
  status=$?
  if [[ $status == 1 ]]; then
    echo DIFFERENT
  fi
  exit "$status"
fi
