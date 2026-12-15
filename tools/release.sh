#!/usr/bin/env bash
# Builds a release from the committed tree:
#   tools/release.sh vX.Y.Z  ->  dist/setout-vX.Y.Z/ (a new project, ready for Init)
#                                plus dist/setout-vX.Y.Z.zip and .tar.gz of it
# Layout: seeds from templates/project/ at their paths, managed files from sync/manifest,
# pristine seed copies in .setout/templates/, and .setout/setout.lock hashing the managed files.
# Publishing is separate: tag, then gh release create vX.Y.Z dist/setout-vX.Y.Z.{zip,tar.gz}.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

die() { echo "release: $*" >&2; exit 1; }

version=${1:-}
[[ $version =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "usage: tools/release.sh vX.Y.Z"
[ -z "$(git status --porcelain)" ] || die "commit or stash your changes first"
grep -qx "## $version.*" CHANGELOG.md || die "CHANGELOG.md has no '## $version' entry"
git tag --points-at HEAD | grep -qx "$version" || echo "release: warning: HEAD is not tagged $version" >&2
if [ -z "${SETOUT_REPO:-}" ] && ! git remote get-url origin >/dev/null 2>&1; then
  die "set SETOUT_REPO=owner/repo or add an origin remote"
fi
source=${SETOUT_REPO:-$(git remote get-url origin | sed -E 's#\.git$##; s#.*github\.com[:/]##')}
name=setout-$version
out=dist/$name
rm -rf "$out" "dist/$name.zip" "dist/$name.tar.gz"
mkdir -p "$out"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
pairs=$work/pairs # <source> TAB <destination>

while read -r from to; do
  case $from in ''|'#'*) continue ;; esac
  if [[ $from == */ ]]; then
    git ls-files -- "$from" | while IFS= read -r f; do
      printf '%s\t%s\n' "$f" "$to${f#"$from"}"
    done
  else
    git ls-files --error-unmatch -- "$from" >/dev/null 2>&1 || die "manifest names missing file $from"
    printf '%s\t%s\n' "$from" "$to"
  fi
done < sync/manifest > "$pairs"

cut -f1 "$pairs" > "$work/managed-sources"
git ls-files -- templates/project/ | while IFS= read -r f; do
  grep -qxF -- "$f" "$work/managed-sources" && continue
  rel=${f#templates/project/}
  install -D -m "$(stat -c %a "$f")" "$f" "$out/$rel"
  # A pristine .gitignore would apply inside .setout/templates/ and hide managed copies: keep it dotless.
  copy=$rel
  [ "${copy##*/}" = .gitignore ] && copy=${copy%.gitignore}gitignore
  printf '%s\t%s\n' "$f" ".setout/templates/$copy" >> "$pairs"
done

dup=$(cut -f2 "$pairs" | sort | uniq -d | head -n 1)
[ -z "$dup" ] || die "two sources write $dup"

while IFS=$'\t' read -r from to; do
  mode=$(stat -c %a "$from")
  case $to in .setout/templates/*) mode=644 ;; esac # reference copies, never run
  install -D -m "$mode" "$from" "$out/$to"
done < "$pairs"

{
  echo "# Setout managed files and their hashes. Written by .setout/sync.sh; never edit by hand."
  echo "version $version"
  echo "source $source"
  echo "updates off"
  while IFS=$'\t' read -r _ to; do
    echo "file $(sha256sum "$out/$to" | cut -d' ' -f1) $to"
  done < "$pairs"
} > "$out/.setout/setout.lock"

# Archives through a throwaway git index: git keeps the executable bits in both formats.
git init -q --bare "$work/git"
GIT_DIR=$work/git GIT_WORK_TREE=$out git add -A -f
tree=$(GIT_DIR=$work/git git write-tree)
GIT_DIR=$work/git git archive --format=zip --prefix="$name/" -o "dist/$name.zip" "$tree"
GIT_DIR=$work/git git archive --format=tar.gz --prefix="$name/" -o "dist/$name.tar.gz" "$tree"
echo "release: $out ($(grep -c '^file ' "$out/.setout/setout.lock") managed files), dist/$name.zip, dist/$name.tar.gz"
