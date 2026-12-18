# Setout

Spec-driven development method for Claude Code. This repo evolves the method and builds its releases; project development happens in each project's own repo. Usage: `README.md` (also shipped as `.setout/README.md`).

Rules for working here (the method's own rules are for projects, not this repo):

- Conventional Commits, one-line subject, one logical change per commit.
- Concise commits, docs and comments; English.
- Ask before decisions on architecture, public behavior, cost or compatibility, with options and a recommendation.

## Layout

- `method/`: shared rules (`rules/`), lenses (`lenses/`), formats (`formats/`), Init (`init.md`).
- `templates/project/`: a new project's files. Those listed in `sync/manifest` are managed; the rest are seeds.
- `sync/manifest`: managed files and where they go in a project.
- `tools/release.sh`: builds a release into `dist/`. `tools/test.sh`: end-to-end test of releases, updates and rollbacks (needs Docker).
- `identity/`: name, logo and colors (not shipped in releases).
- `LICENSE` (Apache-2.0) and `NOTICE`, shipped in `.setout/`.

## Here

- No project names in files, branches or commits; examples use neutral names.
- Tracked by commits and PRs only. Check: `.githooks/pre-commit` runs shellcheck on every shell script (`git config core.hooksPath .githooks` on a new machine); run `tools/test.sh` after changing anything under `tools/`, `sync/` or `templates/project/.setout/`. CI (`.github/workflows/test.yml`) runs both.

## Releases

Semver, 0.x while in beta (`CHANGELOG.md` explains patch and minor). The `.zip` and `.tar.gz` that `tools/release.sh` builds are the release: a project ready for Init, with `.setout/setout.lock`; that's what Init and `sync.sh apply` take. GitHub's "Source code" archives are the repo and can't be installed.

1. Changelog entry `## vX.Y.Z (YYYY-MM-DD)` at the top of `CHANGELOG.md`, in its own PR (`docs: release vX.Y.Z changelog entry`); merge it.
2. On the updated `main`: `git tag -a vX.Y.Z -m vX.Y.Z`, then `tools/release.sh vX.Y.Z` (after the tag, or it warns that HEAD isn't tagged).
3. `git push origin vX.Y.Z`, then `gh release create vX.Y.Z --title vX.Y.Z --notes-file <notes> dist/setout-vX.Y.Z.zip dist/setout-vX.Y.Z.tar.gz`. The notes are the entry's body under a first line: "Download `setout-vX.Y.Z.zip` or `setout-vX.Y.Z.tar.gz`; the "Source code" archives can't be installed."
4. Check: `gh release download vX.Y.Z` matches `dist/`.

For now releases are built locally. Planned: build them in CI from the pushed tag (a workflow runs `tools/release.sh` and creates the release with its assets), so a release doesn't depend on one machine's tree.
