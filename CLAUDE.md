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
- `LICENSE`: MIT, shipped as `.setout/LICENSE`.

## Here

- No project names in files, branches or commits; examples use neutral names.
- Tracked by commits and PRs only. Check: `.githooks/pre-commit` runs shellcheck on every shell script (`git config core.hooksPath .githooks` on a new machine); run `tools/test.sh` after changing anything under `tools/`, `sync/` or `templates/project/.setout/`. CI (`.github/workflows/test.yml`) runs both.
- Releases: semver tag (0.x in beta) with its `CHANGELOG.md` entry, `tools/release.sh vX.Y.Z`, then `gh release create vX.Y.Z dist/setout-vX.Y.Z.zip dist/setout-vX.Y.Z.tar.gz`.
