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

def grow(mask, px):
    # A dilation by `px` pixels, for outlines.
    return mask.filter(ImageFilter.MaxFilter(int(px) | 1))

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

def cartoon():
    # A cartoon sky: flat blue, puffy clouds with a soft underside, and the badge in bright yellow with a thick
    # black ink line, the way a TV cartoon's title card is drawn.
    y = np.linspace(0, 1, N)[:, None]
    sky = np.zeros((N, N, 3)) + (np.array(hexrgb('#5DB8F5')) * (1 - y[..., None]) + np.array(hexrgb('#9ED8FF')) * y[..., None])
    bg = Image.fromarray(sky.astype(np.uint8), 'RGB')
    clouds = Image.new('L', (N, N), 0)
    d = ImageDraw.Draw(clouds)
    for (cx, cy, k) in [(0.12, 0.16, 1.0), (0.86, 0.12, 0.8), (0.08, 0.86, 1.1), (0.9, 0.82, 1.2), (0.55, 0.06, 0.6)]:
        for (dx, dy, rr) in [(-0.09, 0.02, 0.07), (-0.03, -0.03, 0.09), (0.05, -0.01, 0.08), (0.11, 0.03, 0.06), (0.01, 0.04, 0.08)]:
            r = rr * k
            X, Y = (cx + dx * k) * N, (cy + dy * k) * N
            d.ellipse([X - r * N, Y - r * N, X + r * N, Y + r * N], fill=255)
    under = clouds.transform((N, N), Image.AFFINE, (1, 0, 0, 0, 1, -0.025 * N))
    bg = paint(bg, '#FFFFFF', clouds)
    bg = paint(bg, '#D6ECFF', ImageChops.subtract(clouds, under))
    r = 0.37
    badge = disc(0.5, 0.5, r)
    ink = grow(badge, 0.05 * N)
    bg = shadow(bg, ink, k=0.25)
    bg = paint(bg, '#1A1A1A', ink)
    # The yellow, with a hard cartoon highlight up and to the left.
    bg = paint(bg, '#FFD90F', badge)
    hi = ImageChops.multiply(badge, disc(0.43, 0.42, 0.27))
    hi = ImageChops.subtract(hi, disc(0.47, 0.47, 0.28))
    bg = paint(bg, '#FFF07A', hi)
    bg = paint(bg, '#1A1A1A', arcs(0.5, 0.5, r))
    return bg

def synthwave():
    # A retro sunset: the badge as a striped sun over a neon grid.
    bg = linear(None, None, 90, stops=['#14002E', '#4A0B6B', '#B3135F', '#FF6A3D'])
    stars = Image.new('L', (N, N), 0)
    d = ImageDraw.Draw(stars)
    for _ in range(160):
        X, Y, r = rng.uniform(0, N), rng.uniform(0, N * 0.45), rng.uniform(1.5, 4.5)
        d.ellipse([X - r, Y - r, X + r, Y + r], fill=int(rng.uniform(90, 220)))
    bg = paint(bg, '#FFFFFF', stars)
    cy, r = 0.44, 0.33
    sun = linear(None, None, 90, stops=['#FFE45C', '#FF8A3D', '#FF2E88'])
    badge = disc(0.5, cy, r)
    # The sun's stripes, thicker towards the horizon.
    cuts = Image.new('L', (N, N), 0)
    d = ImageDraw.Draw(cuts)
    y0 = (cy + 0.08) * N
    for i in range(6):
        top = y0 + i * 0.045 * N
        d.rectangle([0, top, N, top + (0.006 + 0.004 * i) * N], fill=255)
    mark = ImageChops.subtract(ImageChops.subtract(badge, arcs(0.5, cy, r)), cuts)
    bg = glow(bg, badge, '#FF4FA3', 0.7, 0.06)
    bg = paint(bg, sun, mark)
    # The floor: a perspective grid below the horizon.
    hz = 0.74
    floor = Image.new('L', (N, N), 0)
    bg = paint(bg, '#12001F', Image.fromarray(((np.mgrid[0:N, 0:N][0] > hz * N) * 255).astype(np.uint8), 'L'))
    d = ImageDraw.Draw(floor)
    for i in range(-14, 15):
        d.line([(0.5 * N + i * 0.02 * N, hz * N), (0.5 * N + i * 0.16 * N, N)], fill=255, width=int(0.004 * N))
    for k in range(1, 9):
        yy = hz * N + (N - hz * N) * (k / 8) ** 1.8
        d.line([(0, yy), (N, yy)], fill=255, width=int(0.004 * N))
    bg = glow(bg, floor, '#FF2EC4', 0.9, 0.006)
    bg = paint(bg, '#FF6AD5', floor)
    return bg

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

def pixel():
    # 8-bit: the badge on a 40-cell grid, in a handheld's four greens.
    cells = 40
    # The arcs a little wider, or a cell eats them.
    badge = disc(0.5, 0.5, 0.37)
    small = ImageChops.subtract(badge, arcs(0.5, 0.5, 0.37, widen=1.12)).resize((cells, cells), Image.BOX)
    a = np.array(small).astype(float) / 255
    whole = np.array(badge.resize((cells, cells), Image.BOX)) > 127
    pal = [hexrgb(c) for c in ['#0F380F', '#306230', '#8BAC0F', '#9BBC0F']]
    out = np.zeros((cells, cells, 3), np.uint8)
    out[:] = pal[0]
    out[a > 0.5] = pal[3]
    # A one-cell shade on the badge's lower right.
    on = a > 0.5
    edge = on & ~np.roll(whole, -1, 0) | on & ~np.roll(whole, -1, 1)
    out[edge] = pal[2]
    # Its drop shadow, a cell down and right, in the second green.
    drop = np.roll(np.roll(whole, 1, 0), 1, 1) & ~whole
    out[drop] = pal[1]
    img = Image.fromarray(out, 'RGB').resize((N, N), Image.NEAREST)
    grid = Image.new('L', (N, N), 0)
    d = ImageDraw.Draw(grid)
    for i in range(cells + 1):
        p = i * N / cells
        d.line([(p, 0), (p, N)], fill=60, width=4)
        d.line([(0, p), (N, p)], fill=60, width=4)
    return paint(img, '#0F380F', grid)

def vinyl():
    bg = solid('#0B0B10')
    d = ImageDraw.Draw(bg)
    c = N / 2
    for i, r in enumerate(np.linspace(N * 0.47, N * 0.19, 50)):
        shade = 22 + (i % 2) * 9
        d.ellipse([c - r, c - r, c + r, c + r], outline=(shade, shade, shade + 4), width=int(N * 0.004))
    sheen = Image.new('L', (N, N), 0)
    ImageDraw.Draw(sheen).pieslice([c - N * 0.47, c - N * 0.47, c + N * 0.47, c + N * 0.47], 200, 245, fill=46)
    ImageDraw.Draw(sheen).pieslice([c - N * 0.47, c - N * 0.47, c + N * 0.47, c + N * 0.47], 20, 65, fill=30)
    bg = paint(bg, '#FFFFFF', blur(sheen, 0.03))
    bg = paint(bg, '#1ED760', logo(0.5, 0.5, 0.18))
    return paint(bg, '#0B0B10', disc(0.5, 0.5, 0.012))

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

def galaxy():
    bg = mesh('#03030A', [(0.25, 0.3, 0.45, '#3B1C7A', 0.8), (0.78, 0.7, 0.5, '#0E4C7A', 0.7), (0.6, 0.25, 0.3, '#7A1C5C', 0.5)])
    stars = Image.new('L', (N, N), 0)
    d = ImageDraw.Draw(stars)
    for _ in range(420):
        X, Y, r = rng.uniform(0, N), rng.uniform(0, N), rng.uniform(1.2, 4.2)
        d.ellipse([X - r, Y - r, X + r, Y + r], fill=int(rng.uniform(80, 255)))
    bg = paint(bg, '#FFFFFF', stars)
    badge = disc(0.5, 0.5, 0.33)
    bg = glow(bg, badge, '#1ED760', 0.8, 0.07)
    planet = mesh('#0B6B33', [(0.4, 0.36, 0.28, '#6BFFA8', 0.95)])
    bg = paint(bg, planet, badge)
    bg = paint(bg, '#04140B', arcs(0.5, 0.5, 0.33))
    # A ring round the planet, behind it at the top and in front at the bottom.
    ring = Image.new('L', (N, N), 0)
    ImageDraw.Draw(ring).ellipse([0.08 * N, 0.42 * N, 0.92 * N, 0.58 * N], outline=255, width=int(0.014 * N))
    ring = ring.rotate(-14, resample=Image.BICUBIC, center=(N / 2, N / 2))
    front = ImageChops.multiply(ring, Image.fromarray(((np.mgrid[0:N, 0:N][0] > N * 0.5) * 255).astype(np.uint8), 'L'))
    back = ImageChops.subtract(ring, disc(0.5, 0.5, 0.33))
    bg = paint(bg, '#E9D8FF', ImageChops.lighter(back, front))
    return bg

def pop_art():
    # Comic print: halftone dots, a cyan badge with a heavy ink line.
    bg = solid('#FFE14D')
    dots = Image.new('L', (N, N), 0)
    d = ImageDraw.Draw(dots)
    step = N / 38
    for j in range(40):
        for i in range(40):
            X = i * step + (step / 2 if j % 2 else 0)
            Y = j * step
            k = 0.18 + 0.22 * (X + Y) / (2 * N)
            r = step * k
            d.ellipse([X - r, Y - r, X + r, Y + r], fill=255)
    bg = paint(bg, '#FF4F7B', dots)
    badge = disc(0.5, 0.5, 0.36)
    ink = grow(badge, 0.045 * N)
    bg = paint(bg, '#111111', ink.transform((N, N), Image.AFFINE, (1, 0, -0.02 * N, 0, 1, -0.02 * N)))
    bg = paint(bg, '#111111', ink)
    bg = paint(bg, '#29C6F0', badge)
    return paint(bg, '#111111', arcs(0.5, 0.5, 0.36))

ICONS = {
    'Disco_Violet':  lambda: disco(hue=0.74, sat=1.0),
    'Disco_Gold':    lambda: disco(hue=0.115, sat=1.05, val=1.08),
    'Disco_Rose':    lambda: disco(hue=0.93, sat=0.9, val=1.05),
    'Disco_Chrome':  lambda: disco(chrome=True),
    'Cartoon':       cartoon,
    'Synthwave':     synthwave,
    'Neon':          neon,
    'Pixel':         pixel,
    'Vinyl':         vinyl,
    'Glass':         glass,
    'Holo':          holo,
    'Chrome':        chrome,
    'Galaxy':        galaxy,
    'Pop_Art':       pop_art,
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
