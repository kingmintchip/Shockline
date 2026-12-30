"""Export the guns with first-person hands, the grenades, the Comet round and the Saucer's disc for the Roblox version.

The guns come straight from art/export/godot/weapons/. The Mk2's own glove is one rounded block with no fingers, so the
hands that hold the guns are built here, in the Mk2's glove, shell and team colours. Writes:
  roblox/assets/shockline_guns.glb       every gun in one file, so Studio needs one import. One node per piece,
                                         named "<gun>__<piece>__<material>", guns side by side
  roblox/src/shared/Weapons/GunRig.luau         where each piece belongs, muzzle and grip points, and every colour
                                         (Studio's importer drops plain glTF colours)
roblox/src/shared/Weapons/Guns.luau turns the import into ready models from that data.
Usage: python3 tools/roblox/export_guns.py
"""
import json, math, os, struct
import numpy as np

from export_map import paint, read_glb
from export_spaceman import ROOT, TURN, Builder, acc, worlds

GUNS = os.path.join(ROOT, "art/export/godot/weapons")
BODY = os.path.join(ROOT, "art/export/godot/spaceman_mk2.glb")
OUT_GLB = os.path.join(ROOT, "roblox/assets/shockline_guns.glb")
OUT_RIG = os.path.join(ROOT, "roblox/src/shared/Weapons/GunRig.luau")
MAX_TRIS = 20000  # Roblox's cap per mesh

# layout: metres to the side in the GLB, so the guns don't overlap in Studio before Guns.luau sorts them out.
# view: where the grip sits from the eye in first person (vmRoot in src/game.js).
# grip: the gun's grip box in build_carbine.py / build_weapons.py: centre, half width, half depth, lean.
# trigger: height of the trigger finger on that grip.
# turn: how the gun is held in first person (degrees: pitch, yaw, roll), if not straight ahead.
# left: the left hand. "grip" wraps the right hand, "fore" holds a grip under the barrel, "under" cups the barrel from
#   below (then centre, half height, half width). None leaves the gun one-handed.
SPEC = {
    "carbine": {"layout": 0.0, "view": [0.22, -0.22, -0.48], "grip": ((0, -0.07, 0.02), 0.0225, 0.03, -0.25), "trigger": 0.054,
                "left": ("fore", (0, -0.045, -0.4), 0.019, 0.0225, 0.022)},
    "pistol": {"layout": 0.7, "view": [0.22, -0.22, -0.48], "grip": ((0, -0.04, 0.01), 0.0225, 0.0275, -0.25), "trigger": 0.037,
               "left": ("grip",)},
    "rail": {"layout": 1.4, "view": [0.22, -0.22, -0.48], "grip": ((0, -0.07, 0.07), 0.0225, 0.03, -0.25), "trigger": 0.048,
             "left": ("under", (0, 0.04, -0.35), 0.05, 0.025)},
    "scatter": {"layout": 2.1, "view": [0.22, -0.22, -0.50], "grip": ((0, -0.06, 0.07), 0.025, 0.03, -0.25), "trigger": 0.040,
                "left": ("under", (0, -0.05, -0.28), 0.035, 0.045)},
    "rocket": {"layout": 2.8, "view": [0.30, -0.34, -0.56], "grip": ((0, -0.03, 0.0), 0.025, 0.03, -0.25), "trigger": 0.040,
               "left": ("fore", (0, -0.02, -0.36), 0.025, 0.03, 0.022)},
    "orb": {"layout": 3.5, "view": [0.28, -0.34, -0.56], "grip": ((0, -0.10, 0.0), 0.025, 0.03, -0.25), "trigger": 0.045,
            "left": ("fore", (0, -0.09, -0.27), 0.025, 0.03, 0.022)},
    "blade": {"layout": 4.2, "view": [0.27, -0.30, -0.42], "turn": [28, 9, -28], "grip": ((0, 0, 0.02), 0.024, 0.024, -math.pi / 2),
              "trigger": None, "left": None},
    "arc": {"layout": 6.0, "view": [0.22, -0.22, -0.48], "grip": ((0, -0.06, 0.05), 0.0225, 0.0275, -0.25), "trigger": 0.045,
            "left": ("under", (0, 0.04, -0.205), 0.055, 0.0435)},
    "marksman": {"layout": 6.7, "view": [0.22, -0.24, -0.50], "grip": ((0, -0.06, 0.03), 0.0225, 0.03, -0.25), "trigger": 0.042,
                 "left": ("under", (0, 0.04, -0.21), 0.055, 0.035)},
    "saucer": {"layout": 7.4, "view": [0.27, -0.32, -0.54], "grip": ((0, -0.07, 0.06), 0.025, 0.03, -0.25), "trigger": 0.045,
               "left": ("fore", (0, -0.04, -0.25), 0.025, 0.03, 0.022),
               "points": {"Muzzle": (0, 0.05, -0.43), "Sight": (0, 0.25, -0.1), "SupportHand": (0, -0.04, -0.25), "MagWell": (0, 0.11, -0.1)}},
    "chill": {"layout": 8.1, "view": [0.23, -0.27, -0.55], "grip": ((0, -0.06, 0.08), 0.025, 0.03, -0.3), "trigger": 0.05,
              "left": ("grip",),
              "points": {"Muzzle": (0, 0.05, -0.36), "Sight": (0, 0.19, 0.0), "MagWell": (0, 0.12, 0.02)}},
}
# Parts of a gun's one mesh that a reload moves by itself: which triangles they are, by their middle and material.
SPLIT = {
    "arc": ("Cell", lambda c, mat: mat != "GunCeramic" and c[1] < -0.0145 and -0.18 < c[2] < -0.085),
    "saucer": ("Drum", lambda c, mat: c[1] > 0.101),
    "chill": ("Cell", lambda c, mat: mat == "GunGlass" or c[1] > 0.1 and mat in ("GunDark", "IceGlow")),
}
# Things that fly, from the same folder: file, and where they sit in the GLB. No hands, all one piece.
ITEMS = {"frag": ("grenade_frag", 4.8), "pulse": ("grenade_pulse", 5.1), "comet": ("rocket_round", 5.4), "disc": ("saucer_round", 8.8)}


# ------------------------------------------------------------------ small mesh kit
def rot_x(a):
    c, s = np.cos(a), np.sin(a)
    return np.array([[1, 0, 0], [0, c, -s], [0, s, c]])


def aim(d):
    """Rotation whose +Z points along d, with Y kept as near up as it can be."""
    z = np.array(d, float); z /= np.linalg.norm(z)
    x = np.cross([0, 1, 0], z); x /= np.linalg.norm(x)
    return np.c_[x, np.cross(z, x), z]


def rbox(size, r, seg=1):
    """Rounded box with smooth normals: positions, normals, triangles."""
    h = np.array(size) / 2
    r = min(r, *(h - 1e-4))
    edge = [r * np.tan(np.pi / 4 * k / seg) for k in range(seg + 1)]  # 0 at the flat, r at the outer edge
    P, N, I = [], [], []
    for ax in range(3):
        u, v = (ax + 1) % 3, (ax + 2) % 3
        gu, gv = ([-(h[a] - r) - e for e in reversed(edge)] + [h[a] - r + e for e in edge] for a in (u, v))
        for s in (-1, 1):
            base = len(P)
            for a in gu:
                for b in gv:
                    p = np.empty(3); p[ax], p[u], p[v] = s * h[ax], a, b
                    core = np.clip(p, -(h - r), h - r)
                    n = (p - core) / np.linalg.norm(p - core)
                    P.append(core + n * r); N.append(n)
            w = len(gv)
            for i in range(len(gu) - 1):
                for k in range(w - 1):
                    a, b, c, d = (base + i * w + k, base + (i + 1) * w + k, base + (i + 1) * w + k + 1, base + i * w + k + 1)
                    I += [[a, b, c], [a, c, d]] if s > 0 else [[a, c, b], [a, d, c]]
    return np.array(P), np.array(N), np.array(I)


# A hand on its back: what was the grip's up is forward, and the palm faces up.
UNDER = np.array([[0, 1, 0], [-1, 0, 0], [0, 0, 1]], float) @ rot_x(-math.pi / 2)


class Hand:
    """One glove and forearm, collected per material in gun space (-Z forward, +X right)."""

    def __init__(self, centre, lean, left):
        self.centre, self.R = np.array(centre, float), rot_x(lean) if np.isscalar(lean) else lean
        self.flip = np.array([-1.0 if left else 1.0, 1, 1])  # built as a right hand, mirrored for the left
        self.mesh = {}

    def put(self, mat, geo, R, t):
        P, N, I = geo
        P, N = (P @ R.T + t) * self.flip, (N @ R.T) * self.flip
        if self.flip[0] < 0:
            I = I[:, ::-1]
        self.mesh.setdefault(mat, []).append((P, N, I))

    def box(self, mat, size, r, at, seg=1):  # in the grip's own leaning frame
        self.put(mat, rbox(size, r, seg), self.R, self.R @ np.array(at) + self.centre * self.flip)

    def arm(self, wrist, towards, length=0.95):  # long, so a melee, throw or slash never shows its end
        R, w = aim(towards), self.R @ np.array(wrist) + self.centre * self.flip
        for mat, size, r, along in (("Rib", (0.076, 0.076, 0.09), 0.034, 0.02), ("Team", (0.104, 0.104, 0.034), 0.014, 0.068),
                                    ("Shell", (0.112, 0.112, length), 0.04, 0.075 + length / 2)):
            self.put(mat, rbox(size, r, 2), R, w + R[:, 2] * along)


def fist(hand, hx, hz, top, trigger=None, fingers=3):
    """Closes a glove round a grip of half width hx and half depth hz. top: height of the highest wrapped finger."""
    step = 0.0285
    mid = top - step * (fingers - 1) / 2
    hand.box("Suit", (0.036, step * fingers + 0.026, 0.078), 0.014, (hx + 0.014, mid + 0.008, 0.012), 2)  # palm
    hand.box("Suit", (0.072, step * fingers + 0.012, 0.036), 0.015, (0.012, mid + 0.008, hz + 0.013), 2)  # heel
    for i in range(fingers):
        y = top - step * i
        hand.box("Suit", (0.028, 0.0275, 0.056), 0.010, (hx + 0.022, y, -hz + 0.012))         # knuckle to first joint
        hand.box("Suit", (2 * hx + 0.054, 0.0275, 0.028), 0.010, (0.004, y, -hz - 0.011))    # across the front
        hand.box("Suit", (0.024, 0.0265, 0.044), 0.010, (-hx - 0.011, y, -hz + 0.012))       # fingertip
    over = trigger if trigger is not None else top + step
    if trigger is not None:
        hand.box("Suit", (0.027, 0.0275, 0.082), 0.010, (hx + 0.016, trigger, -hz + 0.006))  # trigger finger
        hand.box("Suit", (0.034, 0.023, 0.022), 0.008, (hx - 0.004, trigger, -hz - 0.030))
    hand.box("Suit", (0.066, 0.030, 0.034), 0.013, (-0.004, over - 0.004, hz + 0.013))        # thumb, over the back
    hand.box("Suit", (0.027, 0.029, 0.078), 0.012, (-hx - 0.012, over - 0.004, -0.002))
    hand.box("Shell", (0.014, step * fingers - 0.006, 0.054), 0.006, (hx + 0.036, mid, 0.016), 2)     # plate on the back


def hands(gun):
    centre, hx, hz, lean = SPEC[gun]["grip"]
    trigger, spec = SPEC[gun]["trigger"], SPEC[gun]["left"]
    right = Hand(centre, lean, False)
    if trigger is None:  # a hilt: all four fingers round it
        fist(right, hx, hz, 0.036, fingers=4)
        right.arm((hx + 0.012, -0.066, 0.006), (0.0, -0.62, 0.72))  # towards you in a slash, so the elbow stays off screen
    else:
        fist(right, hx, hz, trigger - 0.0285, trigger)
        right.arm((hx - 0.004, -0.004, hz + 0.03), (0.16, -0.42, 0.9))
    if not spec:
        return {"HandR": right.mesh}
    if spec[0] == "fore":
        left = Hand(spec[1], 0.15, True)
        fist(left, spec[2], spec[3], spec[4], fingers=4)
        left.arm((spec[2] + 0.007, -0.018, spec[3] + 0.0275), (0.42, -0.62, 0.66))
    elif spec[0] == "under":  # palm up below the barrel, fingers up the far side
        left = Hand(spec[1], UNDER, True)
        fist(left, spec[2], spec[3], 0.043, fingers=4)
        left.arm((spec[2] + 0.02, -0.04, spec[3] + 0.02), (0.42, -0.62, 0.66))
    else:  # wrapped over the right hand, low enough to clear the ring magazine
        left = Hand(centre, lean, True)
        fist(left, hx + 0.026, hz + 0.024, -0.012)
        left.arm((hx + 0.03, -0.036, hz + 0.05), (0.46, -0.52, 0.72))
    return {"HandR": right.mesh, "HandL": left.mesh}


# ------------------------------------------------------------------ export
def gun_pieces(file):
    """The gun's own meshes and sockets, turned to face -Z with the grip at the origin."""
    j, binc = read_glb(os.path.join(GUNS, f"{file}.glb"))
    W = worlds(j)
    pieces, points = {}, {}
    for n, M in zip(j["nodes"], W):
        if n["name"].startswith("Socket_"):
            points[n["name"][7:].split(".")[0]] = M[:3, 3] @ TURN.T
        if "mesh" not in n:
            continue
        piece = n["name"].split("_")[1] if "_" in n["name"] else "Body"
        for prim in j["meshes"][n["mesh"]]["primitives"]:
            P = acc(j, binc, prim["attributes"]["POSITION"]).astype(float) @ M[:3, :3].T + M[:3, 3]
            N = acc(j, binc, prim["attributes"]["NORMAL"]).astype(float) @ M[:3, :3].T
            I = acc(j, binc, prim["indices"]).reshape(-1, 3).astype(int)
            pieces[piece, prim["material"]] = (P @ TURN.T, N @ TURN.T, I)
    if file in SPLIT:
        name, inside = SPLIT[file]
        for (piece, m), (P, N, I) in list(pieces.items()):
            mat = j["materials"][m]["name"][2:]
            moves = np.array([inside(c, mat) for c in P[I].mean(1)])
            if piece == "Body" and moves.any():
                del pieces[piece, m]
                for to, tris in ((name, I[moves]), (piece, I[~moves])):
                    if len(tris):
                        used, tris = np.unique(tris, return_inverse=True)
                        pieces[to, m] = (P[used], N[used], tris.reshape(-1, 3))
    return j["materials"], pieces, points


def vec(v):
    return "{" + ", ".join(str(round(float(x), 4) + 0.0) for x in v) + "}"


def main():
    out, mats, index = Builder(), [], {}

    def material(m):
        name = m["name"][2:]
        if name not in index:
            index[name] = len(mats)
            mats.append({k: v for k, v in m.items() if k != "extensions"})
        return name

    body_mats = {m["name"][2:]: m for m in read_glb(BODY)[0]["materials"]}
    rig = {}
    for gun, spec in SPEC.items():
        gmats, pieces, points = gun_pieces(gun)
        points.update({k: np.array(v, float) for k, v in spec.get("points", {}).items()})
        merged = {(piece, material(gmats[m])): geo for (piece, m), geo in pieces.items()}
        for piece, by_mat in hands(gun).items():
            for mat, parts in by_mat.items():
                base = np.cumsum([0] + [len(p[0]) for p in parts])
                merged[piece, material(body_mats[mat])] = (
                    np.vstack([p[0] for p in parts]), np.vstack([p[1] for p in parts]),
                    np.vstack([p[2] + b for p, b in zip(parts, base)]))
        if "SupportHand" not in points and spec["left"]:
            points["SupportHand"] = np.array(spec["grip"][0], float)
        placed, tris = [], 0
        for (piece, mat), (P, N, I) in sorted(merged.items()):
            assert len(I) <= MAX_TRIS, f"{gun} {piece} {mat} has {len(I)} triangles, over Roblox's cap"
            name = f"{gun}__{piece}__{mat}"
            out.mesh(name, P + [spec["layout"], 0, 0], N, I, index[mat])
            placed.append((name, piece, mat, (P.min(0) + P.max(0)) / 2))
            tris += len(I)
        rig[gun] = (placed, points, spec)
        print(f"{gun}: {len(placed)} pieces, {tris} triangles")
    for item, (file, layout) in ITEMS.items():
        gmats, pieces, _ = gun_pieces(file)
        placed = []
        for (_, m), (P, N, I) in sorted(pieces.items()):
            mat = material(gmats[m])
            name = f"{item}__Body__{mat}"
            out.mesh(name, P + [layout, 0, 0], N, I, index[mat])
            placed.append((name, "Body", mat, (P.min(0) + P.max(0)) / 2))
        rig[item] = (placed, {}, {"layout": layout, "view": [0, 0, 0]})

    gj = {"asset": {"version": "2.0", "generator": "Shockline export_guns.py"}, "scene": 0,
          "scenes": [{"name": "shockline_guns", "nodes": list(range(len(out.nodes)))}],
          "nodes": out.nodes, "meshes": out.meshes, "materials": mats, "accessors": out.accs, "bufferViews": out.views,
          "buffers": [{"byteLength": len(out.bin)}]}
    js = json.dumps(gj, separators=(",", ":")).encode(); js += b" " * (-len(js) % 4)
    bb = bytes(out.bin) + b"\0" * (-len(out.bin) % 4)
    with open(OUT_GLB, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, 28 + len(js) + len(bb)))
        f.write(struct.pack("<II", len(js), 0x4E4F534A) + js)
        f.write(struct.pack("<II", len(bb), 0x004E4942) + bb)

    L = ["-- GENERATED by tools/roblox/export_guns.py from art/export/godot/weapons/. Do not edit by hand.",
         "-- Metres in each gun's own space: grip at the origin, -Z out of the barrel, +X right, +Y up.",
         "-- layout: how far to the side the gun sits in shockline_guns.glb. view: the grip's place from the eye in first person.",
         "-- turn: how it is held in first person, degrees of pitch, yaw and roll. frag, pulse, comet and disc are thrown or fired.",
         "-- pieces: centre of each imported mesh. points: Muzzle, Sight, SupportHand, MagWell, EjectPort.",
         "return {", "\tguns = {"]
    for gun, (placed, points, spec) in rig.items():
        L += [f"\t\t{gun} = {{", f"\t\t\tlayout = {spec['layout']},", f"\t\t\tview = {vec(spec['view'])},"]
        L += [f"\t\t\tturn = {vec(spec['turn'])},"] if "turn" in spec else []
        L += ["\t\t\tpoints = {"]
        L += [f"\t\t\t\t{k} = {vec(points[k])}," for k in sorted(points)]
        L += ["\t\t\t},", "\t\t\tpieces = {"]
        L += [f"\t\t\t\t{{ name = \"{n}\", piece = \"{p}\", mat = \"{m}\", center = {vec(c)} }}," for n, p, m, c in placed]
        L += ["\t\t\t},", "\t\t},"]
    L += ["\t},", "\t-- sRGB colours, because Studio's importer drops them. neon: glows. metal: shiny. alpha: see-through.", "\tpaints = {"]
    for m in mats:
        p = paint(m)
        L.append(f"\t\t{m['name'][2:]} = {{ color = {{{', '.join(map(str, p['color']))}}}, neon = {str(p['neon']).lower()}, metal = {str(p['metal']).lower()}"
                 + (f", alpha = {p['alpha']}" if "alpha" in p else "") + " },")
    L += ["\t},", "\tteam = \"Team\", -- the material that takes the player's colour", "}"]
    os.makedirs(os.path.dirname(OUT_RIG), exist_ok=True)
    with open(OUT_RIG, "w") as f:
        f.write("\n".join(L) + "\n")
    print(f"wrote {os.path.relpath(OUT_GLB, ROOT)} ({len(out.nodes)} meshes) and {os.path.relpath(OUT_RIG, ROOT)}")


if __name__ == "__main__":
    main()
