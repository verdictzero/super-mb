#!/usr/bin/env python3
"""Cuts the tiles the Godot port can use out of two Super Mario World sheets supplied by the
project owner, and packs them into godot/assets/smw/sprites.png + sprites.json.

  scripts/smw-sprites.py <smw-pipes.png> <smw-static-objects.png>

The sheets are Nintendo's art (see godot/assets/smw/SOURCE.txt) and are not kept in this
repository; only the cut-out atlas is, for personal use. Delete godot/assets/smw and the game
goes back to its own art for everything listed here.
"""
import json
import os
import sys
from PIL import Image

PIPES, OBJ = sys.argv[1:3]
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'godot', 'assets', 'smw')
PIPE_BACK = [(9, 59, 115), (128, 16, 8)]   # sheet backdrop and the dark red cell borders
OBJ_BACK = [(0, 158, 0), (248, 0, 248)]    # sheet backdrop and the sprite backdrop


def pipe(x, y):  # a 2x2-tile upright pipe: cap on top, repeatable body below
    return (PIPES, (x, y, x + 32, y + 32), PIPE_BACK)


# name: (sheet, box, colours to make transparent)  -- boxes are x0, y0, x1, y1
CUTS = {
    'pipe_orange': pipe(80, 80), 'pipe_silver': pipe(112, 80), 'pipe_blue': pipe(144, 80),
    'pipe_lilac': pipe(176, 80), 'pipe_pink': pipe(208, 80),
    'pipe_green': pipe(80, 112), 'pipe_yellow': pipe(112, 112), 'pipe_amber': pipe(144, 112),
    'pipe_grey': pipe(176, 112), 'pipe_ice': pipe(208, 112),
    'used_block': (OBJ, (264, 32, 280, 48), OBJ_BACK),
    'q_block': (OBJ, (288, 32, 304, 48), OBJ_BACK),
    'turn_block': (OBJ, (312, 32, 328, 48), OBJ_BACK),
    'log': (OBJ, (64, 416, 112, 432), OBJ_BACK),  # three tiles: left end, middle, right end
}

sheets = {}
cut = {}
for name, (path, box, back) in CUTS.items():
    if path not in sheets:
        sheets[path] = Image.open(path).convert('RGBA')
    im = sheets[path].crop(box)
    px = im.load()
    for y in range(im.height):
        for x in range(im.width):
            if px[x, y][:3] in back:
                px[x, y] = (0, 0, 0, 0)
    cut[name] = im

W = 200  # simple shelf packing, one transparent pixel between sprites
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
open(os.path.join(OUT, 'SOURCE.txt'), 'w').write('''Tiles supplied by the project owner, cut from two fan-ripped Super Mario World sheets by
scripts/smw-sprites.py:

  pipe_*                            "Pipes" sheet (rip by Viiper; cleanup by Barack Obama)
  q_block, used_block, turn_block,  "Static Sprite Objects" sheet (ripped by Barack Obama)
  log

They are Nintendo's copyrighted art, included here for personal use only. They are not used in
the web demo. Delete this folder before distributing builds publicly: the game then falls back
to its own art for all of these.
''')
print('wrote', len(frames), 'sprites,', atlas.size)
