"""Tileable map textures, one retro-future theme per map (plain Python: Pillow + numpy, no Blender).

    python art/blender/scripts/make_textures.py      ->  art/textures/<theme>_<surface>_{albedo,normal[,emissive]}.jpg

Themes (references: the Consumer Aesthetics Research Institute index, cari.institute/aesthetics)
    ultra     Relay    Supergraphic Ultramodern (late 60s-70s): cream fibreglass, rounded panels, big parallel
                       stripes in brown / orange / amber that sweep across walls and floors, orange pod plastics
    laser     Spindle  Laser Grid (80s high-tech): black gloss, chrome strips, glass blocks, glowing magenta and
                       cyan grids (emissive maps, so they glow in the dark station)
    cassette  Cistern  Cassette Futurism (70s-80s hardware): beige and warm-grey housings, chunky ribs and vent
                       slots, red / orange accents, LED readouts, stencilled unit numbers

Every texture is 512 px and tiles; TILE gives the metres one copy covers as (u, v). build_map.py reads TILE from
here (via art/textures/tiles.json), so the two always agree. Normals are 256 px to keep the browser build light.
"""
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

N = 512
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "textures")
SURFACES = ["floor", "wall", "ramp", "catwalk", "deck", "bunker", "cover", "pit", "metal", "ceiling"]
THEME_OF_MAP = {"relay": "ultra", "spindle": "laser", "cistern": "cassette", "confetti": "memphis", "halcyon": "y2k"}
_base = {"floor": (4, 4), "wall": (9, 9), "ramp": (2, 2), "catwalk": (2, 2), "deck": (6, 6), "bunker": (2, 2),
         "cover": (2.6, 2.6), "pit": (4, 4), "metal": (1, 1), "ceiling": (4, 4)}
TILE = {t: dict(_base) for t in THEME_OF_MAP.values()}
TILE["cassette"]["wall"] = (6, 6)
TILE["memphis"].update({"wall": (6, 6), "floor": (3, 3), "cover": (2, 2)})
TILE["y2k"].update({"wall": (9, 9), "floor": (6, 6), "pit": (6, 6), "catwalk": (2, 2)})

yy, xx = np.mgrid[0:N, 0:N].astype(np.float32) / N
RNG = np.random.default_rng(11)


def font(px):
    for f in ("arialbd.ttf", "Arial Bold.ttf", "DejaVuSans-Bold.ttf"):
        try:
            return ImageFont.truetype(f, px)
        except OSError:
            pass
    return ImageFont.load_default()


def C(h):
    return np.array([(h >> 16) & 255, (h >> 8) & 255, h & 255], np.float32) / 255.0


def noise(cells, octaves=4, amp=0.5):
    out = np.zeros((N, N), np.float32); a = 1.0; tot = 0.0
    for o in range(octaves):
        c = cells * 2 ** o
        g = np.tile(RNG.random((c, c)).astype(np.float32), (3, 3))
        im = Image.fromarray((g * 255).astype(np.uint8)).resize((N * 3, N * 3), Image.BICUBIC)
        out += a * (np.asarray(im, np.float32)[N:2 * N, N:2 * N] / 255.0); tot += a; a *= amp
    return out / tot


def grime(k=0.1, cells=5):
    return 1 - k + 2 * k * (noise(cells) - 0.5)


def seams(nx, ny, w=0.004, bevel=0.012, ox=0.0, oy=0.0):
    """(height 0 in a seam -> 1 on the panel, seam line mask)"""
    fx = (xx * nx + ox) % 1.0; fy = (yy * ny + oy) % 1.0
    d = np.minimum(np.minimum(fx, 1 - fx) / nx, np.minimum(fy, 1 - fy) / ny)
    return np.clip((d - w) / bevel, 0, 1), (d < w * 1.6).astype(np.float32)


def rounded_panels(nx, ny, r, w=0.006):
    """Panels with rounded corners (fibreglass / plastic). r is the corner radius as a fraction of a panel."""
    fx = (xx * nx) % 1.0 - 0.5; fy = (yy * ny) % 1.0 - 0.5
    qx = np.abs(fx) - (0.5 - r); qy = np.abs(fy) - (0.5 - r)
    out = np.sqrt(np.maximum(qx, 0) ** 2 + np.maximum(qy, 0) ** 2) + np.minimum(np.maximum(qx, qy), 0) - r
    d = -out / max(nx, ny)
    return np.clip((d - w) / 0.02, 0, 1) ** 0.7, (d < w).astype(np.float32)


def band(lo, hi, coord):
    return ((coord >= lo) & (coord < hi)).astype(np.float32)


def soft(mask, px=1.5):
    im = Image.fromarray((np.clip(mask, 0, 1) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(px))
    return np.asarray(im, np.float32) / 255.0


def text_mask(txt, px, cx, cy, rot=0):
    im = Image.new("L", (N, N), 0); d = ImageDraw.Draw(im)
    f = font(px); b = d.textbbox((0, 0), txt, font=f)
    d.text((cx * N - (b[2] - b[0]) / 2 - b[0], cy * N - (b[3] - b[1]) / 2 - b[1]), txt, fill=255, font=f)
    if rot:
        im = im.rotate(rot, resample=Image.BICUBIC, center=(cx * N, cy * N))
    return np.asarray(im, np.float32) / 255.0


def paint(base, shade, *layers):
    if isinstance(base, np.ndarray) and base.ndim == 3:      # an image to paint over
        c = base * shade[..., None]
    else:
        c = (C(base) if isinstance(base, int) else base)[None, None, :] * shade[..., None]
    for m, col in layers:
        c = c * (1 - m[..., None]) + C(col)[None, None, :] * m[..., None]
    return c


def normal_from(h, strength):
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * strength
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * strength
    n = np.stack([-dx, dy, np.ones_like(h)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    return n * 0.5 + 0.5


def save(theme, name, albedo, height, strength=6.0, emissive=None):
    os.makedirs(OUT, exist_ok=True)
    p = os.path.join(OUT, f"{theme}_{name}")
    Image.fromarray((np.clip(albedo, 0, 1) * 255).astype(np.uint8)).save(p + "_albedo.jpg", quality=84, optimize=True)
    nm = Image.fromarray((normal_from(height, strength) * 255).astype(np.uint8)).resize((256, 256), Image.LANCZOS)
    nm.save(p + "_normal.jpg", quality=88, optimize=True)
    if emissive is not None:
        Image.fromarray((np.clip(emissive, 0, 1) * 255).astype(np.uint8)).save(p + "_emissive.jpg", quality=86, optimize=True)


def stripes3(coord, start, width, gap, cols):
    """Parallel supergraphic bands. Returns [(mask, colour)]."""
    out = []
    for i, c in enumerate(cols):
        lo = start + i * (width + gap)
        out.append((soft(band(lo, lo + width, coord), 0.8), c))
    return out


# ================================================================== ultra (Relay)
def ultra():
    T = "ultra"; cream, orange, amber, brown, tan = 0xF1E4C8, 0xE8642A, 0xF2A33A, 0x6B3A22, 0xC8A27A
    # floor: tan studded rubber with 2 m tiles
    h0, sm = seams(2, 2, 0.003, 0.008)
    sx = (xx * 32) % 1.0 - 0.5; sy = (yy * 32) % 1.0 - 0.5
    stud = np.clip(1 - np.sqrt(sx * sx + sy * sy) / 0.28, 0, 1) ** 0.5
    save(T, "floor", paint(tan, (0.82 + 0.18 * stud) * grime(0.08), (sm * 0.6, 0x5A3A26)), h0 * (0.7 + 0.3 * stud), 5)
    # wall: cream rounded fibreglass panels; a three-colour supergraphic band at 1.0-2.6 m that kinks up 45 degrees
    hp, lm = rounded_panels(3, 2, 0.12)
    H = (1 - yy) * 9.0                       # metres above the floor along the wall
    W = xx * 9.0
    kink = np.clip(W - 2.0, 0, 2.2) - np.clip(W - 6.0, 0, 2.2)     # up 2.2 m, along, back down: tiles sideways
    layers = stripes3(H - kink, 1.0, 0.42, 0.12, [brown, orange, amber])
    save(T, "wall", paint(cream, (0.84 + 0.16 * hp) * grime(0.06), (lm * 0.7, 0x9A8668), *layers), hp * 0.9, 6)
    # ramp: amber with three stripes running up the slope + rubber treads
    tread = band(0.0, 0.18, (yy * 12) % 1.0)
    layers = stripes3(xx, 0.36, 0.08, 0.02, [brown, orange, cream])
    save(T, "ramp", paint(amber, (0.8 + 0.2 * (1 - tread)) * grime(0.06), *layers), 1 - tread * 0.5, 4)
    # catwalk: orange perforated sheet (staggered round holes)
    col = np.floor(xx * 14)
    hx = (xx * 14) % 1.0 - 0.5; hy = (yy * 14 + 0.5 * (col % 2)) % 1.0 - 0.5
    hole = (np.sqrt(hx * hx + hy * hy) < 0.3).astype(np.float32)
    save(T, "catwalk", paint(orange, 0.85 + 0.15 * noise(10, 2), (soft(hole, 0.6) * 0.9, 0x2A1810)), 1 - hole, 7)
    # deck: cream with a big diagonal supergraphic sweep
    hp, lm = rounded_panels(2, 2, 0.08)
    coord = ((xx + yy) % 1.0) * 6.0
    layers = stripes3(coord, 1.6, 0.5, 0.14, [brown, orange, amber])
    save(T, "deck", paint(cream, (0.85 + 0.15 * hp) * grime(0.05), (lm * 0.6, 0x9A8668), *layers), hp, 5)
    # bunker: glossy orange pod plastic, big rounded panels
    hp, lm = rounded_panels(2, 2, 0.3)
    save(T, "bunker", paint(orange, (0.78 + 0.22 * hp) * grime(0.04), (lm * 0.6, 0x7A2A10)), hp, 8)
    # cover: cream crate, rounded inset frame, brown/orange stripe and a big unit number
    hp, lm = rounded_panels(1, 1, 0.12)
    num = text_mask("07", 150, 0.5, 0.6)
    layers = [(soft(band(0.18, 0.28, yy), 0.8), brown), (soft(band(0.28, 0.33, yy), 0.8), orange), (num, brown)]
    save(T, "cover", paint(cream, (0.82 + 0.18 * hp) * grime(0.06), (lm * 0.7, 0x9A8668), *layers), hp + num * 0.2, 6)
    # pit: brown with an amber grid
    h0, sm = seams(4, 4, 0.004, 0.006)
    save(T, "pit", paint(brown, 0.8 + 0.2 * noise(8, 3), (sm * 0.9, amber)), h0 * 0.6 + 0.4 * noise(12, 2), 4)
    brushed(T, 0xB8B0A2)
    ceiling_plain(T, 0x4A3A30, cream)


# ================================================================== laser (Spindle)
def laser():
    T = "laser"; black, indigo, magenta, cyan, chrome = 0x0B0A14, 0x1A1240, 0xFF3FB4, 0x3FF6FF, 0xC8CCD8
    # floor: black gloss tiles with a magenta laser grid and an airbrushed haze
    _, g1 = seams(4, 4, 0.0025, 0.004)
    h0, _ = seams(2, 2, 0.004, 0.008)
    haze = noise(3, 2)
    glow = np.clip(soft(g1, 2.5) * 0.6 + g1, 0, 1)
    save(T, "floor", paint(0x161226, 0.9 + 0.5 * haze, (g1, magenta)), h0, 4,
         emissive=glow[..., None] * C(magenta)[None, None, :] * 0.9)
    # wall: indigo panels, chrome strips, a glass-block band at 3-4.5 m and a cyan line
    hp, lm = seams(4, 3, 0.004, 0.01)
    H = (1 - yy) * 9.0
    chromeb = np.clip(band(1.0, 1.25, H) + band(5.2, 5.35, H), 0, 1)
    gb = band(3.0, 4.5, H)
    gx = (xx * 18) % 1.0; gy = ((H - 3.0) / 1.5 * 3) % 1.0
    block = gb * np.clip(1 - np.maximum(np.abs(gx - 0.5), np.abs(gy - 0.5)) * 2.2, 0, 1)
    line = band(2.55, 2.65, H)
    alb = paint(indigo, 0.75 + 0.25 * hp, (lm * 0.6, black), (chromeb, chrome),
                (gb * 0.85, 0x6A8AB8), (block * 0.6, 0xD8F0FF), (line, cyan))
    em = line[..., None] * C(cyan) + (gb * 0.25 + block * 0.35)[..., None] * C(0x6AD8FF)
    save(T, "wall", alb, hp * 0.8 + chromeb * 0.3 + block * 0.4, 6, emissive=em)
    # ramp: black with cyan tread edges
    tread = band(0.0, 0.07, (yy * 10) % 1.0)
    save(T, "ramp", paint(0x141020, 1.0 + 0.4 * noise(4, 2), (tread, cyan)), 1 - tread * 0.4, 4,
         emissive=tread[..., None] * C(cyan) * 0.8)
    # catwalk: chrome grating
    gxm = (np.abs(((xx * 16) % 1.0) - 0.5) < 0.3).astype(np.float32)
    gym = (np.abs(((yy * 4) % 1.0) - 0.5) < 0.42).astype(np.float32)
    hole = gxm * gym
    save(T, "catwalk", paint(chrome, 0.8 + 0.2 * noise(12, 3), (hole * 0.95, 0x05040A)), 1 - hole, 8)
    # deck: black with a glowing cyan inset square per 3 m
    hp, _ = seams(2, 2, 0.003, 0.01)
    d = np.maximum(np.abs((xx * 2) % 1.0 - 0.5), np.abs((yy * 2) % 1.0 - 0.5))
    sq = ((d > 0.40) & (d < 0.42)).astype(np.float32)
    save(T, "deck", paint(0x14122A, 1.0 + 0.5 * noise(3, 2), (sq, cyan)), hp, 5, emissive=soft(sq, 1)[..., None] * C(cyan))
    # bunker: glass blocks
    gx = (xx * 4) % 1.0; gy = (yy * 4) % 1.0
    d = np.maximum(np.abs(gx - 0.5), np.abs(gy - 0.5))
    block = np.clip((0.46 - d) * 12, 0, 1)
    ripple = 0.5 + 0.5 * np.sin((gx + gy * 0.6) * 28)
    save(T, "bunker", paint(0x7AA8D8, 0.6 + 0.3 * block + 0.15 * ripple, (1 - block, 0x2A3048)), block + 0.1 * ripple, 7,
         emissive=(block * 0.18)[..., None] * C(0x9AD8FF))
    # cover: black-chrome crate with an airbrushed magenta-to-orange gradient band
    hp, lm = seams(1, 1, 0.02, 0.01)
    grad = np.stack([1.0 + 0 * xx, 0.25 + 0.4 * xx, 0.7 - 0.5 * xx], -1)
    b = soft(band(0.42, 0.58, yy), 2)
    alb = paint(0x16141E, 0.9 + 0.2 * hp, (lm, chrome))
    alb = alb * (1 - b[..., None]) + grad * b[..., None]
    save(T, "cover", alb, hp, 5, emissive=b[..., None] * grad * 0.5)
    # pit (the low-gravity atrium floor): the classic laser grid, magenta on black, glowing
    _, g = seams(8, 8, 0.0018, 0.003)
    glow = np.clip(g + soft(g, 3) * 0.8, 0, 1)
    save(T, "pit", paint(0x08060F, 1 + 0.5 * noise(2, 2), (g, magenta)), 0.5 + 0.2 * noise(10, 2), 2,
         emissive=glow[..., None] * C(magenta))
    brushed(T, chrome)
    # ceiling: black panels with a cyan light-strip grid
    hp, _ = seams(4, 2, 0.004, 0.01)
    strip = band(0.47, 0.53, (yy * 2) % 1.0)
    save(T, "ceiling", paint(0x100C1C, 0.8 + 0.2 * hp, (strip, 0xBFF8FF)), hp + strip * 0.2, 5,
         emissive=strip[..., None] * C(0x8FF0FF) * 0.6)


# ================================================================== cassette (Cistern)
def cassette():
    T = "cassette"; beige, warm, dark, char, red, orange, led = 0xE3DBC8, 0xA8A296, 0x55524C, 0x2E2C2A, 0xD83A2A, 0xF08A24, 0x7CFF6A
    # floor: dark warm-grey ribbed rubber, 2 m beige-edged plates
    h0, sm = seams(2, 2, 0.004, 0.01)
    rib = 0.5 + 0.5 * np.cos(yy * 2 * np.pi * 40)
    save(T, "floor", paint(0x6A665E, (0.85 + 0.15 * rib) * grime(0.08), (sm * 0.8, beige)), h0 * (0.8 + 0.2 * rib), 5)
    # wall: beige hardware panels; vent grille band, red stripe, LED row, stencilled unit numbers
    hp, lm = seams(3, 2, 0.004, 0.01)
    H = (1 - yy) * 6.0
    vent = band(0.6, 1.3, H) * (np.abs(((xx * 60) % 1.0) - 0.5) < 0.22)
    redb = band(1.45, 1.6, H)
    darkb = band(0.0, 0.35, H)
    ledm = band(2.0, 2.06, H) * (np.abs(((xx * 24) % 1.0) - 0.5) < 0.12)
    lab = np.clip(text_mask("C-07", 46, 1 / 6, 1 - 2.6 / 6) + text_mask("C-08", 46, 4 / 6 + 1 / 6, 1 - 2.6 / 6), 0, 1)
    alb = paint(beige, (0.82 + 0.18 * hp) * grime(0.07), (lm * 0.6, 0x7A746A), (darkb, char), (vent, char), (redb, red),
                (ledm, led), (lab * 0.85, dark))
    save(T, "wall", alb, hp * 0.8 - vent * 0.6 + redb * 0.1, 6, emissive=ledm[..., None] * C(led))
    # ramp: warm grey ribbed treads with yellow/black hazard edges
    tread = band(0.0, 0.3, (yy * 14) % 1.0)
    edge = ((xx < 0.08) | (xx > 0.92)).astype(np.float32)
    haz = edge * (((xx + yy) * 14) % 1.0 < 0.5)
    save(T, "ramp", paint(warm, (0.78 + 0.22 * (1 - tread)) * grime(0.06), (edge * 0.9, 0xE8C420), (haz, char)), 1 - tread * 0.5, 4)
    # catwalk: dark grating
    gx = (np.abs(((xx * 16) % 1.0) - 0.5) < 0.32).astype(np.float32)
    gy = (np.abs(((yy * 4) % 1.0) - 0.5) < 0.42).astype(np.float32)
    save(T, "catwalk", paint(0x7A766C, 0.85 + 0.15 * noise(12, 3), (gx * gy * 0.95, 0x141210)), 1 - gx * gy, 8)
    # deck: beige console plating, a keyboard of rectangular keys and an orange accent line
    hp, lm = seams(2, 2, 0.004, 0.01)
    kx = (xx * 12) % 1.0; ky = (yy * 24) % 1.0
    key = ((np.abs(kx - 0.5) < 0.38) & (np.abs(ky - 0.5) < 0.32)).astype(np.float32) * band(0.62, 0.86, yy)
    acc = band(0.56, 0.58, yy)
    save(T, "deck", paint(beige, (0.84 + 0.16 * hp) * grime(0.06), (lm * 0.5, 0x8A8478), (key * 0.6, warm), (acc, orange)),
         hp + key * 0.3, 5)
    # bunker (the pump housing): white ribbed hardware, dark vent slots, an LED readout window
    rib = 0.5 + 0.5 * np.cos(xx * 2 * np.pi * 10)
    slot = band(0.15, 0.2, (yy * 4) % 1.0) * (np.abs(((xx * 10) % 1.0) - 0.5) < 0.35)
    win = band(0.32, 0.44, (yy * 2) % 1.0) * band(0.25, 0.75, (xx * 2) % 1.0)
    digits = (np.abs(((xx * 16) % 1.0) - 0.5) < 0.3) * band(0.35, 0.41, (yy * 2) % 1.0) * band(0.3, 0.7, (xx * 2) % 1.0)
    save(T, "bunker", paint(0xEFEBE0, (0.8 + 0.2 * rib) * grime(0.05), (slot, char), (win, 0x101410), (digits, 0xFF5A3A)),
         rib * 0.5 - slot * 0.5 - win * 0.3, 6, emissive=digits[..., None] * C(0xFF5A3A))
    # cover: chunky beige case with dark side slots, a red handle stripe and a unit number
    hp, lm = seams(1, 1, 0.03, 0.02)
    slots = band(0.12, 0.9, yy) * band(0.06, 0.16, xx) * (((yy * 16) % 1.0) < 0.5)
    num = text_mask("24", 120, 0.6, 0.55)
    save(T, "cover", paint(beige, (0.84 + 0.16 * hp) * grime(0.07), (lm, warm), (slots, char),
                           (band(0.86, 0.9, yy), red), (num * 0.9, dark)), hp - slots * 0.5, 6)
    # pit: concrete channel floor with drain slots
    h0, sm = seams(2, 2, 0.003, 0.006)
    drain = band(0.45, 0.55, (yy * 2) % 1.0) * (np.abs(((xx * 20) % 1.0) - 0.5) < 0.3)
    save(T, "pit", paint(0x8C8A84, 0.8 + 0.3 * noise(10, 4), (sm * 0.6, 0x4A4844), (drain, 0x1A1A18)), h0 - drain * 0.6, 4)
    brushed(T, 0x6C6A66)
    ceiling_plain(T, 0x4A4844, beige)


# ================================================================== memphis (Confetti)
PINK, MINT, LEMON, SKY, RED, COBALT, INK, PAPER = 0xF7A8C8, 0x9EE6C8, 0xFFE66B, 0x8FD3F4, 0xE8402A, 0x2A4BD7, 0x151515, 0xFAF7EE


def terrazzo(base, chips, density=900, size=(3, 9)):
    """Confetti terrazzo: random chips (tiling, drawn 3x3 and cropped)."""
    im = Image.new("RGB", (N * 3, N * 3), tuple(int(v * 255) for v in C(base))); d = ImageDraw.Draw(im)
    rng = np.random.default_rng(5)
    for _ in range(density):
        x, y = rng.random(2) * N; r = rng.uniform(*size); col = tuple(int(v * 255) for v in C(int(rng.choice(chips))))
        pts = [(x + r * np.cos(a) * rng.uniform(0.5, 1.2), y + r * np.sin(a) * rng.uniform(0.5, 1.2)) for a in np.linspace(0, 2 * np.pi, 6)[:-1] + rng.random()]
        for ox in (0, N, 2 * N):
            for oy in (0, N, 2 * N):
                d.polygon([(px + ox, py + oy) for px, py in pts], fill=col)
    return np.asarray(im.crop((N, N, 2 * N, 2 * N)), np.float32) / 255.0


def squiggle(bg, ink, waves=6, rows=10, amp=0.018, w=0.006):
    """Black wavy-line laminate, the Memphis signature pattern."""
    ph = (yy * rows) % 1.0 - 0.5 - amp * rows * np.sin(xx * 2 * np.pi * waves)
    m = soft((np.abs(ph) < w * rows).astype(np.float32), 0.7)
    return paint(bg, 1.0 + 0 * xx, (m, ink)), m


def memphis():
    T = "memphis"
    # floor: confetti terrazzo with 1.5 m tile seams
    h0, sm = seams(2, 2, 0.002, 0.006)
    alb = terrazzo(0xF2EEE4, [PINK, MINT, LEMON, SKY, RED, COBALT, INK], 1400, (2.5, 7))
    alb = alb * (0.92 + 0.08 * h0)[..., None] * (1 - sm[..., None] * 0.3)
    save(T, "floor", alb, h0, 4)
    # wall: pink lower half, black-and-white grid laminate band, squiggle upper, a cobalt dado line
    H = (1 - yy) * 6.0
    grid = (((xx * 24) % 1.0 < 0.06) | (((H * 4) % 1.0) < 0.06)).astype(np.float32)
    sq, sqm = squiggle(PAPER, INK, 3, 8, 0.02, 0.005)
    alb = paint(PINK, 1.0 + 0 * xx)
    up = band(2.6, 6.0, H)[..., None]
    alb = alb * (1 - up) + sq * up
    gb = band(1.6, 2.4, H)
    alb = paint(alb, 1.0 + 0 * xx, (gb, PAPER), (gb * grid, INK), (band(2.4, 2.6, H), COBALT), (band(0, 0.15, H), INK))
    save(T, "wall", alb, 0.5 + 0.1 * band(2.4, 2.6, H), 3)
    # ramp: lemon with black zigzag treads
    zz = ((yy * 8 + np.abs(((xx * 6) % 1.0) - 0.5) * 0.8) % 1.0 < 0.18).astype(np.float32)
    save(T, "ramp", paint(LEMON, 1.0 + 0 * xx, (soft(zz, 0.7), INK)), 1 - zz * 0.4, 4)
    # catwalk: mint perforated with a black edge
    hx = (xx * 12) % 1.0 - 0.5; hy = (yy * 12) % 1.0 - 0.5
    hole = (np.sqrt(hx * hx + hy * hy) < 0.22).astype(np.float32)
    save(T, "catwalk", paint(MINT, 1.0 + 0 * xx, (soft(hole, 0.6), INK)), 1 - hole, 6)
    # deck: sprinkle pattern (short coloured dashes) on paper
    im = Image.new("RGB", (N * 3, N * 3), (250, 247, 238)); d = ImageDraw.Draw(im); rng = np.random.default_rng(9)
    for _ in range(700):
        x, y = rng.random(2) * N; a = rng.random() * np.pi; L = rng.uniform(8, 16)
        col = tuple(int(v * 255) for v in C(int(rng.choice([PINK, MINT, LEMON, SKY, RED, COBALT, INK]))))
        for ox in (0, N, 2 * N):
            for oy in (0, N, 2 * N):
                d.line([(x + ox - L * np.cos(a), y + oy - L * np.sin(a)), (x + ox + L * np.cos(a), y + oy + L * np.sin(a))], fill=col, width=5)
    save(T, "deck", np.asarray(im.crop((N, N, 2 * N, 2 * N)), np.float32) / 255.0, 0.5 + 0 * xx, 1)
    # bunker: black-and-white checkerboard (columns)
    chk = (((np.floor(xx * 4) + np.floor(yy * 4)) % 2) == 0).astype(np.float32)
    save(T, "bunker", paint(PAPER, 1.0 + 0 * xx, (chk, INK)), 0.5 + 0 * xx, 1)
    # cover: glossy cobalt with a fat red stripe and lemon dots
    dx = (xx * 6) % 1.0 - 0.5; dy = (yy * 6) % 1.0 - 0.5
    dots = (np.sqrt(dx * dx + dy * dy) < 0.16).astype(np.float32) * band(0.0, 0.42, yy)
    save(T, "cover", paint(COBALT, 1.0 + 0 * xx, (band(0.55, 0.72, yy), RED), (soft(dots, 0.6), LEMON)), 0.5 + 0 * xx, 1)
    # pit: sky-blue squiggle
    sq, sqm = squiggle(SKY, INK, 4, 6, 0.02, 0.005)
    save(T, "pit", sq, 0.5 - sqm * 0.2, 2)
    brushed(T, 0xD8D8D8)
    # ceiling: white skylight grid
    hp, sm = seams(4, 4, 0.01, 0.01)
    save(T, "ceiling", paint(PAPER, 0.9 + 0.1 * hp, (sm, INK)), hp, 3, emissive=(hp * 0.5)[..., None] * C(0xFFFFFF))


# ================================================================== y2k (Halcyon Expo)
TANG, SEA, GRAPE, LIME, SILVER, GLOSS, INKY = 0xFF8A1F, 0x2FA4D9, 0x8B5CC4, 0x9BD630, 0xC9CED6, 0xF6F8FA, 0x1B2430


def swoosh(cx, cy, r, w, a0, a1):
    """A curved chrome stroke: part of a circle of radius r around (cx, cy), from angle a0 to a1 (tiles)."""
    out = np.zeros((N, N), np.float32)
    for ox in (-1, 0, 1):
        for oy in (-1, 0, 1):
            dx = xx - cx - ox; dy = yy - cy - oy
            ang = np.arctan2(dy, dx); d = np.abs(np.sqrt(dx * dx + dy * dy) - r)
            t = np.clip((ang - a0) / (a1 - a0), 0, 1)
            inside = ((ang >= a0) & (ang <= a1)).astype(np.float32)
            out = np.maximum(out, inside * np.clip(1 - d / (w * (0.25 + np.sin(np.pi * t))), 0, 1))
    return out


def y2k():
    T = "y2k"
    # floor: gloss white 1.5 m tiles, a chrome swoosh inlay sweeping across each 6 m repeat
    h0, sm = seams(4, 4, 0.0015, 0.004)
    sw = swoosh(0.5, 0.92, 0.38, 0.012, -2.75, -0.39)
    alb = paint(GLOSS, (0.95 + 0.05 * h0) * (1 - sm * 0.18), (sw * 0.9, SILVER), (soft(sw * (yy < 0.6), 0.5) * 0.35, SEA))
    save(T, "floor", alb, h0 + sw * 0.4, 3)
    # wall: white panels with a row of rounded oval cut-outs (sea-blue glow behind), a silver dado and a grape skirting
    Hh = (1 - yy) * 9.0
    ph, pm = rounded_panels(3, 2, 0.12)
    ox = ((xx * 6) % 1.0 - 0.5) / 0.4; oy = (Hh - 4.6) / 0.36
    oval = soft(((np.maximum(np.abs(ox) - 0.45, 0) / 0.55) ** 2 + oy * oy < 1).astype(np.float32), 1.0)
    alb = paint(GLOSS, 0.9 + 0.1 * ph, (pm * 0.6, SILVER), (oval, SEA), (band(2.9, 3.15, Hh), SILVER), (band(0, 0.35, Hh), GRAPE))
    save(T, "wall", alb, ph * 0.6 - oval * 0.5 + 0.2 * band(2.9, 3.15, Hh), 4,
         emissive=(oval * 0.8)[..., None] * C(SEA))
    # ramp: brushed silver with lime grip stripes
    br = noise(64, 2)
    br = np.asarray(Image.fromarray((br * 255).astype(np.uint8)).resize((N, 8)).resize((N, N), Image.BILINEAR), np.float32) / 255
    tread = band(0.0, 0.16, (yy * 6) % 1.0)
    save(T, "ramp", paint(SILVER, 0.85 + 0.2 * br, (soft(tread, 0.6), LIME)), br * 0.2 + tread * 0.5, 4)
    # catwalk: brushed aluminium, rounded slot perforations
    sx = ((xx * 8) % 1.0 - 0.5) / 0.32; sy = ((yy * 4) % 1.0 - 0.5) / 0.12
    slot = (np.maximum(np.abs(sx) - 0.6, 0) ** 2 + sy * sy < 0.16).astype(np.float32)
    save(T, "catwalk", paint(0xD3D8DF, 0.82 + 0.22 * br, (soft(slot, 0.6), INKY)), br * 0.2 + (1 - slot), 5)
    # deck: candy panel (white rounded panels; the bases themselves use solid team plastic)
    ph, pm = rounded_panels(3, 3, 0.2)
    save(T, "deck", paint(GLOSS, 0.88 + 0.12 * ph, (pm * 0.5, SILVER)), ph, 4)
    # bunker: iridescent film
    ang = (xx + yy + 0.08 * np.sin(yy * 2 * np.pi * 2)) % 1.0
    film = np.stack([0.85 + 0.15 * np.cos(2 * np.pi * (ang + s)) for s in (0.0, 0.33, 0.66)], -1)
    save(T, "bunker", film, 0.5 + 0 * xx, 1)
    # cover: glossy white plastic with soft rounded panel lines
    ph, pm = rounded_panels(2, 2, 0.3)
    save(T, "cover", paint(GLOSS, 0.9 + 0.1 * ph, (pm * 0.4, SILVER)), ph, 3)
    # pit: liquid metal, soft mottled reflections with thin chrome swoosh inlays
    lm = noise(3, 4, 0.55)
    sw2 = swoosh(0.2, 0.5, 0.45, 0.008, -1.2, 1.2)
    alb = np.stack([0.42 + 0.5 * lm, 0.45 + 0.5 * lm, 0.5 + 0.5 * lm], -1)
    alb = paint(alb, 1.0 + 0 * xx, (sw2, 0xF2F4F7))
    save(T, "pit", alb, lm * 0.3 + sw2 * 0.3, 3)
    brushed(T, 0xD0D5DC)
    ceiling_plain(T, 0xEEF2F6, SEA)


def brushed(T, col):
    br = noise(64, 2)
    br = np.asarray(Image.fromarray((br * 255).astype(np.uint8)).resize((N, 8)).resize((N, N), Image.BILINEAR), np.float32) / 255
    save(T, "metal", paint(col, 0.8 + 0.25 * br), br * 0.3, 2)


def ceiling_plain(T, col, strip_col):
    hp, _ = seams(4, 2, 0.004, 0.01)
    strip = band(0.47, 0.53, (yy * 2) % 1.0)
    save(T, "ceiling", paint(col, 0.8 + 0.2 * hp, (strip, strip_col)), hp + strip * 0.2, 5)


def main():
    if os.path.isdir(OUT):
        for f in os.listdir(OUT):
            if f.endswith(".jpg"):
                os.remove(os.path.join(OUT, f))
    ultra(); laser(); cassette(); memphis(); y2k()
    import json
    with open(os.path.join(OUT, "tiles.json"), "w") as fh:
        json.dump({"theme_of_map": THEME_OF_MAP, "tile": TILE}, fh, indent=1)
    fs = os.listdir(OUT)
    print(f"textures: {len(fs)} files, {sum(os.path.getsize(os.path.join(OUT, f)) for f in fs) / 1024:.0f} KB")


if __name__ == "__main__":
    main()
