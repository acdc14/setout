# Plan: host-neutral Setout

Status: draft, not started. Planned for the next minor; version numbers are assigned when a release is cut.

## Goal

Setout works on a git host other than GitHub, with the same method: a PR per change, labels as approval signals, CI running the same scripts, the owner merging. GitHub stays the default and behaves exactly as today.

Not in scope: a no-host (local-only) mode, which would lose CI, the queue lock and owner notifications; more than one host per project.

## Where GitHub is used today

| Layer | Where | Coupling |
|---|---|---|
| CI | `.github/workflows/{check,approval,e2e}.yml` (managed) | Thin wrappers: the logic is in `.setout/run-check.sh`, `.setout/approval.sh`, `tools/e2e.sh`. `approval.yml` passes base SHA, labels, branch and the other open PRs' branches (unique change numbers). |
| PR as unit of work | `process.md` (draft PR per change, open PR = queue lock, ready, owner hand-off comment) | Concepts every host has (MR on GitLab, PR on Forgejo/Gitea). |
| Labels | `process.md` Labels, `setout-tracker.md`, `approval.sh` input | Every host has labels; only reading and setting differ. |
| `gh` CLI in rules | `init.md` steps 6–7 (repo create, labels, branch protection, repo variable), `workflow.md` (credential helper, `gh api` for labels), `process.md` | Written as GitHub commands. The heaviest part. |
| Auto-merge | `.setout/merge.sh` (managed, opt-in): `gh pr view` fields (state, draft, labels, checks, mergeable) and `gh pr merge --match-head-commit` | One more host operation, `pr-merge`, only for projects that chose auto-merge. |
| Permissions | `.claude/settings.json` (`gh pr view/checks/diff/create` allowed, `gh pr merge` denied) | Per CLI. |
| Repo variable | `SETOUT_E2E` (`gh variable set`, read by `e2e.yml`) | Every host has CI variables. |
| Profile | `profile.md` "GitHub owner" | Naming only. |
| Release notice | `sync.sh check` reads Setout's releases with `gh api` | About Setout's own repo, not the project's host: stays on GitHub. Once Setout is public, plain `curl` works without `gh`. |
| Docs | `README.md` requirements and "No GitHub?" FAQ, `release.md` and `ops.md` (notes in the GitHub release) | Wording. |

## Design

1. **Host operations.** A short vocabulary the rules use instead of CLI commands: `repo-create`, `labels-setup`, `protect-main`, `var-set`, `pr-open` (draft), `pr-ready`, `pr-view`, `pr-diff`, `pr-checks`, `pr-labels`, `label-add`, `label-remove`, `pr-comment`. `pr-merge` only for auto-merge (`merge.sh`); in manual projects Claude never merges.
2. **Adapter script.** `.setout/host.sh <operation> …` (managed) reads the project's host from `.setout/host` (`github` when missing) and runs `.setout/hosts/<host>.sh`. Host quirks live there once (e.g. labels via `gh api` because `gh pr edit` fails on repos without classic Projects). The permissions allowlist names `.setout/host.sh` operations; the deny list keeps each CLI's merge command.
3. **CI per host.** The release ships every host's CI files; the manifest marks them by host and `sync.sh apply` installs only the project's. The scripts they call don't change; each wrapper normalizes its inputs (base SHA, labels, branch) for `approval.sh`.
4. **Init** asks the host (default from the profile, GitHub otherwise) and writes `.setout/host`. Profile section "GitHub" becomes "Host" (host, owner, repo name pattern).
5. **Tests.** `tools/test.sh` gets a fake host adapter that records calls, so the rules' scripts are tested without network.

## Phases

1. **First minor: the neutral layer, GitHub only.** Operations, `host.sh` with the GitHub adapter, rules/Init/agents/permissions moved to it, manifest host markers, fake adapter in tests. No behavior change on GitHub. Validate: fresh Init test and a sync PR on the existing test project.
2. **Second host (own minor).** One adapter and its CI files, then a full real test on that host (Init, one change through the queue, a sync). One host at a time, like the agents plan.

## Risks

- CI event semantics differ. GitLab (to verify) doesn't start a pipeline on a label change, so the `approval` check would need a retrigger from `label-add` or a different gate. Each host's approval gate is designed and tested, not assumed.
- Branch protection, draft PRs and self-approval rules vary by host and plan.
- Each adapter is maintained with every release.

## Decisions for the owner

1. Adapter form: script (recommended: one place for quirks, testable) or per-host notes in the rules (cheaper, less reliable).
2. Second host: GitLab (recommended: most common alternative, `glab` CLI) or Forgejo/Gitea; and whether it waits for its own minor (recommended) or joins the first one.
3. Roadmap order: host-neutral, then adopting existing projects, then other agents (each its own minor).
