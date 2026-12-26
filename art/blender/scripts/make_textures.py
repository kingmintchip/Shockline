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
THEME_OF_MAP = {"relay": "ultra", "spindle": "laser", "cistern": "cassette", "confetti": "memphis", "halcyon": "y2k",
                "starlite": "googie", "coralline": "nouveau", "kosmograd": "cosmo", "gunmetal": "metalheart",
                "lumen": "scholastic",
                "whirligig": "wacky", "palmside": "vapor"}
_base = {"floor": (4, 4), "wall": (9, 9), "ramp": (2, 2), "catwalk": (2, 2), "deck": (6, 6), "bunker": (2, 2),
         "cover": (2.6, 2.6), "pit": (4, 4), "metal": (1, 1), "ceiling": (4, 4)}
TILE = {t: dict(_base) for t in THEME_OF_MAP.values()}
TILE["cassette"]["wall"] = (6, 6)
TILE["memphis"].update({"wall": (6, 6), "floor": (3, 3), "cover": (2, 2)})
TILE["y2k"].update({"wall": (9, 9), "floor": (6, 6), "pit": (6, 6), "catwalk": (2, 2)})
TILE["googie"].update({"wall": (8, 8), "floor": (6, 6), "pit": (4, 4), "deck": (6, 3), "deckb": (6, 3), "catwalk": (3, 3),
                       "ramp": (3, 3)})
TILE["nouveau"].update({"wall": (7.5, 7.5), "floor": (4, 4), "pit": (3, 3), "ramp": (2.5, 2.5), "catwalk": (3, 3),
                        "glass": (3.5, 3.5), "cover": (1.5, 1.5)})
TILE["cosmo"].update({"wall": (9, 9), "floor": (4, 4), "pit": (4, 4), "deck": (6, 3), "deckb": (6, 3), "catwalk": (4, 4),
                      "ramp": (2.5, 2.5), "cover": (2, 2)})
TILE["wacky"].update({"wall": (9, 9), "floor": (4, 4), "pit": (4, 2.5), "deck": (6, 3), "deckb": (6, 3), "catwalk": (2, 2),
                      "ramp": (2.5, 2.5), "cover": (1.5, 1.5), "bunker": (1.5, 1.5), "metal": (1, 1)})
TILE["scholastic"].update({"wall": (9, 9), "wallb": (9, 9), "floor": (4, 4), "pit": (4, 4), "deck": (6, 3), "deckb": (6, 3),
                          "catwalk": (3, 3), "ramp": (2.5, 2.5), "cover": (1.5, 1.5)})
TILE["vapor"].update({"wall": (9, 9), "floor": (4, 4), "pit": (4, 4), "deck": (6, 3), "deckb": (6, 3), "catwalk": (3, 3),
                     "ramp": (2, 2), "cover": (1.5, 1.5), "bunker": (1.5, 1.5), "metal": (1, 1), "signs": (1, 1)})
TILE["metalheart"].update({"wall": (9, 9), "floor": (2, 2), "pit": (6, 6), "catwalk": (2, 2), "ramp": (2, 2), "cover": (1.5, 1.5)})

yy, xx = np.mgrid[0:N, 0:N].astype(np.float32) / N
RNG = np.random.default_rng(11)


def font(px):
    for f in ("arialbd.ttf", "Arial Bold.ttf", "DejaVuSans-Bold.ttf"):
        try:
            return ImageFont.truetype(f, px)
        except OSError:
            pass
    return ImageFont.load_default()


def serif(px):
    for f in ("timesbd.ttf", "Times New Roman Bold.ttf", "LiberationSerif-Bold.ttf", "DejaVuSerif-Bold.ttf"):
        try:
            return ImageFont.truetype(f, px)
        except OSError:
            pass
    return font(px)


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


def text_mask(txt, px, cx, cy, rot=0, face=None):
    im = Image.new("L", (N, N), 0); d = ImageDraw.Draw(im)
    f = (face or font)(px); b = d.textbbox((0, 0), txt, font=f)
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


# ================================================================== googie (Starlite Motor Court)
G_TANG, G_TURQ, G_PINK, G_GOLD, G_CREAM, G_CHROME, G_STONE, G_INDIGO = (0xFF7A3D, 0x2BB3B1, 0xF27BA5, 0xF2B53A, 0xF6EBD2,
                                                                        0xC9CED6, 0x6B5E55, 0x2A2457)


def chips(base, cols, count, make, seed):
    """Scatter shapes over a base colour, tiling (drawn 3x3 and cropped). make(draw, x, y, colour, rng)."""
    im = Image.new("RGB", (N * 3, N * 3), tuple(int(v * 255) for v in C(base))); d = ImageDraw.Draw(im)
    rng = np.random.default_rng(seed)
    for _ in range(count):
        x, y = rng.random(2) * N; col = tuple(int(v * 255) for v in C(int(rng.choice(cols))))
        for ox in (0, N, 2 * N):
            for oy in (0, N, 2 * N):
                make(d, x + ox, y + oy, col, rng)
    return np.asarray(im.crop((N, N, 2 * N, 2 * N)), np.float32) / 255.0


def boomerang(d, x, y, col, rng, s=1.0):
    a = rng.random() * 2 * np.pi; L = rng.uniform(9, 14) * s; w = 2.4 * s
    for sgn in (-1, 1):                                   # two arms meeting at a bent elbow
        b = a + sgn * 0.55
        d.line([(x, y), (x + L * np.cos(b), y + L * np.sin(b))], fill=col, width=int(w * 2))
    d.ellipse([x - w, y - w, x + w, y + w], fill=col)


def ledgestone(courses=18, seed=3):
    """Stacked flagstone: uneven horizontal courses of stones in warm greys (tiles). Returns (albedo, height)."""
    rng = np.random.default_rng(seed)
    alb = np.zeros((N, N, 3), np.float32); h = np.zeros((N, N), np.float32)
    edges = np.cumsum(rng.uniform(0.6, 1.4, courses)); edges = np.concatenate([[0], edges / edges[-1]])
    tones = [0x9A8C80, 0x7D7068, 0x8E8378, 0x6E655E, 0xA69888, 0x857A72, 0xB0A08C, 0x77695C]
    for a, b in zip(edges, edges[1:]):
        rows = (yy[:, 0] >= a) & (yy[:, 0] < b)
        cuts = np.sort(rng.random(rng.integers(9, 15)))
        seg = np.searchsorted(cuts, xx[0]) % len(cuts)
        for k in range(len(cuts)):
            m = rows[:, None] & (seg == k)[None, :]
            alb[m] = C(int(rng.choice(tones))) * rng.uniform(0.9, 1.08)
            h[m] = rng.uniform(0.6, 1.0)
        g = rows[:, None] & ((np.abs(yy - a) < 0.006) | (np.abs(yy - b) < 0.004))
        for c in cuts:                                        # vertical joints between stones
            g |= rows[:, None] & (np.abs(xx - c) < 0.0035)
        alb[g] = C(0x4A403A); h[g] = 0
    alb *= (0.88 + 0.24 * noise(40, 3))[..., None]
    return alb, h * (0.8 + 0.2 * noise(30, 2))


def googie():
    T = "googie"
    # floor: pebble concrete (exposed aggregate) in 3 m slabs with soft joints
    h0, sm = seams(2, 2, 0.002, 0.006)
    peb = chips(0xC8BFB5, [0xA79C92, 0x7E746B, 0xE2DAD0, 0x8A7B70], 2600,
                lambda d, x, y, c, r: d.ellipse([x - 1.6, y - 1.3, x + 1.6, y + 1.3], fill=c), 21)
    alb = peb * ((0.93 + 0.07 * h0) * (1 - sm * 0.35) * grime(0.05))[..., None]
    save(T, "floor", alb, h0 + 0.15 * noise(60, 2), 3)
    # pit (the diner's lounge trench): boomerang terrazzo on cream with brass divider strips
    h0, sm = seams(2, 2, 0.0018, 0.003)
    tz = chips(G_CREAM, [G_TANG, G_TURQ, G_GOLD, G_PINK], 300, boomerang, 7)
    alb = paint(tz, 1.0 + 0 * xx, (sm, 0xC98C16))
    save(T, "pit", alb, 0.5 + 0.3 * h0, 2)
    # wall (8 m): stacked flagstone up to 5 m, a cream stucco frieze with a turquoise band and pink neon line, stone cap
    st, sh = ledgestone(30, 3)
    Hh = (1 - yy) * 8.0
    fr = band(5.0, 7.6, Hh)
    stucco = C(G_CREAM)[None, None, :] * (0.92 + 0.08 * noise(50, 3))[..., None]
    alb = st * (1 - fr[..., None]) + stucco * fr[..., None]
    alb = paint(alb, 1.0 + 0 * xx, (band(5.5, 5.9, Hh), G_TURQ), (band(6.6, 6.68, Hh), G_PINK), (band(7.6, 8.0, Hh), 0x8A7B70))
    neon = band(6.58, 6.70, Hh)
    save(T, "wall", alb, sh * (1 - fr) + fr * 0.7, 5, emissive=soft(neon, 1.5)[..., None] * C(G_PINK))
    # ramp: pebble concrete with tangerine chevrons pointing uphill
    chev = band(0.0, 0.14, ((1 - yy) * 4 - np.abs(xx - 0.5) * 1.2) % 1.0)
    save(T, "ramp", paint(peb * grime(0.04)[..., None], 1.0 + 0 * xx, (soft(chev, 0.7), G_TANG)), 0.5 + 0.3 * chev, 3)
    # catwalk (boomerang canopy roofs): cream standing-seam roof with a turquoise underline every seam
    seam = band(0.0, 0.03, (xx * 6) % 1.0)
    save(T, "catwalk", paint(G_CREAM, (0.9 + 0.1 * np.cos(((xx * 6) % 1.0) * 2 * np.pi)) * grime(0.03), (soft(seam, 0.6), 0xBFC6CE)),
         0.5 + 0.2 * np.cos(((xx * 6) % 1.0) * 2 * np.pi), 4)
    # deck (motel facade, 6 m x 3 m): cream stucco, a door, a glowing window, stone plinth (Ember tangerine, Tide turquoise)
    Hh = (1 - yy) * 3.0; Wd = xx * 6.0
    door = band(0.6, 1.6, Wd) * band(0.25, 2.3, Hh)
    win = band(2.4, 5.2, Wd) * band(1.0, 2.1, Hh)
    mull = win * ((np.abs(Wd - 3.8) < 0.04) | (np.abs(Hh - 1.55) < 0.03)).astype(np.float32)
    knob = ((Wd - 1.45) ** 2 + (Hh - 1.2) ** 2 < 0.004).astype(np.float32)
    plinth = band(0.0, 0.25, Hh); cap = band(2.75, 3.0, Hh)
    for key, col in (("deck", G_TANG), ("deckb", G_TURQ)):
        alb = paint(G_CREAM, (0.9 + 0.1 * noise(50, 3)), (plinth, G_STONE), (cap, G_PINK), (door, col), (knob, G_GOLD),
                    (win, 0xFFD69A), (mull, G_CHROME))
        save(T, key, alb, 0.6 - 0.3 * door - 0.2 * win + 0.2 * plinth, 4, emissive=(win * (1 - mull) * 0.85)[..., None] * C(0xFFC070))
    # cover: starburst laminate, turquoise with small gold sparkle bursts and a chrome edge band
    def burst(d, x, y, c, r):
        s = r.uniform(5, 9)
        for k in range(4):
            a = k * np.pi / 4
            d.line([(x - s * np.cos(a), y - s * np.sin(a)), (x + s * np.cos(a), y + s * np.sin(a))], fill=c, width=2)
    lam = chips(0x9EE3E0, [G_GOLD, 0xFFFFFF], 120, burst, 4)
    save(T, "cover", paint(lam, 1.0 + 0 * xx, (band(0.0, 0.06, yy), G_CHROME), (band(0.94, 1.0, yy), G_CHROME)), 0.5 + 0 * xx, 1)
    # bunker: glass curtain wall, warm amber behind thin chrome mullions
    mull = ((xx * 5) % 1.0 < 0.04).astype(np.float32)
    glow = np.stack([1.0 + 0 * yy, 0.84 - 0.2 * (1 - yy), 0.6 - 0.35 * (1 - yy)], -1)
    save(T, "bunker", paint(glow, 1.0 + 0 * xx, (mull, G_CHROME)), 1 - mull * 0.5, 3, emissive=((1 - mull) * 0.6)[..., None] * C(0xFFB050))
    brushed(T, 0xD6DBE2)
    ceiling_plain(T, G_INDIGO, G_PINK)


# ================================================================== nouveau (Coralline)
N_CORAL, N_TEAL, N_GLASS, N_VERD, N_GOLD, N_PEARL, N_DEEP, N_AMBER = (0xFF7A5C, 0x1F8A8A, 0x8FD3B6, 0x5FA38C, 0xC9A23A,
                                                                      0xF3EDE2, 0x0B2A3A, 0xFFC79A)


def cells(n, seed, jitter=0.85):
    """Tiling Voronoi on an n x n jittered grid: (cell id, distance to the nearest edge in cell units)."""
    rng = np.random.default_rng(seed)
    pts = 0.5 + (rng.random((n, n, 2)) - 0.5) * jitter
    gx, gy = xx * n, yy * n
    ix, iy = np.floor(gx).astype(int), np.floor(gy).astype(int)
    d1 = np.full((N, N), 9.0, np.float32); d2 = np.full((N, N), 9.0, np.float32); cid = np.zeros((N, N), np.int32)
    for dx in (-1, 0, 1):
        for dy in (-1, 0, 1):
            cx, cy = ix + dx, iy + dy
            p = pts[cy % n, cx % n]
            d = np.sqrt((cx + p[..., 0] - gx) ** 2 + (cy + p[..., 1] - gy) ** 2)
            closer = d < d1
            d2 = np.where(closer, d1, np.minimum(d2, d)); cid = np.where(closer, (cy % n) * n + cx % n, cid)
            d1 = np.minimum(d1, d)
    return cid, (d2 - d1) * 0.5


def trencadis(n, cols, seed, grout=0x2C3A3E, gw=0.045):
    """Broken-tile mosaic: Voronoi shards in the given colours with dark grout. Returns (albedo, height)."""
    cid, edge = cells(n, seed)
    rng = np.random.default_rng(seed + 1)
    pal = np.array([C(c) for c in cols])[rng.integers(0, len(cols), n * n)] * rng.uniform(0.86, 1.08, (n * n, 1))
    alb = pal[cid] * (0.94 + 0.06 * noise(30, 2))[..., None]
    g = np.clip(1 - (edge - gw * 0.5) / (gw * 0.5), 0, 1)
    alb = alb * (1 - g[..., None]) + C(grout)[None, None, :] * g[..., None]
    return alb, 1 - g


def nouveau():
    T = "nouveau"
    # floor: nacre (mother-of-pearl) tiles with thin gold grout and a soft rainbow sheen that drifts across each tile
    h0, sm = seams(4, 4, 0.002, 0.006)
    sheen = noise(6, 3, 0.55)
    alb = np.stack([0.95 + 0.05 * np.cos(2 * np.pi * (sheen + s)) for s in (0.0, 0.33, 0.66)], -1) * C(N_PEARL)[None, None, :] / C(N_PEARL).max()
    alb = paint(alb * (0.92 + 0.08 * h0)[..., None], 1.0 + 0 * xx, (sm, N_GOLD))
    save(T, "floor", alb, h0 + 0.1 * sheen, 3)
    # wall (7.5 m): wavy hand plaster in pearl, a broken-tile mosaic dado to 1.2 m under a gold line, ribs at the top
    Hh = (1 - yy) * 7.5
    rip = np.sin((Hh * 3.2 + 0.6 * np.sin(xx * 2 * np.pi * 2) + 0.35 * noise(4, 2)) * 2 * np.pi)
    plaster = C(N_PEARL)[None, None, :] * (0.9 + 0.05 * rip + 0.05 * noise(40, 2))[..., None]
    mos, mh = trencadis(14, [N_TEAL, N_GLASS, N_PEARL, N_CORAL, N_DEEP, N_TEAL], 5)
    dado = band(0, 1.2, Hh)[..., None]
    alb = plaster * (1 - dado) + mos * dado
    alb = paint(alb, 1.0 + 0 * xx, (band(1.2, 1.32, Hh), N_GOLD), (band(6.9, 7.5, Hh), 0xE7C9B5))
    save(T, "wall", alb, (0.5 + 0.2 * rip) * (1 - dado[..., 0]) + mh * dado[..., 0], 4)
    # ramp: trencadis in coral, pearl and gold (the spiral ramps up the tower)
    alb, h = trencadis(10, [N_CORAL, N_PEARL, N_GOLD, 0xF6E6D6, N_CORAL, N_TEAL], 9)
    save(T, "ramp", alb, h, 5)
    # catwalk (the tower top): gold and pearl mosaic in a sunburst of shards
    alb, h = trencadis(12, [N_GOLD, N_PEARL, 0xF0D58A, N_GLASS, N_PEARL], 13)
    save(T, "catwalk", alb, h, 5)
    # pit (under the water): teal and sea-glass mosaic, darker toward the grout
    alb, h = trencadis(9, [N_TEAL, N_GLASS, 0x17706F, 0x6FC4C0, N_PEARL], 17, grout=0x0F2E36)
    save(T, "pit", alb, h, 5)
    # cover: ribbed shell plaster, fluted cream to blush
    fl = np.cos(((xx * 8) % 1.0) * 2 * np.pi)
    alb = (C(0xF6E6D6)[None, None, :] * (1 - yy[..., None] * 0.4) + C(0xE7C9B5)[None, None, :] * yy[..., None] * 0.4) * (0.88 + 0.12 * fl)[..., None]
    save(T, "cover", alb, 0.5 + 0.4 * fl, 4)
    save(T, "deck", alb, 0.5 + 0.4 * fl, 4)
    save(T, "bunker", alb, 0.5 + 0.4 * fl, 4)
    # metal: verdigris copper, green-blue patina with warm copper showing at the edges
    pat = noise(10, 4, 0.6)
    alb = C(N_VERD)[None, None, :] * (0.8 + 0.3 * pat)[..., None]
    alb = paint(alb, 1.0 + 0 * xx, (np.clip((pat - 0.62) * 6, 0, 1), 0xB8774A), (np.clip((0.3 - pat) * 6, 0, 1), 0x8CC4AE))
    save(T, "metal", alb, pat * 0.4, 2)
    # ceiling: wavy plaster with ribs like a whale's ribcage
    rib = np.cos(((xx * 3) % 1.0) * 2 * np.pi) ** 8
    alb = C(0xE6DCCB)[None, None, :] * (0.75 + 0.15 * noise(20, 3) + 0.2 * rib)[..., None]
    save(T, "ceiling", alb, rib, 5)
    # glass: stained glass (dome, portholes), leaded panes in sea glass, amber and teal, glowing
    cid, edge = cells(5, 23, 0.6)
    rng = np.random.default_rng(29)
    pal = np.array([C(c) for c in (N_GLASS, N_AMBER, N_TEAL, 0xC2EBD8, 0x6FC4C0, N_AMBER)])[rng.integers(0, 6, 25)]
    lead = np.clip(1 - (edge - 0.02) / 0.02, 0, 1)
    alb = pal[cid] * (0.85 + 0.15 * noise(12, 2))[..., None] * (1 - lead[..., None]) + C(0x1A2A2E)[None, None, :] * lead[..., None]
    save(T, "glass", alb, 1 - lead, 4, emissive=alb * (1 - lead[..., None]) * 0.9)


# ================================================================== cosmo (Kosmograd)
# Late-Soviet cosmic modernism, invented: board-marked concrete, hammered star-and-orbit relief, smalt mosaic murals,
# worn terrazzo, mustard-painted steel. In use and looked after (clean and lit), at winter dusk: frost in the joints.
K_CONC, K_DARK, K_RUST, K_TEAL, K_MUST, K_SKY, K_CREAM, K_BRONZE = (0x9E9B94, 0x6E6B64, 0xA63A22, 0x2F7F84, 0xE8C44A,
                                                                    0x8FB3C8, 0xE8E2D4, 0x8A6A3A)


def mosaic(img, nx, ny, seed, grout=0x5E5A54, gw=0.12):
    """Turn a picture into small glass tiles: one colour per tile, a little jitter, grout lines. Returns (albedo, height)."""
    rng = np.random.default_rng(seed)
    tx = (xx * nx).astype(int) % nx; ty = (yy * ny).astype(int) % ny
    small = np.asarray(Image.fromarray((np.clip(img, 0, 1) * 255).astype(np.uint8)).resize((nx, ny), Image.BOX), np.float32) / 255
    jit = 0.9 + 0.2 * rng.random((ny, nx, 1)).astype(np.float32)
    alb = (small * jit)[ty, tx]
    fx = (xx * nx) % 1.0; fy = (yy * ny) % 1.0
    g = ((fx < gw) | (fy < gw)).astype(np.float32)
    alb = alb * (1 - g[..., None]) + C(grout)[None, None, :] * g[..., None]
    return alb, 1 - g * 0.8


def cosmo():
    T = "cosmo"
    frost = np.clip((noise(40, 3) - 0.62) * 5, 0, 1)
    # floor: poured concrete paving in 2 m slabs, frost settling in the joints
    h0, sm = seams(2, 2, 0.003, 0.008)
    agg = chips(K_CONC, [0x8E8B84, 0xB4B1A9, 0x7E7B74], 1600, lambda d, x, y, c, r: d.ellipse([x - 1.2, y - 1, x + 1.2, y + 1], fill=c), 31)
    alb = agg * ((0.92 + 0.08 * h0) * grime(0.06))[..., None]
    alb = paint(alb, 1.0 + 0 * xx, (soft(sm, 1.2) * 0.8, 0xEEF2F6), (frost * 0.15, 0xF4F7FA))
    save(T, "floor", alb, h0 + 0.1 * noise(50, 2), 3)
    # wall (9 m): board-marked concrete (timber grain in 0.15 m boards), a hammered relief frieze of stars and orbits,
    # rain streaks under the frieze, snow on the cap
    Hh = (1 - yy) * 9.0
    board = (Hh / 0.15) % 1.0
    grain = noise(3, 3) * 0.5 + 0.5 * np.asarray(Image.fromarray((noise(96, 2) * 255).astype(np.uint8)).resize((N, 6)).resize((N, N), Image.BILINEAR), np.float32) / 255
    conc = C(K_CONC)[None, None, :] * (0.86 + 0.1 * grain - 0.12 * (board < 0.07))[..., None]
    streak = np.clip(noise(48, 1)[0:1, :].repeat(N, 0) - 0.55, 0, 1) * 2.5 * np.clip((6.4 - Hh) / 3, 0, 1)
    conc = conc * (1 - 0.18 * streak[..., None])
    fr = band(6.4, 8.6, Hh)
    u = (xx * 6) % 1.0; v = (Hh - 6.4) / 2.2
    star = (np.abs(u - 0.5) + np.abs(v - 0.5) < 0.22).astype(np.float32) * (np.abs(np.abs(u - 0.5) - np.abs(v - 0.5)) < 0.08)
    orbit = (np.abs(np.hypot((u - 0.5) * 1.0, (v - 0.5) * 1.8) - 0.36) < 0.03).astype(np.float32)
    relief = np.clip(star + orbit, 0, 1) * fr
    cap = band(8.6, 9.0, Hh); snow = band(8.86, 9.0, Hh)
    alb = paint(conc * (0.95 + 0.1 * relief)[..., None], 1.0 + 0 * xx, (cap, 0xB4B1A9), (snow, 0xF4F7FA))
    save(T, "wall", alb, 0.4 + 0.1 * (board > 0.06) + 0.4 * relief - 0.2 * fr + 0.3 * cap, 5)
    # ramp: concrete with cast anti-slip ribs and mustard edge stripes
    rib = band(0.0, 0.18, ((1 - yy) * 8) % 1.0)
    edge = ((xx < 0.05) | (xx > 0.95)).astype(np.float32)
    save(T, "ramp", paint(agg * grime(0.05)[..., None] * (0.9 + 0.1 * rib)[..., None], 1.0 + 0 * xx, (edge, K_MUST)), 0.5 + 0.3 * rib, 3)
    # catwalk (saucer rim and roof, bridges, gantry): worn terrazzo with brass divider strips, paler where people walk
    h0, sm = seams(2, 2, 0.002, 0.004)
    tz = chips(0x7E7B74, [K_CREAM, K_CREAM, K_RUST, 0xB4B1A9, 0x4A4640], 2200,
               lambda d, x, y, c, r: d.polygon([(x + r.uniform(-2.5, 2.5), y + r.uniform(-2.5, 2.5)) for _ in range(4)], fill=c), 37)
    wear = np.clip(1 - np.abs(yy - 0.5) * 3, 0, 1) * 0.12
    save(T, "catwalk", paint(tz * (1 + wear)[..., None], 1.0 + 0 * xx, (sm, 0xC9A23A)), 0.5 + 0.2 * h0, 2)
    # deck (lab blocks, 6 m x 3 m faces): smalt mosaic murals. Ember: a rust-red sun with rays; Tide: a teal orbit
    Wd = xx * 6.0; Hh = (1 - yy) * 3.0
    cxm, cym = 3.0, 1.55; rr = np.hypot(Wd - cxm, (Hh - cym) * 1.0)
    ang = np.arctan2(Hh - cym, Wd - cxm)
    sun_img = np.zeros((N, N, 3), np.float32) + C(K_RUST)
    rays = ((np.cos(ang * 12) > 0.4) & (rr > 0.9) & (rr < 1.35)).astype(np.float32)
    sun_img = paint(sun_img, 0.9 + 0.1 * noise(8, 2), (rays, K_MUST), ((rr < 0.8).astype(np.float32), K_MUST),
                    ((rr < 0.55).astype(np.float32), 0xF2D878), (band(0, 0.3, Hh), 0x5E5A54), (band(2.75, 3.0, Hh), K_CREAM))
    orb_img = np.zeros((N, N, 3), np.float32) + C(K_TEAL)
    ring1 = (np.abs(np.hypot(Wd - cxm, (Hh - cym) * 2.4) - 1.25) < 0.08).astype(np.float32)
    ring2 = (np.abs(np.hypot((Wd - cxm) * 2.2, Hh - cym) - 1.1) < 0.08).astype(np.float32)
    planet = (rr < 0.42).astype(np.float32)
    stars = (chips(0x000000, [0xFFFFFF], 26, lambda d, x, y, c, r: d.ellipse([x - 4, y - 4, x + 4, y + 4], fill=c), 41)[..., 0] > 0.5).astype(np.float32)
    orb_img = paint(orb_img, 0.9 + 0.1 * noise(8, 2), (stars * (1 - band(0, 0.3, Hh)), K_CREAM), (ring1, K_CREAM), (ring2, K_SKY),
                    (planet, K_MUST), (band(0, 0.3, Hh), 0x5E5A54), (band(2.75, 3.0, Hh), K_CREAM))
    for key, img, sd in (("deck", sun_img, 43), ("deckb", orb_img, 47)):
        alb, h = mosaic(img, 96, 48, sd)
        save(T, key, alb, h, 3)
    # pit (test trench): concrete scorched toward the engine end, soot that fades along the trench
    h0, sm = seams(1, 2, 0.003, 0.01)
    soot = np.clip(0.75 - yy * 0.8 + 0.25 * (noise(12, 3) - 0.5), 0, 1)
    alb = paint(agg * (0.9 + 0.1 * h0)[..., None] * (1 - 0.55 * soot)[..., None], 1.0 + 0 * xx, (sm * 0.5, 0x3A3632))
    save(T, "pit", alb, h0, 3)
    # cover (instrument benches, dish plinths): faded sky-blue painted steel, rivets, chipped edges
    h0, sm = seams(2, 2, 0.004, 0.01)
    riv = chips(0x000000, [0xFFFFFF], 0, lambda d, x, y, c, r: None, 1)[..., 0]
    rv = (((xx * 16) % 1.0 - 0.5) ** 2 + (((yy * 2) % 1.0) - 0.08) ** 2 < 0.004).astype(np.float32)
    chip = np.clip((noise(30, 3) - 0.7) * 6, 0, 1)
    alb = paint(K_SKY, (0.85 + 0.15 * h0) * grime(0.05), (chip, 0x6E6B64), (rv, 0xB4B1A9))
    for key in ("cover", "bunker"):
        save(T, key, alb, h0 + 0.5 * rv, 3)
    # metal: mustard paint on steel, chipped to bare grey at the edges of every chip
    pat = noise(14, 4, 0.6)
    alb = paint(K_MUST, 0.85 + 0.15 * noise(40, 2), (np.clip((pat - 0.66) * 8, 0, 1), 0x6E6B64))
    save(T, "metal", alb, pat * 0.3, 2)
    ceiling_plain(T, 0xB4B1A9, 0xFF963C)


# ================================================================== metalheart (Gunmetal)
# Metalheart (1998-2004): machined gunmetal and chrome, tread plate, hazard plating, smoked glass with status lights.
# Worn and scuffed: scratches, scuffed walking lines, chipped hazard paint.
M_VOID, M_GUN, M_SILVER, M_GLINT, M_YEL, M_RED, M_BLUE = (0x0E1013, 0x3A4048, 0x9AA3AC, 0xE9ECEF, 0xFFC21A, 0xFF3B2F, 0x3D8BFF)


def scratches(count, seed, length=(20, 90)):
    """Thin random scratch lines (tiles). Returns a 0..1 mask."""
    im = Image.new("L", (N * 3, N * 3), 0); d = ImageDraw.Draw(im)
    rng = np.random.default_rng(seed)
    for _ in range(count):
        x, y = rng.random(2) * N; a = rng.random() * np.pi; L_ = rng.uniform(*length)
        for ox in (0, N, 2 * N):
            for oy in (0, N, 2 * N):
                d.line([(x + ox, y + oy), (x + ox + L_ * np.cos(a), y + oy + L_ * np.sin(a))], fill=int(rng.uniform(90, 255)), width=1)
    return np.asarray(im.crop((N, N, 2 * N, 2 * N)), np.float32) / 255.0


def metalheart():
    T = "metalheart"
    scr = scratches(260, 51)
    scuff = np.clip((noise(6, 3) - 0.45) * 2.5, 0, 1)
    # floor: diamond tread plate, scuffed bright along the walking lines
    u = (xx * 10 + yy * 10) % 1.0; v = (xx * 10 - yy * 10) % 1.0
    dia = ((np.abs(u - 0.5) < 0.08) & (np.abs(v - 0.25) < 0.2) | (np.abs(v - 0.5) < 0.08) & (np.abs(u - 0.75) < 0.2)).astype(np.float32)
    h0, sm = seams(1, 1, 0.003, 0.006)
    base = C(M_GUN)[None, None, :] * (0.85 + 0.15 * noise(30, 2) + 0.25 * dia + 0.25 * scuff * dia)[..., None]
    alb = paint(base, 1.0 + 0 * xx, (scr * 0.5, M_SILVER), (sm, M_VOID))
    save(T, "floor", alb, 0.4 + 0.5 * dia + 0.3 * h0, 4)
    # wall (9 m): stacked server bays behind smoked glass with yellow and blue status lights, a hazard band at the
    # base, brushed panels and a chrome fin rail at the top
    Hh = (1 - yy) * 9.0
    br = np.asarray(Image.fromarray((noise(64, 2) * 255).astype(np.uint8)).resize((N, 8)).resize((N, N), Image.BILINEAR), np.float32) / 255
    panel = C(M_GUN)[None, None, :] * (0.8 + 0.2 * br)[..., None]
    hp, sm = seams(4, 9, 0.003, 0.008)
    bay = band(1.0, 6.2, Hh) * band(0.06, 0.94, (xx * 4) % 1.0)
    glass = C(0x15181C)[None, None, :] * (0.9 + 0.1 * noise(20, 2))[..., None]
    ledx = ((xx * 32) % 1.0); ledy = ((Hh - 1.0) / 0.5) % 1.0
    led = bay * (np.abs(ledx - 0.5) < 0.18) * (np.abs(ledy - 0.5) < 0.08)
    rng = np.random.default_rng(53)
    which = rng.random((16, 32))[(np.clip((Hh - 1) / 0.5, 0, 15)).astype(int), (xx * 32).astype(int) % 32]
    led_y = led * (which < 0.35); led_b = led * (which > 0.8)
    haz = band(0.0, 0.7, Hh) * band(0, 0.5, ((xx * 9 + Hh * 1.3) % 1.0))
    alb = panel * (1 - bay[..., None]) + glass * bay[..., None]
    alb = paint(alb, 1.0 + 0 * xx, (band(0, 0.7, Hh) * (1 - haz), M_VOID), (haz * (1 - scuff * 0.5), M_YEL), (sm, M_VOID),
                (band(8.4, 8.7, Hh), M_GLINT), (led_y, M_YEL), (led_b, M_BLUE), (scr * 0.35 * (1 - bay), M_SILVER))
    em = led_y[..., None] * C(M_YEL) + led_b[..., None] * C(M_BLUE)
    save(T, "wall", alb, hp * (1 - bay) + 0.2 * bay, 4, emissive=em)
    # ramp: tread plate with hazard edges
    edge = ((xx < 0.12) | (xx > 0.88)).astype(np.float32) * band(0, 0.5, (xx * 6 + yy * 6) % 1.0)
    save(T, "ramp", paint(base, 1.0 + 0 * xx, (((xx < 0.12) | (xx > 0.88)).astype(np.float32), M_VOID), (edge * (1 - scuff * 0.6), M_YEL)),
         0.4 + 0.5 * dia, 4)
    # catwalk (galleries, bridges, decks, platform): perforated bead-blast silver grating with a yellow edge line
    holes = ((((xx * 16) % 1.0) - 0.5) ** 2 + (((yy * 16) % 1.0) - 0.5) ** 2 < 0.06).astype(np.float32)
    grate = C(M_SILVER)[None, None, :] * (0.85 + 0.1 * noise(40, 2) - 0.15 * scuff)[..., None]
    alb = paint(grate * (1 - 0.8 * holes)[..., None], 1.0 + 0 * xx, (scr * 0.5, M_GLINT),
                (((xx < 0.03) | (xx > 0.97)).astype(np.float32), M_YEL))
    save(T, "catwalk", alb, 1 - holes, 4)
    # pit (shaft floor): dark plate with a hazard ring and stencilled bay numbers (invented, not a brand)
    h0, sm = seams(2, 2, 0.003, 0.01)
    r = np.hypot(xx - 0.5, yy - 0.5)
    ring = ((r > 0.36) & (r < 0.44)).astype(np.float32) * band(0, 0.5, ((np.arctan2(yy - 0.5, xx - 0.5) / np.pi * 12) % 1.0))
    num = text_mask("09", 90, 0.5, 0.5)
    alb = paint(C(0x23282E)[None, None, :] * (0.85 + 0.15 * h0 + 0.2 * scuff)[..., None], 1.0 + 0 * xx, (ring * (1 - scuff * 0.5), M_YEL),
                (num * 0.8, M_RED), (sm, M_VOID), (scr * 0.4, M_SILVER))
    save(T, "pit", alb, 0.5 + 0.3 * h0, 3)
    # cover (cable cages, rack fronts): smoked glass with a grid of blinking lights over a gunmetal frame
    frame = ((xx < 0.08) | (xx > 0.92) | (yy < 0.08) | (yy > 0.92)).astype(np.float32)
    lights = (((((xx * 6) % 1.0) - 0.5) ** 2 + ((((yy * 10) % 1.0) - 0.5) ** 2) < 0.02) * (1 - frame)).astype(np.float32)
    lc = rng.random((10, 6))[(yy * 10).astype(int) % 10, (xx * 6).astype(int) % 6]
    ly, lb = lights * (lc < 0.5), lights * (lc >= 0.5)
    alb = paint(0x15181C, 0.9 + 0.1 * noise(20, 2), (frame, M_GUN), (ly, M_YEL), (lb, M_BLUE), (scr * 0.4 * frame, M_SILVER))
    for key in ("cover", "bunker", "deck"):
        save(T, key, alb, 0.3 + 0.5 * frame, 3, emissive=ly[..., None] * C(M_YEL) + lb[..., None] * C(M_BLUE))
    brushed(T, C(M_SILVER))
    ceiling_plain(T, M_GUN, M_GLINT)

# ================================================================== scholastic (Lumen Academy)
# Utopian Scholastic (1990s edutainment): chalk-white plaster and pilasters, honey oak, polished terrazzo with brass
# inlay, glossy textbook primaries, a navy frieze with gold serif labels and stock-photo collage panels of our own.
S_RED, S_BLUE, S_NAVY, S_PENCIL, S_GREEN, S_BRASS = 0xD63A2F, 0x2F7FD8, 0x1C2E6B, 0xF6C531, 0x2E9B4F, 0xB88A2E
S_CHALK, S_OAK, S_OAKD, S_STONE, S_SKY = 0xF6F4EC, 0xA8743E, 0x8A5A34, 0xE4E8EE, 0xCFE3FA


def disc_mask(cx, cy, r, sx=1.0, sy=1.0):
    return soft(((xx - cx) * sx) ** 2 + ((yy - cy) * sy) ** 2 < r * r, 1.0)


def oak(boards, along_x=True, seed=0):
    """Honey oak boards with grain and a dark gap between boards. Returns (albedo, height)."""
    c = yy if along_x else xx
    f = (c * boards) % 1.0
    idx = np.floor(c * boards)
    tone = 0.9 + 0.12 * np.sin(idx * 12.9898 + seed) % 0.1 * 10 / 10
    g = noise(64, 2)
    g = np.asarray(Image.fromarray((g * 255).astype(np.uint8)).resize((N, 10) if along_x else (10, N)).resize((N, N), Image.BILINEAR), np.float32) / 255
    gap = (f < 0.03).astype(np.float32)
    alb = paint(S_OAK, (0.82 + 0.25 * g) * tone * (1 - 0.35 * gap))
    return alb, 0.6 - 0.5 * gap + 0.05 * g


def collage(img, cx, cy, R, kind):
    """One glossy stock-style subject (planet, cell, pyramid, leaf, ringed planet) with a soft drop shadow."""
    img = img * (1 - 0.3 * disc_mask(cx + 0.01, cy + 0.012, R))[..., None]
    if kind == 0:     # blue planet with green land and a highlight
        d0 = disc_mask(cx, cy, R)
        img = paint(img, 1.0 + 0 * xx, (d0, S_BLUE), (disc_mask(cx - R * 0.3, cy - R * 0.2, R * 0.4) * d0, S_GREEN),
                    (disc_mask(cx + R * 0.35, cy + R * 0.3, R * 0.3) * d0, S_GREEN), (disc_mask(cx - R * 0.4, cy - R * 0.45, R * 0.18) * 0.6, 0xFFFFFF))
    elif kind == 1:   # a cell: pale membrane, nucleus, organelles
        img = paint(img, 1.0 + 0 * xx, (disc_mask(cx, cy, R, 1, 1.3), 0x9CC4A8), (disc_mask(cx + R * 0.15, cy, R * 0.38), 0x6A4AA8),
                    (disc_mask(cx - R * 0.45, cy + R * 0.3, R * 0.14), S_PENCIL), (disc_mask(cx + R * 0.1, cy - R * 0.45, R * 0.12), S_RED))
    elif kind == 2:   # pyramid under a sun
        tri = ((yy > cy - R) & (yy < cy + R * 0.8) & (np.abs(xx - cx) < (yy - (cy - R)) * 0.75)).astype(np.float32)
        img = paint(img, 1.0 + 0 * xx, (disc_mask(cx + R * 0.6, cy - R * 0.6, R * 0.3), S_PENCIL), (soft(tri, 0.8), 0xE8C46A),
                    (soft(tri * (xx > cx), 0.8) * 0.45, 0x7A5A1A))
    elif kind == 3:   # leaf
        leaf = disc_mask(cx, cy, R, 2.0, 1.0)
        vein = soft(((np.abs(xx - cx) < 0.003) * (np.abs(yy - cy) < R)).astype(np.float32), 0.6)
        img = paint(img, 1.0 + 0 * xx, (leaf, S_GREEN), (vein * leaf, 0xD7EEDC))
    else:             # ringed planet
        ring = soft((np.abs(np.hypot(xx - cx, (yy - cy) * 3.2) - R * 1.05) < R * 0.12).astype(np.float32), 0.8)
        img = paint(img, 1.0 + 0 * xx, (disc_mask(cx, cy, R * 0.7), S_PENCIL), (ring, 0xE8C46A))
    return img


def scholastic():
    T = "scholastic"
    # floor: polished pale terrazzo in 2 m slabs, brass inlay strips in the joints, a brass star where four slabs meet
    h0, sm = seams(2, 2, 0.003, 0.006)
    tz = chips(S_STONE, [0xCDD3DC, 0xF4F6F9, 0xB9C6E0, 0xD7DDE6], 2400, lambda d, x, y, c, r: d.ellipse([x - 1.5, y - 1.2, x + 1.5, y + 1.2], fill=c), 61)
    fx = (xx * 2) % 1.0; fy = (yy * 2) % 1.0
    dx = np.minimum(fx, 1 - fx); dy = np.minimum(fy, 1 - fy)
    star = soft(((dx + dy) < 0.06) & ((dx < 0.012) | (dy < 0.012) | ((dx + dy) < 0.035)), 0.8)
    alb = paint(tz * (0.96 + 0.06 * noise(6, 2))[..., None], 1.0 + 0 * xx, (soft(sm, 0.8), S_BRASS), (star, S_BRASS))
    save(T, "floor", alb, 0.5 + 0.2 * h0 + 0.2 * star, 2)
    # pit (the rotunda floor, 4 x 4 m, centred on the tile corner): a compass rose over a navy world-map disc
    c0 = 0.5
    rr = np.hypot(xx - c0, yy - c0); ang = np.arctan2(yy - c0, xx - c0)
    disc_ = soft(rr < 0.47, 1.0)
    land = np.clip((noise(6, 3) - 0.52) * 9, 0, 1) * soft(rr < 0.44, 1.0)
    ring = soft((np.abs(rr - 0.455) < 0.012).astype(np.float32), 0.8) + soft((np.abs(rr - 0.3) < 0.006).astype(np.float32), 0.6)
    pts = []
    for k in range(8):
        a = k * np.pi / 4; L = 0.42 if k % 2 == 0 else 0.26; w = 0.07 if k % 2 == 0 else 0.05
        u = (xx - c0) * np.cos(a) + (yy - c0) * np.sin(a); v = -(xx - c0) * np.sin(a) + (yy - c0) * np.cos(a)
        pts.append(((u > 0) & (u < L) & (np.abs(v) < w * (1 - u / L))).astype(np.float32))
        pts.append(((u > 0) & (u < L) & (v > 0) & (v < w * (1 - u / L))).astype(np.float32) * 0.0)
    rose = soft(np.clip(sum(pts), 0, 1), 0.8)
    shade = np.clip(sum(((((xx - c0) * np.cos(k * np.pi / 4) + (yy - c0) * np.sin(k * np.pi / 4)) > 0) &
                         ((-(xx - c0) * np.sin(k * np.pi / 4) + (yy - c0) * np.cos(k * np.pi / 4)) > 0)).astype(np.float32) * 0 for k in range(1)), 0, 1)
    half = rose * ((np.sin(ang * 4 + np.pi / 4 * 0) > 0).astype(np.float32))
    alb = paint(tz, 1.0 + 0 * xx, (disc_, S_NAVY), (land * 0.85, 0x4F8F6A), (np.clip(ring, 0, 1), S_BRASS), (rose, 0xE8C46A),
                (half * 0.4, 0x7A5A1A), (disc_mask(c0, c0, 0.03), S_RED))
    alb = np.roll(np.roll(alb, N // 2, 0), N // 2, 1)
    hgt = np.roll(np.roll(0.4 + 0.3 * rose + 0.2 * np.clip(ring, 0, 1) - 0.1 * disc_, N // 2, 0), N // 2, 1)
    save(T, "pit", alb, hgt, 3)
    # wall (9 m): oak wainscot, chalk plaster with pilasters every 3 m, collage panels between them, a navy frieze with
    # gold serif labels, and a dentil cornice
    Hh = (1 - yy) * 9.0
    pil = ((xx * 3) % 1.0)
    pil_m = soft((np.abs(pil - 0.5) > 0.44).astype(np.float32), 0.8)
    plaster = paint(S_CHALK, (0.95 + 0.04 * noise(20, 3)) * (1 - 0.06 * soft((np.abs(np.abs(pil - 0.5) - 0.44) < 0.006).astype(np.float32), 0.8)))
    wo, _ = oak(1, along_x=False)
    wains = band(0, 1.2, Hh)
    wpanel = soft(((np.abs(((xx * 6) % 1.0) - 0.5) < 0.42) & band(0.2, 1.0, Hh).astype(bool)).astype(np.float32), 0.8)
    img = plaster * (1 - wains[..., None]) + wo * (0.9 + 0.1 * wpanel)[..., None] * wains[..., None]
    img = paint(img, 1.0 + 0 * xx, (band(1.2, 1.32, Hh), S_BRASS), (pil_m * band(1.32, 6.4, Hh) * 0.5, 0xFFFFFF))
    panel = ((np.abs(pil - 0.5) < 0.36) & band(2.3, 5.5, Hh).astype(bool)).astype(np.float32)
    framed = paint(img, 1.0 + 0 * xx, (soft(panel, 0.8), S_SKY))
    for k in range(3):     # two overlapping subjects per pilaster bay, each bay a different mix
        bx = (k + 0.5) / 3
        framed = collage(framed, bx - 0.025, 1 - 4.6 / 9, 0.075, (k * 2) % 5)
        framed = collage(framed, bx + 0.03, 1 - 3.3 / 9, 0.06, (k * 2 + 1) % 5)
    img = img * (1 - panel[..., None]) + framed * panel[..., None]
    img = paint(img, 1.0 + 0 * xx, (soft((np.abs(np.abs(pil - 0.5) - 0.36) < 0.006).astype(np.float32) * band(2.3, 5.5, Hh), 0.6), S_BRASS),
                (soft(band(2.3, 2.36, Hh) * (np.abs(pil - 0.5) < 0.36), 0.6) + soft(band(5.44, 5.5, Hh) * (np.abs(pil - 0.5) < 0.36), 0.6), S_BRASS))
    fr = band(6.6, 7.7, Hh)
    words = text_mask("THE SOLAR SYSTEM \u2022 NATURAL HISTORY \u2022", 21, 0.5, 1 - 7.15 / 9, face=serif)
    img = paint(img, 1.0 + 0 * xx, (fr, S_NAVY), (band(6.6, 6.66, Hh) + band(7.64, 7.7, Hh), S_BRASS), (words * fr, 0xE8C46A))
    dent = band(8.2, 8.5, Hh) * (((xx * 36) % 1.0) < 0.55)
    img = paint(img, 1.0 + 0 * xx, (band(8.0, 9.0, Hh) * 0.6, 0xE9E5D8), (dent, 0xD9D3C2))
    save(T, "wall", img * grime(0.03)[..., None], 0.4 + 0.15 * pil_m + 0.2 * panel - 0.1 * fr + 0.2 * dent + 0.1 * wpanel * wains, 5)
    # wallb (library wing): floor-to-cornice oak bookcases with rows of spines, a brass rail for the rolling ladders
    shelf_h = 1.1
    row = (Hh / shelf_h) % 1.0
    rng = np.random.default_rng(71)
    cols = [S_NAVY, S_RED, S_GREEN, 0x6A2A2A, 0x2A4A3A, S_BLUE, 0xE9E0C8, 0x7A5A1A, 0x3E2A5A]
    books = Image.new("RGB", (N, N)); d = ImageDraw.Draw(books)
    px_row = shelf_h / 9 * N
    for ri in range(int(9 / shelf_h) + 1):
        x = 0
        while x < N:
            w = int(rng.integers(5, 12)); hb = rng.uniform(0.62, 0.88) * px_row
            ybot = N - ri * px_row - 0.1 * px_row
            c = cols[int(rng.integers(len(cols)))]
            d.rectangle([x, ybot - hb, min(N, x + w - 1), ybot], fill=((c >> 16) & 255, (c >> 8) & 255, c & 255))
            if rng.random() < 0.5:
                d.rectangle([x + 1, ybot - hb * 0.8, min(N, x + w - 2), ybot - hb * 0.78], fill=(232, 196, 106))
            x += w
    bk = np.asarray(books, np.float32) / 255.0
    shelf = (row < 0.1).astype(np.float32)
    case = np.clip(shelf + soft((((xx * 3) % 1.0) < 0.04).astype(np.float32), 0.6) + band(7.7, 9.1, Hh), 0, 1)
    oo, _ = oak(2, along_x=True, seed=3)
    img = bk * (0.85 + 0.15 * noise(30, 2))[..., None] * (1 - 0.3 * (row < 0.16))[..., None]
    img = img * (1 - case[..., None]) + oo * case[..., None]
    words = text_mask("LIBRARY \u2022 READING ROOM \u2022", 30, 0.5, 1 - 8.3 / 9, face=serif)
    img = paint(img, 1.0 + 0 * xx, (band(7.9, 8.7, Hh), S_NAVY), (words * band(7.9, 8.7, Hh), 0xE8C46A), (band(4.32, 4.4, Hh), S_BRASS))
    save(T, "wallb", img, 0.6 * case + 0.3 * (1 - case) * (row > 0.1) + 0.1 * band(4.32, 4.4, Hh), 5)
    # ramp: oak boards across the slope with brass nosing every half metre
    al, h = oak(10, along_x=True, seed=5)
    nose = band(0.0, 0.06, ((1 - yy) * 5) % 1.0)
    save(T, "ramp", paint(al, 1.0 + 0 * xx, (nose, S_BRASS)), h + 0.3 * nose, 3)
    # catwalk (balconies, bridges, Hall of Maps): oak parquet with a navy runner and a gold border
    al, h = oak(12, along_x=False, seed=9)
    runner = ((yy > 0.25) & (yy < 0.75)).astype(np.float32)
    border = soft(((np.abs(yy - 0.27) < 0.008) | (np.abs(yy - 0.73) < 0.008)).astype(np.float32), 0.6)
    alb = paint(al, 1.0 + 0 * xx, (runner, S_NAVY), (border, 0xE8C46A), (runner * soft(((xx * 6) % 1.0 < 0.05) * (np.abs(yy - 0.5) < 0.06), 0.6), 0xE8C46A))
    save(T, "catwalk", alb * grime(0.03)[..., None], h * (1 - runner) + 0.5 * runner, 2)
    # deck (flag decks, 6 x 3 m faces): glossy team-colour display panels. Ember: SCIENCE with an atom; Tide: LIBRARY
    Wd = xx * 6.0; Hd = (1 - yy) * 3.0
    gloss = band(2.0, 2.7, Hd) * 0.12
    for key, base, title, seed in (("deck", S_RED, "SCIENCE", 1), ("deckb", S_BLUE, "LIBRARY", 2)):
        img = paint(base, 0.92 + 0.08 * (1 - yy), (band(0, 0.3, Hd), S_NAVY), (band(2.8, 3.0, Hd), S_CHALK), (band(2.74, 2.8, Hd), S_BRASS))
        cxm, cym = 1.05, 1.5
        if key == "deck":
            orb = sum((np.abs(np.hypot(((Wd - cxm) * np.cos(a) + (Hd - cym) * np.sin(a)), ((Wd - cxm) * -np.sin(a) + (Hd - cym) * np.cos(a)) * 3) - 0.85) < 0.05).astype(np.float32)
                      for a in (0, np.pi / 3, -np.pi / 3))
            img = paint(img, 1.0 + 0 * xx, (soft(np.clip(orb, 0, 1), 0.8), S_CHALK), (soft((np.hypot(Wd - cxm, Hd - cym) < 0.2).astype(np.float32), 0.8), S_PENCIL))
        else:
            gl = np.hypot(Wd - cxm, Hd - cym) < 0.85
            landg = np.clip((noise(5, 3) - 0.5) * 8, 0, 1) * gl
            mer = gl * (np.abs(np.cos((Wd - cxm) / 0.85 * np.pi * 1.5)) < 0.06)
            img = paint(img, 1.0 + 0 * xx, (soft(gl.astype(np.float32), 0.8), 0x9CC4F2), (landg, S_GREEN), (mer.astype(np.float32) * 0.6, S_CHALK),
                        (soft((np.abs(np.hypot(Wd - cxm, Hd - cym) - 0.92) < 0.04).astype(np.float32), 0.6), S_BRASS))
        words = text_mask(title, 60, 0.66, 1 - 1.5 / 3, face=serif)
        img = paint(img, 1.0 + 0 * xx, (words, S_CHALK), (gloss, 0xFFFFFF))
        save(T, key, img, 0.5 + 0.2 * words - 0.2 * band(0, 0.3, Hd), 3)
    # cover (learning pods, cases, planters): glossy beige plastic with rounded panels and a navy pinstripe
    hp, sm = rounded_panels(2, 2, 0.12)
    alb = paint(0xE6DCC4, 0.88 + 0.12 * hp, (sm * 0.5, 0x9A907A), (band(0.48, 0.5, yy), S_NAVY))
    for key in ("cover", "bunker"):
        save(T, key, alb, hp, 3)
    brushed(T, S_BRASS)
    ceiling_plain(T, S_CHALK, S_PENCIL)


# ================================================================== wacky (Whirligig Works)
# Factory Pomo pushed into Wacky Pomo, invented: a 1991 cartoon gadget factory. Full-strength primaries on putty and
# blueprint navy, like a CAD printout coloured in with markers. Every edge gets a thick navy line, so it reads as a
# cartoon. Clean and brand new: goofy, not grimy (only the vat has goo stains).
W_ORANGE, W_BLUE, W_LIME, W_VIOLET, W_YEL, W_RED, W_PINK, W_PUTTY, W_NAVY, W_CREAM = (
    0xF26B21, 0x2E6BE6, 0x9EE04A, 0x9B5DE5, 0xFFD23F, 0xE8452C, 0xFF7FB0, 0xECE4D2, 0x1B2340, 0xFFF6DC)


def hypno(cx, cy, r, turns=4, w=0.35, rot=0.0, coordx=None, coordy=None):
    """Archimedean spiral mask round (cx, cy), radius r (in the units of coordx/coordy). w: stroke as a share of the gap."""
    X = xx if coordx is None else coordx; Y = yy if coordy is None else coordy
    dx, dy = X - cx, Y - cy; rr = np.hypot(dx, dy); a = (np.arctan2(dy, dx) + rot) / (2 * np.pi) % 1.0
    gap = r / turns
    ph = (rr / gap - a) % 1.0
    return ((ph < w) & (rr < r)).astype(np.float32)


def gear_mask(cx, cy, R, teeth, coordx=None, coordy=None):
    X = xx if coordx is None else coordx; Y = yy if coordy is None else coordy
    dx, dy = X - cx, Y - cy; rr = np.hypot(dx, dy); a = np.arctan2(dy, dx)
    edge = R * (0.84 + 0.16 * (np.cos(a * teeth) > 0))
    return ((rr < edge) & (rr > R * 0.3)).astype(np.float32)


def outline(mask, px=2.5):
    """A navy cartoon line round a shape: the blurred mask minus the shape."""
    return np.clip(soft(mask, px) * 3 - mask * 3, 0, 1)


def wacky():
    T = "wacky"
    # floor (4 m tiles): putty epoxy with a faint blueprint grid every 0.5 m, a firmer line on the 2 m seams and little
    # registration crosses where they meet, like the floor was laid out on a CAD sheet
    fine = (band(0, 0.006, (xx * 8) % 1.0) + band(0, 0.006, (yy * 8) % 1.0)).clip(0, 1)
    h0, sm = seams(2, 2, 0.003, 0.006)
    cx_ = np.minimum((xx * 2) % 1.0, 1 - (xx * 2) % 1.0); cy_ = np.minimum((yy * 2) % 1.0, 1 - (yy * 2) % 1.0)
    cross = (((cx_ < 0.004) & (cy_ < 0.05)) | ((cy_ < 0.004) & (cx_ < 0.05))).astype(np.float32)
    alb = paint(W_PUTTY, (0.95 + 0.05 * noise(30, 3)), (fine * 0.22, W_NAVY), (sm * 0.6, W_NAVY), (cross, W_BLUE))
    save(T, "floor", alb, h0 + 0.05 * noise(60, 2), 2)
    # wall (9 m): hazard chevrons at the base, candy corrugated sheet in three primary panels, a blueprint band with our
    # own gadget schematics (gear, spiral, dimension arrows), and a cream pomo cornice with red dentils. Navy lines between
    Hh = (1 - yy) * 9.0; Wd = xx * 9.0
    rib = 0.5 + 0.5 * np.cos(((Wd / 0.2) % 1.0) * 2 * np.pi)
    panel = (Wd / 3).astype(int) % 3
    corr = np.zeros((N, N, 3), np.float32)
    for k, col in enumerate((W_RED, W_YEL, W_BLUE)):
        corr += (panel == k)[..., None] * C(col)[None, None, :]
    corr *= (0.82 + 0.18 * rib)[..., None]
    haz = band(0, 0.8, Hh) * band(0, 0.5, ((Wd + Hh) / 0.6) % 1.0)
    bp = band(5.6, 8.3, Hh)
    bx, by = Wd, Hh
    grid = bp * np.clip(band(0, 0.015, (bx / 0.3) % 1.0) + band(0, 0.015, (by / 0.3) % 1.0), 0, 1)
    g1 = gear_mask(1.5, 6.95, 0.95, 10, bx, by) * bp
    sp = hypno(4.5, 6.95, 1.0, 3, 0.3, 0, bx, by) * bp
    g2 = gear_mask(7.4, 7.25, 0.6, 8, bx, by) * bp
    dim = bp * (band(6.0, 6.03, by) * band(6.6, 8.6, bx) + band(6.6, 6.64, bx) * band(5.9, 6.1, by) + band(8.56, 8.6, bx) * band(5.9, 6.1, by))
    cornice = band(8.3, 9.0, Hh); dent = band(8.3, 8.55, Hh) * band(0, 0.5, (Wd / 0.4) % 1.0)
    lines = band(0.78, 0.86, Hh) + band(5.56, 5.64, Hh) + band(8.26, 8.34, Hh) + (1 - band(0, 0.8, Hh)) * (1 - bp) * (1 - cornice) * band(0, 0.03, (Wd / 3) % 1.0)
    alb = paint(corr, 1.0 + 0 * xx, (band(0, 0.8, Hh), W_NAVY), (haz, W_YEL), (bp, 0x1F4FB8), (grid * 0.45, W_CREAM),
                (outline(g1, 1.2) * bp * 0 + g1 * 0.9, W_CREAM), (sp * 0.95, W_CREAM), (g2 * 0.9, W_CREAM), (dim, W_CREAM),
                (cornice, W_CREAM), (dent, W_RED), (np.clip(lines, 0, 1), W_NAVY))
    save(T, "wall", alb, 0.45 + 0.15 * rib * (1 - bp) * (1 - cornice) + 0.25 * cornice - 0.2 * np.clip(lines, 0, 1), 5)
    # ramp: yellow rubber with navy treads across the slope and hazard edges
    tread = band(0, 0.22, ((1 - yy) * 6) % 1.0)
    edge = ((xx < 0.08) | (xx > 0.92)).astype(np.float32)
    ehaz = edge * band(0, 0.5, ((xx + yy) * 8) % 1.0)
    save(T, "ramp", paint(W_YEL, 0.95 + 0.05 * noise(30, 2), (tread * 0.85, W_NAVY), (edge, W_NAVY), (ehaz, W_YEL)), 0.5 + 0.4 * tread, 4)
    # catwalk: polka checker plate (tread plate with big round bumps), a yellow line along each edge
    du = (xx * 6) % 1.0 - 0.5; dv = (yy * 6) % 1.0 - 0.5
    du2 = ((xx * 6 + 0.5) % 1.0) - 0.5; dv2 = ((yy * 6 + 0.5) % 1.0) - 0.5
    dot = ((du ** 2 + dv ** 2 < 0.06) | (du2 ** 2 + dv2 ** 2 < 0.06)).astype(np.float32)
    ring = outline(dot, 1.5)
    alb = paint(0x8A8E9E, 0.92 + 0.08 * noise(30, 2), (dot, W_CREAM), (ring, W_NAVY), (((yy < 0.04) | (yy > 0.96)).astype(np.float32), W_YEL))
    save(T, "catwalk", alb, 0.4 + 0.5 * dot, 4)
    # deck (dock fronts, 6 m x 3 m): corrugated team colour (Ember safety orange, Tide drafting blue) with a cream
    # roller-shutter door, a stencilled dock number, a hazard kerb and a navy outline round everything
    Hh = (1 - yy) * 3.0; Wd = xx * 6.0
    rib = 0.5 + 0.5 * np.cos(((Wd / 0.2) % 1.0) * 2 * np.pi)
    door = band(0.6, 3.0, Wd) * band(0.25, 2.55, Hh)
    slat = door * band(0, 0.12, (Hh / 0.22) % 1.0)
    kerb = band(0, 0.25, Hh); kh = kerb * band(0, 0.5, ((Wd + Hh) / 0.5) % 1.0)
    cap = band(2.75, 3.0, Hh)
    dl = outline(door, 2.0)
    for key, col, num in (("deck", W_ORANGE, "1"), ("deckb", W_BLUE, "2")):
        txt = text_mask(f"DOCK {num}", 54, 0.75, 0.42)
        alb = paint(col, 0.84 + 0.16 * rib, (door, W_CREAM), (slat, 0xC9C0AE), (dl, W_NAVY), (kerb, W_NAVY), (kh, W_YEL),
                    (cap, W_NAVY), (txt, W_CREAM))
        save(T, key, alb, 0.5 + 0.2 * rib * (1 - door) - 0.2 * slat + 0.2 * cap, 4)
    # pit (the mixing vat, 4 m x 2.5 m): riveted mint steel plates, lime goo stains running down from the fill line
    Hh = (1 - yy) * 2.5
    h0, sm = seams(2, 2, 0.003, 0.012)
    rv = ((((xx * 16) % 1.0 - 0.5) ** 2 + (((yy * 2) % 1.0) - 0.07) ** 2) < 0.003).astype(np.float32)
    drip = np.clip(noise(40, 1)[0:1, :].repeat(N, 0) - 0.5, 0, 1) * 3 * np.clip((Hh - 0.2) / 2.0, 0, 1)
    stain = np.clip(drip + band(0, 0.55, Hh) * (0.6 + 0.4 * noise(20, 2)), 0, 1)
    alb = paint(0xB9D8CC, (0.9 + 0.1 * h0), (stain * 0.75, W_LIME), (sm, W_NAVY), (rv, W_CREAM), (band(1.78, 1.86, Hh), W_YEL))
    save(T, "pit", alb, h0 + 0.5 * rv, 4)
    # cover (gizmo crates, 1.5 m): marker-yellow boards in a navy frame with a cross brace and a violet hypno spiral
    frame = ((xx < 0.08) | (xx > 0.92) | (yy < 0.08) | (yy > 0.92)).astype(np.float32)
    brace = ((np.abs(xx - yy) < 0.035) | (np.abs(xx + yy - 1) < 0.035)).astype(np.float32) * (1 - frame)
    board = band(0, 0.02, (yy * 5) % 1.0)
    sp = hypno(0.5, 0.5, 0.26, 3, 0.4)
    disc_ = (np.hypot(xx - 0.5, yy - 0.5) < 0.29).astype(np.float32)
    alb = paint(W_YEL, 0.92 + 0.08 * noise(30, 2), (board * 0.5, 0xC9A21A), (brace, 0xE0B21E), (outline(brace, 1.2) * (1 - frame), W_NAVY),
                (disc_, W_CREAM), (sp, W_VIOLET), (outline(disc_, 1.5), W_NAVY), (frame, W_NAVY))
    for key in ("cover", "bunker"):
        save(T, key, alb, 0.5 + 0.3 * frame + 0.2 * brace, 3)
    # metal (rails, catwalk sides, pickup pads): glossy signal-red paint with a navy pinstripe
    save(T, "metal", paint(W_RED, 0.9 + 0.1 * noise(40, 2), (band(0.46, 0.54, yy), W_NAVY)), 0.5 * band(0.46, 0.54, yy), 2)
    ceiling_plain(T, W_CREAM, W_YEL)


# ================================================================== vapor (Palmside Galleria)
# A 1989 mall at 2 a.m.: warm cream terrazzo, brass, glass block, coral and teal wings, pink and aqua neon on night plum.
# Kept apart from Halcyon (no frosted white, lilac or iridescence) and from Confetti (bigger, calmer chips; brass strips).
V_CREAM, V_CORAL, V_TEAL, V_PINK, V_AQUA, V_GRAPE, V_PLUM, V_PALM, V_BRASS, V_INK = (
    0xD9CFC4, 0xFF8A5C, 0x2FA8B0, 0xFF6FB5, 0x3FE0D0, 0x7B3FE4, 0x241640, 0x2E7D5B, 0xC9A04E, 0x3A2E40)
SHOPS = ["LAGOON VIDEO", "SUNSET SHOES", "MIRAGE FITNESS", "PYRAMID PRETZEL",
         "PALM TRONICS", "CABANA CASSETTE", "AQUA ARCADE", "DREAM PERFUME"]   # our own names, west to east, north row first


def _face(name, px):
    for d in ("/usr/share/fonts/opentype/inter/", "/usr/share/fonts/truetype/liberation/", ""):
        try:
            return ImageFont.truetype(d + name, px)
        except OSError:
            pass
    return font(px)


def neon_text(W_, H_, txt, face, px, cx, cy, tube=3):
    """A neon sign: the outline of the letters as a glowing tube (stroke minus fill), as a W_ x H_ float mask."""
    def draw(stroke):
        im = Image.new("L", (W_, H_), 0); d = ImageDraw.Draw(im)
        b = d.textbbox((0, 0), txt, font=face, stroke_width=tube)
        d.text((cx - (b[2] - b[0]) / 2 - b[0], cy - (b[3] - b[1]) / 2 - b[1]), txt, fill=255, font=face,
               stroke_width=stroke, stroke_fill=255)
        return np.asarray(im, np.float32) / 255.0
    return np.clip(draw(tube) - draw(0) * 0.85, 0, 1)


def vapor():
    T = "vapor"
    # floor (4 m): polished cream terrazzo, pink / teal / ink chips, brass divider strips on a 2 m grid with a small
    # diamond inlay where they cross
    alb = terrazzo(V_CREAM, [0xE98AB8, 0x5FB4B4, 0x6A5E70, 0xE8A07E, 0xF4EEE6, 0xC8BEB4], 1800, (1.2, 3.2))
    h0, sm = seams(2, 2, 0.0025, 0.004)
    gx = np.minimum((xx * 2) % 1.0, 1 - (xx * 2) % 1.0); gy = np.minimum((yy * 2) % 1.0, 1 - (yy * 2) % 1.0)
    dia = ((gx + gy) < 0.07).astype(np.float32)
    dia_in = ((gx + gy) < 0.045).astype(np.float32)
    alb = paint(alb, 0.94 + 0.06 * noise(12, 2), (sm, V_BRASS), (dia, V_BRASS), (dia_in, V_TEAL))
    save(T, "floor", alb, 0.5 + 0.1 * h0 - 0.2 * sm, 2)
    # wall (9 m, bands set by height): plum skirting, warm coral stucco with lit glass-block panels at street level, a
    # chrome band and a pink neon tube at gallery height (3 m), night-plum upper walls with recessed panels and an aqua
    # neon line, then a coral cornice with grape Memphis triangles
    Hh = (1 - yy) * 9.0; Wd = xx * 9.0
    stucco = 0.93 + 0.07 * noise(40, 3)
    gb = band(0.7, 2.5, Hh) * band(0.4, 2.6, Wd % 3.0)                         # glass-block windows, 2.2 m wide
    gcell = gb * (band(0, 0.03, (Wd / 0.3) % 1.0) + band(0, 0.03, (Hh / 0.3) % 1.0)).clip(0, 1)
    gshade = gb * (0.75 + 0.25 * np.cos(((Wd / 0.3) % 1.0 - 0.5) * np.pi) * np.cos(((Hh / 0.3) % 1.0 - 0.5) * np.pi))
    chrome = band(2.75, 3.05, Hh)
    tube = band(3.18, 3.3, Hh)
    upper = band(3.4, 8.2, Hh)
    pfx = (Wd / 3.0) % 1.0; pfy = ((Hh - 3.4) / 2.4) % 1.0
    recess = upper * ((pfx > 0.08) & (pfx < 0.92) & (pfy > 0.1) & (pfy < 0.9)).astype(np.float32)
    rline = upper * outline(recess, 1.5)
    aq = band(7.85, 7.95, Hh)
    cornice = band(8.2, 9.0, Hh)
    tri = cornice * ((((Wd / 0.75) % 1.0) - 0.5) ** 2 * 4 < (Hh - 8.3) / 0.6).astype(np.float32) * band(8.3, 8.9, Hh)
    alb = paint(V_CORAL, stucco, (band(0, 0.3, Hh), V_PLUM), (gshade, 0x9FE3E0), (gcell, 0x5FA8A8),
                (outline(gb, 1.2), V_BRASS), (chrome, 0xC8C6D2), (band(2.75, 2.8, Hh) + band(3.0, 3.05, Hh), 0x6E6A7A),
                (band(3.05, 3.4, Hh), V_PLUM), (tube, 0xFFC2E0), (upper, V_PLUM), (recess * 0.55, 0x3B2A5E),
                (rline * 0.8, V_GRAPE), (aq, 0xBFFAF2), (cornice, V_CORAL), (tri, V_GRAPE), (band(8.2, 8.26, Hh), V_BRASS))
    em = paint(0x000000, 0 * xx + 1, (soft(tube, 1.2), V_PINK), (tube, 0xFFD0E8), (soft(aq, 1.0), V_AQUA),
               (gshade * 0.35, 0x3FA8A0))
    save(T, "wall", alb, 0.5 + 0.08 * stucco - 0.25 * gcell - 0.2 * recess + 0.2 * chrome + 0.15 * cornice, 4, em)
    # ramp (escalator steps): ribbed aluminium treads, a yellow edge line on every step and a black comb at the sides
    step = (1 - yy) * 2 / 0.4 % 1.0
    rib = band(0, 0.5, (xx * 2 / 0.025) % 1.0) * (1 - band(0.85, 1.0, step))
    edge = band(0.88, 1.0, step)
    side = ((xx < 0.05) | (xx > 0.95)).astype(np.float32)
    alb = paint(0xB8B6C0, 0.9 + 0.1 * noise(30, 2), (rib * 0.5, 0x6E6A7A), (edge, 0xF2C230), (side, V_INK))
    save(T, "ramp", alb, 0.5 + 0.3 * rib - 0.3 * band(0.82, 0.88, step), 4)
    # catwalk (gallery floors, 3 m): the same terrazzo with a coral and teal diamond border along the rail edge
    alb = terrazzo(0xE3D8CC, [0xE98AB8, 0x5FB4B4, 0x6A5E70, 0xC8BEB4], 1500, (1.2, 3.0))
    dd = (np.abs(((xx * 6) % 1.0) - 0.5) + np.abs(((yy * 6) % 1.0) - 0.5))
    diamond = (dd < 0.32).astype(np.float32)
    checker = (((xx * 6).astype(int) + (yy * 6).astype(int)) % 2).astype(np.float32)
    rim = band(0, 0.167, yy) + band(0.833, 1.0, yy)
    alb = paint(alb, 0.95 + 0.05 * noise(12, 2), (rim * diamond * checker, V_CORAL), (rim * diamond * (1 - checker), V_TEAL),
                (band(0.163, 0.17, yy) + band(0.83, 0.837, yy), V_BRASS))
    save(T, "catwalk", alb, 0.5 + 0.1 * rim * diamond, 2)
    # deck fronts (6 m x 3 m): the two anchor stores. Sunset Court: coral stucco, an 80s striped sun in a glass-block
    # arch, SUNSET COURT in brass. Lagoon Court: teal, three wave stripes and LAGOON COURT.
    Hh = (1 - yy) * 3.0; Wd = xx * 6.0
    arch = ((((Wd - 3.0) / 1.3) ** 2 + ((Hh - 1.2) / 1.5) ** 2) < 1).astype(np.float32) * band(0.25, 3, Hh)
    for key, col, word, dark in (("deck", V_CORAL, "SUNSET COURT", 0xB04A2A), ("deckb", V_TEAL, "LAGOON COURT", 0x1E6E74)):
        if key == "deck":
            sun = (np.hypot(Wd - 3.0, Hh - 1.2) < 1.05).astype(np.float32) * arch
            stripes = sun * band(0, 0.55, ((Hh - 0.3) / 0.22) % 1.0) * band(0, 1.25, Hh)
            motif = [(arch, V_PLUM), (sun, 0xFFC46B), (sun * band(1.2, 3, Hh), V_PINK), (stripes, V_PLUM)]
        else:
            wave = sum(band(-0.07, 0.07, Hh - (0.7 + 0.35 * k) - 0.12 * np.sin(Wd * 3.0 + k)) for k in range(3))
            motif = [(arch, V_PLUM), (arch * wave.clip(0, 1), V_AQUA), (arch * band(1.9, 2.4, Hh) * (np.hypot(Wd - 3.6, Hh - 2.15) < 0.25), 0xFFE9A8)]
        txt = text_mask(word, 34, 0.5, 0.08, face=lambda px: _face("Inter-ExtraBoldItalic.otf", px))
        alb = paint(col, 0.92 + 0.08 * noise(30, 3), *motif, (outline(arch, 2.0), V_BRASS), (band(0, 0.2, Hh), dark),
                    (band(2.7, 3.0, Hh), dark), (txt, 0xFFE9A8))
        save(T, key, alb, 0.5 + 0.1 * noise(30, 2) - 0.2 * arch + 0.15 * band(2.7, 3.0, Hh), 3)
    # pit (the food court, 4 m): coral and cream checker tiles with a teal grout line
    ck = (((xx * 8).astype(int) + (yy * 8).astype(int)) % 2).astype(np.float32)
    h0, sm = seams(8, 8, 0.002, 0.004)
    alb = paint(0xF1E6DA, 0.95 + 0.05 * noise(20, 2), (ck, 0xF29A86), (sm, V_TEAL))
    save(T, "pit", alb, 0.5 + 0.1 * h0, 2)
    # cover (planters, counters, fountain basin; 1.5 m): Memphis tile, pink squiggles and aqua dots on blush laminate,
    # a brass kick strip
    sq, sqm = squiggle(0xF3E8EE, V_PINK, 3, 6, 0.02, 0.006)
    du = (xx * 6) % 1.0 - 0.5; dv = (yy * 6 + 0.5) % 1.0 - 0.5
    dots = ((du ** 2 + dv ** 2) < 0.02).astype(np.float32) * (1 - sqm)
    tri = ((((xx * 3) % 1.0) < ((yy * 3) % 1.0) * 0.6) & (((yy * 3) % 1.0) < 0.35)).astype(np.float32)
    alb = paint(sq, 1.0 + 0 * xx, (dots, V_AQUA), (tri * 0.6, V_GRAPE), (band(0.9, 1.0, yy), V_BRASS), (band(0, 0.04, yy), V_PLUM))
    for key in ("cover", "bunker"):
        save(T, key, alb, 0.5 + 0.2 * band(0.9, 1.0, yy), 3)
    # metal (rails, gallery fascia, pads): polished brass
    br = noise(64, 2)
    br = np.asarray(Image.fromarray((br * 255).astype(np.uint8)).resize((N, 8)).resize((N, N), Image.BILINEAR), np.float32) / 255
    save(T, "metal", paint(V_BRASS, 0.85 + 0.25 * br + 0.15 * np.cos(yy * np.pi * 2)), br * 0.3, 2)
    ceiling_plain(T, 0x3B2A5E, V_PINK)
    vapor_signs()


def vapor_signs():
    """Neon shop signs: one 1024 x 512 atlas, 2 columns x 4 rows of 512 x 128 signs (4:1, hung 6 m x 1.5 m). Albedo is
    the dark backing board, emissive is the tube. Order matches SHOPS."""
    W_, H_ = 1024, 512
    alb = np.zeros((H_, W_, 3), np.float32); em = np.zeros((H_, W_, 3), np.float32)
    faces = [("LiberationSerif-BoldItalic.ttf", 58), ("Inter-BlackItalic.otf", 52)]
    tubes = [V_PINK, V_AQUA, 0xFFB36B, V_PINK, V_AQUA, 0xFFE9A8, V_PINK, V_AQUA]
    for i, name in enumerate(SHOPS):
        c, r = i % 2, i // 2
        x0, y0 = c * 512, r * 128
        px = faces[i % 2][1]
        while px > 20:   # shrink until the name fits inside the frame
            f = _face(faces[i % 2][0], px)
            b = ImageDraw.Draw(Image.new("L", (8, 8))).textbbox((0, 0), name, font=f, stroke_width=3)
            if b[2] - b[0] < 440:
                break
            px -= 2
        txt = neon_text(512, 128, name, f, px, 256, 64, 3)
        frame = np.zeros((128, 512), np.float32)
        frame[8:12, 16:496] = 1; frame[116:120, 16:496] = 1; frame[8:120, 16:20] = 1; frame[8:120, 492:496] = 1
        tube = C(tubes[i]); glow = np.asarray(Image.fromarray((txt * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(4)), np.float32) / 255
        board = np.ones((128, 512, 3), np.float32) * C(V_PLUM)
        a = board * (1 - glow[..., None] * 0.6) + tube * glow[..., None] * 0.6
        a = a * (1 - txt[..., None]) + np.clip(tube + 0.35, 0, 1) * txt[..., None]
        a = a * (1 - frame[..., None]) + C(V_BRASS) * frame[..., None]
        e = tube * np.clip(glow * 0.7 + txt, 0, 1)[..., None]
        alb[y0:y0 + 128, x0:x0 + 512] = a; em[y0:y0 + 128, x0:x0 + 512] = e
    p = os.path.join(OUT, "vapor_signs")
    Image.fromarray((alb * 255).astype(np.uint8)).save(p + "_albedo.jpg", quality=86, optimize=True)
    Image.fromarray((em * 255).astype(np.uint8)).save(p + "_emissive.jpg", quality=86, optimize=True)
    Image.new("RGB", (64, 64), (128, 128, 255)).save(p + "_normal.jpg", quality=90)


def brushed(T, col):
    br = noise(64, 2)
    br = np.asarray(Image.fromarray((br * 255).astype(np.uint8)).resize((N, 8)).resize((N, N), Image.BILINEAR), np.float32) / 255
    save(T, "metal", paint(col, 0.8 + 0.25 * br), br * 0.3, 2)


def ceiling_plain(T, col, strip_col):
    hp, _ = seams(4, 2, 0.004, 0.01)
    strip = band(0.47, 0.53, (yy * 2) % 1.0)
    save(T, "ceiling", paint(col, 0.8 + 0.2 * hp, (strip, strip_col)), hp + strip * 0.2, 5)


def main():
    only = [a for a in __import__("sys").argv[1:] if a in THEME_OF_MAP.values()]
    if only:                     # python make_textures.py wacky: just that theme, the others stay as they are
        for t in only:
            globals()[t]()
        import json
        with open(os.path.join(OUT, "tiles.json"), "w") as fh:
            json.dump({"theme_of_map": THEME_OF_MAP, "tile": TILE}, fh, indent=1)
        return
    if os.path.isdir(OUT):
        for f in os.listdir(OUT):
            if f.endswith(".jpg"):
                os.remove(os.path.join(OUT, f))
    ultra(); laser(); cassette(); memphis(); y2k(); googie(); nouveau(); cosmo(); metalheart(); scholastic(); wacky(); vapor()
    import json
    with open(os.path.join(OUT, "tiles.json"), "w") as fh:
        json.dump({"theme_of_map": THEME_OF_MAP, "tile": TILE}, fh, indent=1)
    fs = os.listdir(OUT)
    print(f"textures: {len(fs)} files, {sum(os.path.getsize(os.path.join(OUT, f)) for f in fs) / 1024:.0f} KB")


if __name__ == "__main__":
    main()
