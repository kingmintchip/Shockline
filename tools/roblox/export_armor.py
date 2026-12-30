"""Export the armor that players wear over their own Roblox avatars: helmet, shield collar, backpack and team trim.

Avatars come in every shape, so the armor isn't one suit. It is a set of slots (helmet, shoulder, boot...), each modelled
round a limb of a known size. Characters/Armor.luau stretches each slot to the avatar's own limb. Slots for limbs are the
same left and right, so one import serves both sides. The helmet is the Mk2's Slot helmet; the rest is built here to match
the Mk2 and the first-person sleeves in export_guns.py (dark glove, ribbed wrist, team band, cream shell). Writes:
  roblox/assets/shockline_armor.glb                 every piece in one file, laid out as a suit; one Studio import
  roblox/assets/shockline_helmets.glb               the helmets players can earn or buy; a second import
  roblox/src/shared/Characters/ArmorRig.luau        what each slot fits, where its pieces go, and every colour
Usage: python3 tools/roblox/export_armor.py
"""
import json, os, struct
import numpy as np

from export_guns import BODY, rbox, vec
from export_map import paint, read_glb
from export_spaceman import HELMET, ROOT, TURN, Builder, acc

OUT_GLB = os.path.join(ROOT, "roblox/assets/shockline_armor.glb")
HELMETS_GLB = os.path.join(ROOT, "roblox/assets/shockline_helmets.glb")
OUT_RIG = os.path.join(ROOT, "roblox/src/shared/Characters/ArmorRig.luau")

# One entry per slot. Metres, facing -Z.
#   parts   the avatar parts that wear it
#   anchor  the slot's origin on that part: an attachment's name, or a point on its box (-1 to 1 on each axis)
#   ref     the limb size it is modelled round. The slot stretches by (limb size / ref) on each axis; 0 on an axis means
#           "stretch by the average of the others". No ref: never changes size.
#   limits  smallest and largest stretch
#   layout  where the slot sits in the GLB, so the import looks like a suit
ARM, LEG = 0.25, 0.25
SLOTS = {
    "helmet": {"parts": ["Head"], "anchor": "NeckRigAttachment", "layout": [0, 1.42, 0]},
    "collar": {"parts": ["UpperTorso"], "anchor": "NeckRigAttachment", "layout": [0, 1.42, 0]},
    "yoke": {"parts": ["UpperTorso"], "anchor": "NeckRigAttachment", "ref": [0.6, 0, 0.3], "limits": [0.75, 1.4], "layout": [0, 1.42, 0]},
    "chest": {"parts": ["UpperTorso"], "anchor": [0, 0, 0], "ref": [0.6, 0, 0.3], "limits": [0.4, 3], "layout": [0, 1.15, 0]},
    "pack": {"parts": ["UpperTorso"], "anchor": [0, 0.1, 1], "ref": [0.6, 0, 0], "limits": [0.8, 1.2], "layout": [0, 1.17, 0.15]},
    "shoulder": {"parts": ["LeftUpperArm", "RightUpperArm"], "anchor": [0, 1, 0], "ref": [ARM, 0, ARM], "limits": [0.6, 2.5], "layout": [0.5, 1.4, 0]},
    "forearm": {"parts": ["LeftLowerArm", "RightLowerArm"], "anchor": [0, 0, 0], "ref": [ARM, 0.37, ARM], "limits": [0.4, 2.5], "layout": [0.5, 0.95, 0]},
    "glove": {"parts": ["LeftHand", "RightHand"], "anchor": [0, 0, 0], "ref": [ARM, 0.15, ARM], "limits": [0.4, 2.5], "layout": [0.5, 0.7, 0]},
    "shin": {"parts": ["LeftLowerLeg", "RightLowerLeg"], "anchor": [0, 0, 0], "ref": [LEG, 0.42, LEG], "limits": [0.4, 2.5], "layout": [0.2, 0.4, 0]},
    "boot": {"parts": ["LeftFoot", "RightFoot"], "anchor": [0, -1, 0], "ref": [LEG, 0, 0.28], "limits": [0.4, 2.5], "layout": [0.2, 0, 0]},
}

# Helmets to swap for the Slot: how each one's materials change. The largest surface takes the team colour, as on the Slot.
# "forward" brings a material that far towards the front, in metres. "aerial" shortens what a material has
# above a height: (height, how much is left). "shift" moves one. "layout" spreads them out in their GLB.
HELMETS = {
    "dome": {"swap": {"Shell": "Team", "Suit": "Team", "Team": "Shell", "ShellShade": "Shell"}, "layout": [0, 1.42, 0]},
    # its window and visor lie inside the solid shell, so they go just in front of it
    "porthole": {"swap": {"Shell": "Team", "Team": "Shell"}, "forward": {"Glass": 0.022, "Visor": 0.022}, "layout": [0.7, 1.42, 0]},
    # its lamp glowed orange, like a team: now it takes the wearer's. The aerial is half as long, or it would show over cover
    "mast": {"swap": {"Shell": "Team", "ShellShade": "Shell", "Team": "Shell", "AccentGlow": "Team"}, "layout": [1.4, 1.42, 0],
             "shift": {"ShellShade": [0.036, 0, 0]},  # its dish hung in the air beside the head
             "aerial": {"Metal": (0.321, 0.5), "AccentGlow": (0.321, 0.5)}},
    "bulwark": {"swap": {"Shell": "Team", "ShellShade": "Shell", "Team": "Shell"}, "layout": [2.1, 1.42, 0]},
    "hare": {"swap": {"Shell": "Team", "ShellShade": "Shell", "Team": "Shell", "Accent": "Team"}, "layout": [2.8, 1.42, 0]},
}


def ring(R, t, n=28, m=8):
    """A torus lying flat round the Y axis."""
    u, v = np.meshgrid(np.arange(n) * 2 * np.pi / n, np.arange(m) * 2 * np.pi / m, indexing="ij")
    N = np.stack([np.cos(v) * np.cos(u), np.sin(v), np.cos(v) * np.sin(u)], -1).reshape(-1, 3)
    P = N * t + np.stack([np.cos(u), 0 * u, np.sin(u)], -1).reshape(-1, 3) * R
    I = []
    for i in range(n):
        for k in range(m):
            a, b, c, d = (i * m + k, ((i + 1) % n) * m + k, ((i + 1) % n) * m + (k + 1) % m, i * m + (k + 1) % m)
            I += [[a, d, c], [a, c, b]]
    return P, N, np.array(I)


def helmet(path, swap, aerial={}, shift={}):
    """A helmet's [(material, (positions, normals, triangles))], turned to face -Z, and its glTF materials by name."""
    j, binc = read_glb(path)
    out = []
    for prim in j["meshes"][0]["primitives"]:
        mat = j["materials"][prim["material"]]["name"][2:]
        P, N = (acc(j, binc, prim["attributes"][k]).astype(float) @ TURN.T for k in ("POSITION", "NORMAL"))
        P += shift.get(mat, [0, 0, 0])
        if mat in aerial:
            foot, left = aerial[mat]
            tall = P[:, 1].max() - P[:, 1].min()
            if tall > 0.1:  # the rod gets shorter; the lamp on top of it only comes down
                P[:, 1] = foot + (P[:, 1] - foot) * left
            else:
                P[:, 1] -= (P[:, 1].min() - foot) * (1 - left)
        out.append((swap.get(mat, mat), (P, N, acc(j, binc, prim["indices"]).reshape(-1, 3).astype(int))))
    return out, {m["name"][2:]: m for m in j["materials"]}


def build():
    """{(slot, material): [(positions, normals, triangles)]} in each slot's own space."""
    out = {}

    def put(slot, mat, geo, at=(0, 0, 0)):
        out.setdefault((slot, mat), []).append((geo[0] + np.array(at, float), geo[1], geo[2]))

    def box(slot, mat, size, r, at=(0, 0, 0), seg=2):
        put(slot, mat, rbox(size, r, seg), at)

    # the shell takes the team colour here, and the brow and stripe the Mk2's cream: avatars bring colours of their own, and
    # the helmet is what shows over cover
    for mat, geo in helmet(HELMET, {"Shell": "Team", "ShellShade": "Shell", "Team": "Shell"})[0]:
        put("helmet", mat, geo)

    put("collar", "ShieldGlow", ring(0.195, 0.038), (0, 0.004, 0))
    put("collar", "Metal", ring(0.222, 0.022, m=6), (0, -0.026, 0))
    box("yoke", "Shell", (0.52, 0.08, 0.38), 0.035, (0, -0.05, 0))

    box("chest", "Team", (0.655, 0.11, 0.345), 0.03)
    box("chest", "ShieldGlow", (0.13, 0.05, 0.02), 0.008, (0, 0, -0.176), 1)

    box("pack", "Shell", (0.40, 0.42, 0.18), 0.06, (0, 0, 0.08))
    box("pack", "Team", (0.42, 0.09, 0.19), 0.03, (0, 0.13, 0.08))
    box("pack", "Suit", (0.34, 0.11, 0.02), 0.009, (0, 0.01, 0.17), 1)
    for i in range(3):  # 1, 2, 3 from left to right, seen from behind
        box("pack", f"PackLight{i + 1}", (0.085, 0.07, 0.02), 0.008, ((i - 1) * 0.105, 0.01, 0.18), 1)
    for s in (-1, 1):
        box("pack", "Rib", (0.12, 0.10, 0.12), 0.04, (s * 0.1, -0.23, 0.09))

    box("shoulder", "Team", (0.315, 0.20, 0.315), 0.075, (0, -0.055, 0), 3)
    box("shoulder", "ShieldGlow", (0.09, 0.03, 0.12), 0.012, (0, 0.045, 0), 1)

    box("forearm", "Shell", (0.292, 0.23, 0.292), 0.06, (0, 0.045, 0))
    box("forearm", "Team", (0.306, 0.06, 0.306), 0.022, (0, -0.095, 0))
    box("forearm", "Rib", (0.272, 0.06, 0.272), 0.025, (0, -0.15, 0))
    box("glove", "Suit", (0.285, 0.19, 0.285), 0.06)

    box("shin", "Shell", (0.288, 0.25, 0.288), 0.06, (0, -0.03, 0))
    box("shin", "Team", (0.302, 0.06, 0.302), 0.022, (0, 0.115, 0))
    box("boot", "Shell", (0.295, 0.17, 0.35), 0.06, (0, 0.10, -0.018))
    box("boot", "Suit", (0.305, 0.05, 0.362), 0.02, (0, 0.022, -0.018))
    box("boot", "Team", (0.304, 0.04, 0.20), 0.018, (0, 0.135, 0.062))
    return out


def write_glb(path, geometry, layouts, looks, paints):
    """Writes {(slot, material): [geometry]} as one mesh each. Returns {slot: [(mesh name, material, centre)]} and the
    triangles in each slot, and adds the glTF materials it used to `paints`."""
    out, mats, index, pieces, tris = Builder(), [], {}, {}, {}
    for (slot, mat), parts in sorted(geometry.items()):
        base = np.cumsum([0] + [len(p[0]) for p in parts])
        P, N, I = np.vstack([p[0] for p in parts]), np.vstack([p[1] for p in parts]), np.vstack([p[2] + b for p, b in zip(parts, base)])
        if mat not in index:
            index[mat] = len(mats)
            mats.append({k: v for k, v in looks[mat].items() if k != "extensions"})
            paints.setdefault(mat, mats[-1])
        name = f"{slot}__{mat}"
        out.mesh(name, P + layouts[slot], N, I, index[mat])
        pieces.setdefault(slot, []).append((name, mat, (P.min(0) + P.max(0)) / 2))
        tris[slot] = tris.get(slot, 0) + len(I)

    scene = os.path.splitext(os.path.basename(path))[0]
    gj = {"asset": {"version": "2.0", "generator": "Shockline export_armor.py"}, "scene": 0,
          "scenes": [{"name": scene, "nodes": list(range(len(out.nodes)))}],
          "nodes": out.nodes, "meshes": out.meshes, "materials": mats, "accessors": out.accs, "bufferViews": out.views,
          "buffers": [{"byteLength": len(out.bin)}]}
    js = json.dumps(gj, separators=(",", ":")).encode(); js += b" " * (-len(js) % 4)
    bb = bytes(out.bin) + b"\0" * (-len(out.bin) % 4)
    with open(path, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, 28 + len(js) + len(bb)))
        f.write(struct.pack("<II", len(js), 0x4E4F534A) + js)
        f.write(struct.pack("<II", len(bb), 0x004E4942) + bb)
    return pieces, tris


def slot_lines(slot, sp, pieces):
    anchor = f'"{sp["anchor"]}"' if isinstance(sp["anchor"], str) else vec(sp["anchor"])
    L = [f"\t\t{slot} = {{", "\t\t\tparts = {" + ", ".join(f'"{p}"' for p in sp["parts"]) + "},", f"\t\t\tanchor = {anchor},"]
    if "ref" in sp:
        L += [f"\t\t\tref = {vec(sp['ref'])},", f"\t\t\tlimits = {vec(sp['limits'])},"]
    L += [f"\t\t\tlayout = {vec(sp['layout'])},", "\t\t\tpieces = {"]
    L += [f'\t\t\t\t{{ name = "{n}", mat = "{m}", center = {vec(c)} }},' for n, m, c in pieces]
    return L + ["\t\t\t},", "\t\t},"]


def main():
    looks, paints = {m["name"][2:]: m for m in read_glb(BODY)[0]["materials"]}, {}
    pieces, tris = write_glb(OUT_GLB, build(), {k: sp["layout"] for k, sp in SLOTS.items()}, looks, paints)
    geometry, more = {}, {}
    for name, sp in HELMETS.items():
        parts, own = helmet(os.path.join(ROOT, f"art/export/godot/helmets/helmet_{name}.glb"), sp["swap"], sp.get("aerial", {}), sp.get("shift", {}))
        more = {**own, **more}
        for mat, (P, N, I) in parts:
            geo = (P - [0, 0, sp.get("forward", {}).get(mat, 0)], N, I)
            geometry.setdefault((name, mat), []).append(geo)
    extra, more_tris = write_glb(HELMETS_GLB, geometry, {k: sp["layout"] for k, sp in HELMETS.items()}, {**more, **looks}, paints)

    L = ["-- GENERATED by tools/roblox/export_armor.py. Do not edit by hand.",
         "-- Metres, facing -Z. Each slot has its own space, with its origin at `anchor` on the avatar part that wears it:",
         "-- an attachment's name, or a point on the part's box (-1 to 1 on each axis).",
         "-- ref: the limb size the slot is modelled round (0 = stretch by the average of the other axes; no ref = fixed size).",
         "-- limits: smallest and largest stretch. layout: where the slot sits in shockline_armor.glb.",
         "return {", "\tslots = {"]
    for slot, sp in SLOTS.items():
        L += slot_lines(slot, sp, pieces[slot])
    L += ["\t},", "\t-- what can replace the helmet slot, from shockline_helmets.glb", "\thelmets = {"]
    for name, sp in HELMETS.items():
        L += slot_lines(name, {**SLOTS["helmet"], "layout": sp["layout"]}, extra[name])
    L += ["\t},", "\t-- sRGB colours, because Studio's importer drops them. neon: glows. metal: shiny. alpha: glass.", "\tpaints = {"]
    for name, m in paints.items():
        p = paint(m)
        alpha = f", alpha = {p['alpha']}" if "alpha" in p else ""
        L.append(f"\t\t{name} = {{ color = {{{', '.join(map(str, p['color']))}}}, neon = {str(p['neon']).lower()}, metal = {str(p['metal']).lower()}{alpha} }},")
    L += ["\t},", "\tteam = \"Team\", -- the material that takes the player's colour", "}"]
    with open(OUT_RIG, "w") as f:
        f.write("\n".join(L) + "\n")
    print(f"wrote {os.path.relpath(OUT_GLB, ROOT)} ({sum(tris[s] * len(SLOTS[s]['parts']) for s in tris)} triangles per player), "
          f"{os.path.relpath(HELMETS_GLB, ROOT)} ({more_tris}) and {os.path.relpath(OUT_RIG, ROOT)}")


if __name__ == "__main__":
    main()
