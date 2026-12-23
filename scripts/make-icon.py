#!/usr/bin/env python3
"""Draw the FitTrack app icon (1024x1024 PNG) in the dark "Ink" theme:
near-black background with a soft Ember glow, Ember gradient goal ring with a halo,
and a light dumbbell."""
import math
import sys

from PIL import Image, ImageDraw, ImageFilter

OUT = sys.argv[1] if len(sys.argv) > 1 else "Resources/AppIcon.png"
S = 4096  # draw large, then downscale for smooth edges
FINAL = 1024

INK900 = (10, 10, 14)
INK800 = (19, 19, 24)
EMBER_A = (255, 138, 76)   # FF8A4C
EMBER_B = (255, 61, 113)   # FF3D71
TEXT = (244, 244, 246)     # F4F4F6


def lerp(a, b, t):
    return tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(len(a)))


# Background: Ink900, lifted to Ink800 towards the top, plus a soft Ember glow from the top centre
# (like PremiumCard's glow).
small = Image.new("RGB", (256, 256))
px = small.load()
for y in range(256):
    for x in range(256):
        base = lerp(INK800, INK900, y / 255)
        dist = math.hypot(x - 128, (y - 10) * 1.1) / 256
        k = max(0.0, 1 - dist / 0.85) ** 2 * 0.22
        px[x, y] = lerp(base, EMBER_B, k)
bg = small.resize((S, S), Image.BICUBIC).convert("RGBA")

c = S / 2
r, w = S * 0.34, S * 0.062
box = (c - r, c - r, c + r, c + r)
start, sweep = -90, 270  # clockwise from the top: 75% progress


def gradient_arc(width, alpha=255):
    """Arc drawn in small steps so its colour sweeps from EMBER_A to EMBER_B, with round caps."""
    layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    steps = 540
    for i in range(steps):
        t0 = i / steps
        a0 = start + sweep * t0
        a1 = start + sweep * (i + 1.5) / steps
        d.arc(box, a0, a1, fill=lerp(EMBER_A, EMBER_B, t0) + (alpha,), width=round(width))
    for ang, col in ((start, EMBER_A), (start + sweep, EMBER_B)):
        a = math.radians(ang)
        ex, ey = c + (r - w / 2) * math.cos(a), c + (r - w / 2) * math.sin(a)
        d.ellipse((ex - width / 2, ey - width / 2, ex + width / 2, ey + width / 2), fill=col + (alpha,))
    return layer


# Faint full track.
track = Image.new("RGBA", (S, S), (0, 0, 0, 0))
ImageDraw.Draw(track).ellipse(box, outline=(255, 255, 255, 20), width=round(w))

# Halo behind the ring, then the ring itself.
halo = gradient_arc(w, alpha=150).filter(ImageFilter.GaussianBlur(S * 0.03))
ring = gradient_arc(w)

# Dumbbell, drawn horizontally on its own layer and then tilted.
db = Image.new("RGBA", (S, S), (0, 0, 0, 0))
dd = ImageDraw.Draw(db)
white = TEXT + (255,)
bar_h = S * 0.055
dd.rounded_rectangle((c - S * 0.19, c - bar_h / 2, c + S * 0.19, c + bar_h / 2), radius=bar_h / 2, fill=white)
for side in (-1, 1):
    px0 = c + side * S * 0.105
    pw, ph = S * 0.07, S * 0.27
    dd.rounded_rectangle((px0 - pw / 2, c - ph / 2, px0 + pw / 2, c + ph / 2), radius=pw * 0.45, fill=white)
    px1 = c + side * S * 0.175
    pw2, ph2 = S * 0.05, S * 0.18
    dd.rounded_rectangle((px1 - pw2 / 2, c - ph2 / 2, px1 + pw2 / 2, c + ph2 / 2), radius=pw2 * 0.45, fill=white)
db = db.rotate(35, resample=Image.BICUBIC, center=(c, c))

# Soft dark shadow under the dumbbell.
shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
shadow.putalpha(db.split()[3].point(lambda v: v * 0.6))
shadow = shadow.filter(ImageFilter.GaussianBlur(S * 0.015))
shadow = shadow.transform((S, S), Image.AFFINE, (1, 0, 0, 0, 1, -S * 0.015))

out = bg
for layer in (track, halo, ring, shadow, db):
    out = Image.alpha_composite(out, layer)
out = out.convert("RGB").resize((FINAL, FINAL), Image.LANCZOS)  # iOS icons must be opaque
out.save(OUT, "PNG")
print("wrote", OUT, out.size)
