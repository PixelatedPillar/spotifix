# Draws Spotifix's alternate app icons: 1024x1024 RGB PNGs, no transparency (icons/README.md).
# Every one is the Spotify mark (a round badge with three arcs) given a look of its own. The Disco ones recolour
# icons/20th_Anniversary.png, which has to sit beside this folder.
#
#   python make_icons.py OUT_DIR [NAME ...]
import math, os, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageChops

OUT = sys.argv[1]
HERE = os.path.dirname(os.path.abspath(__file__))
N = 2048          # drawn at twice the size, then scaled down for smooth edges
FINAL = 1024
rng = np.random.default_rng(11)

# ---------------------------------------------------------------- helpers

def hexrgb(h):
    h = h.lstrip('#'); return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))

def solid(col):
    return Image.new('RGB', (N, N), hexrgb(col))

def linear(c1, c2, angle=135, stops=None):
    a = math.radians(angle)
    y, x = np.mgrid[0:N, 0:N] / (N - 1)
    t = (x - 0.5) * math.cos(a) + (y - 0.5) * math.sin(a)
    t = (t - t.min()) / (t.max() - t.min())
    cols = stops or [c1, c2]
    cols = [np.array(hexrgb(c), float) for c in cols]
    seg = len(cols) - 1
    idx = np.minimum((t * seg).astype(int), seg - 1)
    f = t * seg - idx
    out = np.zeros((N, N, 3))
    for i in range(seg):
        m = idx == i
        out[m] = cols[i] * (1 - f[m, None]) + cols[i + 1] * f[m, None]
    return Image.fromarray(out.clip(0, 255).astype(np.uint8), 'RGB')

def mesh(base, blobs):
    img = np.zeros((N, N, 3), float) + np.array(hexrgb(base), float)
    y, x = np.mgrid[0:N, 0:N] / (N - 1)
    for (cx, cy, r, col, k) in blobs:
        d = np.sqrt((x - cx) ** 2 + (y - cy) ** 2) / r
        w = np.exp(-d ** 2 * 2.2) * k
        img = img * (1 - w[..., None]) + np.array(hexrgb(col), float)[None, None] * w[..., None]
    return Image.fromarray(img.clip(0, 255).astype(np.uint8), 'RGB')

def grain(img, amount=4):
    a = np.array(img).astype(np.int16)
    a += rng.integers(-amount, amount + 1, size=a.shape[:2], dtype=np.int16)[..., None]
    return Image.fromarray(a.clip(0, 255).astype(np.uint8), 'RGB')

def paint(bg, fill, mask):
    # `fill` (a colour or an image) over `bg` where `mask` is.
    src = fill if isinstance(fill, Image.Image) else solid(fill)
    return Image.composite(src.convert('RGB'), bg.convert('RGB'), mask)

def scaled(mask, k):
    return mask.point(lambda v: int(min(255, v * k)))

def blur(mask, r):
    return mask.filter(ImageFilter.GaussianBlur(r * N))

# ---------------------------------------------------------------- the mark

# The three arcs on a 168-unit badge (its centre at 84,84), from the logo's own outline: each a quadratic through
# its two cap centres and the middle of the stroke, with the stroke's width.
ARCS = [((34.5, 57.0), (85.0, 52.6), (138.0, 67.5), 16.0),
        ((38.0, 84.0), (84.4, 80.6), (128.0, 96.0), 13.0),
        ((41.0, 109.7), (82.7, 106.6), (119.5, 117.5), 10.6)]

def disc(cx=0.5, cy=0.5, r=0.36):
    m = Image.new('L', (N, N), 0)
    ImageDraw.Draw(m).ellipse([(cx - r) * N, (cy - r) * N, (cx + r) * N, (cy + r) * N], fill=255)
    return m

def arcs(cx=0.5, cy=0.5, r=0.36, widen=1.0):
    m = Image.new('L', (N, N), 0)
    d = ImageDraw.Draw(m)
    s = r * N / 84.0
    ox, oy = cx * N - 84 * s, cy * N - 84 * s
    for (p0, mid, p2, w) in ARCS:
        c = (2 * mid[0] - (p0[0] + p2[0]) / 2, 2 * mid[1] - (p0[1] + p2[1]) / 2)
        rad = w / 2 * s * widen
        steps = 600
        for i in range(steps + 1):
            t = i / steps
            x = (1 - t) ** 2 * p0[0] + 2 * (1 - t) * t * c[0] + t ** 2 * p2[0]
            y = (1 - t) ** 2 * p0[1] + 2 * (1 - t) * t * c[1] + t ** 2 * p2[1]
            X, Y = ox + x * s, oy + y * s
            d.ellipse([X - rad, Y - rad, X + rad, Y + rad], fill=255)
    return m

def logo(cx=0.5, cy=0.5, r=0.36):
    # The badge with its arcs cut out.
    return ImageChops.subtract(disc(cx, cy, r), arcs(cx, cy, r))

def shadow(bg, mask, k=0.35, r=0.02, dy=0.012):
    sh = blur(mask, r).transform((N, N), Image.AFFINE, (1, 0, 0, 0, 1, -dy * N))
    return paint(bg, '#000000', scaled(sh, k))

def glow(bg, mask, col, k=1.0, r=0.04):
    return paint(bg, col, scaled(blur(mask, r), k))

# ---------------------------------------------------------------- the looks

def disco(hue=None, sat=1.0, val=1.0, chrome=False):
    # The 20th anniversary disco ball in another colour: only its green moves, the black and the sparkles stay.
    src = Image.open(os.path.join(HERE, '..', '20th_Anniversary.png')).convert('RGB').resize((N, N), Image.LANCZOS)
    hsv = np.array(src.convert('HSV')).astype(float)
    h, s, v = hsv[..., 0], hsv[..., 1], hsv[..., 2]
    green = (np.abs(h - 95) < 40) & (s > 30)
    if chrome:
        s = np.where(green, s * 0.12, s)
        h = np.where(green, 150, h)
    else:
        h = np.where(green, hue * 255, h)
        s = np.where(green, np.clip(s * sat, 0, 255), s)
        v = np.where(green, np.clip(v * val, 0, 255), v)
    out = np.stack([h, s, v], -1).clip(0, 255).astype(np.uint8)
    return Image.fromarray(out, 'HSV').convert('RGB')

def knockout(bg, fill='#FFFFFF', r=0.36, cy=0.5, drop=True):
    m = logo(0.5, cy, r)
    if drop: bg = shadow(bg, m)
    return paint(bg, fill, m)

def neon():
    # The badge as a neon sign: tubes for the ring and the arcs, a hot core in each.
    bg = grain(mesh('#0B0710', [(0.5, 0.5, 0.7, '#1D1026', 0.8)]), 5)
    r = 0.34
    ring = ImageChops.subtract(disc(0.5, 0.5, r), disc(0.5, 0.5, r - 0.026))
    tubes = ImageChops.lighter(ring, arcs(0.5, 0.5, r * 0.9, widen=0.62))
    bg = glow(bg, tubes, '#FF2E88', 1.0, 0.05)
    bg = glow(bg, tubes, '#FF5FA8', 1.0, 0.015)
    bg = paint(bg, '#FFD6E8', tubes)
    core = tubes.filter(ImageFilter.MinFilter(13))
    return paint(bg, '#FFFFFF', core)

def glass():
    bg = mesh('#07060D', [(0.2, 0.22, 0.45, '#1ED760', 0.9), (0.85, 0.3, 0.42, '#00B3FF', 0.8),
                          (0.6, 0.88, 0.48, '#8B5CF6', 0.85)])
    pane = Image.blend(bg.filter(ImageFilter.GaussianBlur(N * 0.06)), solid('#FFFFFF'), 0.2)
    badge = disc(0.5, 0.5, 0.37)
    bg = shadow(bg, badge, 0.3)
    bg = paint(bg, pane, badge)
    rim = ImageChops.subtract(badge, disc(0.5, 0.5, 0.364))
    bg = paint(bg, '#FFFFFF', scaled(rim, 0.55))
    return paint(bg, '#FFFFFF', arcs(0.5, 0.5, 0.37))

def holo():
    # Iridescent foil on black.
    y, x = np.mgrid[0:N, 0:N] / (N - 1)
    ang = np.arctan2(y - 0.5, x - 0.5)
    t = (ang / (2 * np.pi) + 0.5 + 0.15 * np.sin(x * 9 + y * 6)) % 1
    hsv = np.stack([t * 255, np.full_like(t, 120), np.full_like(t, 250)], -1).astype(np.uint8)
    foil = Image.fromarray(hsv, 'HSV').convert('RGB')
    bg = grain(solid('#050507'), 3)
    m = logo(0.5, 0.5, 0.37)
    bg = glow(bg, m, '#B9A6FF', 0.5, 0.05)
    return paint(bg, foil, m)

def chrome():
    # Liquid metal: a banded vertical gradient with a sky reflection.
    metal = linear(None, None, 90, stops=['#FFFFFF', '#9AA3AE', '#F4F6F8', '#4A515B', '#D8DDE3', '#7C8591'])
    bg = linear('#1B1E24', '#050608', 90)
    m = logo(0.5, 0.5, 0.37)
    bg = shadow(bg, m, 0.6)
    bg = paint(bg, metal, m)
    rim = ImageChops.subtract(disc(0.5, 0.5, 0.37), disc(0.5, 0.5, 0.362))
    return paint(bg, '#FFFFFF', scaled(rim, 0.6))

# Spotifix originals. These start with geometry only, so one recipe works for
# the large gallery artwork and for the much smaller iPhone and iPad variants.
def spectrum(t, colors):
    table = np.array([hexrgb(color) for color in colors], np.float32)
    x = t.clip(0, 1) * (len(table) - 1)
    i = np.minimum(x.astype(np.int32), len(table) - 2)
    return table[i] + (table[i + 1] - table[i]) * (x - i)[..., None]

def face(radius):
    axis = (np.arange(N, dtype=np.float32) + 0.5 - N / 2) / (N * radius)
    x, y = axis[None, :], axis[:, None]
    return x, y, np.hypot(x, y)

def render(pixels):
    return Image.fromarray(np.rint(pixels).clip(0, 255).astype(np.uint8))

def garnet():
    # A polished cabochon. Light entering at upper left gathers at the lower rim.
    r = 0.381
    x, y, d = face(r)
    light = -0.39 * x - 0.92 * y
    rim = np.exp(-((d - 0.975) / 0.019) ** 2)
    glass = spectrum(0.57 - light * 0.37 + 0.18 * x - 0.21 * d * d,
                     ['440214','830226','B60031','F0083E','FF714A'])
    glass += (np.exp(-((d - 0.90) / 0.11) ** 2) * np.maximum(-light, 0))[..., None] * [69, 45, 28]
    glass += (rim * (0.19 + 0.65 * light**4))[..., None] * [222, 147, 129]
    sheen = np.clip((0.67 - np.hypot((x + 0.27) * 0.65, (y + 0.99))) * 4, 0, 1)
    glass += (sheen * np.maximum(light, 0) ** 2)[..., None] * [132, 72, 78]
    edge = np.exp(-((d - 0.995) / 0.0045) ** 2)
    glass += (edge * np.clip(light + 0.4, 0, 1))[..., None] * [160, 192, 173]
    bg = mesh('#0D0009', [(0.3, 0, 0.88, '#480721', 1), (0.7, 0.99, 0.66, '#720C1E', 0.68)])
    badge = disc(r=r)
    bg = paint(shadow(bg, badge, 0.8, 0.036, 0.043), render(glass), badge)
    waves = arcs(r=r)
    # Hairline reflected light on the inset enamel.
    edge = waves.transform((N, N), Image.AFFINE, (1, 0, 0, 0, 1, -N * 0.003))
    bg = paint(bg, '#FF9380', scaled(blur(edge, 0.001), 0.63))
    return paint(bg, '#260110', waves)

def orbit():
    # Fine concentric machining and split bands reflected in a violet alloy.
    r = 0.38
    x, y, d = face(r)
    angle = np.arctan2(y, x)
    t = 0.5 + 0.28 * np.cos(2 * angle + 1.35) + 0.16 * np.sin(4 * angle - 0.3)
    t += 0.08 * np.sin(6 * angle + 1) - y * 0.145
    metal = spectrum(t, ['5032A3','8863ED','B7A2FF','E6E6FF','FFF8FF'])
    ring = np.cos(d * 2 * math.pi * 53)
    metal += (4 * ring + 3 * np.sin(d * 2 * math.pi * 128))[..., None]
    edge = np.where(d > 0.976, -1, 1) * (0.2 * x + 0.8 * y)
    bevel = spectrum(0.5 + edge * 0.7, ['3D2184','9986EA','FFFAFF'])
    metal = np.where((d > 0.958)[..., None], bevel, metal)
    bg = mesh('#070517', [(0.12, -0.12, 0.93, '#3E2E64', 1), (0.93, 1, 0.72, '#27115B', 0.9)])
    bg = paint(shadow(bg, disc(r=r), 0.86, 0.036, 0.041), render(metal), disc(r=r))
    return paint(bg, '#160D30', arcs(r=r, widen=1.04))

def relay():
    # Four offset screen prints on warm paper, aligned along a diagonal.
    bg = solid('#FFF1D7')
    for i, color in enumerate(['#181229', '#DD2549', '#FF6134', '#FFBE33']):
        cx, cy = 0.434 + 0.044 * i, 0.589 - 0.059 * i
        bg = paint(bg, color, disc(cx, cy, 0.301))
    return paint(bg, '#181229', arcs(cx, cy, 0.301, 1.04))

def tide():
    # Parallel slices of a cyan lens. The highlight follows each flute.
    r = 0.379
    x, y, d = face(r)
    u = x * 0.935 - y * 0.355
    v = y * 0.935 + x * 0.355
    cut = (u * 7.5 + 0.5) % 1
    wave = v - 0.42 * np.cos(u * 2.5 - 0.8) + 0.19 * (cut - 0.5)
    pixels = spectrum(0.60 - 0.39 * wave, ['191ACE','2251FF','00B7FA','24E6DF','D8FFF2'])
    pixels += ((cut ** 4 - 0.34) * 32)[..., None]
    pixels += (np.exp(-((d - 0.985) / 0.01)**2) * 0.5)[..., None] * [116, 165, 176]
    bg = mesh('#031335', [(0.25, 0.04, 0.95, '#034164', 0.86), (0.64, 1.02, 0.71, '#0F238B', 0.86)])
    bg = paint(bg, render(pixels), disc(r=r))
    return paint(bg, '#020F28', arcs(r=r, widen=1.035))

ICONS = {
    'Spotifix_Garnet': garnet,
    'Spotifix_Orbit':   orbit,
    'Spotifix_Relay':   relay,
    'Spotifix_Tide':    tide,
    'Disco_Violet':  lambda: disco(hue=0.74, sat=1.0),
    'Disco_Gold':    lambda: disco(hue=0.115, sat=1.05, val=1.08),
    'Disco_Rose':    lambda: disco(hue=0.93, sat=0.9, val=1.05),
    'Disco_Chrome':  lambda: disco(chrome=True),
    'Neon':          neon,
    'Glass':         glass,
    'Holo':          holo,
    'Chrome':        chrome,
    'Midnight':      lambda: paint(glow(grain(solid('#050508'), 3), logo(), '#7C4DFF', 0.9, 0.05), '#B69CFF', logo()),
    'Sunset':        lambda: knockout(grain(linear('#FFB347', '#E8336D', 150))),
    'Ocean':         lambda: knockout(grain(linear('#38E1FF', '#1640D6', 150))),
    'Inverted':      lambda: paint(solid('#1ED760'), '#000000', logo()),
    'Mono_Light':    lambda: paint(linear('#FFFFFF', '#E9E9EE', 160), '#0B0B0F', logo()),
    'Mono_Dark':     lambda: knockout(grain(linear('#2A2A30', '#050507', 160), 3)),
}

os.makedirs(OUT, exist_ok=True)
only = set(sys.argv[2:])
for name, draw in ICONS.items():
    if only and name not in only: continue
    img = draw().resize((FINAL, FINAL), Image.LANCZOS)
    img.save(os.path.join(OUT, name + '.png'), optimize=True)
    print('wrote', name, flush=True)
