#!/usr/bin/env python3
"""Cuts robot enemies out of two fan-ripped sprite sheets supplied by the project owner and packs
them into godot/assets/bots/sprites.png + sprites.json as bot_<name>_<frame>:

  walkers: helmet (its walk is made here: the sheet has none), turtle, gunner, shell, tank, drilltank, mech
  flyers:  dragonfly, batbot, clawbot, saucer

  scripts/bot-sprites.py <sheet with the walking mechs> <sheet with the dragonflies>

(needs numpy and scipy.) The sheets are on magenta. Sprites are found as the blobs that are not
magenta, numbered in reading order of discovery; where the sheet has frames touching, the blob is
split into its truly connected pieces, taken top row first, left to right. The sheets are
Capcom's art (see godot/assets/bots/SOURCE.txt) and are not kept in this repository; only the
cut-out atlas is, for personal use. Delete godot/assets/bots and the game uses its other enemies.
"""
import json
import os
import sys
import numpy as np
from PIL import Image
from scipy import ndimage as ndi

EIGHT = np.ones((3, 3), bool)


def load(path):
    rgb = np.asarray(Image.open(path).convert('RGB')).astype(int)
    solid = ~((abs(rgb[..., 0] - 255) < 40) & (rgb[..., 1] < 40) & (abs(rgb[..., 2] - 255) < 40))
    lab, _ = ndi.label(ndi.binary_dilation(solid, iterations=1))
    blobs = []
    for i, box in enumerate(ndi.find_objects(lab)):
        mask = np.zeros(solid.shape, bool)
        mask[box] = (lab[box] == i + 1) & solid[box]
        ys, xs = np.where(mask)
        if xs.max() - xs.min() + 1 >= 10 and ys.max() - ys.min() + 1 >= 10:
            blobs.append(mask)
    return rgb, blobs


def cut(rgb, mask):
    ys, xs = np.where(mask)
    y0, y1, x0, x1 = ys.min(), ys.max() + 1, xs.min(), xs.max() + 1
    out = np.zeros((y1 - y0, x1 - x0, 4), np.uint8)
    out[..., :3] = rgb[y0:y1, x0:x1]
    out[..., 3] = mask[y0:y1, x0:x1] * 255
    return Image.fromarray(out, 'RGBA')


def pieces(mask, least):
    """the truly connected parts of a blob that are at least `least` pixels, with the scraps
    that touch nothing big handed to the nearest part; top row first, left to right"""
    lab, n = ndi.label(mask, EIGHT)
    sizes = ndi.sum(mask, lab, range(1, n + 1))
    big = [k + 1 for k in range(n) if sizes[k] >= least]
    cores = np.isin(lab, big)
    idx = ndi.distance_transform_edt(~cores, return_distances=False, return_indices=True)
    owner = np.where(mask, lab[idx[0], idx[1]], 0)
    parts = []
    for k in big:
        m = owner == k
        ys, xs = np.where(m)
        parts.append((ys.max(), xs.min(), m))
    parts.sort(key=lambda p: (round(p[0] / 40.0), p[1]))
    return [p[2] for p in parts]


# name: (sheet, [frames]); a frame is a blob number, or (blob, piece) for a blob of several frames
BOTS = {
    'helmet': (0, [97]),  # the sheet has no walk for it (only its head opening to fire): a walk is made below
    'turtle': (0, [52, 49, 47, 50, 48, 51]),
    'gunner': (0, [8, 6, 7, 9]),
    'mech': (0, [109, 111, 115, 116]),
    'batbot': (0, [25, 26, 27, 29, 30, 31]),
    'saucer': (0, [(56, 0), (56, 1), (56, 2), 57]),
    'shell': (1, [55, 56, 53, 54]),
    'tank': (1, [(26, 0), (26, 1)]),
    'drilltank': (1, [(86, 0), (86, 1)]),
    'dragonfly': (1, [3, 0, 1, 2]),
    'clawbot': (1, [75, 76, 77, 79]),
}
sheets = [load(sys.argv[1]), load(sys.argv[2])]
frames = []
for name, (which, wanted) in BOTS.items():
    rgb, blobs = sheets[which]
    for i, f in enumerate(wanted):
        mask = blobs[f] if isinstance(f, int) else pieces(blobs[f[0]], 300)[f[1]]
        frames.append(('bot_%s_%d' % (name, i), cut(rgb, mask)))


def walk(img, waist, split):
    """A four-frame walk for a sprite the sheet only shows standing: the body above `waist`
    dips a pixel as each foot comes down, and the legs either side of column `split` lift in turn."""
    out = []
    for body, left, right in ((0, -3, 0), (1, 0, 0), (0, 0, -3), (1, 0, 0)):
        f = Image.new('RGBA', img.size, (0, 0, 0, 0))
        back = img.crop((split, waist, img.width, img.height))
        front = img.crop((0, waist, split, img.height))
        top = img.crop((0, 0, img.width, waist + 2))
        f.alpha_composite(back, (split, waist + right))
        f.alpha_composite(front, (0, waist + left))
        f.alpha_composite(top, (0, body))
        out.append(f)
    return out


standing = [f for f in frames if f[0] == 'bot_helmet_0'][0][1]
frames = [f for f in frames if f[0] != 'bot_helmet_0'] + [('bot_helmet_%d' % i, f) for i, f in enumerate(walk(standing, 22, 18))]
WIDTH = 512
x = y = row = 0
places = {}
for name, img in frames:
    if x + img.width + 1 > WIDTH:
        x, y, row = 0, y + row + 1, 0
    places[name] = [x, y, img.width, img.height]
    x += img.width + 1
    row = max(row, img.height)
sheet = Image.new('RGBA', (WIDTH, y + row), (0, 0, 0, 0))
for name, img in frames:
    sheet.paste(img, tuple(places[name][:2]))
out = os.path.join(os.path.dirname(__file__), '..', 'godot', 'assets', 'bots')
os.makedirs(out, exist_ok=True)
sheet.save(os.path.join(out, 'sprites.png'))
json.dump(places, open(os.path.join(out, 'sprites.json'), 'w'))
print(len(places), 'frames', sheet.size)
