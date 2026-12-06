#!/usr/bin/env python3
"""Generate the cabinet monitor bezel as DXF + SVG (units: inches, 1:1).

Writes bezel.dxf / bezel.svg (whole panel), bezel-left.dxf / bezel-right.dxf
(split down the vertical centerline) and bezel-{top,bottom}-{left,right}.dxf
(split on both centerlines), plus the separate 25 x 7 strip as
bezel-25x7.dxf / .svg and bezel-25x7-half.dxf (cut two).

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

# Second piece: a solid strip with no opening.
STRIP_W = 25.0
STRIP_H = 7.0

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

(here / "bezel-25x7.svg").write_text(f"""<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" width="{STRIP_W:g}in" height="{STRIP_H:g}in" viewBox="0 0 {STRIP_W:g} {STRIP_H:g}">
  <title>Cabinet bezel strip - {STRIP_W:g} x {STRIP_H:g} in</title>
  <rect id="outer" x="0" y="0" width="{STRIP_W:g}" height="{STRIP_H:g}" fill="none" stroke="#000000" stroke-width="0.01"/>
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
    # separate solid strip, whole and as one of two identical halves
    "25x7": rect(0, 0, STRIP_W, STRIP_H),
    "25x7-half": rect(0, 0, STRIP_W / 2, STRIP_H),
}
for name, pts in PIECES.items():
    x0, y0 = min(x for x, _ in pts), min(y for _, y in pts)
    piece = ezdxf.new("R2010", setup=False)
    piece.units = units.IN
    piece.header["$MEASUREMENT"] = 0
    piece.layers.add("OUTLINE", color=7)
    piece.modelspace().add_lwpolyline([(x - x0, y - y0) for x, y in pts],
                                      close=True, dxfattribs={"layer": "OUTLINE"})
    piece.saveas(here / f"bezel-{name}.dxf")

print(f"strip   {STRIP_W:g} x {STRIP_H:g}, halves {STRIP_W / 2:g} x {STRIP_H:g}")
print(f"outer   {OUTER_W:g} x {OUTER_H:g}")
print(f"halves  {CX:g} x {OUTER_H:g} each")
print(f"quarters {CX:g} x {CY:g} each")
print(f"opening {INNER_W:g} x {INNER_H:g}")
print(f"borders top {TOP_BORDER:g}  bottom {BOTTOM_BORDER:g}  sides {SIDE_BORDER:g}")
