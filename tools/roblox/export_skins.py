"""Export the patterns that sit on the skinned guns in the Roblox version: stripes, starbursts, squiggles.

Roblox can't recolour half a mesh, and a texture would be one more upload per skin, so a pattern is a set of thin raised
shapes laid on the gun's shell. Each shape is dropped on to the real gun from the side or from above, and is left out (with an
error) if it would cover a screen, a vent or a rounded edge. Shapes are grouped by colour (A, B, C...), and the Confetti groups run
from the back of the gun to the front, so changing their colours in turn makes the pattern move. Writes:
  roblox/assets/shockline_skins.glb              every pattern, one mesh per skin, piece and group; one Studio import
  roblox/src/shared/Weapons/SkinRig.luau         where each mesh belongs
The colours are in roblox/src/shared/Cosmetics.luau.
Usage: python3 tools/roblox/export_skins.py
"""
import json, math, os, struct
import numpy as np

from export_guns import SPEC, gun_pieces, vec
from export_spaceman import ROOT, Builder

OUT_GLB = os.path.join(ROOT, "roblox/assets/shockline_skins.glb")
OUT_RIG = os.path.join(ROOT, "roblox/src/shared/Weapons/SkinRig.luau")
THICK = 0.0012  # metres a shape stands proud of the shell
FINE = 0.008  # longest edge of a shape that bends round a corner
SINK = 0.003  # and how far its edge goes into it, so no gap shows on a rounded corner


# ------------------------------------------------------------------ flat shapes: (points, triangles)
def turned(P, at, angle=0.0):
    c, s = math.cos(math.radians(angle)), math.sin(math.radians(angle))
    return np.array(P, float) @ np.array([[c, s], [-s, c]]) + np.array(at, float)


def fan(outline, at, angle=0.0):
    n = len(outline)
    P = turned(np.vstack([outline, [[0, 0]]]), at, angle)
    return P, [[i, (i + 1) % n, n] for i in range(n)]


def disc(at, r, n=14):
    return fan([[r * math.cos(2 * math.pi * i / n), r * math.sin(2 * math.pi * i / n)] for i in range(n)], at)


def triangle(at, r, angle=0):
    return fan([[r * math.cos(2 * math.pi * i / 3), r * math.sin(2 * math.pi * i / 3)] for i in range(3)], at, angle)


def burst(at, r, points=4, waist=0.22, angle=0, long=1.0):
    """An atomic-age star. `long` stretches the points along the gun."""
    out = []
    for i in range(2 * points):
        a, k = math.pi * i / points, r if i % 2 == 0 else r * waist
        out.append([k * math.cos(a) * long, k * math.sin(a)])
    return fan(out, at, angle)


def strip(line, width, closed=False):
    """A ribbon along `line`. `width` is one number, or one for each point."""
    L = np.array(line, float)
    n = len(L)
    w = np.broadcast_to(np.array(width, float), n) / 2
    ahead = (np.roll(L, -1, 0) - np.roll(L, 1, 0)) if closed else np.gradient(L, axis=0)
    ahead /= np.linalg.norm(ahead, axis=1)[:, None]
    side = np.c_[-ahead[:, 1], ahead[:, 0]] * w[:, None]
    P = np.vstack([L + side, L - side])
    I = []
    for i in range(n if closed else n - 1):
        k = (i + 1) % n
        I += [[i, k, n + k], [i, n + k, n + i]]
    return P, I


def ring(at, r, width, n=16):
    return strip([[at[0] + r * math.cos(2 * math.pi * i / n), at[1] + r * math.sin(2 * math.pi * i / n)] for i in range(n)], width, True)


def bar(a, b, width, n=8):
    return strip([np.array(a) + (np.array(b) - a) * i / n for i in range(n + 1)], width)


def slash(z, low, high, width, lean):
    """A slanted hazard stripe with level ends."""
    n = 4
    P, I = [], []
    for i in range(n + 1):
        y = low + (high - low) * i / n
        x = z + lean * i / n
        P += [[x - width / 2, y], [x + width / 2, y]]
        if i:
            k = 2 * i
            I += [[k - 2, k - 1, k + 1], [k - 2, k + 1, k]]
    return np.array(P, float), I


def squiggle(at, length, height, waves=2, width=0.006, angle=0):
    n = waves * 10
    L = [[length * (i / n - 0.5), height / 2 * math.sin(2 * math.pi * waves * i / n)] for i in range(n + 1)]
    return strip(turned(L, at, angle), width)


def zigzag(at, length, height, teeth=3, width=0.006, angle=0):
    L = []
    for i in range(2 * teeth + 1):
        L.append([length * (i / (2 * teeth) - 0.5), height / 2 * (1 if i % 2 else -1)])
    return strip(turned(L, at, angle), width)


# ------------------------------------------------------------------ the guns to lay them on
class Gun:
    def __init__(self, gun):
        mats, pieces, _ = gun_pieces(gun)
        self.tris, self.names = [], []
        for (piece, m), (P, _, I) in pieces.items():
            self.tris.append(P[I])
            self.names += [(piece, mats[m]["name"][2:])] * len(I)
        self.tris = np.vstack(self.tris)

    def drop(self, point, axis, side, at_most=1.0):
        """The first surface met going inwards along `axis` from outside: (how far out it is, its normal, (piece, material))."""
        u, v = [k for k in range(3) if k != axis]
        T = self.tris
        a, b, c = (T[:, i][:, [u, v]] for i in range(3))
        p = np.array([point[u], point[v]])
        cross = lambda o, d, q: (d[:, 0] - o[:, 0]) * (q[1] - o[:, 1]) - (d[:, 1] - o[:, 1]) * (q[0] - o[:, 0])
        w0, w1, w2 = cross(b, c, p), cross(c, a, p), cross(a, b, p)
        area = w0 + w1 + w2
        ok = np.abs(area) > 1e-12
        safe = np.where(ok, area, 1)
        inside = ok & (w0 / safe >= -1e-6) & (w1 / safe >= -1e-6) & (w2 / safe >= -1e-6)
        out = (w0 * T[:, 0, axis] + w1 * T[:, 1, axis] + w2 * T[:, 2, axis]) / safe * side
        out = np.where(inside & (out <= at_most), out, -np.inf)
        i = int(out.argmax())
        if not np.isfinite(out[i]):
            return None
        n = np.cross(T[i, 1] - T[i, 0], T[i, 2] - T[i, 0])
        n = n / np.linalg.norm(n)
        return out[i], n * (1 if n[axis] * side > 0 else -1), self.names[i]


def split(P, I):
    """Every triangle cut into four."""
    P, middle, out = [tuple(p) for p in P], {}, []

    def between(a, b):
        key = (min(a, b), max(a, b))
        if key not in middle:
            middle[key] = len(P)
            P.append(tuple((np.array(P[a]) + np.array(P[b])) / 2))
        return middle[key]

    for a, b, c in I:
        ab, bc, ca = between(a, b), between(b, c), between(c, a)
        out += [[a, ab, ca], [ab, b, bc], [ca, bc, c], [ab, bc, ca]]
    return np.array(P), out


def lay(gun, shape, axis, side, on, at_most=1.0):
    """A flat shape on the gun: positions, normals, triangles, and the piece that carries it. Shapes are drawn in (z, y) for the
    sides and (z, x) for the top."""
    flat, I = shape

    def drop(flat):
        top, normals, pieces = [], [], set()
        for z, v in flat:
            p = np.array([0.0, v, z]) if axis == 0 else np.array([v, 0.0, z])
            hit = gun.drop(p, axis, side, at_most)
            if hit is None or hit[2][1] not in on or abs(hit[1][axis]) < 0.35:
                raise ValueError(f"a shape leaves the shell at z={z:.3f} v={v:.3f}: {hit and hit[2]} {hit and hit[1].round(2)}")
            pieces.add(hit[2][0])
            p[axis] = hit[0] * side
            top.append(p + hit[1] * THICK)
            normals.append(hit[1])
        assert len(pieces) == 1, "a shape crosses two moving pieces"
        return np.array(top), np.array(normals), pieces.pop()

    top, normals, piece = drop(flat)
    while np.ptp(normals, 0).max() > 0.01 and max(np.linalg.norm(flat[t[i]] - flat[t[i - 1]]) for t in I for i in range(3)) > FINE:
        flat, I = split(flat, I)  # over a rounded corner: more points, or the shape would cut through it
        top, normals, piece = drop(flat)
    want = np.zeros(3); want[axis] = side
    face = lambda t: t if np.dot(np.cross(top[t[1]] - top[t[0]], top[t[2]] - top[t[0]]), want) > 0 else [t[0], t[2], t[1]]
    P, N, T = [top], [normals], [face(t) for t in I]
    base, edges = len(top), {(t[i], t[(i + 1) % 3]) for t in T for i in range(3)}
    for b, a in sorted(edges):
        if (a, b) not in edges:  # the outline: a wall down into the shell
            quad = np.array([top[a], top[b], top[b] - normals[b] * SINK, top[a] - normals[a] * SINK])
            n = np.cross(quad[1] - quad[0], quad[2] - quad[0])
            P.append(quad); N.append(np.tile(n / (np.linalg.norm(n) or 1), (4, 1)))
            T += [[base, base + 1, base + 2], [base, base + 2, base + 3]]
            base += 4
    return np.vstack(P), np.vstack(N), np.array(T), piece


# ------------------------------------------------------------------ the patterns
SHELL = ("GunCeramic",)
BLADE = ("BladeEdge", "BladeCore")


def sides(group, *shapes, on=SHELL):
    return [(group, s, 0, side, on) for s in shapes for side in (1, -1)]


def over(group, *shapes, on=SHELL):
    return [(group, s, 1, 1, on) for s in shapes]


def digit(z, y, w, h, on, stroke, side):
    """A stencilled numeral out of seven bars. `on`: which are lit, as on a clock (top, upper right, lower right, bottom, lower
    left, upper left, middle). `side`: which side of the gun it is read from."""
    f = -side  # reading direction: +Z on the left of the gun, -Z on the right
    x0, x1, t = -w / 2, w / 2, stroke / 2
    ends = [((x0 + t, h), (x1 - t, h)), ((x1, h + t), (x1, h / 2)), ((x1, h / 2), (x1, -t)), ((x0 + t, 0), (x1 - t, 0)),
            ((x0, h / 2), (x0, -t)), ((x0, h + t), (x0, h / 2)), ((x0 + t, h / 2), (x1 - t, h / 2))]
    return [("B", bar((z + f * a[0], y + a[1]), (z + f * b[0], y + b[1]), stroke, 2), 0, side, SHELL) for i, (a, b) in enumerate(ends) if i in on]


def stencil(z, y, w, h, stroke):  # "09", its map's number
    return [d for side in (1, -1) for k, on in ((-1, (0, 1, 2, 3, 4, 5)), (1, (0, 1, 2, 3, 5, 6)))
            for d in digit(z - side * k * w * 0.85, y, w, h, on, stroke, side)]


def rivets(*at, r=0.0032):
    return sides("B", *(disc(a, r, 8) for a in at))


def confetti(shapes, make, groups="ABCDE"):
    """Hands out the groups from the back of the gun to the front, so the colours can run along it."""
    order = sorted(range(len(shapes)), key=lambda i: -shapes[i][0][:, 0].mean())
    return [x for n, i in enumerate(order) for x in make(groups[n % len(groups)], shapes[i])]


def patterns():
    """{item id: (gun, [(group, shape, axis, side, materials it may lie on)])}"""
    blade = lambda g, *s: sides(g, *s, on=BLADE)
    return {
        # Gunmetal: a machine shop. Hazard stripes, a stencilled number, rivets.
        "carbine_gunmetal": ("carbine",
            sides("A", *(slash(-0.158 + 0.017 * i, 0.022, 0.069, 0.0085, 0.018) for i in range(5)))
            + sides("A", *(slash(0.166 + 0.017 * i, 0.012, 0.062, 0.0085, 0.018) for i in range(3)))
            + over("A", *(slash(-0.310 + 0.016 * i, -0.022, 0.022, 0.008, 0.016) for i in range(3)))
            + stencil(-0.268, 0.032, 0.021, 0.045, 0.008)
            + rivets((-0.314, 0.0855), (-0.316, 0.026), (0.045, 0.0855), (0.045, 0.006), (0.094, 0.06), (0.094, 0.0), (0.228, 0.066))),
        "pistol_gunmetal": ("pistol",
            sides("A", *(slash(-0.158 + 0.014 * i, 0.027, 0.076, 0.007, 0.015) for i in range(4)))
            + over("A", *(slash(-0.155 + 0.014 * i, -0.02, 0.02, 0.007, 0.012) for i in range(4)))
            + stencil(-0.050, 0.025, 0.0155, 0.031, 0.006)
            + rivets((-0.085, 0.077), (-0.085, 0.028), (-0.02, 0.028), r=0.0026)),
        "blade_gunmetal": ("blade",
            blade("A", *(slash(-0.316 + 0.026 * i, -0.028, 0.026, 0.013, 0.026) for i in range(4)))
            + blade("B", *(bar((-0.38 - 0.06 * i, 0.012), (-0.42 - 0.06 * i, 0.012), 0.012, 3) for i in range(5)))
            + rivets((-0.108, 0.034), (-0.077, 0.034), (0.137, 0.002))),
        # Starlite: a roadside diner at dusk. Chrome, a neon speed line and atomic stars.
        "carbine_starlite": ("carbine",
            sides("A", strip([(-0.322 + 0.0195 * i, 0.029) for i in range(20)], np.linspace(0.004, 0.0085, 20)),
                  strip([(0.090 + 0.0145 * i, 0.027 + 0.022 * (i / 9) ** 2) for i in range(10)], np.linspace(0.0085, 0.022, 10)))
            + sides("B", burst((-0.275, 0.064), 0.021, long=1.5), burst((-0.118, 0.053), 0.017, long=1.5), burst((0.036, 0.055), 0.013, long=1.4),
                    burst((0.128, 0.057), 0.011, long=1.5))
            + sides("C", disc((-0.236, 0.083), 0.0036), disc((-0.163, 0.062), 0.0036), disc((-0.083, 0.045), 0.0036), disc((0.014, 0.036), 0.0036),
                    disc((0.106, 0.005), 0.0036), disc((0.106, 0.043), 0.003))
            + over("B", burst((-0.297, 0), 0.017, long=1.4)) + over("A", bar((-0.25, 0.021), (0.0, 0.021), 0.005), bar((-0.25, -0.021), (0.0, -0.021), 0.005))),
        "pistol_starlite": ("pistol",
            sides("A", strip([(-0.167 + 0.0145 * i, 0.031 + 0.010 * (i / 10) ** 2) for i in range(11)], np.linspace(0.003, 0.014, 11)))
            + sides("B", burst((-0.132, 0.061), 0.017, long=1.5), burst((-0.064, 0.056), 0.0075, long=1.4))
            + sides("C", disc((-0.1, 0.075), 0.0028), disc((-0.095, 0.052), 0.0028), disc((-0.16, 0.046), 0.0024))
            + over("B", burst((-0.125, 0), 0.017, long=1.5)) + over("A", bar((-0.02, 0.0), (0.015, 0.0), 0.006))),
        "blade_starlite": ("blade",
            blade("A", strip([(-0.745 + 0.0275 * i, 0.006 + 0.010 * (i / 19) ** 2) for i in range(20)], np.linspace(0.003, 0.010, 20)))
            + blade("B", burst((-0.30, -0.026), 0.026, long=1.5), burst((-0.45, -0.033), 0.021, long=1.5), burst((-0.585, -0.03), 0.017, long=1.5))
            + blade("C", disc((-0.375, -0.035), 0.0055), disc((-0.52, -0.042), 0.005), disc((-0.645, -0.026), 0.0045))
            + sides("B", burst((-0.094, 0.002), 0.015, waist=0.26))),
        # Confetti: 1980s Memphis. Squiggles, zigzags and dots whose colours run along the gun.
        "carbine_confetti": ("carbine",
            confetti([
                squiggle((-0.275, 0.073), 0.066, 0.016, 2, 0.0065), triangle((-0.304, 0.040), 0.013, 20), disc((-0.262, 0.036), 0.0075),
                zigzag((-0.220, 0.033), 0.044, 0.014, 2, 0.0055), ring((-0.160, 0.050), 0.0125, 0.0055), triangle((-0.128, 0.035), 0.012, 75),
                squiggle((-0.105, 0.061), 0.045, 0.012, 2, 0.0055), bar((-0.090, 0.024), (-0.062, 0.030), 0.0065, 3), disc((-0.040, 0.022), 0.0062),
                zigzag((-0.012, 0.022), 0.034, 0.011, 2, 0.005), triangle((0.032, 0.058), 0.010, -20), ring((0.045, 0.033), 0.011, 0.005),
                disc((0.018, 0.045), 0.0055), triangle((0.022, 0.012), 0.009, 50),
                squiggle((0.128, 0.052), 0.056, 0.015, 2, 0.006), disc((0.102, 0.022), 0.0068), triangle((0.138, 0.018), 0.011, 10),
                zigzag((0.180, 0.026), 0.046, 0.014, 2, 0.0055), ring((0.205, 0.052), 0.0115, 0.0052), disc((0.224, 0.012), 0.0055),
             ], sides)
            + confetti([triangle((-0.315, 0.0), 0.011, 30), disc((-0.292, 0.013), 0.0055), squiggle((-0.225, 0.021), 0.05, 0.008, 2, 0.0045),
                        squiggle((-0.13, -0.021), 0.05, 0.008, 2, 0.0045), disc((-0.17, 0.021), 0.0045), triangle((-0.07, 0.021), 0.007, 0),
                        squiggle((-0.032, 0.021), 0.040, 0.008, 2, 0.0045), disc((-0.225, -0.021), 0.0045), triangle((-0.04, -0.021), 0.007, 40)], over)),
        "pistol_confetti": ("pistol",
            confetti([
                squiggle((-0.143, 0.069), 0.04, 0.012, 2, 0.005), triangle((-0.155, 0.040), 0.010, 20), disc((-0.133, 0.047), 0.0052),
                zigzag((-0.117, 0.031), 0.034, 0.011, 2, 0.0045), ring((-0.105, 0.062), 0.009, 0.0042), triangle((-0.079, 0.045), 0.0095, 70),
                disc((-0.057, 0.031), 0.005), squiggle((-0.042, 0.050), 0.034, 0.010, 2, 0.0045), triangle((-0.028, 0.030), 0.007, 0),
             ], sides)
            + confetti([triangle((-0.158, 0.0), 0.010, 30), disc((-0.136, 0.012), 0.005), squiggle((-0.105, -0.008), 0.036, 0.010, 2, 0.0045),
                        ring((-0.09, 0.014), 0.006, 0.0032), zigzag((-0.012, 0.004), 0.03, 0.010, 2, 0.0045)], over)),
        "blade_confetti": ("blade",
            confetti([
                squiggle((-0.265, 0.004), 0.085, 0.022, 2, 0.009), triangle((-0.235, -0.030), 0.014, 20), ring((-0.335, -0.018), 0.0165, 0.007),
                disc((-0.345, 0.022), 0.0085), zigzag((-0.415, 0.010), 0.07, 0.02, 2, 0.008), triangle((-0.405, -0.036), 0.016, 60),
                disc((-0.462, -0.024), 0.009), squiggle((-0.515, 0.008), 0.08, 0.02, 2, 0.008), triangle((-0.535, -0.036), 0.014, 10),
                ring((-0.59, -0.012), 0.0145, 0.0065), disc((-0.632, 0.016), 0.008), zigzag((-0.672, -0.008), 0.055, 0.017, 2, 0.007),
                triangle((-0.728, 0.010), 0.011, 180),
             ], blade)
            + confetti([triangle((-0.096, 0.022), 0.010, 90), disc((-0.096, -0.004), 0.006)], sides)),
    }


def main():
    out, rig = Builder(), {}
    for x, (skin, (gun, items)) in enumerate(patterns().items()):
        target, groups = Gun(gun), {}
        for group, shape, axis, side, on in items:
            P, N, I, piece = lay(target, shape, axis, side, on)
            groups.setdefault((piece, group), []).append((P, N, I))
        layout, pieces, tris = round(0.4 * x, 2), [], 0
        for (piece, group), parts in sorted(groups.items()):
            base = np.cumsum([0] + [len(p[0]) for p in parts])
            P, N, I = np.vstack([p[0] for p in parts]), np.vstack([p[1] for p in parts]), np.vstack([p[2] + b for p, b in zip(parts, base)])
            name = f"{skin}__{piece}__{group}"
            out.mesh(name, P + [layout, 0, 0], N, I, 0)
            pieces.append((name, piece, group, (P.min(0) + P.max(0)) / 2))
            tris += len(I)
        rig[skin] = (layout, pieces)
        print(f"{skin}: {len(pieces)} meshes, {tris} triangles")

    gj = {"asset": {"version": "2.0", "generator": "Shockline export_skins.py"}, "scene": 0,
          "scenes": [{"name": "shockline_skins", "nodes": list(range(len(out.nodes)))}], "nodes": out.nodes, "meshes": out.meshes,
          "materials": [{"name": "Pattern", "pbrMetallicRoughness": {"baseColorFactor": [1, 1, 1, 1], "metallicFactor": 0}}],
          "accessors": out.accs, "bufferViews": out.views, "buffers": [{"byteLength": len(out.bin)}]}
    js = json.dumps(gj, separators=(",", ":")).encode(); js += b" " * (-len(js) % 4)
    bb = bytes(out.bin) + b"\0" * (-len(out.bin) % 4)
    with open(OUT_GLB, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, 28 + len(js) + len(bb)))
        f.write(struct.pack("<II", len(js), 0x4E4F534A) + js)
        f.write(struct.pack("<II", len(bb), 0x004E4942) + bb)
    L = ["-- GENERATED by tools/roblox/export_skins.py. Do not edit by hand.",
         "-- The raised patterns on skinned guns, by item id. Metres in the gun's own space, as in GunRig.luau.",
         "-- layout: how far to the side the pattern sits in shockline_skins.glb. piece: the gun piece it moves with.",
         "-- group: which of the skin's pattern colours it takes (Cosmetics.luau).", "return {"]
    for skin, (layout, pieces) in rig.items():
        L += [f"\t{skin} = {{", f"\t\tlayout = {layout},", "\t\tpieces = {"]
        L += [f'\t\t\t{{ name = "{n}", piece = "{p}", group = "{g}", center = {vec(c)} }},' for n, p, g, c in pieces]
        L += ["\t\t},", "\t},"]
    with open(OUT_RIG, "w") as f:
        f.write("\n".join(L + ["}"]) + "\n")
    print(f"wrote {os.path.relpath(OUT_GLB, ROOT)} ({len(out.nodes)} meshes) and {os.path.relpath(OUT_RIG, ROOT)}")


if __name__ == "__main__":
    main()
