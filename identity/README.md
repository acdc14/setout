# Setout identity

> Mark out the work before you build it.

Setout is a spec-driven development method for Claude Code (beta, 0.x). Every change starts as a spec you approve; agents build it, verify it against the spec and review it through lenses (security, UI, data, performance, testing, ops).

## Name

In construction, *setting out* is marking the plan on the ground with pegs and string lines before anything is built. Setout does the same for software: the spec marks the work, the build follows the marks, verification checks the build against them.

## Principles

- **Spec first.** No code without an approved spec.
- **You decide.** The method proposes options (stack, approach); the owner picks and approves.
- **Small changes.** One change, one spec, one PR.
- **Containers only.** Nothing installed on the host.
- **GitHub is the control surface.** Labels and owner merges are the approval signals.

## Writing

- `Setout` in prose; `setout` in commands and files. A project keeps the method's files in `.setout/` (`.setout/sync.sh`, `.setout/setout.lock`).
- English, short and plain. Say what it does; no hype.

## Logo

The mark is a plot set out on the ground: the dashed square is the planned work, the orange corner is the first marks already set, the dot is the peg.

| File | Use |
|---|---|
| `mark.svg` | Icon, avatar, favicon (works from 16 px) |
| `logo.svg` | Mark + wordmark; follows the viewer's light/dark setting |
| `logo-light.svg`, `logo-dark.svg` | Fixed versions, e.g. a README `<picture>` that follows GitHub's theme |

- Clear space around the mark: at least a quarter of its width.
- Don't recolor, stretch, rotate or add effects.
- The peg orange is for graphics only: as text it doesn't reach 4.5:1 on light backgrounds.

Wordmark: "setout" in Inter Display SemiBold 4.1 (SIL OFL 1.1), kerned with HarfBuzz and converted to paths, so no font is needed to show it. Regenerate after a change to `build.py`:

```sh
docker run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp -v <fonts>:/fonts:ro -v "$PWD/identity":/out python:3.13.5-slim \
  sh -c 'pip install -q --user fonttools==4.69.1 uharfbuzz==0.57.0 && python /out/build.py /fonts/InterDisplay-SemiBold.ttf /out'
```

`<fonts>` holds `InterDisplay-SemiBold.ttf` from the Inter 4.1 release (`Inter-4.1.zip`, sha256 `9883fdd4a49d4fb66bd8177ba6625ef9a64aa45899767dde3d36aa425756b11e`).

## Colors

| Role | Light | Dark |
|---|---|---|
| Ink | `#1C2430` | `#E7EAEE` |
| Peg | `#D9480F` | `#FF8A4C` |

Peg against its background: 4.3:1 light, 8:1 dark (WCAG non-text contrast needs 3:1).
