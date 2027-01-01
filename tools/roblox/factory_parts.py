"""Whirligig Works' moving parts and cartoon ink, added to its look on export (export_map.py). The browser game draws them
in code when it starts (addCogs and addOutline in src/world.js); on Roblox they have to be meshes in the import.

  add_spins   the cogs on the walls and the striped spiral wheel over the vat, each its own mesh so it can turn
  add_ink     one navy mesh that shows as an outline round the props: their own shape, a little bigger and inside out, so only
              the far side of it is ever drawn
"""
import math

import numpy as np

HUB, SPOKE = (0xFF, 0xF1, 0xD0), (0x1B, 0x2A, 0x5C)
PAINT = [(0xFF, 0xC5, 0x1A), (0xE8, 0x33, 0x2A), (0x2F, 0x6F, 0xE0), (0xFF, 0x7A, 0xB8), (0x4A, 0xD0, 0x8A)]
VIOLET, CREAM = (0x7A, 0x4A, 0xD0), (0xFF, 0xF6, 0xDC)


class Glb:
    """Adds meshes to a glTF read by export_map.read_glb."""

    def __init__(self, j, binchunk):
        self.j, self.b, self.mats = j, bytearray(binchunk), {}

    def view(self, data, target):
        self.b += b"\0" * (-len(self.b) % 4)
        self.j["bufferViews"].append({"buffer": 0, "byteOffset": len(self.b), "byteLength": len(data), "target": target})
        self.b += data
        return len(self.j["bufferViews"]) - 1

    def accessor(self, a, kind, code, target, **more):
        self.j["accessors"].append({"bufferView": self.view(a.tobytes(), target), "componentType": code, "count": a.shape[0] if a.ndim > 1 else a.size,
                                    "type": kind, **more})
        return len(self.j["accessors"]) - 1

    def material(self, color):
        if color not in self.mats:
            lin = [c / 255 / 12.92 if c <= 10 else ((c / 255 + 0.055) / 1.055) ** 2.4 for c in color]
            self.j["materials"].append({"name": "M_Factory_%02X%02X%02X" % color,
                                        "pbrMetallicRoughness": {"baseColorFactor": [*lin, 1], "metallicFactor": 0, "roughnessFactor": 0.6}})
            self.mats[color] = len(self.j["materials"]) - 1
        return self.mats[color]

    def mesh(self, name, pieces):
        """pieces: (color, points n x 3, normals n x 3, triangles m x 3)."""
        prims = []
        for color, pos, nor, tri in pieces:
            pos, nor, tri = np.asarray(pos, "<f4"), np.asarray(nor, "<f4"), np.asarray(tri, "<u4")
            prims.append({"attributes": {
                "POSITION": self.accessor(pos, "VEC3", 5126, 34962, min=pos.min(0).tolist(), max=pos.max(0).tolist()),
                "NORMAL": self.accessor(nor, "VEC3", 5126, 34962)},
                "indices": self.accessor(tri.reshape(-1), "SCALAR", 5125, 34963), "material": self.material(color)})
        self.j["meshes"].append({"name": name, "primitives": prims})
        self.j["nodes"].append({"name": name, "mesh": len(self.j["meshes"]) - 1})

    def done(self):
        self.j["buffers"][0]["byteLength"] = len(self.b)
        return bytes(self.b)


def read(j, b, i):
    a = j["accessors"][i]
    v = j["bufferViews"][a["bufferView"]]
    n = {"VEC3": 3, "SCALAR": 1}[a["type"]]
    assert v.get("byteStride", 12) == 12 or n == 1, "interleaved vertices"
    kind = {5126: "<f4", 5125: "<u4", 5123: "<u2", 5121: "u1"}[a["componentType"]]
    return np.frombuffer(bytes(b), kind, a["count"] * n, v.get("byteOffset", 0) + a.get("byteOffset", 0)).reshape(-1, n)


def flat(quads):
    """Faces that share no corners, so every edge is sharp. Each is 3 or 4 points, anticlockwise from outside."""
    pos, nor, tri = [], [], []
    for q in quads:
        q = np.array(q, float)
        n = np.cross(q[1] - q[0], q[2] - q[0])
        n /= np.linalg.norm(n)
        at = len(pos)
        pos += list(q)
        nor += [n] * len(q)
        tri += [[at, at + k, at + k + 1] for k in range(1, len(q) - 1)]
    return np.array(pos), np.array(nor), np.array(tri)


def prism(outline, depth):
    """A flat shape, star-shaped round (0, 0) and anticlockwise, made `depth` thick along Z."""
    h, faces = depth / 2, []
    for (x0, y0), (x1, y1) in zip(outline, outline[1:] + outline[:1]):
        faces += [[(0, 0, h), (x0, y0, h), (x1, y1, h)], [(0, 0, -h), (x1, y1, -h), (x0, y0, -h)],
                  [(x0, y0, -h), (x1, y1, -h), (x1, y1, h), (x0, y0, h)]]
    return faces


def circle(r, n):
    return [(r * math.cos(2 * math.pi * i / n), r * math.sin(2 * math.pi * i / n)) for i in range(n)]


def turned(piece, at, axis):
    """Moves a piece made round Z to `at`, facing along `axis`."""
    color, pos, nor, tri = piece
    if axis == "x":  # a quarter turn about Y: z to x, x to -z
        pos, nor = (np.stack([v[:, 2], v[:, 1], -v[:, 0]], 1) for v in (pos, nor))
    return color, pos + np.array(at), nor, tri


def smooth(pos, nor, tri):
    """The same shape with one point per corner, and the average normal there, so it stays closed when it grows."""
    keys, where = np.unique(np.round(pos, 4), axis=0, return_inverse=True)
    where = where.reshape(-1)
    # each different facing counts once, however many triangles it was cut into
    facing = np.unique(np.concatenate([where[:, None], np.round(nor, 2)], 1), axis=0)
    total = np.zeros_like(keys, dtype=float)
    np.add.at(total, facing[:, 0].astype(int), facing[:, 1:])
    size = np.linalg.norm(total, axis=1, keepdims=True)
    tri = where[tri]
    tri = tri[(tri[:, 0] != tri[:, 1]) & (tri[:, 1] != tri[:, 2]) & (tri[:, 0] != tri[:, 2])]
    return keys, np.where(size > 1e-6, total / np.maximum(size, 1e-6), 0), tri


def hull(pos, nor, tri, width):
    pos, nor, tri = smooth(pos, nor, tri)
    return pos + nor * width, -nor, tri[:, ::-1]


def add_spins(glb, cogs, hypno, ink):
    """cogs: x, y, z, radius, which way it turns. hypno: x, y, z, radius. Returns what turns, round which point and how fast,
    for the scripts. `ink`: (width, color)."""
    spins = []

    def add(name, at, axis, speed, pieces, inked, alarm=None):
        glb.mesh(name, [turned(p, at, axis) for p in [*pieces, (ink[1], *hull(*flat(inked), ink[0]))]])
        spins.append({"piece": name, "pieces": len(pieces) + 1, "at": at, "axis": axis, "speed": round(speed, 4), "alarm": alarm or round(speed, 4)})

    for i, (x, y, z, r, way) in enumerate(cogs):
        n = round(r * 6) * 4
        teeth = prism([(q * math.cos(2 * math.pi * k / n), q * math.sin(2 * math.pi * k / n))
                       for k in range(n) for q in [r if k % 4 < 2 else r * 0.82]], 0.3)
        spokes = []
        for k in range(3):  # so you can see it turn
            c, s = math.cos(k * math.pi / 3), math.sin(k * math.pi / 3)
            w, h = r * 0.65, r * 0.06
            spokes += [f for f in prism([(a * c - b * s, a * s + b * c) for a, b in ((-w, -h), (w, -h), (w, h), (-w, h))], 0.42)]
        hub = prism(circle(r * 0.32, 20), 0.5)
        add("Cog" + "ABCDEFGHIJ"[i], [x, y, z], "x" if abs(x) > abs(z) else "z", 0.4 * way / r,
            [(PAINT[i % len(PAINT)], *flat(teeth)), (HUB, *flat(hub)), (SPOKE, *flat(spokes))], teeth + hub)

    x, y, z, r = hypno
    faces, stripe, n = prism(circle(r, 48), 0.3), [], 24
    rim = [f for f in faces if len(f) == 4]
    turns, wide = 6, r * 0.0625
    for k in range(turns * n):  # the spiral, just proud of both faces
        a0, a1 = 2 * math.pi * k / n, 2 * math.pi * (k + 1) / n
        r0, r1 = (max(0.0, r * 0.95 * k / (turns * n)), r * 0.95 * (k + 1) / (turns * n))
        p = [(q * math.cos(a), q * math.sin(a)) for a, q in ((a0, max(0, r0 - wide)), (a0, r0 + wide), (a1, r1 + wide), (a1, max(0, r1 - wide)))]
        if p[0] == p[3]:
            p = p[:3]  # at the middle
        stripe += [[(u, v, 0.165) for u, v in p], [(u, v, -0.165) for u, v in p[::-1]]]
    add("Hypno", [x, y, z], "x", 0.6, [(CREAM, *flat([f for f in faces if len(f) == 3])), (VIOLET, *flat(rim + stripe))], faces, 6)
    # what it hangs from
    glb.mesh("HypnoAxle", [(SPOKE, *(lambda p, q, t: (p[:, [0, 2, 1]] * [1, 1, -1] + [x, y + 2.25, z], q[:, [0, 2, 1]] * [1, 1, -1], t))(*flat(prism(circle(0.15, 8), 4.5))))])
    return spins


def add_ink(glb, skip, plain, ink):
    """`skip`: a pattern for meshes that get none, as in the browser. `plain`: materials already as dark as the ink."""
    pos, nor, tri, at = [], [], [], 0
    for m in list(glb.j["meshes"]):
        if skip.search(m["name"]):
            continue
        ps, ns, ts, n = [], [], [], 0
        for p in m["primitives"]:
            if glb.j["materials"][p["material"]]["name"] in plain:
                continue
            v = read(glb.j, glb.b, p["attributes"]["POSITION"])
            ps.append(v); ns.append(read(glb.j, glb.b, p["attributes"]["NORMAL"]))
            ts.append(read(glb.j, glb.b, p["indices"]).reshape(-1, 3).astype(int) + n)
            n += len(v)
        if ps:
            a, b, c = hull(np.concatenate(ps), np.concatenate(ns), np.concatenate(ts), ink[0])
            pos.append(a); nor.append(b); tri.append(c + at)
            at += len(a)
    glb.mesh("Ink", [(ink[1], np.concatenate(pos), np.concatenate(nor), np.concatenate(tri))])
