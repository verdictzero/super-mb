#!/usr/bin/env python3
"""Cuts the sprites the Godot port can use out of three sprite sheets supplied by the project
owner, and packs them into godot/assets/sega/sprites.png + sprites.json.

  scripts/sega-sprites.py <sonic-advance-3-enemies.png> <sonic-3-common-objects.png> <sonic-3-rings.png>

The sheets are Sega's art (see godot/assets/sega/SOURCE.txt) and are not kept in this repository;
only the cut-out atlas is, for personal use. Delete godot/assets/sega and the game goes back to
its own art for everything listed here.
"""
import json
import os
import sys
from PIL import Image

ADV3, OBJ, RINGS = sys.argv[1:4]
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'godot', 'assets', 'sega')
PANEL = [(16, 112, 132), (65, 169, 184)]  # the two backdrop colours of the Sonic 3 sheets

# name: (sheet, box, colours to make transparent)  -- boxes are x0, y0, x1, y1
CUTS = {
    # Sonic Advance 3, Route 99: the red ladybird walks, the purple hover-bot flies
    'walker_0': (ADV3, (51, 96, 73, 113), None), 'walker_1': (ADV3, (82, 95, 104, 113), None),
    'walker_2': (ADV3, (114, 96, 136, 113), None), 'walker_3': (ADV3, (148, 96, 170, 113), None),
    'flyer_0': (ADV3, (5, 130, 44, 154), None), 'flyer_1': (ADV3, (52, 129, 96, 153), None),
    'flyer_2': (ADV3, (102, 128, 140, 152), None), 'flyer_3': (ADV3, (147, 127, 177, 151), None),
    # Sonic 3 common objects
    'spikes': (OBJ, (24, 217, 56, 249), PANEL),
    'spring_cap': (OBJ, (414, 497, 446, 505), PANEL), 'spring_cap_hi': (OBJ, (454, 497, 486, 505), PANEL),
    'spring_coil': (OBJ, (422, 513, 438, 521), PANEL), 'spring_coil_out': (OBJ, (462, 513, 478, 537), PANEL),
    'boom_0': (OBJ, (27, 500, 39, 512), PANEL), 'boom_1': (OBJ, (49, 500, 70, 520), PANEL),
    'boom_2': (OBJ, (80, 498, 104, 522), PANEL), 'boom_3': (OBJ, (112, 498, 136, 520), PANEL),
    'boom_4': (OBJ, (144, 500, 168, 518), PANEL),
    'pts_100': (OBJ, (489, 329, 501, 337), PANEL),
    'game_over': (OBJ, (456, 95, 600, 111), PANEL), 'time_over': (OBJ, (460, 119, 592, 135), PANEL),
    # Sonic 3 rings sheet: the pick-up sparkle
    'spark_0': (RINGS, (24, 323, 40, 339), PANEL), 'spark_1': (RINGS, (44, 323, 60, 339), PANEL),
    'spark_2': (RINGS, (64, 323, 80, 339), PANEL), 'spark_3': (RINGS, (84, 323, 100, 339), PANEL),
}

sheets = {}
cut = {}
for name, (path, box, clear) in CUTS.items():
    if path not in sheets:
        sheets[path] = Image.open(path).convert('RGBA')
    im = sheets[path].crop(box)
    back = clear or [sheets[path].getpixel((2, 2))[:3]]
    px = im.load()
    for y in range(im.height):
        for x in range(im.width):
            if px[x, y][:3] in back:
                px[x, y] = (0, 0, 0, 0)
    cut[name] = im

# simple shelf packing, one transparent pixel between sprites
W = 300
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
