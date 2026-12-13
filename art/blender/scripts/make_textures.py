"""Tileable map textures for the greyboxes, drawn procedurally (plain Python: Pillow + numpy, no Blender).

    python art/blender/scripts/make_textures.py        ->  art/textures/<name>_albedo.jpg, <name>_normal.jpg

Look: retro-future station, the same palette as the Spaceman (warm cream ceramic, violet steel, orange and
teal accents). Every texture is 512 px and tiles seamlessly; TILE says how many metres one copy covers.
Kept small on purpose so the browser build stays light (the whole set is well under 2 MB).
"""
import os

import numpy as np
from PIL import Image

N = 512
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "textures")
RNG = np.random.default_rng(7)

# metres covered by one copy of each texture (build_map.py reads this when it lays out UVs)
TILE = {"floor": 4.0, "wall": 4.0, "ramp": 2.0, "catwalk": 2.0, "deck": 4.0, "bunker": 2.0,
        "cover": 2.0, "pit": 4.0, "metal": 1.0, "ceiling": 4.0}

yy, xx = np.mgrid[0:N, 0:N].astype(np.float32) / N   # 0..1, wraps


def hexc(h):
    return np.array([(h >> 16) & 255, (h >> 8) & 255, h & 255], np.float32) / 255.0


def noise(cells, octaves=4, amp=0.5):
    """Periodic value noise in 0..1."""
    out = np.zeros((N, N), np.float32); a, tot = 1.0, 0.0
    for o in range(octaves):
        c = cells * 2 ** o
        g = RNG.random((c, c)).astype(np.float32)
        big = np.tile(g, (3, 3))
        im = Image.fromarray((big * 255).astype(np.uint8)).resize((N * 3, N * 3), Image.BICUBIC)
        out += a * (np.asarray(im, np.float32)[N:2 * N, N:2 * N] / 255.0); tot += a; a *= amp
    return out / tot


def grid_dist(nx, ny, ox=0.0, oy=0.0):
    """Distance (in texture units) to the nearest panel seam of an nx by ny grid."""
    fx = ((xx * nx + ox) % 1.0); fy = ((yy * ny + oy) % 1.0)
    dx = np.minimum(fx, 1 - fx) / nx; dy = np.minimum(fy, 1 - fy) / ny
    return np.minimum(dx, dy), dx, dy


def groove(d, width, bevel):
    """Height: 0 in a seam, ramping up to 1 across a bevel."""
    return np.clip((d - width) / bevel, 0, 1)


def bolts(nx, ny, inset, r, ox=0.0, oy=0.0):
    """Little domes in every panel corner. Returns height 0..1."""
    h = np.zeros((N, N), np.float32)
    for cx in (inset, 1 - inset):
        for cy in (inset, 1 - inset):
            fx = ((xx * nx + ox) % 1.0) - cx; fy = ((yy * ny + oy) % 1.0) - cy
            d = np.sqrt((fx / ny) ** 2 + (fy / nx) ** 2) * min(nx, ny)
            h = np.maximum(h, np.clip(1 - (d / r) ** 2, 0, 1) ** 0.5)
    return h


def stripes(period, width, angle_deg, phase=0.0):
    a = np.radians(angle_deg)
    t = (xx * np.cos(a) + yy * np.sin(a)) * period + phase
    return ((t % 1.0) < width).astype(np.float32)


def normal_from(h, strength):
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * strength
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * strength
    n = np.stack([-dx, dy, np.ones_like(h)], -1)   # OpenGL convention (+Y up), what glTF expects
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    return n * 0.5 + 0.5


def save(name, albedo, height, strength=6.0):
    os.makedirs(OUT, exist_ok=True)
    a = np.clip(albedo, 0, 1)
    Image.fromarray((a * 255).astype(np.uint8)).save(os.path.join(OUT, f"{name}_albedo.jpg"), quality=86, optimize=True)
    nm = normal_from(height, strength)
    Image.fromarray((nm * 255).astype(np.uint8)).save(os.path.join(OUT, f"{name}_normal.jpg"), quality=90, optimize=True)


def paint(base, shade, *layers):
    """base colour times a shade map, then (mask, colour) layers painted over."""
    c = base[None, None, :] * shade[..., None]
    for mask, col in layers:
        c = c * (1 - mask[..., None]) + col[None, None, :] * mask[..., None]
    return c


def grime(cells=6, k=0.12):
    return 1 - k + k * 2 * (noise(cells) - 0.5) - k * 0.5 * (noise(24, 2) - 0.5)


def main():
    # floor: 2x2 m plates (2x2 per 4 m tile), bevelled seams, corner bolts, a faint scuffed path
    d, _, _ = grid_dist(2, 2)
    h = groove(d, 0.004, 0.012) * 0.8 + bolts(2, 2, 0.07, 0.02) * 0.25
    seam = 1 - groove(d, 0.002, 0.006)
    shade = (0.82 + 0.18 * h) * grime(5, 0.10)
    save("floor", paint(hexc(0x8a8296), shade, (seam * 0.55, hexc(0x2a2438))), h)

    # wall: tall violet panels, a lit cream trim band, vertical ribs
    d, dx, dy = grid_dist(2, 1)
    band = ((yy > 0.47) & (yy < 0.53)).astype(np.float32)
    rib = (np.abs(((xx * 8) % 1.0) - 0.5) < 0.04).astype(np.float32) * (1 - band)
    h = groove(dx, 0.004, 0.01) * 0.7 + rib * 0.2 + band * 0.4
    shade = (0.75 + 0.25 * h) * grime(4, 0.12)
    save("wall", paint(hexc(0x4a4060), shade, (band, hexc(0xe8dcc4) * 0.95),
                       ((1 - groove(dx, 0.002, 0.004)) * 0.6, hexc(0x1a1424))), h)

    # ramp: anti-slip tread bars across the slope, orange edge chevrons
    tread = stripes(10, 0.35, 90)
    h = tread * 0.6 + 0.4 * noise(32, 2)
    edge = ((xx < 0.05) | (xx > 0.95)).astype(np.float32)
    chev = edge * stripes(8, 0.5, 45)
    save("ramp", paint(hexc(0xa49abd), (0.7 + 0.3 * tread) * grime(6, 0.08), (chev, hexc(0xe8742a))), h, 5.0)

    # catwalk: steel grating (dark slots in a light frame)
    gx = (np.abs(((xx * 16) % 1.0) - 0.5) < 0.32).astype(np.float32)
    gy = (np.abs(((yy * 4) % 1.0) - 0.5) < 0.42).astype(np.float32)
    hole = gx * gy
    h = 1 - hole
    save("catwalk", paint(hexc(0xb8afd0), (0.85 + 0.15 * noise(12, 3)), (hole * 0.92, hexc(0x15121e))), h, 8.0)

    # deck: cream plating, big panels with an inset hatch and teal status lights
    d, _, _ = grid_dist(2, 2)
    hd, _, _ = grid_dist(2, 2, 0.5, 0.5)
    hatch = np.clip((0.12 - hd) * 40, 0, 1) * (hd < 0.12)
    h = groove(d, 0.003, 0.01) * 0.8 + bolts(2, 2, 0.06, 0.018) * 0.2 - (1 - groove(np.abs(hd - 0.1), 0.002, 0.004)) * 0.3
    light = ((np.abs(((xx * 2) % 1.0) - 0.5) < 0.03) & (np.abs(((yy * 2) % 1.0) - 0.08) < 0.012)).astype(np.float32)
    save("deck", paint(hexc(0xd9cfb8), (0.8 + 0.2 * h) * grime(5, 0.08), ((1 - groove(d, 0.002, 0.005)) * 0.5, hexc(0x6a5f4a)),
                       (light, hexc(0x3ff6ff))), h)

    # bunker: rounded ceramic tiles, like the Spaceman's shell
    d, _, _ = grid_dist(4, 4)
    h = groove(d, 0.004, 0.03) ** 0.6
    save("bunker", paint(hexc(0xf2e6cc), (0.78 + 0.22 * h) * grime(8, 0.06), ((1 - groove(d, 0.003, 0.006)) * 0.5, hexc(0x8a7d62))), h, 7.0)

    # cover: cargo crate panels, X brace, yellow stencil band
    d, _, _ = grid_dist(2, 2)
    fx = (xx * 2) % 1.0; fy = (yy * 2) % 1.0
    xb = ((np.abs(fx - fy) < 0.06) | (np.abs(fx + fy - 1) < 0.06)).astype(np.float32)
    frame = (1 - groove(d, 0.02, 0.004))
    h = np.maximum(xb, frame) * 0.7 + 0.3 * noise(16, 2)
    band = ((fy > 0.42) & (fy < 0.5)).astype(np.float32) * (1 - xb) * (1 - frame)
    save("cover", paint(hexc(0x6f6690), (0.75 + 0.25 * np.maximum(xb, frame)) * grime(6, 0.1), (band, hexc(0xe0b030))), h)

    # pit: dark coolant floor with a glowing teal grid
    d, _, _ = grid_dist(4, 4)
    line = (1 - groove(d, 0.002, 0.004))
    h = groove(d, 0.003, 0.006) * 0.5 + 0.5 * noise(10, 3)
    save("pit", paint(hexc(0x3a4a6c), 0.75 + 0.25 * noise(8, 3), (line * 0.85, hexc(0x3fd8ff))), h, 4.0)

    # metal: brushed steel for posts and rails
    brush = noise(64, 2)
    br = np.asarray(Image.fromarray((brush * 255).astype(np.uint8)).resize((N, 8)).resize((N, N), Image.BILINEAR), np.float32) / 255
    save("metal", paint(hexc(0x8d93a0), 0.8 + 0.25 * br), br * 0.3, 2.0)

    # ceiling: dark panels with light strips
    d, dx, dy = grid_dist(4, 2)
    strip = (np.abs(((yy * 2) % 1.0) - 0.5) < 0.04).astype(np.float32)
    h = groove(d, 0.004, 0.01) * 0.7 + strip * 0.3
    save("ceiling", paint(hexc(0x5a5270), (0.75 + 0.25 * h) * grime(4, 0.08), (strip, hexc(0xdcecff))), h)

    total = sum(os.path.getsize(os.path.join(OUT, f)) for f in os.listdir(OUT))
    print(f"textures: {len(os.listdir(OUT))} files, {total / 1024:.0f} KB in {os.path.abspath(OUT)}")


if __name__ == "__main__":
    main()
