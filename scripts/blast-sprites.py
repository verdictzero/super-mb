#!/usr/bin/env python3
"""Cuts three explosion animations out of a Metal Slug explosion sheet supplied by the project
owner and packs them into godot/assets/blast/sprites.png + sprites.json:

  blast_m_0..10   "normal explosion (medium)"   enemies, hits on the boss
  blast_b_0..10   "normal explosion (big)"      the boss breaking up
  blast_h_0..15   "huge explosion"              the boss blowing apart

  scripts/blast-sprites.py <metal-slug-explosions.png|webp>

Frames are found as the blobs that are not green screen, inside each animation's part of the
sheet, and taken in the order given below. The sheet is SNK's art (see
godot/assets/blast/SOURCE.txt) and is not kept in this repository; only the cut-out atlas is, for
personal use. Delete godot/assets/blast and the game uses its other explosions.
"""
import json
import os
import sys
from PIL import Image

im = Image.open(sys.argv[1]).convert('RGB')
px = im.load()


def green(c):
    return (c[1] > 190 and c[0] < 90 and c[2] < 90) or (c[1] > 90 and c[1] > max(c[0], c[2]) * 1.3)


def find(x0, y0, x1, y1, gap=1, least=10):
    W, H = x1 - x0, y1 - y0
    solid = [[not (px[x0 + x, y0 + y][1] > 190 and px[x0 + x, y0 + y][0] < 90 and px[x0 + x, y0 + y][2] < 90) for x in range(W)] for y in range(H)]
    seen = [[False] * W for _ in range(H)]
    boxes = []
    for y in range(H):
        for x in range(W):
            if solid[y][x] and not seen[y][x]:
                st = [(x, y)]
                seen[y][x] = True
                a = b = x
                c = d = y
                while st:
                    cx, cy = st.pop()
                    a, b, c, d = min(a, cx), max(b, cx), min(c, cy), max(d, cy)
                    for dy in range(-gap, gap + 1):
                        for dx in range(-gap, gap + 1):
                            nx, ny = cx + dx, cy + dy
                            if 0 <= nx < W and 0 <= ny < H and solid[ny][nx] and not seen[ny][nx]:
                                seen[ny][nx] = True
                                st.append((nx, ny))
                if b - a + 1 >= least and d - c + 1 >= least:
                    boxes.append((a + x0, c + y0, b + x0 + 1, d + y0 + 1))
    return boxes


SETS = {  # name: (region of the sheet, blobs in the order they play)
    'blast_m': ((0, 50, 353, 330), [11, 9, 7, 2, 0, 21, 18, 20, 17, 13, 15]),
    'blast_b': ((0, 50, 353, 330), [32, 30, 28, 38, 36, 33, 45, 47, 41, 43, 48]),
    'blast_h': ((0, 1500, 353, 1800), [5, 4, 3, 0, 1, 2, 10, 9, 8, 7, 14, 13, 12, 20, 18, 17]),
}
cut = {}
found = {}
for name, (region, order) in SETS.items():
    if region not in found:
        found[region] = find(*region)
    for i, n in enumerate(order):
        frame = im.crop(found[region][n]).convert('RGBA')
        fp = frame.load()
        for y in range(frame.height):
            for x in range(frame.width):
                if green(fp[x, y]):
                    fp[x, y] = (0, 0, 0, 0)
        cut['%s_%d' % (name, i)] = frame
W = 400
x = y = row = 0
frames = {}
for name, frame in cut.items():
    if x + frame.width > W:
        x, y, row = 0, y + row + 1, 0
    frames[name] = [x, y, frame.width, frame.height]
    x += frame.width + 1
    row = max(row, frame.height)
atlas = Image.new('RGBA', (W, y + row), (0, 0, 0, 0))
for name, frame in cut.items():
    atlas.paste(frame, tuple(frames[name][:2]))
out = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'godot', 'assets', 'blast')
os.makedirs(out, exist_ok=True)
atlas.save(os.path.join(out, 'sprites.png'))
json.dump(frames, open(os.path.join(out, 'sprites.json'), 'w'), indent=0)
print('wrote', len(frames), 'sprites,', atlas.size)
