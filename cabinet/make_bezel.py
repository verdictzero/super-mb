#!/usr/bin/env python3
"""Generate the cabinet monitor bezel as DXF + SVG (units: inches, 1:1).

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

print(f"outer   {OUTER_W:g} x {OUTER_H:g}")
print(f"opening {INNER_W:g} x {INNER_H:g}")
print(f"borders top {TOP_BORDER:g}  bottom {BOTTOM_BORDER:g}  sides {SIDE_BORDER:g}")
