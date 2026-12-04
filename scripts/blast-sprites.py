#!/usr/bin/env python3
"""Cuts three explosion animations out of a Metal Slug explosion sheet supplied by the project
owner and packs them into godot/assets/blast/sprites.png + sprites.json:

  blast_m_*    "normal explosion (medium)"   enemies destroyed in the air
  blast_b_*    "normal explosion (big)"      the boss breaking up
  blast_h_*    "huge explosion"              the boss blowing apart
  blast_g_*    "grenade explosion (normal)"  enemies destroyed on the ground
  blast_G_*    "grenade explosion (big)"     columns of fire from the floor as the boss dies
  blast_f_*    "fire bomb explosion (big)"   hits on the boss
  blast_fire_* "fire effect"                 flames that burn on (looped)

Every frame of the sheet's animation is kept, whole. All the frames of one animation are put on
canvases of one size, lined up as they are on the sheet (a row that shares a bottom edge stands
on one baseline; a row that shares a top edge, the smoke at the end, hangs from the height the
row before reached), so an animation plays in place without jumping or changing scale. The frames are then redrawn
as sprites: a few flat colours (a fire ramp and a smoke ramp), stray pixels smoothed away, and
a one-pixel dark outline.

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


SETS = {  # name: (region of the sheet, frames in the order they play: a blob number, or a box given outright)
    'blast_m': ((0, 50, 353, 330), [11, 10, 9, 8, 7, 6, 2, 3, 0, 1, 21, 22, 18, 19, 20, 16, 17, 12, 13, 14, 15, 23, 24, 25]),
    'blast_b': ((0, 50, 353, 330), [32, 31, 30, 29, 28, 39, 38, 37, 36, 35, 33, 34, 45, 46, 47, 40, 41, 42, 43, 44, 48, 49, 50, 51]),
    'blast_h': ((0, 1500, 353, 1800), [5, 4, 3, 0, 1, 2, 10, 9, 8, 7, 6, 14, 15, 13, 12, 11, 20, 19, 18, 16, 17, 21, 22]),
    'blast_g': ((0, 335, 353, 500), [8, 7, 6, 5, 4, 3, 2, (254, 346, 284, 405), (284, 346, 314, 405), 0, (3, 410, 33, 471), (33, 410, 62, 471),
                                    (62, 410, 92, 471), 17, 11, 12, 13, 14, 9, 10, 15]),
    'blast_G': ((0, 530, 353, 815), [7, 6, 5, 0, 1, 2, 3, 4, 15, 14, 13, 11, 12, 8, 9, 10, 18, 19, 20, 21, 22, 16, 23, 17]),
    'blast_f': ((0, 1205, 353, 1495), [9, 7, 3, 8, 0, 4, 1, 2, 6, 5, 10, 11, 30, 33, 31, 25, 26, 27, 28, 29, 24, 34, 35, 32]),
    'blast_fire': ((0, 1205, 353, 1495), [39, 40, 46, 41, 48, 47, 42, 37, 38, 43, 44, 45]),
}
INK = (20, 10, 46, 255)  # the game's outline colour
PALETTE = [(255, 255, 236), (255, 238, 130), (255, 196, 48), (250, 136, 24), (214, 76, 18), (150, 38, 16), (88, 22, 16),   # fire, hot to cool
           (176, 168, 160), (124, 116, 110), (80, 74, 72), (46, 42, 44)]                                                # smoke, light to dark
PAD = 3  # look this far outside a blob's box for the wisps that belong to it


def clean(box, whole):
    """Cut a frame out with a margin, take the green screen out properly (drop every pixel that
    leans green, cap what green is left at the stronger of red and blue so no edge keeps a tint,
    remove lone specks), and keep only what joins up with the frame itself, not a neighbour.
    Returns the image and its box on the sheet."""
    x0, y0 = max(0, box[0] - PAD), max(0, box[1] - PAD)
    x1, y1 = min(im.width, box[2] + PAD), min(im.height, box[3] + PAD)
    if whole:
        x0, y0, x1, y1 = box
    frame = im.crop((x0, y0, x1, y1)).convert('RGBA')
    fp = frame.load()
    w, h = frame.size
    for y in range(h):
        for x in range(w):
            r, g, b, _ = fp[x, y]
            if (green((r, g, b)) or g > max(r, b) + 8) and r < 190:  # bright flame cores can read a shade green: keep those
                fp[x, y] = (0, 0, 0, 0)
            else:
                fp[x, y] = (r, min(g, max(r, b)), b, 255)
    for _ in range(2):
      gone = [(x, y) for y in range(h) for x in range(w) if fp[x, y][3] and sum(
          1 for dx in (-1, 0, 1) for dy in (-1, 0, 1) if (dx or dy) and 0 <= x + dx < w and 0 <= y + dy < h and fp[x + dx, y + dy][3]) < 3]
      for x, y in gone:
          fp[x, y] = (0, 0, 0, 0)
    # keep the blobs that reach into the frame's own box
    seen = [[False] * w for _ in range(h)]
    for y in range(h):
        for x in range(w):
            if fp[x, y][3] and not seen[y][x]:
                st, blob, inside = [(x, y)], [], False
                seen[y][x] = True
                while st:
                    cx, cy = st.pop()
                    blob.append((cx, cy))
                    inside = inside or (box[0] <= cx + x0 < box[2] and box[1] <= cy + y0 < box[3])
                    for dy in (-2, -1, 0, 1, 2):
                        for dx in (-2, -1, 0, 1, 2):
                            nx, ny = cx + dx, cy + dy
                            if 0 <= nx < w and 0 <= ny < h and fp[nx, ny][3] and not seen[ny][nx]:
                                seen[ny][nx] = True
                                st.append((nx, ny))
                if not inside:
                    for bx, by in blob:
                        fp[bx, by] = (0, 0, 0, 0)
    # sprite style: the blurred, compressed source is redrawn in a few flat colours (a fire ramp
    # and a smoke ramp, each pixel taking the nearest), then pixels that stick out alone are
    # smoothed to match their neighbours, which leaves clean flat shapes
    for y in range(h):
        for x in range(w):
            if fp[x, y][3]:
                r, g, b, _ = fp[x, y]
                fp[x, y] = min(PALETTE, key=lambda c: (c[0] - r) ** 2 * 2 + (c[1] - g) ** 2 * 3 + (c[2] - b) ** 2) + (255,)
    for _ in range(2):
        swap = []
        for y in range(h):
            for x in range(w):
                if fp[x, y][3]:
                    near = [fp[x + dx, y + dy] for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)) if 0 <= x + dx < w and 0 <= y + dy < h and fp[x + dx, y + dy][3]]
                    if len(near) >= 3 and fp[x, y] not in near:
                        swap.append((x, y, max(set(near), key=near.count)))
        for x, y, c in swap:
            fp[x, y] = c
    bb = frame.getbbox() or (0, 0, 1, 1)
    return frame.crop(bb), (x0 + bb[0], y0 + bb[1], x0 + bb[2], y0 + bb[3])


cut = {}
found = {}
for name, (region, order) in SETS.items():
    if region not in found:
        found[region] = find(*region)
    got = [clean(n if isinstance(n, tuple) else found[region][n], isinstance(n, tuple)) for n in order]
    # line the frames up as the sheet has them, row by row
    rows = [[0]]
    for i in range(1, len(got)):
        a, b = got[i - 1][1], got[i][1]
        if abs((a[1] + a[3]) - (b[1] + b[3])) / 2 < 0.5 * max(a[3] - a[1], b[3] - b[1]) and b[0] > a[0]:
            rows[-1].append(i)
        else:
            rows.append([i])
    place = {}  # frame -> (top, bottom) on a shared vertical scale
    base, hang = 0, None
    for row in rows:
        tops = [got[i][1][1] for i in row]
        bots = [got[i][1][3] for i in row]
        on_top = hang is not None and len(row) > 1 and max(tops) - min(tops) < max(bots) - min(bots)
        for i in row:
            hgt = got[i][1][3] - got[i][1][1]
            if on_top:
                place[i] = (hang + got[i][1][1] - min(tops), hang + got[i][1][1] - min(tops) + hgt)
            else:
                place[i] = (base - (max(bots) - got[i][1][3]) - hgt, base - (max(bots) - got[i][1][3]))
        hang = place[row[-1]][0] if not on_top else hang
    top = min(v[0] for v in place.values())
    tall = max(v[1] for v in place.values()) - top
    wide = max(g[0].width for g in got)
    for i, (frame, _) in enumerate(got):
        canvas = Image.new('RGBA', (wide + 2, tall + 2), (0, 0, 0, 0))
        canvas.paste(frame, (1 + (wide - frame.width) // 2, 1 + place[i][0] - top))
        cp = canvas.load()  # a one-pixel dark outline, like the rest of the game's sprites
        edge = [(x, y) for y in range(tall + 2) for x in range(wide + 2) if not cp[x, y][3] and any(
            0 <= x + dx < wide + 2 and 0 <= y + dy < tall + 2 and cp[x + dx, y + dy][3] for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)))]
        for x, y in edge:
            cp[x, y] = INK
        cut['%s_%d' % (name, i)] = canvas
    print(name, len(got), 'frames', (wide, tall))
W = 1024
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
