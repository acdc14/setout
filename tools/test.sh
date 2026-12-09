#!/usr/bin/env bash
# End-to-end test of the release tooling, on a copy of the working tree (uncommitted changes included):
# builds two test releases, starts a project from the first, updates it to the second, rolls it
# back, and runs the project's check (needs Docker). Usage: tools/test.sh
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
g() { git -c user.name=setout-test -c user.email=test@example.invalid "$@"; }
step() { echo "== $*"; }
fail() { echo "test: FAIL: $*" >&2; exit 1; }

step "copy of the working tree"
mkdir "$work/repo"
git ls-files -co --exclude-standard -z | while IFS= read -r -d '' f; do
  [ -e "$f" ] && cp --parents -p -- "$f" "$work/repo/"
done
cd "$work/repo"
g init -q -b main
sed -i '0,/^## v/s//## v9.9.0 (test)\n\n- Test release.\n\n## v/' CHANGELOG.md
g add -A && g -c core.hooksPath=/dev/null commit -qm base

step "release v9.9.0"
SETOUT_REPO=test/setout tools/release.sh v9.9.0 2>/dev/null

step "release v9.9.1: one rule changed, one rule dropped"
sed -i '0,/^## v/s//## v9.9.1 (test)\n\n- Test update.\n\n## v/' CHANGELOG.md
echo "Test line." >> method/rules/core.md
g rm -q method/rules/release.md
g -c core.hooksPath=/dev/null commit -qam update
SETOUT_REPO=test/setout tools/release.sh v9.9.1 2>/dev/null

step "new project from v9.9.0, initial commit through the hook"
cp -r dist/setout-v9.9.0 "$work/project"
cd "$work/project"
g init -q -b main
git config core.hooksPath .setout/hooks
g add -A && g commit -qm "chore: initial"
.setout/sync.sh verify

step "apply refuses main"
if .setout/sync.sh apply "$work/repo/dist/setout-v9.9.1" 2>/dev/null; then fail "apply ran on main"; fi

step "update to v9.9.1"
git switch -qc sync-v9.9.1
out=$(.setout/sync.sh apply "$work/repo/dist/setout-v9.9.1.tar.gz")
grep -qx -- "- Test update." <<< "$out" || fail "update notes missing"
grep -qx "Test line." .setout/method/rules/core.md || fail "changed rule not replaced"
[ ! -e .setout/method/rules/release.md ] || fail "dropped rule still there"
[ "$(stat -c %a .setout/templates/tools/check.sh)" = 644 ] || fail "seed copy made executable"
git add -A
.setout/sync.sh verify
g commit -qm "chore: update Setout v9.9.1"

step "roll back to v9.9.0"
git switch -qc sync-v9.9.0
out=$(.setout/sync.sh apply "$work/repo/dist/setout-v9.9.0")
grep -qx -- "- Test update." <<< "$out" || fail "rolled-back notes missing"
! grep -qx "Test line." .setout/method/rules/core.md || fail "changed rule not restored"
[ -e .setout/method/rules/release.md ] || fail "dropped rule not restored"
git add -A
.setout/sync.sh verify

step "edited managed file fails verify"
echo x >> .setout/README.md
if .setout/sync.sh verify 2>/dev/null; then fail "verify missed an edit"; fi
git checkout -q -- .setout/README.md

step "project check"
.setout/run-check.sh

echo "test: OK"
