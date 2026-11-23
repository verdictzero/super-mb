# Builds the app icons from the player's head (assets/hero-head.png): the head inside its clear
# sphere on a banded blue sky. Writes godot/icon.png plus the Android launcher layers.
from PIL import Image, ImageDraw, ImageFilter

head = Image.open('assets/hero-head.png').convert('RGBA')

def sky(size):
    im = Image.new('RGBA', (size, size))
    d = ImageDraw.Draw(im)
    top, mid, bot = (26, 74, 224), (58, 184, 255), (255, 200, 240)
    bands = 10
    for i in range(bands):
        t = i / (bands - 1) * 2
        a, b, f = (top, mid, t) if t <= 1 else (mid, bot, t - 1)
        d.rectangle([0, i * size // bands, size, (i + 1) * size // bands + 1], fill=tuple(round(a[k] + (b[k] - a[k]) * f) for k in range(3)) + (255,))
    return im

def ball(size, r):  # transparent layer with the sphere and head, sphere radius r
    S = 4  # supersample for smooth edges
    full = (size * S, size * S)
    c, R = size * S / 2, r * S
    im = Image.new('RGBA', full, (0, 0, 0, 0))
    ImageDraw.Draw(im).ellipse([c - R, c - R, c + R, c + R], fill=(190, 230, 255, 70))               # glass
    hr = int(R * 0.8)
    im.alpha_composite(head.resize((hr * 2, hr * 2), Image.LANCZOS), (int(c - hr), int(c - hr)))
    top = Image.new('RGBA', full, (0, 0, 0, 0))  # drawn on its own layer so it blends over the head
    d = ImageDraw.Draw(top)
    d.ellipse([c - R * 0.72, c - R * 0.78, c - R * 0.05, c - R * 0.2], fill=(255, 255, 255, 30))     # soft highlight
    d.ellipse([c - R, c - R, c + R, c + R], outline=(30, 60, 140, 200), width=max(2, int(R * 0.035))) # rim
    d.ellipse([c - R * 0.965, c - R * 0.965, c + R * 0.965, c + R * 0.965], outline=(255, 255, 255, 215), width=max(2, int(R * 0.02)))
    d.arc([c - R * 0.82, c - R * 0.82, c + R * 0.82, c + R * 0.82], 205, 252, fill=(255, 255, 255, 235), width=max(3, int(R * 0.05)))  # glint
    im.alpha_composite(top)
    return im.resize((size, size), Image.LANCZOS)

icon = sky(512); icon.alpha_composite(ball(512, 236)); icon.save('godot/icon.png')
main = sky(192); main.alpha_composite(ball(192, 88)); main.save('godot/icon-android-192.png')
sky(432).save('godot/icon-android-bg.png')
ball(432, 132).save('godot/icon-android-fg.png')  # adaptive icons only show the middle two thirds
print('icons written')
