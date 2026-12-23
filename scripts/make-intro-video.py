"""Render a ~25 s vertical intro video for FitTrack (1080x1920, 30 fps) with a synthesized soundtrack.

Usage: python scripts/make-intro-video.py [out.mp4]
Needs Pillow, numpy and ffmpeg on PATH.
"""
import math, os, subprocess, sys, wave
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "Marketing", "FitTrack-intro.mp4")
os.makedirs(os.path.dirname(OUT), exist_ok=True)

W, H, FPS, S = 1080, 2340, 30, 2          # app-screen canvas (iPhone 9:19.5), S = supersampling
SW, SH = W * S, H * S
YOFF = (H - 1920) / 2                      # scenes are laid out for 1920 tall
OW, OH = 1080, 1920                         # output video size (portrait)

# ---------- palette (Theme.swift) ----------
def hx(v): return ((v >> 16) & 255, (v >> 8) & 255, v & 255)
BG, CARD, RAISED, HIGH = hx(0x0A0A0E), hx(0x131318), hx(0x1C1C23), hx(0x282831)
TEXT, TEXT2, TEXT3 = hx(0xF4F4F6), hx(0x9D9DA8), hx(0x62626D)
EMBER, AQUA, GOLD = hx(0xFF6A45), hx(0x5CD6E8), hx(0xE6C07E)
G_EMBER = (hx(0xFF8A4C), hx(0xFF3D71))
G_AQUA = (hx(0x7BE8F2), hx(0x3B8BFF))
G_GOLD = (hx(0xF5DCA8), hx(0xD49B45))
PINK, BLUE = hx(0xFF3D71), hx(0x3B8BFF)

# ---------- fonts ----------
FD = r"C:\Windows\Fonts"
_fc = {}
def font(name, size):
    k = (name, size)
    if k not in _fc:
        _fc[k] = ImageFont.truetype(os.path.join(FD, name), int(size * S))
    return _fc[k]
BOLD, SEMI, REG, LIGHT, BLACK = "segoeuib.ttf", "seguisb.ttf", "segoeui.ttf", "segoeuil.ttf", "seguibl.ttf"

# ---------- math helpers ----------
def clamp(x, a=0.0, b=1.0): return max(a, min(b, x))
def prog(t, a, b): return clamp((t - a) / (b - a)) if b > a else float(t >= a)
def ease(x): x = clamp(x); return 1 - (1 - x) ** 3
def ease_io(x): x = clamp(x); return 3 * x * x - 2 * x * x * x
def back(x):
    x = clamp(x); c1 = 1.70158; c3 = c1 + 1
    return 1 + c3 * (x - 1) ** 3 + c1 * (x - 1) ** 2
def mix(c1, c2, t): return tuple(int(a + (b - a) * t) for a, b in zip(c1, c2))
def P(v): return int(round(v * S))

# ---------- image helpers ----------
def lin_grad(w, h, c1, c2, vertical=False):
    t = np.linspace(0, 1, h if vertical else w, dtype=np.float32)
    col = np.array(c1, np.float32)[None, :] * (1 - t[:, None]) + np.array(c2, np.float32)[None, :] * t[:, None]
    arr = np.broadcast_to(col[:, None, :], (h, w, 3)) if vertical else np.broadcast_to(col[None, :, :], (h, w, 3))
    return Image.fromarray(arr.astype(np.uint8), "RGB")

def colorize(mask, fill):
    """mask: L image. fill: rgb tuple or (c1,c2) gradient (horizontal)."""
    w, h = mask.size
    if isinstance(fill[0], tuple):
        img = lin_grad(w, h, fill[0], fill[1]).convert("RGBA")
    else:
        img = Image.new("RGBA", (w, h), fill + (255,))
    img.putalpha(mask)
    return img

_tc = {}
def text_img(s, fnt, fill):
    key = (s, id(fnt), str(fill))
    if key in _tc: return _tc[key]
    pad = P(4)
    asc, desc = fnt.getmetrics()
    w = int(fnt.getlength(s)) + 2 * pad
    m = Image.new("L", (w, asc + desc + 2 * pad))
    ImageDraw.Draw(m).text((pad, pad), s, font=fnt, fill=255, anchor="la")
    img = colorize(m, fill)
    if len(_tc) > 400: _tc.clear()
    _tc[key] = img
    return img

def with_alpha(img, a):
    if a >= 0.999: return img
    img = img.copy()
    al = img.getchannel("A").point(lambda v: int(v * a))
    img.putalpha(al)
    return img

def blit(cv, img, x, y, anchor="lt", alpha=1.0, scale=1.0):
    """x, y in 1080-space. anchor: l/c/r + t/m/b."""
    if alpha <= 0.003: return
    if abs(scale - 1) > 1e-3:
        img = img.resize((max(1, int(img.width * scale)), max(1, int(img.height * scale))), Image.BICUBIC)
    img = with_alpha(img, alpha)
    px, py = P(x), P(y + YOFF)
    if anchor[0] == "c": px -= img.width // 2
    elif anchor[0] == "r": px -= img.width
    if anchor[1] == "m": py -= img.height // 2
    elif anchor[1] == "b": py -= img.height
    cv.alpha_composite(img, (px, py)) if px >= 0 and py >= 0 and px + img.width <= SW and py + img.height <= SH else _safe_comp(cv, img, px, py)

def _safe_comp(cv, img, px, py):
    x0, y0 = max(0, px), max(0, py)
    x1, y1 = min(SW, px + img.width), min(SH, py + img.height)
    if x1 <= x0 or y1 <= y0: return
    cv.alpha_composite(img.crop((x0 - px, y0 - py, x1 - px, y1 - py)), (x0, y0))

def glow(img, radius, strength=1.0):
    """Return a padded, blurred copy of img (plus pad) to blit behind it."""
    pad = P(radius) * 2
    big = Image.new("RGBA", (img.width + 2 * pad, img.height + 2 * pad))
    big.alpha_composite(img, (pad, pad))
    small = big.resize((max(1, big.width // 8), max(1, big.height // 8)), Image.BILINEAR)
    small = small.filter(ImageFilter.GaussianBlur(max(1, P(radius) / 8)))
    g = small.resize(big.size, Image.BILINEAR)
    return with_alpha(g, strength), pad / S

def blit_glow(cv, img, x, y, anchor="lt", alpha=1.0, radius=40, strength=0.9, scale=1.0):
    g, pad = glow(img, radius, strength)
    # convert anchor to top-left so the padded glow lines up
    w, h = img.width * scale / S, img.height * scale / S
    lx = x - (w / 2 if anchor[0] == "c" else w if anchor[0] == "r" else 0)
    ty = y - (h / 2 if anchor[1] == "m" else h if anchor[1] == "b" else 0)
    blit(cv, g, lx - pad * scale, ty - pad * scale, "lt", alpha, scale)
    blit(cv, img, lx, ty, "lt", alpha, scale)

def rrect(w, h, r, fill, outline=None, ow=1.5):
    img = Image.new("RGBA", (P(w), P(h)))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((0, 0, P(w) - 1, P(h) - 1), P(r), fill=fill + (255,) if len(fill) == 3 else fill)
    if outline:
        d.rounded_rectangle((0, 0, P(w) - 1, P(h) - 1), P(r), outline=outline, width=P(ow))
    return img

def card(w, h, r=44, glow_col=None):
    img = rrect(w, h, r, CARD)
    if glow_col:  # soft colour wash from the top, like PremiumCard(glow:)
        wash = lin_grad(P(w), P(h), glow_col, CARD, vertical=True).convert("RGBA")
        a = np.linspace(0.22, 0, P(h), dtype=np.float32)[:, None] * np.ones((1, P(w)), np.float32)
        mask = np.array(img.getchannel("A"), np.float32) / 255 * a
        wash.putalpha(Image.fromarray((mask * 255).astype(np.uint8)))
        img.alpha_composite(wash)
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((0, 0, P(w) - 1, P(h) - 1), P(r), outline=(255, 255, 255, 30), width=P(1.5))
    return img

_conic = {}
def conic(size, c1, c2):
    key = (size, c1, c2)
    if key not in _conic:
        yy, xx = np.mgrid[0:size, 0:size].astype(np.float32) - (size - 1) / 2
        ang = (np.degrees(np.arctan2(yy, xx)) + 90) % 360 / 360  # 0 at top, clockwise
        arr = np.array(c1, np.float32) * (1 - ang[..., None]) + np.array(c2, np.float32) * ang[..., None]
        _conic[key] = Image.fromarray(arr.astype(np.uint8), "RGB").convert("RGBA")
    return _conic[key]

def ring(r, width, frac, grad, track_alpha=22):
    """Ring of radius r (centre line), stroke width, filled fraction from 12 o'clock clockwise."""
    size = P(2 * r + width) + 4
    c = size / 2
    out = Image.new("RGBA", (size, size))
    box = (c - P(r + width / 2), c - P(r + width / 2), c + P(r + width / 2), c + P(r + width / 2))
    if track_alpha:
        tr = Image.new("L", (size, size)); ImageDraw.Draw(tr).ellipse(box, outline=track_alpha, width=P(width))
        out.alpha_composite(colorize(tr, (255, 255, 255)))
    if frac > 0.002:
        m = Image.new("L", (size, size)); d = ImageDraw.Draw(m)
        a0, a1 = -90, -90 + 360 * min(frac, 0.9999)
        d.arc(box, a0, a1, fill=255, width=P(width))
        for a in (a0, a1):  # round caps
            ex, ey = c + P(r) * math.cos(math.radians(a)), c + P(r) * math.sin(math.radians(a))
            d.ellipse((ex - P(width / 2), ey - P(width / 2), ex + P(width / 2), ey + P(width / 2)), fill=255)
        g = conic(size, grad[0], grad[1]).copy(); g.putalpha(m)
        out.alpha_composite(g)
    return out

_bg = {}
def background(accent, cy=0.18):
    key = (accent, cy)
    if key not in _bg:
        w, h = W // 2, H // 2
        yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
        d = np.sqrt(((xx - w / 2) / w) ** 2 + ((yy - h * cy) / (h * 0.85)) ** 2)
        k = np.clip(1 - d / 0.9, 0, 1) ** 2 * 0.28
        base = np.array(BG, np.float32); acc = np.array(accent, np.float32)
        arr = base * (1 - k[..., None]) + acc * k[..., None]
        _bg[key] = Image.fromarray(arr.astype(np.uint8), "RGB").resize((SW, SH), Image.BICUBIC).convert("RGBA")
    return _bg[key].copy()

def appear(t, start, dur=0.5):
    p = ease(prog(t, start, start + dur))
    return p, (1 - p) * 46  # alpha, y offset

def header(cv, t, tag, title, sub, grad, y=250):
    a, dy = appear(t, 0.05)
    blit(cv, text_img(tag, font(BOLD, 30), grad), 540, y + dy, "ct", a)
    a, dy = appear(t, 0.15)
    for i, line in enumerate(title.split("\n")):
        blit(cv, text_img(line, font(BOLD, 86), TEXT), 540, y + 56 + i * 104 + dy, "ct", a)
    a, dy = appear(t, 0.3)
    n = title.count("\n") + 1
    blit(cv, text_img(sub, font(REG, 36), TEXT2), 540, y + 76 + n * 104 + dy, "ct", a)

# ---------- scenes (t = local seconds) ----------
ICON = Image.open(os.path.join(ROOT, "Resources", "AppIcon.png")).convert("RGBA")

def dumbbell_disc(radius):
    """Centre of the app icon (dumbbell on dark disc), feathered to a circle."""
    crop_r = 280
    c = ICON.crop((512 - crop_r, 512 - crop_r, 512 + crop_r, 512 + crop_r))
    m = Image.new("L", c.size); ImageDraw.Draw(m).ellipse((6, 6, c.width - 6, c.height - 6), fill=255)
    m = m.filter(ImageFilter.GaussianBlur(6))
    c.putalpha(m)
    return c.resize((P(radius * 2), P(radius * 2)), Image.LANCZOS)
DISC = dumbbell_disc(205)

def icon_rounded(size):
    img = ICON.resize((P(size), P(size)), Image.LANCZOS)
    m = Image.new("L", img.size); ImageDraw.Draw(m).rounded_rectangle((0, 0, img.width - 1, img.height - 1), int(img.width * 0.225), fill=255)
    img.putalpha(m)
    return img

def s_intro(cv, t, D):
    cx, cy = 540, 820
    p = ease_io(prog(t, 0.15, 1.4))
    rg = ring(232, 46, 0.75 * p, (G_EMBER[0], G_EMBER[1]))
    # rotate so the arc ends at 9 o'clock like the icon (start at top)
    blit_glow(cv, rg, cx, cy, "cm", 1, radius=36, strength=0.8 * p)
    a = ease(prog(t, 0.7, 1.4))
    blit(cv, DISC, cx, cy, "cm", a, scale=0.85 + 0.15 * back(prog(t, 0.7, 1.4)))
    a, dy = appear(t, 1.3, 0.6)
    blit(cv, text_img("FitTrack", font(BOLD, 132), TEXT), 540, 1130 + dy, "ct", a)
    a, dy = appear(t, 1.6, 0.6)
    blit(cv, text_img("Your training, all in one place.", font(REG, 42), TEXT2), 540, 1320 + dy, "ct", a)
    a, dy = appear(t, 1.9, 0.6)
    blit(cv, text_img("STRENGTH  ·  CARDIO  ·  RECOVERY", font(BOLD, 28), G_EMBER), 540, 1410 + dy, "ct", a)

SETS = [(60, 10), (65, 8), (70, 6), (70, 6)]
def s_sets(cv, t, D):
    header(cv, t, "01 · WORKOUTS", "Log every set.", "Tick it off. Watch the volume climb.", G_EMBER)
    a, dy = appear(t, 0.35)
    x0, y0, cw, ch = 90, 690, 900, 820
    blit(cv, card(cw, ch, glow_col=EMBER), x0, y0 + dy, "lt", a)
    # header row
    ic = rrect(96, 96, 28, (0, 0, 0)); ic = colorize(ic.getchannel("A"), G_EMBER)
    blit(cv, ic, x0 + 48, y0 + 48 + dy, "lt", a)
    db = DISC.resize((P(84), P(84)), Image.LANCZOS)
    blit(cv, text_img("B", font(BLACK, 54), TEXT), x0 + 96, y0 + 96 + dy, "cm", a)
    blit(cv, text_img("Bench Press", font(SEMI, 46), TEXT), x0 + 172, y0 + 46 + dy, "lt", a)
    blit(cv, text_img("Chest · 4 sets", font(REG, 32), TEXT2), x0 + 172, y0 + 104 + dy, "lt", a)
    vol = 0.0
    for i, (kg, reps) in enumerate(SETS):
        ra, rdy = appear(t, 0.55 + i * 0.12, 0.45)
        ry = y0 + 200 + i * 122 + rdy
        row = rrect(cw - 72, 104, 30, RAISED)
        blit(cv, row, x0 + 36, ry, "lt", ra)
        blit(cv, text_img(f"SET {i+1}", font(BOLD, 26), TEXT3), x0 + 72, ry + 52, "lm", ra)
        blit(cv, text_img(f"{kg} kg", font(SEMI, 40), TEXT), x0 + 230, ry + 52, "lm", ra)
        blit(cv, text_img(f"×  {reps} reps", font(REG, 36), TEXT2), x0 + 420, ry + 52, "lm", ra)
        ck = prog(t, 1.15 + i * 0.42, 1.45 + i * 0.42)
        vol += kg * reps * ease(ck)
        cx, cy = x0 + cw - 100, ry + 52
        circ = Image.new("L", (P(64), P(64))); ImageDraw.Draw(circ).ellipse((0, 0, P(64) - 1, P(64) - 1), outline=255, width=P(4))
        blit(cv, colorize(circ, HIGH), cx, cy, "cm", ra)
        if ck > 0:
            fill = Image.new("L", (P(64), P(64))); fd = ImageDraw.Draw(fill); fd.ellipse((0, 0, P(64) - 1, P(64) - 1), fill=255)
            f = colorize(fill, G_EMBER)
            chk = ImageDraw.Draw(f)
            chk.line([(P(18), P(33)), (P(28), P(43)), (P(47), P(22))], fill=TEXT + (255,), width=P(6), joint="curve")
            blit_glow(cv, f, cx, cy, "cm", ra, radius=18, strength=0.7, scale=back(ck))
    a2, dy2 = appear(t, 0.9)
    blit(cv, text_img("VOLUME", font(BOLD, 26), TEXT3), x0 + 72, y0 + ch - 70 + dy2, "lm", a2)
    blit(cv, text_img(f"{int(vol):,} kg", font(SEMI, 46), G_EMBER), x0 + cw - 72, y0 + ch - 70 + dy2, "rm", a2)
    # PR chip
    pr = prog(t, 3.0, 3.35)
    if pr > 0:
        chip = rrect(330, 74, 37, (0, 0, 0)); chip = colorize(chip.getchannel("A"), G_GOLD)
        ImageDraw.Draw(chip).text((chip.width // 2, chip.height // 2), "NEW PR · 70 kg", font=font(BOLD, 28), fill=BG + (255,), anchor="mm")
        blit_glow(cv, chip, 540, 1600, "cm", ease(pr), radius=24, strength=0.6, scale=back(pr))

def fmt_clock(s): return f"0:{int(s):02d}"
def s_timer(cv, t, D):
    header(cv, t, "02 · INTERVAL TIMER", "Push. Rest. Repeat.", "Work and rest rounds with haptic cues.", G_AQUA)
    cx, cy, r = 540, 1080, 300
    a = ease(prog(t, 0.3, 0.8))
    work_end = 2.0
    if t < work_end:
        remain = 12 * (1 - prog(t, 0.4, work_end)); frac = remain / 12 if t > 0.4 else 1
        grad, label, lc = G_EMBER, "WORK", EMBER
        shown = math.ceil(remain - 1e-6)
    else:
        el = prog(t, work_end, D) * 7
        remain = 15 - el; frac = remain / 15
        grad, label, lc = G_AQUA, "REST", AQUA
        shown = math.ceil(remain - 1e-6)
    rg = ring(r, 40, frac * (0.2 + 0.8 * ease(prog(t, 0.3, 0.9))) if t < 0.9 else frac, grad)
    flash = 1 - prog(t, work_end, work_end + 0.5) if t >= work_end else 0
    blit_glow(cv, rg, cx, cy, "cm", a, radius=40, strength=0.75 + 0.5 * flash)
    sc = 1 + 0.08 * flash
    blit(cv, text_img(label, font(BOLD, 34), lc), cx, cy - 150, "cm", a, scale=sc)
    blit(cv, text_img(fmt_clock(shown), font(LIGHT, 170), TEXT), cx, cy + 10, "cm", a, scale=sc)
    rnd = 3 if t >= work_end else 2
    blit(cv, text_img(f"Round {rnd + 1 if t >= work_end else 3} of 8", font(SEMI, 34), TEXT2), cx, cy + 150, "cm", a)
    # round dots
    for i in range(8):
        dx = cx - 7 * 26 + i * 52
        done = i < (3 if t >= work_end else 2)
        cur = i == (3 if t >= work_end else 2)
        d = Image.new("L", (P(26), P(26))); ImageDraw.Draw(d).ellipse((0, 0, P(26) - 1, P(26) - 1), fill=255)
        col = grad if done else (lc if cur else HIGH)
        sc2 = 1 + 0.25 * (0.5 + 0.5 * math.sin(t * 8)) if cur else 1
        blit(cv, colorize(d, col), dx, 1500, "cm", a, scale=sc2)
    a2, dy = appear(t, 0.8)
    blit(cv, text_img("30 / 15  ×  8", font(SEMI, 40), TEXT3), 540, 1580 + dy, "ct", a2)

def route_pts():
    pts = []
    for i in range(400):
        u = i / 399
        x = 200 + 680 * u + 70 * math.sin(u * 7.0)
        y = 1300 - 440 * u + 120 * math.sin(u * 4.2 + 0.6) - 60 * math.sin(u * 11)
        pts.append((x, y))
    return pts
ROUTE = route_pts()

def map_card():
    x0, y0, cw, ch = 90, 680, 900, 760
    img = rrect(cw, ch, 44, hx(0x0F0F14))
    d = ImageDraw.Draw(img)
    for gx in range(0, cw, 90): d.line([(P(gx), 0), (P(gx), P(ch))], fill=(255, 255, 255, 10), width=P(1.5))
    for gy in range(0, ch, 90): d.line([(0, P(gy)), (P(cw), P(gy))], fill=(255, 255, 255, 10), width=P(1.5))
    streets = [[(0, 200), (300, 260), (620, 180), (900, 240)], [(150, 0), (230, 380), (170, 760)],
               [(560, 0), (520, 400), (640, 760)], [(0, 560), (420, 520), (900, 600)]]
    for s in streets: d.line([(P(a), P(b)) for a, b in s], fill=(255, 255, 255, 22), width=P(10), joint="curve")
    d.ellipse((P(620), P(300), P(820), P(470)), fill=(92, 214, 232, 16))
    m = Image.new("L", img.size); ImageDraw.Draw(m).rounded_rectangle((0, 0, img.width - 1, img.height - 1), P(44), fill=255)
    img.putalpha(Image.fromarray(np.minimum(np.array(img.getchannel("A")), np.array(m))))
    ImageDraw.Draw(img).rounded_rectangle((0, 0, img.width - 1, img.height - 1), P(44), outline=(255, 255, 255, 30), width=P(1.5))
    return img
MAP = None

def s_route(cv, t, D):
    global MAP
    if MAP is None: MAP = map_card()
    header(cv, t, "03 · GPS ROUTES", "Map every run.", "Live distance, pace and elevation.", G_AQUA)
    a, dy = appear(t, 0.3)
    x0, y0 = 90, 680
    blit(cv, MAP, x0, y0 + dy, "lt", a)
    p = ease_io(prog(t, 0.6, D - 0.5))
    n = max(2, int(len(ROUTE) * p))
    lay = Image.new("RGBA", (P(900), P(760)))
    d = ImageDraw.Draw(lay)
    pts = [(P(x - x0), P(y - 680)) for x, y in ROUTE[:n]]
    step = 6
    for i in range(0, n - 1, step):
        seg = pts[i:i + step + 1]
        col = mix(G_AQUA[0], G_AQUA[1], i / len(ROUTE))
        d.line(seg, fill=col + (255,), width=P(14), joint="curve")
        for q in (seg[0], seg[-1]): d.ellipse((q[0] - P(7), q[1] - P(7), q[0] + P(7), q[1] + P(7)), fill=col + (255,))
    sx, sy = pts[0]
    d.ellipse((sx - P(16), sy - P(16), sx + P(16), sy + P(16)), fill=TEXT + (255,))
    d.ellipse((sx - P(9), sy - P(9), sx + P(9), sy + P(9)), fill=BLUE + (255,))
    if t > 0.6:
        hx_, hy_ = pts[-1]
        pulse = 0.5 + 0.5 * math.sin(t * 7)
        rr = P(26 + 14 * pulse)
        d.ellipse((hx_ - rr, hy_ - rr, hx_ + rr, hy_ + rr), fill=AQUA + (int(70 * (1 - pulse) + 30),))
        d.ellipse((hx_ - P(16), hy_ - P(16), hx_ + P(16), hy_ + P(16)), fill=TEXT + (255,))
    blit_glow(cv, lay, x0, y0 + dy, "lt", a, radius=22, strength=0.6)
    stats = [(f"{5.24 * p:.2f}", "km"), ("5'12\"", "pace /km"), (f"{int(86 * p)}", "m climbed")]
    for i, (v, l) in enumerate(stats):
        sa, sdy = appear(t, 0.7 + i * 0.1)
        cx = 240 + i * 300
        blit(cv, text_img(v, font(SEMI, 64), TEXT if i else G_AQUA), cx, 1500 + sdy, "ct", sa)
        blit(cv, text_img(l, font(REG, 30), TEXT2), cx, 1594 + sdy, "ct", sa)

ZONES = [("Z1", "Recovery", "95–114", 0.34, BLUE), ("Z2", "Endurance", "114–133", 0.62, AQUA),
         ("Z3", "Tempo", "133–152", 0.88, GOLD), ("Z4", "Threshold", "152–171", 0.46, EMBER),
         ("Z5", "Max", "171–190", 0.18, PINK)]
def heart_shape(size, fill):
    s = P(size); img = Image.new("L", (s, s)); d = ImageDraw.Draw(img)
    r = s * 0.27
    d.ellipse((s * 0.5 - 2 * r, s * 0.12, s * 0.5, s * 0.12 + 2 * r), fill=255)
    d.ellipse((s * 0.5, s * 0.12, s * 0.5 + 2 * r, s * 0.12 + 2 * r), fill=255)
    d.polygon([(s * 0.5 - 2 * r + s * 0.012, s * 0.12 + r * 1.25), (s * 0.5 + 2 * r - s * 0.012, s * 0.12 + r * 1.25), (s * 0.5, s * 0.92)], fill=255)
    return colorize(img, fill)
HEART = heart_shape(110, G_EMBER)

def s_heart(cv, t, D):
    header(cv, t, "04 · HEART & FITNESS", "Train in the zone.", "Heart-rate zones and your VO₂max.", G_EMBER)
    a, dy = appear(t, 0.3)
    beat = (t * 2.3) % 1
    pulse = 1 + 0.14 * math.exp(-beat * 7)
    blit_glow(cv, HEART, 300, 800 + dy, "cm", a, radius=26, strength=0.8, scale=pulse)
    bpm = int(118 + 24 * ease(prog(t, 0.3, 1.6)))
    num = text_img(str(bpm), font(LIGHT, 150), TEXT)
    blit(cv, num, 380, 800 + dy, "lm", a)
    blit(cv, text_img("bpm", font(SEMI, 40), TEXT2), 380 + num.width / S + 6, 836 + dy, "lm", a)
    ca, cdy = appear(t, 0.45)
    x0, y0, cw = 90, 940, 900
    blit(cv, card(cw, 600, glow_col=GOLD), x0, y0 + cdy, "lt", ca)
    blit(cv, text_img("Heart-rate zones", font(SEMI, 38), TEXT), x0 + 48, y0 + 40 + cdy, "lt", ca)
    for i, (z, name, rng, f, col) in enumerate(ZONES):
        za, zdy = appear(t, 0.6 + i * 0.08)
        y = y0 + 130 + i * 92 + cdy + zdy
        cur = i == 2
        blit(cv, text_img(z, font(BOLD, 30), col if cur else TEXT2), x0 + 48, y + 26, "lm", za)
        blit(cv, text_img(name, font(REG, 26), TEXT if cur else TEXT3), x0 + 110, y + 26, "lm", za)
        bw = 400
        track = rrect(bw, 22, 11, HIGH)
        blit(cv, track, x0 + 290, y + 15, "lt", za)
        fw = bw * f * ease(prog(t, 0.75 + i * 0.08, 1.6 + i * 0.08))
        if fw > 22:
            bar = rrect(fw, 22, 11, col)
            (blit_glow if cur else blit)(cv, bar, x0 + 290, y + 15, "lt", za, **({"radius": 14, "strength": 0.8} if cur else {}))
        blit(cv, text_img(rng, font(REG, 24), TEXT3), x0 + cw - 44, y + 26, "rm", za)
    va = ease(prog(t, 1.8, 2.3))
    chip = rrect(520, 88, 44, (0, 0, 0)); chip = colorize(chip.getchannel("A"), G_GOLD)
    ImageDraw.Draw(chip).text((chip.width // 2, chip.height // 2), "VO₂max 48 · Excellent", font=font(BOLD, 34), fill=BG + (255,), anchor="mm")
    blit_glow(cv, chip, 540, 1630, "cm", va, radius=26, strength=0.6, scale=back(prog(t, 1.8, 2.3)))

def glass(level, w=120, h=160):
    img = Image.new("RGBA", (P(w), P(h)))
    poly = [(P(6), P(6)), (P(w - 6), P(6)), (P(w - 20), P(h - 6)), (P(20), P(h - 6))]
    if level > 0:
        fm = Image.new("L", img.size); ImageDraw.Draw(fm).polygon(poly, fill=255)
        top = P(6) + (P(h - 12)) * (1 - level)
        cut = Image.new("L", img.size); ImageDraw.Draw(cut).rectangle((0, top, img.width, img.height), fill=255)
        fm = Image.fromarray(np.minimum(np.array(fm), np.array(cut)))
        water = lin_grad(img.width, img.height, G_AQUA[0], G_AQUA[1], vertical=True).convert("RGBA"); water.putalpha(fm)
        img.alpha_composite(water)
    ImageDraw.Draw(img).line(poly + [poly[0]], fill=(255, 255, 255, 70), width=P(4), joint="curve")
    return img

def s_water(cv, t, D):
    header(cv, t, "05 · HYDRATION & MUSIC", "Stay in rhythm.", "Water reminders and your own playlists.", G_AQUA)
    a, dy = appear(t, 0.3)
    x0, y0, cw = 90, 660, 900
    blit(cv, card(cw, 520, glow_col=AQUA), x0, y0 + dy, "lt", a)
    filled = 0
    for i in range(8):
        lv = ease_io(prog(t, 0.6 + i * 0.22, 0.95 + i * 0.22)) if i < 6 else 0
        filled += lv > 0.98
        gx = x0 + 130 + (i % 4) * 213
        gy = y0 + 70 + (i // 4) * 190
        blit(cv, glass(lv), gx, gy + dy, "ct", a)
    blit(cv, text_img(f"{filled} / 8 glasses", font(SEMI, 44), TEXT), x0 + 48, y0 + 460 + dy, "lm", a)
    blit(cv, text_img(f"{filled * 250} ml", font(SEMI, 44), G_AQUA), x0 + cw - 48, y0 + 460 + dy, "rm", a)
    # mini player
    ma, mdy = appear(t, 0.9)
    py0 = 1240
    blit(cv, card(cw, 300, glow_col=EMBER), x0, py0 + mdy, "lt", ma)
    art = rrect(170, 170, 34, (0, 0, 0)); art = colorize(art.getchannel("A"), G_EMBER)
    ImageDraw.Draw(art).text((art.width // 2, art.height // 2), "♪", font=font("seguisym.ttf", 96), fill=TEXT + (255,), anchor="mm")
    blit(cv, art, x0 + 44, py0 + 44 + mdy, "lt", ma)
    blit(cv, text_img("UP NEXT", font(BOLD, 24), TEXT3), x0 + 250, py0 + 60 + mdy, "lt", ma)
    blit(cv, text_img("Morning Run Mix", font(SEMI, 42), TEXT), x0 + 250, py0 + 98 + mdy, "lt", ma)
    blit(cv, text_img("My Music", font(REG, 30), TEXT2), x0 + 250, py0 + 156 + mdy, "lt", ma)
    # play/pause bars
    for k in (0, 1):
        bar = rrect(14, 56, 7, TEXT)
        blit(cv, bar, x0 + cw - 110 + k * 30, py0 + 90 + mdy, "lt", ma)
    pw = 580
    blit(cv, rrect(pw, 10, 5, HIGH), x0 + 250, py0 + 236 + mdy, "lt", ma)
    f = 0.2 + 0.5 * prog(t, 0.9, D)
    blit(cv, rrect(pw * f, 10, 5, EMBER), x0 + 250, py0 + 236 + mdy, "lt", ma)
    # equaliser
    for k in range(5):
        hh = 14 + 30 * abs(math.sin(t * (5 + k * 1.7) + k))
        blit(cv, rrect(10, hh, 5, EMBER), x0 + cw - 220 + k * 18, py0 + 120 - hh / 2 + mdy, "lt", ma)

PILLS = ["Workouts", "Timer", "Routes", "Heart", "Water", "Music"]
def s_outro(cv, t, D):
    p = prog(t, 0.1, 0.8)
    ic = icon_rounded(360)
    blit_glow(cv, ic, 540, 760, "cm", ease(p), radius=60, strength=0.55, scale=0.6 + 0.4 * back(p))
    a, dy = appear(t, 0.6)
    blit(cv, text_img("FitTrack", font(BOLD, 128), TEXT), 540, 1000 + dy, "ct", a)
    a, dy = appear(t, 0.8)
    blit(cv, text_img("Train smarter. Every day.", font(REG, 46), TEXT2), 540, 1180 + dy, "ct", a)
    # pills in two rows
    rows = [PILLS[:3], PILLS[3:]]
    for r, row in enumerate(rows):
        widths = [font(SEMI, 32).getlength(s) / S + 64 for s in row]
        tot = sum(widths) + 20 * (len(row) - 1)
        x = 540 - tot / 2
        for j, s in enumerate(row):
            k = r * 3 + j
            pa, pdy = appear(t, 1.1 + k * 0.08, 0.4)
            pill = rrect(widths[j], 70, 35, RAISED, outline=(255, 255, 255, 38))
            col = [EMBER, AQUA, AQUA, EMBER, AQUA, GOLD][k]
            ImageDraw.Draw(pill).text((pill.width // 2, pill.height // 2), s, font=font(SEMI, 32), fill=col + (255,), anchor="mm")
            blit(cv, pill, x, 1310 + r * 92 + pdy, "lt", pa)
            x += widths[j] + 20
    a, dy = appear(t, 1.8)
    blit(cv, text_img("Built for iPhone", font(BOLD, 28), G_EMBER), 540, 1580 + dy, "ct", a)

SCENES = [(s_intro, 3.2, EMBER), (s_sets, 3.8, EMBER), (s_timer, 3.6, AQUA), (s_route, 3.6, BLUE),
          (s_heart, 3.6, PINK), (s_water, 3.6, AQUA), (s_outro, 3.8, EMBER)]
TOTAL = sum(d for _, d, _ in SCENES)
FADE = 0.28

def render_screen(T):
    """Returns (screen image W x H, scene index, local t)."""
    acc = 0
    for i, (fn, D, col) in enumerate(SCENES):
        if T < acc + D or i == len(SCENES) - 1:
            t = T - acc
            cv = background(col)
            fn(cv, t, D)
            img = cv.convert("RGB").resize((PHONE_SW, PHONE_SH), Image.LANCZOS)
            k = 1.0
            if t < FADE and acc > 0: k = ease(t / FADE)
            if t > D - FADE and i < len(SCENES) - 1: k = min(k, ease((D - t) / FADE))
            if k < 1: img = Image.blend(Image.new("RGB", img.size, BG), img, max(0.0, k))
            return img, i, t
        acc += D

# ---------- phone frame ----------
PHONE_SH = 1640
PHONE_SW = round(PHONE_SH * W / H)
BEZEL = 20
PW, PH = PHONE_SW + 2 * BEZEL, PHONE_SH + 2 * BEZEL
PX, PY = (OW - PW) // 2, (OH - PH) // 2
SCR_R, PH_R = 104, 104 + BEZEL

def _rr_mask(w, h, r, ss=4):
    m = Image.new("L", (w * ss, h * ss)); ImageDraw.Draw(m).rounded_rectangle((0, 0, w * ss - 1, h * ss - 1), r * ss, fill=255)
    return m.resize((w, h), Image.LANCZOS)
SCREEN_MASK = _rr_mask(PHONE_SW, PHONE_SH, SCR_R)

def _phone_body():
    ss = 3
    img = Image.new("RGBA", ((PW + 16) * ss, PH * ss))
    d = ImageDraw.Draw(img)
    ox = 8 * ss
    # side buttons
    for (x, y, h) in [(-5, 300, 70), (-5, 410, 120), (-5, 550, 120), (PW - 1, 440, 180)]:
        d.rounded_rectangle(((x + 8) * ss, y * ss, (x + 14) * ss, (y + h) * ss), 3 * ss, fill=(44, 44, 52, 255))
    d.rounded_rectangle((ox, 0, ox + PW * ss - 1, PH * ss - 1), PH_R * ss, fill=(22, 22, 27, 255))
    d.rounded_rectangle((ox, 0, ox + PW * ss - 1, PH * ss - 1), PH_R * ss, outline=(92, 92, 104, 255), width=3 * ss)
    d.rounded_rectangle((ox + 7 * ss, 7 * ss, ox + (PW - 7) * ss, (PH - 7) * ss), (PH_R - 7) * ss, outline=(8, 8, 10, 255), width=4 * ss)
    return img.resize((PW + 16, PH), Image.LANCZOS)
PHONE = None

def _island():
    ss = 4; w, h = 200, 58
    m = Image.new("L", (w * ss, h * ss)); ImageDraw.Draw(m).rounded_rectangle((0, 0, w * ss - 1, h * ss - 1), h * ss // 2, fill=255)
    img = Image.new("RGBA", (w, h), (0, 0, 0, 255)); img.putalpha(m.resize((w, h), Image.LANCZOS))
    return img
ISLAND = None

_obg = {}
def out_bg(accent):
    if accent not in _obg:
        yy, xx = np.mgrid[0:OH, 0:OW].astype(np.float32)
        d = np.sqrt(((xx - OW / 2) / OW) ** 2 + ((yy - OH * 0.45) / OH) ** 2)
        k = np.clip(1 - d / 0.75, 0, 1) ** 2 * 0.35
        base = np.array(hx(0x060609), np.float32); acc = np.array(accent, np.float32)
        arr = base * (1 - k[..., None]) + acc * k[..., None]
        img = Image.fromarray(arr.astype(np.uint8), "RGB")
        # soft drop shadow under the phone
        sh = Image.new("L", (OW, OH)); ImageDraw.Draw(sh).rounded_rectangle((PX + 10, PY + 40, PX + PW - 10, PY + PH + 30), PH_R, fill=200)
        sh = sh.filter(ImageFilter.GaussianBlur(40))
        img = Image.composite(Image.new("RGB", (OW, OH), (0, 0, 0)), img, sh)
        _obg[accent] = img
    return _obg[accent]

def status_bar(scr):
    d = ImageDraw.Draw(scr)
    f = ImageFont.truetype(os.path.join(FD, SEMI), 30)
    d.text((86, 50), "9:41", font=f, fill=TEXT, anchor="lm")
    x = PHONE_SW - 70  # battery
    d.rounded_rectangle((x, 38, x + 44, 62), 7, outline=(200, 200, 205), width=2)
    d.rounded_rectangle((x + 4, 42, x + 34, 58), 4, fill=TEXT)
    d.rectangle((x + 46, 45, x + 49, 55), fill=(200, 200, 205))
    for j in range(4):  # signal
        h = 8 + j * 5
        d.rounded_rectangle((x - 70 + j * 10, 61 - h, x - 63 + j * 10, 61), 2, fill=TEXT)

def render_frame(T):
    global PHONE, ISLAND
    if PHONE is None: PHONE, ISLAND = _phone_body(), _island()
    scr, i, t = render_screen(T)
    D = SCENES[i][1]
    bg = out_bg(SCENES[i][2])
    if t < FADE and i > 0:
        bg = Image.blend(out_bg(SCENES[i - 1][2]), bg, 0.5 + 0.5 * t / FADE)
    elif t > D - FADE and i < len(SCENES) - 1:
        bg = Image.blend(bg, out_bg(SCENES[i + 1][2]), 0.5 * (t - (D - FADE)) / FADE)
    frame = bg.copy().convert("RGBA")
    frame.alpha_composite(PHONE, (PX - 8, PY))
    status_bar(scr)
    scr = scr.convert("RGBA"); scr.putalpha(SCREEN_MASK)
    frame.alpha_composite(scr, (PX + BEZEL, PY + BEZEL))
    frame.alpha_composite(ISLAND, (OW // 2 - ISLAND.width // 2, PY + BEZEL + 22))
    frame = frame.convert("RGB")
    # end of video: fade everything out
    k = 1 - prog(T, TOTAL - 0.6, TOTAL)
    if k < 1: frame = Image.blend(Image.new("RGB", frame.size, (0, 0, 0)), frame, k)
    return frame

# ---------- soundtrack ----------
def soundtrack(path):
    sr = 44100; n = int(sr * TOTAL); t = np.arange(n) / sr
    out = np.zeros(n, np.float32)
    bpm = 120; beat = 60 / bpm
    def add(sig, start):
        i = int(start * sr); j = min(n, i + len(sig))
        if i < n: out[i:j] += sig[: j - i]
    kl = int(0.35 * sr); kt = np.arange(kl) / sr
    kick = np.sin(2 * np.pi * (45 * kt + (110 / 18) * (1 - np.exp(-kt * 18)))) * np.exp(-kt * 9)
    rng = np.random.default_rng(1)
    hl = int(0.06 * sr); hat = rng.standard_normal(hl) * np.exp(-np.arange(hl) / sr * 70)
    hat = np.diff(hat, prepend=0) * 0.5
    cl = int(0.2 * sr); clap = rng.standard_normal(cl) * np.exp(-np.arange(cl) / sr * 22) * 0.5
    start = 1.4  # drums enter after the logo draws
    b = start
    k = 0
    while b < TOTAL - 1.2:
        add(kick * 0.9, b)
        add(hat * 0.35, b + beat / 2)
        if k % 2 == 1: add(clap * 0.45, b)
        b += beat; k += 1
    # chord pad + bass: Am  F  C  G  (2 bars each)
    chords = [[220.0, 261.63, 329.63], [174.61, 220.0, 261.63], [196.0, 261.63, 329.63], [196.0, 246.94, 293.66]]
    bar = beat * 4
    pad = np.zeros(n, np.float32)
    for ci in range(int(TOTAL / (bar * 2)) + 1):
        ch = chords[ci % 4]; s0 = ci * bar * 2; s1 = s0 + bar * 2
        i0, i1 = int(s0 * sr), min(n, int(s1 * sr))
        if i0 >= n: break
        tt = t[i0:i1] - s0
        env = np.minimum(1, tt / 0.3) * np.minimum(1, (s1 - s0 - tt) / 0.3)
        sig = sum(np.sin(2 * np.pi * f * tt) + 0.3 * np.sin(2 * np.pi * f * 2.003 * tt) for f in ch) / len(ch)
        bass = np.sin(2 * np.pi * ch[0] / 2 * tt) * (0.6 + 0.4 * np.abs(np.sin(np.pi * tt / beat)))
        pad[i0:i1] += (sig * 0.22 + bass * 0.32) * env
    out += pad * np.minimum(1, t / 1.5)
    # whoosh at each scene change
    acc = 0
    for _, D, _ in SCENES[:-1]:
        acc += D
        wl = int(0.5 * sr); w = rng.standard_normal(wl)
        w = np.convolve(w, np.ones(30) / 30, mode="same") * np.sin(np.linspace(0, np.pi, wl)) ** 2
        add(w * 0.9, acc - 0.35)
    # ending: final hit + fade
    add(kick * 1.0, TOTAL - 3.8 + 0.1)
    fade = np.clip((TOTAL - t) / 1.6, 0, 1)
    out *= fade
    out /= np.max(np.abs(out)) * 1.12
    stereo = np.stack([out, out], 1)
    with wave.open(path, "wb") as wf:
        wf.setnchannels(2); wf.setsampwidth(2); wf.setframerate(sr)
        wf.writeframes((stereo * 32767).astype(np.int16).tobytes())

def main():
    if len(sys.argv) > 2 and sys.argv[2] == "--stills":
        for i, T in enumerate([2.6, 6.0, 8.6, 12.5, 16.4, 20.0, 24.0]):
            render_frame(T).save(os.path.splitext(OUT)[0] + f"-still{i}.png")
        return
    wav = os.path.splitext(OUT)[0] + ".wav"
    soundtrack(wav)
    nframes = int(TOTAL * FPS)
    ff = subprocess.Popen(["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{OW}x{OH}",
                           "-r", str(FPS), "-i", "-", "-i", wav, "-c:v", "libx264", "-preset", "medium", "-crf", "18",
                           "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "192k", "-shortest", "-movflags", "+faststart", OUT],
                          stdin=subprocess.PIPE)
    for f in range(nframes):
        ff.stdin.write(render_frame(f / FPS).tobytes())
        if f % 60 == 0: print(f"frame {f}/{nframes}", flush=True)
    ff.stdin.close(); ff.wait()
    os.remove(wav)
    print("wrote", OUT)

if __name__ == "__main__":
    main()
