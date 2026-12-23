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
  [ -e "$f" ] && cp --parents -p -- "$f" "$work/repo/" && printf '%s\0' "$f"
done > "$work/files"
cd "$work/repo"
g init -q -b main
xargs -0 git add -f -- < "$work/files" # also files a nested .gitignore matches, as in the real repo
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
[ -e .setout/templates/.setout/profile.md ] || fail "release lacks the profile template"
for f in .github/workflows/*; do
  [[ ${f##*/} == setout-* ]] || fail "managed workflow without the setout- prefix: $f"
done
grep -qF "timeout-minutes: \${{ fromJSON(vars.SETOUT_CHECK_TIMEOUT || '20') }}" .github/workflows/setout-check.yml ||
  fail "the check's time limit can't be set per project"
[ -e .setout/LICENSE ] && [ -e .setout/NOTICE ] || fail "release lacks LICENSE or NOTICE"
[ ! -e .setout/templates/.gitignore ] && [ -e .setout/templates/gitignore ] || fail "pristine .gitignore copy not dotless"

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

step "the project's own hooks run after Setout's"
g commit -qm "chore: roll back"
mkdir -p .own/_
cat > .own/_/pre-commit <<'HOOK'
#!/bin/sh
hook=${0##*/}
echo "$hook $*" >> "$HOOK_LOG"
[ "$hook" != pre-push ] || cat >> "$HOOK_LOG"
[ "${HOOK_FAIL:-}" != "$hook" ]
HOOK
cp .own/_/pre-commit .own/_/commit-msg
cp .own/_/pre-commit .own/_/pre-push
chmod +x .own/_/*
export HOOK_LOG="$work/hook-log"
g commit -q --allow-empty -m "chore: no project hooks set"
[ ! -e "$HOOK_LOG" ] || fail "ran hooks the project didn't set"
! .setout/sync.sh hooks .setout/hooks 2>/dev/null || fail "took Setout's hooks as the project's"
.setout/sync.sh hooks .own/_
g add -A && g commit -qm "chore: own hooks"
grep -q "^pre-commit" "$HOOK_LOG" || fail "project pre-commit didn't run"
grep -q "^commit-msg .*COMMIT_EDITMSG" "$HOOK_LOG" || fail "project commit-msg didn't get git's arguments"
! HOOK_FAIL=pre-commit g commit -q --allow-empty -m x 2>/dev/null || fail "project pre-commit didn't block"
! HOOK_FAIL=commit-msg g commit -q --allow-empty -m x 2>/dev/null || fail "project commit-msg didn't block"
git init -q --bare "$work/remote.git"
git push -q "$work/remote.git" HEAD:refs/heads/topic
grep -q "^HEAD .* refs/heads/topic " "$HOOK_LOG" || fail "project pre-push didn't get git's input"
! HOOK_FAIL=pre-push git push -q "$work/remote.git" HEAD:refs/heads/topic2 2>/dev/null || fail "project pre-push didn't block"
: > "$HOOK_LOG"
! git push -q "$work/remote.git" HEAD:refs/heads/main 2>/dev/null || fail "pushed to main"
[ ! -s "$HOOK_LOG" ] || fail "project pre-push ran on a rejected push"
cp .own/_/commit-msg .git/hooks/ && .setout/sync.sh hooks .git/hooks
g commit -q --allow-empty -m "chore: hooks in .git/hooks"
grep -q "^commit-msg" "$HOOK_LOG" || fail "hooks in .git/hooks didn't run"
.setout/sync.sh hooks none
! grep -q "^hooks " .setout/setout.lock || fail "hooks none left the setting"
rm -rf .own && g commit -qam "chore: no own hooks"

step "default branch with another name"
cp -r "$work/project" "$work/trunk"
cd "$work/trunk"
! .setout/sync.sh branch 'a b' 2>/dev/null || fail "took an invalid branch name"
.setout/sync.sh branch v1
.setout/sync.sh branch release/1.0
grep -qxF '    branches: ["release/1.0"]' .github/workflows/setout-check.yml || fail "branch with a slash not written"
.setout/sync.sh branch trunk
g commit -qam "chore: default branch" && git branch -q trunk
on_trunk() { grep -qxF '    branches: ["trunk"]' .github/workflows/setout-check.yml && grep -qxF '    branches: ["trunk"]' .github/workflows/setout-e2e.yml; }
on_trunk || fail "workflows don't run on the default branch"
.setout/sync.sh verify
push() { echo "refs/heads/x 1 refs/heads/$1 0" | .setout/hooks/pre-push 2>/dev/null; }
! push trunk || fail "pre-push let a push to the default branch through"
push main || fail "pre-push rejected a branch that isn't the default"
git switch -q trunk
! .setout/sync.sh apply "$work/repo/dist/setout-v9.9.1" 2>/dev/null || fail "apply ran on the default branch"
git switch -qc sync-trunk
.setout/sync.sh apply "$work/repo/dist/setout-v9.9.1" >/dev/null
on_trunk || fail "update lost the default branch in the workflows"
[ "$(grep -cxE 'branch trunk|updates off' .setout/setout.lock)" = 2 ] || fail "update lost the project's settings"
.setout/sync.sh verify
.setout/sync.sh branch main
cmp .github/workflows/setout-check.yml "$work/repo/dist/setout-v9.9.1/.github/workflows/setout-check.yml" || fail "back on main, the workflow isn't the released one"
.setout/sync.sh verify
cd "$work/project"
push() { echo "refs/heads/x 1 refs/heads/$1 0" | .setout/hooks/pre-push 2>/dev/null; }
! push main || fail "pre-push let a push to main through"

step "edited managed file fails verify"
echo x >> .setout/README.md
if .setout/sync.sh verify 2>/dev/null; then fail "verify missed an edit"; fi
git checkout -q -- .setout/README.md

step "release notice: silent while off, --now checks anyway"
mkdir -p "$work/bin" && printf '#!/bin/sh\necho v99.0.0\n' > "$work/bin/gh" && chmod +x "$work/bin/gh"
[ -z "$(PATH="$work/bin:$PATH" .setout/sync.sh check)" ] || fail "check spoke with updates off"
PATH="$work/bin:$PATH" .setout/sync.sh check --now | grep -q "v99.0.0 available" || fail "check --now missed a newer release"

step "auto-merge refuses unless nothing waits on the owner"
# A fake gh that runs the script's own --jq filters on made-up answers.
cat > "$work/bin/gh" <<'GH'
#!/bin/bash
filter=${*: -1}
run() { if command -v jq >/dev/null; then jq -r "$filter"; else docker run --rm -i ghcr.io/jqlang/jq:1.7.1 -r "$filter"; fi; }
case "$1 $2" in
  "pr view")
    labels=$(printf '{"name":"%s"},' ${LABELS:-spec-approved})
    run <<< "{\"state\":\"OPEN\",\"isDraft\":${DRAFT:-false},\"headRefName\":\"${BRANCH:-005-thing}\",\"headRefOid\":\"abc123\",\"baseRefName\":\"main\",
      \"mergeStateStatus\":\"${STATE:-CLEAN}\",\"labels\":[${labels%,}],\"statusCheckRollup\":[${CHECKS-$OK}]}" ;;
  "api "*/commits/abc123/check-runs*) run <<< "{\"check_runs\":[${E2E:-}]}" ;;
  "api "*/variables/SETOUT_E2E) [ -n "${MODE:-}" ] || { echo '{"message":"Not Found"}'; exit 1; }; run <<< "{\"value\":\"$MODE\"}" ;;
  "api "*/contents/*ref=main) [ -n "${MERGED:-}" ] ;;
  "api -H") case $4 in
    */contents/docs/changes/archive/005-thing.md?ref=abc123) [ -n "${SPEC:-}" ] && printf '%s\n\nGoal: x\n' "$SPEC" ;;
    *) exit 1 ;;
  esac ;;
  "pr merge") echo "gh $*" ;;
  *) exit 1 ;;
esac
GH
ck() { # <workflow> <name> <conclusion, or empty while it runs> <minute>: a check in the PR's list
  printf '{"__typename":"CheckRun","workflowName":"%s","name":"%s","status":"%s","conclusion":"%s","startedAt":"2026-01-01T00:%s:00Z"}' \
    "$1" "$2" "$([ -n "$3" ] && echo COMPLETED || echo IN_PROGRESS)" "$3" "$4"
}
er() { # <id> <conclusion, or empty while it runs>: an E2E run on the commit
  printf '{"id":%s,"app":{"slug":"github-actions"},"status":"%s","conclusion":%s}' \
    "$1" "$([ -n "$2" ] && echo completed || echo in_progress)" "$([ -n "$2" ] && echo "\"$2\"" || echo null)"
}
OK="$(ck check check SUCCESS 01),$(ck approval approval SUCCESS 01)"
export OK
mm() { PATH="$work/bin:$PATH" .setout/merge.sh 7 squash 2>/dev/null; }
out=$(mm || true)
grep -q "pr merge 7 --squash --match-head-commit abc123" <<< "$out" || fail "ready PR not merged"
! LABELS="spec-approved visual-review" mm >/dev/null || fail "merged without visual-ok"
LABELS="visual-review visual-ok" mm >/dev/null || fail "visual-ok PR not merged"
! LABELS="needs-owner" mm >/dev/null || fail "merged a PR waiting on the owner"
! CHECKS="" mm >/dev/null || fail "merged without checks"
! CHECKS="$(ck check check FAILURE 01)" mm >/dev/null || fail "merged with a failed check"
! CHECKS="$(ck check check "" 01)" mm >/dev/null || fail "merged with a check running"
CHECKS="$(ck check check SUCCESS 01),$(ck approval approval CANCELLED 01),$(ck approval approval SUCCESS 02)" STATE=UNSTABLE mm >/dev/null || fail "an old cancelled run blocked the merge"
! CHECKS="$OK,$(ck check check CANCELLED 02)" mm >/dev/null || fail "merged with the last run cancelled"
! CHECKS="$(ck approval approval SUCCESS 01),$(ck check check FAILURE 01),$(ck check check SKIPPED 02)" mm >/dev/null || fail "a skipped run hid a failure"
! CHECKS="$(ck check check SKIPPED 01),$(ck approval approval SUCCESS 01)" mm >/dev/null || fail "merged with the check only skipped"
! CHECKS="$(ck check check SUCCESS 01),$(ck approval approval SKIPPED 01)" mm >/dev/null || fail "merged with the approval only skipped"
CHECKS="$(ck check check SKIPPED 01),$OK" mm >/dev/null || fail "a run skipped on the draft blocked the merge"
! CHECKS="$OK,$(ck one test FAILURE 01),$(ck two test SUCCESS 02)" mm >/dev/null || fail "another workflow's check hid a failure"
CHECKS="$OK,{\"__typename\":\"StatusContext\",\"context\":\"ext\",\"state\":\"SUCCESS\",\"startedAt\":\"2026-01-01T00:01:00Z\"}" mm >/dev/null || fail "passed commit status blocked the merge"
! CHECKS="$OK,{\"__typename\":\"StatusContext\",\"context\":\"ext\",\"state\":\"PENDING\",\"startedAt\":\"2026-01-01T00:01:00Z\"}" mm >/dev/null || fail "merged with a commit status pending"
for state in BLOCKED DIRTY BEHIND; do ! STATE=$state mm >/dev/null || fail "merged a PR that is $state"; done
E2E="$(er 1 skipped)" mm >/dev/null || fail "skipped E2E blocked a PR without the label"
! LABELS="spec-approved e2e" mm >/dev/null || fail "merged with the label e2e and no E2E"
! LABELS="spec-approved e2e" E2E="$(er 1 skipped)" mm >/dev/null || fail "merged with the label e2e and the E2E skipped"
LABELS="spec-approved e2e" E2E="$(er 1 skipped)" MODE=local mm >/dev/null || fail "local E2E blocked the merge"
! LABELS="spec-approved e2e" E2E="$(er 1 cancelled),$(er 2 skipped)" mm >/dev/null || fail "merged with the E2E cancelled"
! LABELS="spec-approved e2e" E2E="$(er 1 failure),$(er 2 skipped)" mm >/dev/null || fail "a skipped E2E hid a failed one"
! LABELS="spec-approved e2e" E2E="$(er 1 success),$(er 2 "")" mm >/dev/null || fail "merged with the E2E running"
# Started by hand: passed on the commit, while the PR still lists the cancelled one.
LABELS="spec-approved e2e" E2E="$(er 1 cancelled),$(er 2 skipped),$(er 3 success)" STATE=UNSTABLE \
  CHECKS="$OK,$(ck e2e e2e CANCELLED 01),$(ck e2e e2e SKIPPED 02)" mm >/dev/null || fail "E2E started by hand not accepted"
touch tools/e2e.sh
release="# 005 Second version · release · S"
! SPEC="$release" mm >/dev/null || fail "merged a release without its E2E"
! SPEC="$release" E2E="$(er 1 skipped)" mm >/dev/null || fail "merged a release with the E2E skipped"
SPEC="$release" E2E="$(er 1 success)" mm >/dev/null || fail "release with its E2E passed not merged"
SPEC="$release" MODE=local mm >/dev/null || fail "local E2E blocked a release"
SPEC="$release" MERGED=1 mm >/dev/null || fail "asked the E2E for the results of a merged release"
SPEC="# 005 Release notes page · docs · S" mm >/dev/null || fail "asked the E2E for a change that isn't a release"
! mm >/dev/null || fail "merged a change whose spec can't be read"
rm tools/e2e.sh
SPEC="$release" mm >/dev/null || fail "asked the E2E in a project without it"
BRANCH=1000-thing mm >/dev/null || fail "change past 999 not merged"
! BRANCH=0100-thing mm >/dev/null || fail "merged a number with an extra zero"
! DRAFT=true mm >/dev/null || fail "merged a draft"
! BRANCH=000-roadmap mm >/dev/null || fail "merged the roadmap PR"
! BRANCH=specs-topic mm >/dev/null || fail "merged a specs PR"
! BRANCH=sync-v9.9.2 mm >/dev/null || fail "merged a Setout update"

step "approval check"
git switch -q main
mkdir -p docs
printf '| # | Change | Depends on | Size | Status |\n|---|---|---|---|---|\n| 001 | Setup | - | S | approved |\n| 002 | Next | 001 | S | needs-approval |\n| 1000 | Late | 001 | S | approved |\n| 1001 | Later | 1000 | S | needs-approval |\n' > docs/roadmap.md
mkdir -p docs/changes/archive && touch docs/changes/001-setup.md docs/changes/002-next.md docs/changes/1000-late.md docs/changes/1001-later.md docs/changes/archive/008-old.md
g add docs && g commit -qm "docs: roadmap"
base=$(git rev-parse HEAD)
pr() { # <branch> <labels> <file to change> [<other open branches>]: run approval.sh on a fresh branch from main
  git switch -q -c "$1" main && echo x > "$3" && g add "$3" && g -c core.hooksPath=/dev/null commit -qm "$1"
  .setout/approval.sh "$base" "$2" "$1" "${4:-}" >/dev/null 2>&1; local rc=$?
  git switch -q main; return "$rc"
}
pr 001-setup "" app.txt || fail "change approved in the roadmap was refused"
! pr 002-next "" app.txt || fail "change pending approval passed"
pr 008-old "" app.txt || fail "done change was refused"
pr 004-labeled "spec-approved" app.txt || fail "labeled change was refused"
! pr 008-other "spec-approved" app.txt || fail "number of an archived change was reused"
! pr 002-other "" docs/other.md || fail "number of a change file on main was reused"
! pr 005-mine "spec-approved" app.txt "005-theirs" || fail "number of another open PR was reused"
pr 006-mine "spec-approved" app.txt "006-mine 007-other" || fail "own branch counted as a clash"
pr 1000-late "" app.txt "100-early" || fail "change past 999 approved in the roadmap was refused"
! pr 1001-later "" app.txt || fail "change past 999 pending approval passed"
! pr 1000-other "spec-approved" app.txt || fail "number past 999 of a change file on main was reused"
! pr 1002-mine "spec-approved" app.txt "1002-theirs" || fail "number past 999 of another open PR was reused"
pr 100-early "spec-approved" app.txt "1000-late" || fail "100 clashed with 1000"
! pr feature-x "" app.txt || fail "branch without a change number passed"
pr sync-v9.9.2 "sync" app.txt || fail "sync PR was refused"
pr 003-spec "" docs/changes.md || fail "docs-only PR was refused"

step "status: the roadmap has only what isn't done"
mkdir -p "$work/status/.setout" "$work/status/docs/changes/archive"
cp .setout/status.sh "$work/status/.setout/"
(
  cd "$work/status"
  st() { .setout/status.sh "$@" 2>&1; }
  row() { printf '| %s | %s | %s | S | %s |\n' "$@"; }
  table() { printf '# Roadmap\n\n| # | Change | Depends on | Size | Status |\n|---|---|---|---|---|\n'; }
  st check >/dev/null || fail "check failed in a project with no roadmap yet"
  touch docs/changes/archive/{001-setup,002-login,1000-late}.md docs/changes/{003-next,004-after,006-draft,007-now}.md
  { table; row 001 Setup – "done"; row 002 Login 001 "done"; row 1000 Late 001 "done"; row 005 Lost 001 "done"
    row 003 Next "001–002, 1000" approved; row 004 After "001–003" approved; row 006 Draft - draft; row 007 Now 001 building
    printf '\n## v0.1.0 (beta)\n001–002, 1000\n\n## v1.0 notes\nKeep 001 in mind.\n\n## Ideas\n- one: idea (from 001)\n\n<!--\nrule\n-->\n'
  } > docs/roadmap.md
  ! st check >/dev/null || fail "check passed with rows of done changes"
  ! st migrate >/dev/null || fail "migrate didn't report a done change with no archived spec"
  ! grep -qE '^\| (001|002|1000) ' docs/roadmap.md || fail "migrate kept the row of an archived change"
  [ "$(grep -cE '^\| (003|004|005|006|007) ' docs/roadmap.md)" = 5 ] || fail "migrate deleted a row it shouldn't"
  ! grep -q '^## v0.1.0' docs/roadmap.md || fail "migrate kept a version's list"
  [ "$(grep -cE '^(Keep 001 in mind|- one: idea|rule)' docs/roadmap.md)" = 3 ] || fail "migrate deleted text"
  ! st check >/dev/null || fail "check passed with a done change not archived"
  touch docs/changes/archive/005-lost.md
  st migrate >/dev/null || fail "migrate failed with every spec archived"
  st check >/dev/null || fail "check failed after migrating"
  cp docs/roadmap.md good; st migrate >/dev/null; cmp good docs/roadmap.md || fail "a second migrate changed something"
  out=$(st)
  grep -A1 '^Ready to build' <<< "$out" | grep -qx '  003 Next' || fail "change with its dependencies done not ready"
  grep -qx '  004 After · approved, after 003' <<< "$out" || fail "pending dependency not shown"
  [ "$(grep -cxE '  (007 Now · building|006 Draft · draft)' <<< "$out")" = 2 ] || fail "summary misses a change"
  [ "$(st 1; st 1000; st 003)" = "$(printf '%s\n' "001 done · docs/changes/archive/001-setup.md" "1000 done · docs/changes/archive/1000-late.md" \
    "003 approved · Next · docs/changes/003-next.md")" ] || fail "wrong status for one change"
  ! st 999 >/dev/null || fail "unknown change has a status"
  broken() { ! st check >/dev/null || fail "check passed with $1"; cp good docs/roadmap.md; }
  sed -i '/^| 003 /d' docs/roadmap.md; broken "a spec with no row"
  sed -i 's/^| 003 .*/&\n| 009 | Ghost | - | S | draft |/' docs/roadmap.md; broken "a row with no spec"
  sed -i 's/^| 003 .*/&\n&/' docs/roadmap.md; broken "a row twice"
  sed -i 's/| building |/| buidling |/' docs/roadmap.md; broken "an unknown status"
  touch docs/changes/003-twin.md; broken "two specs with one number"
)

step "approval workflow: the PR's labels as they are now"
! grep -q '^ *concurrency:' .github/workflows/setout-approval.yml || fail "approval runs can cancel each other"
sed '1,/^        run: |$/d; s/^          //' .github/workflows/setout-approval.yml > "$work/approval-run.sh"
cat > "$work/bin/gh" <<'GH'
#!/bin/bash
case "$1 $2" in
  "pr view") [ -z "${DOWN:-}" ] && echo "${LABELS:-}" ;;
  "pr list") ;;
  *) exit 1 ;;
esac
GH
ar() { BASE=$base BRANCH=004-labeled PR=7 REPO=test/x PATH="$work/bin:$PATH" bash -e "$work/approval-run.sh" >/dev/null 2>&1; }
git switch -q 004-labeled
LABELS="ui spec-approved ops" ar || fail "approval didn't see the PR's current labels"
! LABELS="ui ops" ar || fail "approval passed without spec-approved"
! LABELS="spec-approved" DOWN=1 ar || fail "approval passed without reading the labels"
git switch -q main

step "project check, and the Compose network it leaves"
project=$(docker compose config | sed -n 's/^name: //p')
networks() { docker network ls -q --filter "label=com.docker.compose.project=$project"; }
.setout/run-check.sh
[ -z "$(networks)" ] || fail "the check left its Compose network"
docker compose run -d --name "$project-busy-$$" app sleep 300 >/dev/null 2>&1
.setout/run-check.sh >/dev/null 2>&1 || busy_failed=1
kept=$(networks)
docker rm -f "$project-busy-$$" >/dev/null
[ -z "${busy_failed:-}" ] || fail "the check failed next to a running container"
[ -n "$kept" ] || fail "the check removed the network of a running container"

step "docs-only PR skips tools/check.sh, a code PR doesn't"
git switch -q 003-spec
out=$(.setout/run-check.sh --base "$base") || fail "docs-only check failed"
grep -q "tools/check.sh skipped" <<< "$out" || fail "docs-only PR ran tools/check.sh"
git switch -q 001-setup
out=$(.setout/run-check.sh --base "$base") || fail "code PR check failed"
grep -qx "== tools/check.sh" <<< "$out" || fail "code PR skipped tools/check.sh"
git switch -q main

step "check in its own container, next to a compose.yaml without an app service"
git switch -q -c own-check
mv Dockerfile Dockerfile.check
printf 'services:\n  check:\n    build:\n      context: .\n      dockerfile: Dockerfile.check\n    volumes:\n      - .:/app\n' > compose.check.yaml
printf 'services:\n  web:\n    image: example.invalid/none\n' > compose.yaml
out=$(.setout/run-check.sh 2>&1) || fail "check failed in its own container: $out"
grep -qx "RUN-CHECK OK" <<< "$out" || fail "check didn't finish in its own container"
out=$(.setout/run-check.sh --base "$base" 2>&1) || fail "check with a base failed in its own container"

echo "test: OK"
