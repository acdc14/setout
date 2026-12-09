"""Builds the Setout mark and logos: wordmark 'setout' as paths (Inter Display SemiBold, HarfBuzz kerning)."""
import sys
import uharfbuzz as hb
from fontTools.ttLib import TTFont
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen

font_path, out = sys.argv[1], sys.argv[2]
INK = ("#1C2430", "#E7EAEE")
PEG = ("#D9480F", "#FF8A4C")

MARK = ('<path class="ink" d="M32 12H52V52H12V32" fill="none" stroke-width="4" stroke-dasharray="6 4" '
        'stroke-dashoffset="3" stroke-linejoin="miter"/>'
        '<path class="peg" d="M12 32V12H32" fill="none" stroke-width="7" stroke-linecap="square"/>'
        '<circle class="pegf" cx="12" cy="12" r="6"/>')

def style(mode):
    rules = lambda i, p: f".ink{{stroke:{i}}}.inkf{{fill:{i}}}.peg{{stroke:{p}}}.pegf{{fill:{p}}}"
    if mode == "auto":
        return f"<style>{rules(INK[0], PEG[0])}@media (prefers-color-scheme:dark){{{rules(INK[1], PEG[1])}}}</style>"
    k = 0 if mode == "light" else 1
    return f"<style>{rules(INK[k], PEG[k])}</style>"

# Wordmark: size so that the x-height is 26 units, centered on the mark's middle (y=32).
blob = hb.Blob.from_file_path(font_path)
face = hb.Face(blob)
hbfont = hb.Font(face)
tt = TTFont(font_path)
upem = tt["head"].unitsPerEm
xh = tt["OS/2"].sxHeight
size = 26 / xh * upem          # font size in units
scale = size / upem
tracking = -0.012 * size
buf = hb.Buffer()
buf.add_str("setout")
buf.guess_segment_properties()
hb.shape(hbfont, buf, {"kern": True, "liga": False})
gs = tt.getGlyphSet()
order = tt.getGlyphOrder()
x0 = 70.0                       # mark ends ~56; gap ~14
baseline = 32 + 26 / 2
pen = SVGPathPen(gs)
x = 0.0
for info, pos in zip(buf.glyph_infos, buf.glyph_positions):
    name = order[info.codepoint]
    t = TransformPen(pen, (scale, 0, 0, -scale, x0 + (x + pos.x_offset) * scale, baseline))
    gs[name].draw(t)
    x += pos.x_advance + tracking / scale
width = x0 + x * scale + 6
word = f'<path class="inkf" d="{pen.getCommands()}"/>'

def write(name, mode, vb, body):
    with open(f"{out}/{name}", "w") as f:
        f.write(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{vb}">{style(mode)}{body}</svg>\n')

write("mark.svg", "auto", "0 0 64 64", MARK)
for mode in ("auto", "light", "dark"):
    suffix = "" if mode == "auto" else f"-{mode}"
    write(f"logo{suffix}.svg", mode, f"2 0 {width - 2:.1f} 64", MARK + word)
print(f"size {size:.1f} units, width {width:.1f}")
