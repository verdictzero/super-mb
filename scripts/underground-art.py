#!/usr/bin/env python3
"""Draws the art for the underground coin rooms reached down pipes (Godot port) and writes
godot/assets/underground/cave.png, a 192x64 sheet:
  0,0   32x32  rock (walls, ceiling, under the floor)      32,0  32x32  floor top
  64,0  64x64  cave wall backdrop, tiles both ways         128,0 32x64  stalactite
  160,0 32x32  crystal cluster (decoration on the floor)   160,32 32x32 wooden prop
Original art; run again to regenerate (it is seeded, so the result is the same)."""
import os
import random
from PIL import Image

random.seed(7)
INK = (20, 10, 46, 255)
ROCK = [(58, 40, 78), (84, 60, 104), (112, 84, 132), (146, 116, 160)]   # dark to light
BACK = [(24, 14, 44), (32, 20, 56), (42, 28, 68)]
EARTH = [(88, 56, 40), (124, 82, 52), (164, 116, 70)]
sheet = Image.new('RGBA', (192, 64), (0, 0, 0, 0))
px = sheet.load()


def stones(x0, y0, w, h, cols, rows, pal, seam, wrap=True):
    """courses of rounded stones with offset joints"""
    ch = h // rows
    for r in range(rows):
        off = (r * 7) % (w // cols)
        for y in range(ch):
            for x in range(w):
                cw = w // cols
                lx = (x + off) % cw
                edge = lx == 0 or y == 0
                corner = (lx in (1, cw - 1) and y in (1, ch - 1))
                c = seam if edge or corner else pal[1]
                if not edge and not corner:
                    if y == 1 or lx == 1:
                        c = pal[2]
                    elif y == ch - 1 or lx == cw - 1:
                        c = pal[0]
                    elif random.random() < 0.06:
                        c = pal[0] if random.random() < 0.5 else pal[2]
                px[x0 + x, y0 + r * ch + y] = c + (255,) if len(c) == 3 else c


stones(0, 0, 32, 32, 2, 2, ROCK, INK)                      # rock
stones(32, 0, 32, 32, 2, 2, ROCK, INK)                     # floor top: rock with a lit earth cap
for x in range(32):
    drip = 6 + (2 if (x * 5) % 11 < 4 else 0) + (1 if x % 7 == 3 else 0)
    for y in range(drip + 1):
        c = INK if y == drip else EARTH[2] if y < 2 else EARTH[1] if y < drip - 1 else EARTH[0]
        px[32 + x, y] = c if len(c) == 4 else c + (255,)
stones(64, 0, 64, 64, 2, 4, BACK, (16, 8, 34))             # backdrop: the same courses, far darker
for _ in range(10):                                        # a few glints of ore in it
    x, y = random.randrange(64), random.randrange(64)
    px[64 + x, y] = (70, 52, 110, 255)
for y in range(64):                                        # stalactite: a tapering spike
    half = int(13 * max(0.0, 1 - y / 60.0) ** 1.4)
    if y > 58:
        half = 0 if y > 60 else 0
    for x in range(-half - 1, half + 2):
        if abs(x) > half:
            c = INK
        elif x < -half * 0.3:
            c = ROCK[3] + (255,)
        elif x > half * 0.45:
            c = ROCK[0] + (255,)
        else:
            c = ROCK[1] + (255,) if (y // 5) % 2 else ROCK[2] + (255,)
        if y <= 60:
            px[128 + 16 + x, y] = c
for cx, hh, tint in [(8, 22, (60, 220, 255)), (17, 30, (255, 80, 200)), (25, 16, (80, 255, 140))]:   # crystals
    for y in range(hh):
        half = min(4, y // 2 + 1, (hh - y) // 3 + 1)
        for x in range(-half, half + 1):
            edge = abs(x) == half
            lit = tuple(min(255, int(v * (1.25 if x < 0 else 0.75))) for v in tint)
            px[160 + cx + x, 31 - (hh - 1 - y) - 0] = INK if edge else lit + (255,)
for y in range(32):                                        # pit prop: two posts and a beam
    for x in range(32):
        post = x in range(3, 8) or x in range(24, 29)
        beam = y in range(2, 8)
        if post or beam:
            edge = (post and x in (3, 7, 24, 28) and not beam) or (beam and y in (2, 7))
            px[160 + x, 32 + y] = INK if edge else (EARTH[2] if (x + y) % 6 < 3 else EARTH[1]) + (255,)
out = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'godot', 'assets', 'underground')
os.makedirs(out, exist_ok=True)
sheet.save(os.path.join(out, 'cave.png'))
print('wrote cave.png', sheet.size)
