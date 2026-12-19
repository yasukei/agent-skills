#!/usr/bin/env bash
set -euo pipefail
check="$(cd "$(dirname "$0")/.." && pwd)/skills/check-agent-skills/scripts/check.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
# Keep the real clone and diff operations offline.
export GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_ALLOW_PROTOCOL=file
git config --global "url.file://$tmp/source.insteadOf" https://github.com/yasukei/agent-skills.git
git init -q -b latest source
mkdir -p source/skills/example/scripts
touch source/plugin.json source/skills/example/{SKILL.md,old}
echo original > source/skills/example/scripts/run.sh
chmod +x source/skills/example/scripts/run.sh
git -C source add .
git -C source -c user.name=test -c user.email=test@example.org commit -qm snapshot
mkdir "loaded copy"
cp -R source/{plugin.json,skills} "loaded copy/"
loaded="$tmp/loaded copy"
echo unrelated > "$loaded/README.md"
bash "$check" "$loaded" > result
grep -F "$(git -C source rev-parse HEAD)" result
grep -x MATCH result

cd "$loaded/skills/example"
echo modified > SKILL.md
chmod -x scripts/run.sh
rm old
touch new
cd "$tmp"
status=0
bash "$check" "$loaded" > result || status=$?
[[ $status == 1 ]]
grep -x DIFFERENT result
grep -E '^M[[:space:]].*/SKILL.md$' result
grep -E '^M[[:space:]].*/run.sh$' result
grep -E '^A[[:space:]].*/new$' result
grep -E '^D[[:space:]].*/old$' result

# Simulate an installation checked out with Git for Windows line endings.
git config --global core.autocrlf true
git clone -q source installed
grep -Fqx $'original\r' installed/skills/example/scripts/run.sh
bash "$check" "$tmp/installed" > result
grep -x MATCH result

mv source offline
if bash "$check" "$loaded" > result 2>&1; then exit 1; fi
if grep -Ex 'MATCH|DIFFERENT' result; then exit 1; fi
