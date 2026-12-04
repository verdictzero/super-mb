#!/usr/bin/env python3
"""Turns the project owner's picture of a red hat (on a green screen) into the pixel-art sprite
the boss wears: godot/assets/boss/hat.png, 120 px wide, a few flat reds and a dark outline.

  scripts/hat-sprite.py <red-hat-on-green.jpg>
"""
import os
import sys
from PIL import Image

src = Image.open(sys.argv[1]).convert('RGB')
W, H = src.size
px = src.load()
mask = Image.new('L', (W, H), 0)
mp = mask.load()
for y in range(H):
    for x in range(W):
        r, g, b = px[x, y]
        if not (g > r * 1.25 and g > b * 1.25):   # not green screen
            mp[x, y] = 255
box = mask.getbbox()
src, mask = src.crop(box), mask.crop(box)
w = 120
h = round(src.height * w / src.width)
small = src.resize((w, h), Image.BOX)
cover = mask.resize((w, h), Image.BOX)
REDS = [(92, 14, 30), (140, 22, 38), (184, 34, 46), (214, 54, 60), (236, 92, 88)]   # dark to light
INK = (20, 10, 46, 255)
out = Image.new('RGBA', (w + 2, h + 2), (0, 0, 0, 0))
op = out.load()
sp, cp = small.load(), cover.load()
for y in range(h):
    for x in range(w):
        if cp[x, y] < 150:
            continue
        r, g, b = sp[x, y]
        lum = (r * 0.6 + g * 0.2 + b * 0.2) / 255.0
        i = min(len(REDS) - 1, max(0, int((lum - 0.18) / 0.5 * len(REDS))))
        op[x + 1, y + 1] = REDS[i] + (255,)
solid = [[op[x, y][3] > 0 for x in range(w + 2)] for y in range(h + 2)]
for y in range(h + 2):
    for x in range(w + 2):
        if not solid[y][x] and any(0 <= x + dx < w + 2 and 0 <= y + dy < h + 2 and solid[y + dy][x + dx] for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1))):
            op[x, y] = INK
d = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'godot', 'assets', 'boss')
os.makedirs(d, exist_ok=True)
out.save(os.path.join(d, 'hat.png'))
print('wrote hat.png', out.size)
