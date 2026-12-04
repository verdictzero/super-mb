#!/usr/bin/env python3
"""Cuts three enemies out of a Sonic 3 Marble Garden sprite sheet supplied by the project owner and
packs them into godot/assets/mgz/sprites.png + sprites.json (same format as scripts/sega-sprites.py).

  scripts/mgz-sprites.py <marble-garden-badniks.png>

The sheet is Sega's art (see godot/assets/mgz/SOURCE.txt) and is not kept in this repository; only
the cut-out atlas is, for personal use. Delete godot/assets/mgz and those enemies are not used.
"""
import json
import os
import sys
from PIL import Image

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'godot', 'assets', 'mgz')
BACK = [(242, 153, 170), (223, 100, 128)]  # the sheet's two pinks
CUTS = {  # boxes are x0, y0, x1, y1
    'bubbles_0': (24, 232, 63, 256), 'bubbles_1': (72, 232, 104, 256), 'bubbles_2': (116, 232, 142, 256),
    'bubbles_3': (56, 268, 95, 300), 'bubbles_4': (104, 265, 144, 308),
    'mantis_0': (351, 262, 388, 295), 'mantis_1': (408, 260, 446, 299),
    'mantis_2': (352, 314, 386, 371), 'mantis_3': (408, 316, 442, 371),
    'spiker_spikes': (172, 280, 203, 312), 'spiker_eyes': (180, 264, 196, 272),
}
sheet = Image.open(sys.argv[1]).convert('RGBA')
cut = {}
for name, box in CUTS.items():
    im = sheet.crop(box)
    px = im.load()
    for y in range(im.height):
        for x in range(im.width):
            if px[x, y][:3] in BACK:
                px[x, y] = (0, 0, 0, 0)
    cut[name] = im
# the spiker: its cone of spikes standing on the little body with the eyes
sp = Image.new('RGBA', (31, 40), (0, 0, 0, 0))
sp.paste(cut.pop('spiker_spikes'), (0, 0))
sp.paste(cut.pop('spiker_eyes'), (8, 32))
cut['spiker'] = sp
W = 200
x = y = row = 0
frames = {}
for name, im in cut.items():
    if x + im.width > W:
        x, y, row = 0, y + row + 1, 0
    frames[name] = [x, y, im.width, im.height]
    x += im.width + 1
    row = max(row, im.height)
atlas = Image.new('RGBA', (W, y + row), (0, 0, 0, 0))
for name, im in cut.items():
    atlas.paste(im, tuple(frames[name][:2]))
os.makedirs(OUT, exist_ok=True)
atlas.save(os.path.join(OUT, 'sprites.png'))
json.dump(frames, open(os.path.join(OUT, 'sprites.json'), 'w'), indent=0)
print('wrote', len(frames), 'sprites,', atlas.size)
