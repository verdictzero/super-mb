#!/usr/bin/env python3
"""Turns the mechanical debris of the GaiaSphere demo (its assets/debris/mech_bits.png: 8 x 8
cells of 128 px, each a cut-out photograph of a broken machine part) into small pixel-art
sprites, packed into godot/assets/debris/sprites.png + sprites.json as scrap_0 .. scrap_63:
what flies out of an enemy, or the boss, when it blows up.

  scripts/debris-sprites.py <gaiasphere-demo>/assets/debris/mech_bits.png

Each piece is shrunk to at most SIZE pixels, cut to a hard edge, redrawn in a few flat colours
of its own (so the yellow plate stays yellow and the circuit board green), given more contrast,
and outlined in the game's ink colour.
"""
import json
import os
import sys
from PIL import Image, ImageEnhance

CELL, COLS, SIZE, COLOURS = 128, 8, 14, 4
INK = (20, 10, 46, 255)
src = Image.open(sys.argv[1]).convert('RGBA')
out_dir = os.path.join(os.path.dirname(__file__), '..', 'godot', 'assets', 'debris')
os.makedirs(out_dir, exist_ok=True)
pieces = []
for i in range(COLS * COLS):
    cell = src.crop(((i % COLS) * CELL, (i // COLS) * CELL, (i % COLS + 1) * CELL, (i // COLS + 1) * CELL))
    box = cell.split()[3].point(lambda a: 255 if a > 128 else 0).getbbox()
    cell = cell.crop(box)
    k = SIZE / max(cell.size)
    w, h = max(3, round(cell.width * k)), max(3, round(cell.height * k))
    # premultiply so the shrink does not pull the dark surround into the edges
    pre = Image.new('RGBA', cell.size, (0, 0, 0, 0))
    pre.paste(cell, (0, 0), cell.split()[3].point(lambda a: 255 if a > 128 else 0))
    small = pre.resize((w, h), Image.BOX)
    sp = small.load()
    rgb = Image.new('RGB', (w, h))
    rp = rgb.load()
    for y in range(h):
        for x in range(w):
            r, g, b, a = sp[x, y]
            if a > 110:
                rp[x, y] = (min(255, r * 255 // a), min(255, g * 255 // a), min(255, b * 255 // a))
    rgb = ImageEnhance.Contrast(ImageEnhance.Color(ImageEnhance.Brightness(rgb).enhance(1.08)).enhance(1.25)).enhance(1.3)
    flat = rgb.quantize(COLOURS, method=Image.MEDIANCUT, dither=Image.NONE).convert('RGB').load()
    piece = Image.new('RGBA', (w + 2, h + 2), (0, 0, 0, 0))
    pp = piece.load()
    for y in range(h):
        for x in range(w):
            if sp[x, y][3] > 110:
                pp[x + 1, y + 1] = flat[x, y] + (255,)
    for y in range(h + 2):
        for x in range(w + 2):
            if pp[x, y][3] == 0 and any(0 <= x + dx < w + 2 and 0 <= y + dy < h + 2 and pp[x + dx, y + dy][3] and pp[x + dx, y + dy] != INK
                                        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1))):
                pp[x, y] = INK
    pieces.append(piece)
PITCH = SIZE + 4
sheet = Image.new('RGBA', (COLS * PITCH, COLS * PITCH), (0, 0, 0, 0))
names = {}
for i, piece in enumerate(pieces):
    x, y = (i % COLS) * PITCH + 1, (i // COLS) * PITCH + 1
    sheet.paste(piece, (x, y))
    names['scrap_%d' % i] = [x, y, piece.width, piece.height]
sheet.save(os.path.join(out_dir, 'sprites.png'))
json.dump(names, open(os.path.join(out_dir, 'sprites.json'), 'w'))
print(len(names), 'pieces', sheet.size)
