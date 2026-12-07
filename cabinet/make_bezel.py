#!/usr/bin/env python3
"""Generate the cabinet monitor bezel as DXF + SVG (units: inches, 1:1).

Writes bezel.dxf / bezel.svg (whole panel), bezel-left.dxf / bezel-right.dxf
(split down the vertical centerline) and bezel-{top,bottom}-{left,right}.dxf
(split on both centerlines) and bezel-8th-*.dxf (eight rectangles with a
bolt hole at every corner), plus the 25 x 7 marquee as marquee.dxf / .svg
and marquee-left.dxf / marquee-middle.dxf / marquee-right.dxf (three sections).

    pip install ezdxf && python3 cabinet/make_bezel.py
"""
from pathlib import Path

import ezdxf
from ezdxf import units

# --- measurements (inches) -------------------------------------------------
OUTER_W = 24 + 5 / 16   # left-right
OUTER_H = 25.5          # top-bottom
INNER_W = 13.5          # monitor opening, portrait
INNER_H = 21.0

TOP_MAX = 3.25          # top border must not exceed this
BOTTOM_MAX = 1 + 7 / 8  # bottom border must not exceed this

# Top + bottom borders must total OUTER_H - INNER_H (4 1/2"), which is 5/8"
# less than the two maximums combined. Split that slack evenly so each border
# sits the same amount under its limit. Override TOP_BORDER to shift it.
_slack = (TOP_MAX + BOTTOM_MAX) - (OUTER_H - INNER_H)
TOP_BORDER = TOP_MAX - _slack / 2
# ---------------------------------------------------------------------------

# Bolt holes for the eighth pieces: one at every corner of every piece.
HOLE_DIA_MM = 10.0
HOLE_INSET_MM = 12.0    # hole centre to each of the two nearest edges

# Marquee: a solid panel with no opening.
MARQUEE_W = 25.0
MARQUEE_H = 7.0
MARQUEE_MIDDLE_W = 12.5   # centre section; the two end sections share the rest

BOTTOM_BORDER = OUTER_H - INNER_H - TOP_BORDER
SIDE_BORDER = (OUTER_W - INNER_W) / 2

assert 0 < TOP_BORDER <= TOP_MAX, TOP_BORDER
assert 0 < BOTTOM_BORDER <= BOTTOM_MAX, BOTTOM_BORDER
assert SIDE_BORDER > 0

here = Path(__file__).parent


def rect(x, y, w, h):
    return [(x, y), (x + w, y), (x + w, y + h), (x, y + h)]


# DXF: origin at bottom-left of the panel, Y up.
doc = ezdxf.new("R2010", setup=False)
doc.units = units.IN
doc.header["$MEASUREMENT"] = 0  # imperial
doc.layers.add("OUTER", color=7)
doc.layers.add("OPENING", color=1)
msp = doc.modelspace()
msp.add_lwpolyline(rect(0, 0, OUTER_W, OUTER_H), close=True,
                   dxfattribs={"layer": "OUTER"})
msp.add_lwpolyline(rect(SIDE_BORDER, BOTTOM_BORDER, INNER_W, INNER_H),
                   close=True, dxfattribs={"layer": "OPENING"})
doc.saveas(here / "bezel.dxf")

# SVG: origin at top-left, Y down, 1 user unit = 1 inch.
svg = f"""<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" width="{OUTER_W:g}in" height="{OUTER_H:g}in" viewBox="0 0 {OUTER_W:g} {OUTER_H:g}">
  <title>Cabinet monitor bezel - {OUTER_W:g} x {OUTER_H:g} in, opening {INNER_W:g} x {INNER_H:g} in</title>
  <g fill="none" stroke-width="0.01">
    <rect id="outer" x="0" y="0" width="{OUTER_W:g}" height="{OUTER_H:g}" stroke="#000000"/>
    <rect id="opening" x="{SIDE_BORDER:g}" y="{TOP_BORDER:g}" width="{INNER_W:g}" height="{INNER_H:g}" stroke="#ff0000"/>
  </g>
</svg>
"""
(here / "bezel.svg").write_text(svg)

(here / "marquee.svg").write_text(f"""<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" width="{MARQUEE_W:g}in" height="{MARQUEE_H:g}in" viewBox="0 0 {MARQUEE_W:g} {MARQUEE_H:g}">
  <title>Cabinet marquee - {MARQUEE_W:g} x {MARQUEE_H:g} in</title>
  <rect id="outer" x="0" y="0" width="{MARQUEE_W:g}" height="{MARQUEE_H:g}" fill="none" stroke="#000000" stroke-width="0.01"/>
</svg>
""")

# Split pieces: straight butt seams on the panel centerlines. Each piece is one
# closed outline, moved so its own bottom-left corner is at the origin.
CX, CY = OUTER_W / 2, OUTER_H / 2
LEFT, RIGHT = SIDE_BORDER, SIDE_BORDER + INNER_W      # opening edges
BOT, TOP = BOTTOM_BORDER, BOTTOM_BORDER + INNER_H
PIECES = {
    # halves
    "left": [(0, 0), (CX, 0), (CX, BOT), (LEFT, BOT), (LEFT, TOP), (CX, TOP),
             (CX, OUTER_H), (0, OUTER_H)],
    "right": [(CX, 0), (OUTER_W, 0), (OUTER_W, OUTER_H), (CX, OUTER_H),
              (CX, TOP), (RIGHT, TOP), (RIGHT, BOT), (CX, BOT)],
    # quarters
    "top-left": [(0, CY), (LEFT, CY), (LEFT, TOP), (CX, TOP), (CX, OUTER_H),
                 (0, OUTER_H)],
    "top-right": [(RIGHT, CY), (OUTER_W, CY), (OUTER_W, OUTER_H), (CX, OUTER_H),
                  (CX, TOP), (RIGHT, TOP)],
    "bottom-left": [(0, 0), (CX, 0), (CX, BOT), (LEFT, BOT), (LEFT, CY), (0, CY)],
    "bottom-right": [(CX, 0), (OUTER_W, 0), (OUTER_W, CY), (RIGHT, CY),
                     (RIGHT, BOT), (CX, BOT)],
}
# Marquee, whole and in three sections: a centred middle section with an equal
# smaller section on each end, so there is no seam on the centerline.
MARQUEE_END_W = (MARQUEE_W - MARQUEE_MIDDLE_W) / 2
assert MARQUEE_END_W > 0
MARQUEE_PIECES = {
    "marquee": rect(0, 0, MARQUEE_W, MARQUEE_H),
    "marquee-left": rect(0, 0, MARQUEE_END_W, MARQUEE_H),
    "marquee-middle": rect(MARQUEE_END_W, 0, MARQUEE_MIDDLE_W, MARQUEE_H),
    "marquee-right": rect(MARQUEE_END_W + MARQUEE_MIDDLE_W, 0, MARQUEE_END_W, MARQUEE_H),
}
PIECES = {f"bezel-{k}": v for k, v in PIECES.items()} | MARQUEE_PIECES
for name, pts in PIECES.items():
    x0, y0 = min(x for x, _ in pts), min(y for _, y in pts)
    piece = ezdxf.new("R2010", setup=False)
    piece.units = units.IN
    piece.header["$MEASUREMENT"] = 0
    piece.layers.add("OUTLINE", color=7)
    piece.modelspace().add_lwpolyline([(x - x0, y - y0) for x, y in pts],
                                      close=True, dxfattribs={"layer": "OUTLINE"})
    piece.saveas(here / f"{name}.dxf")

# Eighths: each L-shaped quarter split into a full-height side piece and a
# top/bottom piece, so all eight are plain rectangles. Numbered left to right,
# upper row then lower row. (x, y, w, h) in panel coordinates.
SIDE_H = OUTER_H - CY
EIGHTHS = {
    "1-side-upper-left": (0, CY, LEFT, SIDE_H),
    "2-top-left": (LEFT, TOP, CX - LEFT, OUTER_H - TOP),
    "3-top-right": (CX, TOP, RIGHT - CX, OUTER_H - TOP),
    "4-side-upper-right": (RIGHT, CY, OUTER_W - RIGHT, SIDE_H),
    "5-side-lower-left": (0, 0, LEFT, CY),
    "6-bottom-left": (LEFT, 0, CX - LEFT, BOT),
    "7-bottom-right": (CX, 0, RIGHT - CX, BOT),
    "8-side-lower-right": (RIGHT, 0, OUTER_W - RIGHT, CY),
}
HOLE_R = HOLE_DIA_MM / 2 / 25.4
INSET = HOLE_INSET_MM / 25.4
for name, (_, _, w, h) in EIGHTHS.items():
    # holes must clear the edges and each other
    assert INSET > HOLE_R and min(w, h) - 2 * INSET > 2 * HOLE_R, name
    piece = ezdxf.new("R2010", setup=False)
    piece.units = units.IN
    piece.header["$MEASUREMENT"] = 0
    piece.layers.add("OUTLINE", color=7)
    piece.layers.add("HOLES", color=1)
    msp = piece.modelspace()
    msp.add_lwpolyline(rect(0, 0, w, h), close=True, dxfattribs={"layer": "OUTLINE"})
    for hx in (INSET, w - INSET):
        for hy in (INSET, h - INSET):
            msp.add_circle((hx, hy), HOLE_R, dxfattribs={"layer": "HOLES"})
    piece.saveas(here / f"bezel-8th-{name}.dxf")

print(f"eighths 4 sides {LEFT:g} x {CY:g}, 2 tops {CX - LEFT:g} x {OUTER_H - TOP:g}, "
      f"2 bottoms {CX - LEFT:g} x {BOT:g}; holes {HOLE_DIA_MM:g} mm, {HOLE_INSET_MM:g} mm in")
print(f"marquee {MARQUEE_W:g} x {MARQUEE_H:g}: sections {MARQUEE_END_W:g} + "
      f"{MARQUEE_MIDDLE_W:g} + {MARQUEE_END_W:g} wide")
print(f"outer   {OUTER_W:g} x {OUTER_H:g}")
print(f"halves  {CX:g} x {OUTER_H:g} each")
print(f"quarters {CX:g} x {CY:g} each")
print(f"opening {INNER_W:g} x {INNER_H:g}")
print(f"borders top {TOP_BORDER:g}  bottom {BOTTOM_BORDER:g}  sides {SIDE_BORDER:g}")
