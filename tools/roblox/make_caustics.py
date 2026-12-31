"""Draws art/textures/roblox/caustics.png: rippling light like the browser game's (addCaustics in src/world.js), in a picture that
repeats without a seam. White, with the ripples in the alpha, for the Beams of roblox/src/client/SeaLight.luau.
Usage: python3 tools/roblox/make_caustics.py"""
import os
import numpy as np
from PIL import Image

SIZE = 512
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../art/textures/roblox/caustics.png")


rng = np.random.default_rng(7)
y, x = np.mgrid[0:SIZE, 0:SIZE] / SIZE


def web(cells, sharp):
    """Bright lines between scattered cells (how much nearer the nearest one is than the next), bent so none is straight."""
    points = (np.stack(np.meshgrid(np.arange(cells), np.arange(cells)), -1).reshape(-1, 2) + rng.uniform(0.08, 0.92, (cells ** 2, 2))) / cells
    tau, p = 2 * np.pi, rng.uniform(0, 6, 4)
    u = x + 0.1 / cells * (np.sin(tau * 2 * y + p[0]) + np.sin(tau * (3 * y + x) + p[1]))
    v = y + 0.1 / cells * (np.sin(tau * 2 * x + p[2]) + np.sin(tau * (3 * x - y) + p[3]))
    away = np.full((2, SIZE, SIZE), 9.0)
    for px, py in points:
        dx, dy = (u - px + 0.5) % 1 - 0.5, (v - py + 0.5) % 1 - 0.5  # the short way round: that is what makes it repeat
        d = np.hypot(dx, dy)
        away[1] = np.minimum(away[1], np.maximum(away[0], d))
        away[0] = np.minimum(away[0], d)
    return np.exp(-(away[1] - away[0]) * cells * sharp)


light = web(4, 9) * 0.6 + web(6, 9) * 0.4
light = np.maximum(light - 0.08, 0) ** 1.2
alpha = np.clip(light / light.max(), 0, 1) * 255
picture = np.dstack([np.full((SIZE, SIZE, 3), 255), alpha]).round().astype(np.uint8)
os.makedirs(os.path.dirname(OUT), exist_ok=True)
Image.fromarray(picture, "RGBA").save(OUT, optimize=True)
print("wrote", os.path.relpath(OUT), "seam", np.abs(alpha[:, 0] - alpha[:, -1]).max().round(1), np.abs(alpha[0] - alpha[-1]).max().round(1))
