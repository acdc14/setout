# Plan: adopting existing projects

Status: phase 1 merged (#33 to #36), not released. Planned for the next two minors (decision 10); version numbers are assigned when a release is cut.

## Goal

A project that already has code, history and a GitHub repo starts using Setout through one PR its owner merges. Nothing of the project is overwritten, and no product code changes in that PR.

Not in scope: hosts other than GitHub (`host-neutral.md`, its own plan), projects whose tests need macOS or native Windows, an audit of the existing code, more than one Setout per repo (a monorepo gets one, at its root).

## What blocks it today

| Where | Problem |
|---|---|
| Install | Init wants a folder that isn't a git repo; `sync.sh apply` wants an existing `.setout/setout.lock`. |
| Files | The project may have its own `CLAUDE.md`, `.gitignore`, `Dockerfile`, `compose.yaml`, `.claude/settings.json`, and workflows named `check.yml` or `e2e.yml`. |
| Check | Runs in the compose service `app`, and gitleaks reads the whole history: one old secret blocks every commit. |
| Hooks | `core.hooksPath` holds one folder: setting Setout's turns the project's hooks off without a word. |
| Branch | `main` is fixed in `pre-push`, `sync.sh`, the `check` and `e2e` workflows and the permissions. With `master`, direct pushes pass and CI doesn't run on the branch. |
| Numbers | Branches named after issues (`1234-fix-login`) look like changes: numbering jumps, duplicates are reported that aren't. |
| Labels | Init deletes GitHub's default labels; an existing `sync` label would skip the approval. |

## Decisions (owner, 2026-12-18)

1. **Existing code is accepted as is.** Only new changes follow the method. Serious problems seen while adopting become proposed changes.
2. **Old PRs don't count.** Adoption records the last existing PR number; PRs up to it are ignored for numbering, duplicates and auto-merge, and those still open need no spec: they finish as they started. Changes start at `001`.
3. **Files.** Project-owned files are never overwritten: Claude proposes the missing lines in the adoption PR. Setout's workflows are renamed, in every project, to `setout-check.yml`, `setout-e2e.yml` and `setout-approval.yml`. Job names stay (`check`, `e2e`, `approval`), so branch protection keeps working; an existing job with one of those names stops the pre-check, which proposes renaming it.
4. **The check has its own container.** Adoption adds `Dockerfile.check` and `compose.check.yaml` (project-owned), with the versions the project uses. `run-check.sh` uses them when present, else the `app` service as today.
5. **Existing hooks are kept.** Setout's run first, then the project's.
6. **Old secrets are reviewed once.** The owner classifies each gitleaks finding and revokes the real ones. Reviewed findings go in `.gitleaksignore` (fingerprints, never values). A real key not revoked yet isn't ignored: it becomes the first proposed change, and adoption waits for the owner.
7. **Any default branch name**, taken from GitHub. One branch only: a `develop` to `main` promotion stays outside Setout.
8. **Labels.** None is deleted; missing ones are created. Informative ones (`security`, `ui`, `data`, `performance`, `ops`) are reused. If one with an effect exists (`spec-approved`, `sync`, `visual-review`, `visual-ok`, `needs-owner`, `e2e`), the pre-check stops and proposes a new name for the project's; GitHub keeps it on its issues and PRs. Nothing is renamed without the owner's OK.
9. **Dependency bots** (Dependabot, Renovate) aren't exempt: their PRs change code with no spec, so the owner adds `spec-approved` to the ones they accept.
10. **Two releases:** phase 1 in its own minor, tried on existing projects by a sync PR; adoption in the next one, on top of it.

## Flow

1. The owner unpacks a release outside the project, opens Claude Code in the project and asks to adopt Setout from that folder.
2. **Pre-check** (read-only): everything that would collide or fail, in one report, each with a proposed fix. Nothing is installed while a blocking item is open.
3. **Install** on branch `000-adoption`: managed files, the seeds the project doesn't have, and `setout.lock`. It checks for collisions again and stops, leaving the tree as it was, if one appeared since the pre-check.
4. **Read, then ask:** Claude reads the code, CI and docs, and drafts `docs/` (product, security, design system, decisions, roadmap) as the project is today, marking what it inferred. The owner corrects it and answers only what the repo can't tell.
5. **Adoption PR:** files, `docs/`, the proposed lines for project-owned files, and the roadmap with `001` and the proposed changes. The owner approves it with `spec-approved`, as with Init's roadmap PR, and merges it. No push to the default branch.
6. **Change 001:** connects the project's existing tests, lint and build to `tools/check.sh`. Until then the check covers managed files and secrets, and the project's CI goes on as before.

The pre-check covers: clean tree, `gh` access and scope, Docker, managed paths, ignored paths (a project that ignores `.claude/` would leave managed files untracked), line-ending settings that would change the hashes, workflow job names, hooks, labels, default branch and its protection, gitleaks over the history, open PRs.

## Design

- `.setout/adopt.sh check|install <project>` (managed), run from the unpacked release. Bash and git, like `sync.sh`; `check` never writes to the project.
- `method/adopt.md`: the flow and the questions, reusing Init's blocks. `init.md` stays for new projects.
- `setout.lock` gets `branch`, `adopted-pr` and `hooks` fields. Missing means `main`, none and none, so existing projects don't change. `sync.sh apply` rewrites the lock with a fixed set of fields today: it has to keep these.
- Workflows are managed and hashed, so `sync.sh branch` writes the branch into them and updates their hashes in the project's lock, and `apply` does it again on each update. Comparing at run time would leave a skipped `check` on every push, which GitHub can count as passed.
- `.setout/hooks/` gets a forwarder for each client hook git supports, so the project's other hooks (`commit-msg`…) still run.

## Phases

1. **Groundwork, for every project:** workflow names, lock fields, default branch, check container, hook forwarding. No behavior change where nothing is configured. Validate with `tools/test.sh` (a second run with another branch name) and a sync PR on an existing test project.
2. **`adopt.sh`**, tested on generated repos: a clean one, and one per collision, each reported and leaving the repo untouched.
3. **`adopt.md`**, README and Init's "new projects only" line.
4. **Real test:** adopt a project with its own CI, hooks, Docker and history, up to 001 merged. Then release.

## Risks

- **Promotion PRs** (`develop` to `main`) run `approval` too and have no spec. To solve with adoption, without trusting the branch name alone: a fork's branch can have the same name.
- **Husky** runs `git config core.hooksPath .husky/_` on each dependency install, which turns Setout's hooks off (read in its 9.1.7 source). Running its hooks after Setout's already works (`sync.sh hooks .husky/_`). Proposed, pending the owner: the adoption PR suggests adding `&& git config core.hooksPath .setout/hooks` to the project's `prepare` script, which also enables Setout's hooks for every teammate.
- **Hooks are per clone:** every teammate has to enable them; `run-check.sh` only warns.
- **Inferred docs can be wrong.** Each inferred line is marked until the owner confirms it.
- **Large histories** make gitleaks slow on every commit. Measure it in phase 4.
