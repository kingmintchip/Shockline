"""Spaceman Mk2: body, rig, six helmets, glTF export and review renders.

    blender -b -P blender/scripts/build_spaceman.py            (build, export, render)
    blender -b -P blender/scripts/build_spaceman.py -- norender

Outputs
    blender/source/spaceman_mk2.blend
    export/godot/spaceman_mk2.glb          body + rig + Slot helmet on the head bone
    export/godot/helmets/helmet_<name>.glb one per helmet, origin = top of neck (head bone)
    renders/mk2_*.png
"""
import json
import math
import os
import sys

import bpy
from mathutils import Matrix

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import shk_lib as L  # noqa: E402

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []

FIT = 0.93                      # proto model scaled to the 1.8 m hitbox, same as models.js
SFIT = Matrix.Diagonal((FIT, FIT, FIT, 1))
T = L.trs
PI = math.pi

TEAMS = {"tide": 0x2F7FD6, "ember": 0xE8642A}   # board choice, still an open question (vs red/blue)
SHIELD, BROKEN = 0x3FF6FF, 0xFF3F5A
GLOW = 2.0                      # emission strength; Godot reads it as emission energy

A_POSE = 0.17                    # arms 10 degrees out from the body in the rest pose
ARM_L1 = ARM_L2 = 0.31


def make_materials(team=TEAMS["tide"]):
    m = L.material
    return {
        "shell": m("M_Shell", 0xEEE3CC, rough=0.42, metal=0.05),
        "shell2": m("M_ShellShade", 0xC9BC9F, rough=0.5, metal=0.05),
        "dark": m("M_Suit", 0x2A2731, rough=0.8),
        "rib": m("M_Rib", 0x1C1A22, rough=0.9),
        "metal": m("M_Metal", 0x8D93A0, rough=0.3, metal=0.85),
        "brass": m("M_Brass", 0xC9A050, rough=0.3, metal=0.9),
        "glass": m("M_Glass", 0x9FE8FF, rough=0.05, metal=0.2, alpha=0.35),
        "team": m("M_Team", team, rough=0.45, metal=0.1),
        "accent": m("M_Accent", team, rough=0.45, metal=0.1),
        "accentGlow": m("M_AccentGlow", team, emissive=GLOW),
        "visor": m("M_Visor", SHIELD, emissive=GLOW),
        "shieldGlow": m("M_ShieldGlow", SHIELD, emissive=GLOW),
        "pack1": m("M_PackLight1", SHIELD, emissive=GLOW),
        "pack2": m("M_PackLight2", SHIELD, emissive=GLOW),
        "pack3": m("M_PackLight3", SHIELD, emissive=GLOW),
    }


# ------------------------------------------------------------------ rig layout (proto space, before FIT)
def arm_points(s):
    sh = (s * 0.36, 0.86 + 0.56, 0.0)
    dx, dy = math.sin(s * A_POSE), -math.cos(s * A_POSE)
    el = (sh[0] + dx * ARM_L1, sh[1] + dy * ARM_L1, 0.0)
    wr = (el[0] + dx * ARM_L2, el[1] + dy * ARM_L2, 0.0)
    tip = (wr[0] + dx * 0.09, wr[1] + dy * 0.09, 0.0)
    return sh, el, wr, tip


def bone_layout():
    B = {  # name: (head, tail, parent)
        "root": ((0, 0, 0), (0, 0, 0.25), None),
        "hips": ((0, 0.86, 0), (0, 0.98, 0), "root"),
        "spine": ((0, 0.98, 0), (0, 1.18, 0), "hips"),
        "chest": ((0, 1.18, 0), (0, 1.53, 0), "spine"),
        "head": ((0, 1.54, 0), (0, 1.94, 0), "chest"),
        "weapon_hold": ((0.13, 1.30, -0.27), (0.13, 1.30, -0.47), "chest"),
    }
    for s, side in ((1, "R"), (-1, "L")):        # proto +x is the model's right
        sh, el, wr, tip = arm_points(s)
        B[f"upper_arm.{side}"] = (sh, el, "chest")
        B[f"forearm.{side}"] = (el, wr, f"upper_arm.{side}")
        B[f"hand.{side}"] = (wr, tip, f"forearm.{side}")
        x = s * 0.13
        B[f"thigh.{side}"] = ((x, 0.84, 0), (x, 0.40, 0), "hips")
        B[f"shin.{side}"] = ((x, 0.40, 0), (x, 0.15, 0), f"thigh.{side}")
        B[f"foot.{side}"] = ((x, 0.15, 0), (x, 0.06, -0.2), f"shin.{side}")
    return B


def build_armature(coll):
    ad = bpy.data.armatures.new("Mk2_Rig")
    ob = bpy.data.objects.new("Mk2_Rig", ad)
    coll.objects.link(ob)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.mode_set(mode="EDIT")
    lay = bone_layout()
    for name, (h, t, _) in lay.items():
        eb = ad.edit_bones.new(name)
        eb.head, eb.tail = L.p2b(*h, scale=FIT), L.p2b(*t, scale=FIT)
        eb.roll = 0
    for name, (_, _, p) in lay.items():
        if p:
            eb = ad.edit_bones[name]
            eb.parent = ad.edit_bones[p]
            eb.use_connect = (eb.head - eb.parent.tail).length < 1e-4
    bpy.ops.object.mode_set(mode="OBJECT")
    ad.display_type = "OCTAHEDRAL"
    ob.show_in_front = True
    return ob


# ------------------------------------------------------------------ body
def build_body(M, coll):
    mb = L.MeshBuilder()

    def group(mat):
        mb.base = SFIT @ mat

    # legs (proto group pivot at the hip)
    for s, side in ((1, "R"), (-1, "L")):
        group(T(s * 0.13, 0.84, 0))
        th, sh, ft = f"thigh.{side}", f"shin.{side}", f"foot.{side}"
        mb.capsule(0.085, 0.28, M["dark"], 0, -0.2, 0, bone=th)
        mb.rbox(0.2, 0.24, 0.2, 0.07, M["shell"], 0, -0.17, -0.02, bone=th)
        for i in range(3):
            mb.torus(0.083, 0.012, M["rib"], 0, -0.38 - i * 0.03, 0, PI / 2, bone=sh, n=16, m=6)
        mb.sph(0.08, M["shell2"], 0, -0.44, -0.05, bone=sh, n=14, rings=8)
        mb.capsule(0.075, 0.22, M["dark"], 0, -0.6, 0, bone=sh)
        mb.rbox(0.19, 0.26, 0.17, 0.07, M["shell"], 0, -0.57, -0.035, bone=sh)
        mb.rbox(0.25, 0.17, 0.36, 0.07, M["shell"], 0, -0.76, -0.04, bone=ft)       # chunky boot
        mb.rbox(0.26, 0.05, 0.37, 0.02, M["dark"], 0, -0.82, -0.04, bone=ft, seg=1)  # sole
        mb.rbox(0.255, 0.04, 0.2, 0.02, M["team"], 0, -0.72, 0.03, bone=ft, seg=1)   # TEAM 5: boot band

    # torso (proto group pivot at the waist)
    group(T(0, 0.86, 0))
    mb.rbox(0.46, 0.16, 0.3, 0.06, M["dark"], 0, 0.02, 0, bone="hips")
    mb.rbox(0.48, 0.05, 0.31, 0.02, M["metal"], 0, 0.09, 0, bone="hips", seg=1)
    mb.rbox(0.08, 0.06, 0.02, 0.015, M["shieldGlow"], 0, 0.09, -0.16, bone="hips", seg=1)  # buckle light
    mb.capsule(0.17, 0.08, M["dark"], 0, 0.2, 0, bone="spine", n=16)
    for i in range(3):
        mb.torus(0.172, 0.014, M["rib"], 0, 0.14 + i * 0.045, 0, PI / 2, bone="spine", n=20, m=6)
    mb.rbox(0.58, 0.42, 0.38, 0.12, M["shell"], 0, 0.45, 0, bone="chest", seg=3)         # chest shell
    mb.rbox(0.6, 0.12, 0.4, 0.05, M["team"], 0, 0.46, 0, bone="chest")                    # TEAM 3: chest band
    mb.rbox(0.2, 0.08, 0.03, 0.02, M["shell2"], 0, 0.6, -0.19, bone="chest", seg=1)       # sternum plate
    mb.rbox(0.07, 0.07, 0.02, 0.02, M["shieldGlow"], -0.15, 0.6, -0.195, bone="chest", seg=1)  # chest node
    mb.cylY(0.09, 0.11, 0.08, M["dark"], 0, 0.67, 0, bone="chest")                         # neck
    mb.torus(0.2, 0.038, M["shieldGlow"], 0, 0.665, 0, PI / 2, bone="chest", n=28, m=8)   # SHIELD collar
    mb.torus(0.23, 0.022, M["metal"], 0, 0.64, 0, PI / 2, bone="chest", n=28, m=6)

    # backpack, 3-light shield meter facing whoever is behind you
    group(T(0, 0.86 + 0.45, 0.27))
    mb.rbox(0.42, 0.46, 0.2, 0.08, M["shell"], 0, 0, 0.02, bone="chest")
    mb.rbox(0.44, 0.08, 0.21, 0.03, M["team"], 0, 0.16, 0.02, bone="chest", seg=1)
    for s in (-1, 1):
        mb.cylY(0.06, 0.07, 0.1, M["dark"], s * 0.11, -0.27, 0.04, bone="chest", n=14)
        mb.torus(0.058, 0.012, M["shieldGlow"], s * 0.11, -0.32, 0.04, PI / 2, bone="chest", n=14, m=6)
    for i, key in enumerate(("pack1", "pack2", "pack3")):   # left to right seen from behind: 1, 2, 3
        mb.rbox(0.08, 0.06, 0.02, 0.012, M[key], 0.1 - i * 0.1, 0.04, 0.125, bone="chest", seg=1)
    mb.rbox(0.12, 0.08, 0.03, 0.02, M["dark"], 0, -0.08, 0.12, bone="chest", seg=1)
    mb.cylY(0.007, 0.01, 0.34, M["metal"], 0.15, 0.38, 0.0, bone="chest", n=6)
    mb.sph(0.016, M["accentGlow"], 0.15, 0.55, 0.0, bone="chest", n=8, rings=5)

    # pauldrons (on the chest so they stay put when the arms aim)
    group(T(0, 0.86, 0))
    for s in (-1, 1):
        mb.rbox(0.25, 0.17, 0.3, 0.08, M["team"], s * 0.38, 0.62, 0, 0, 0, -s * 0.28, bone="chest")  # TEAM 2
        mb.rbox(0.07, 0.035, 0.09, 0.015, M["shieldGlow"], s * 0.42, 0.715, 0, 0, 0, -s * 0.28,
                bone="chest", seg=1)                                                                 # SHIELD node

    # arms, A-pose
    for s, side in ((1, "R"), (-1, "L")):
        sh, el, wr, _ = arm_points(s)
        ua, fa, hd = f"upper_arm.{side}", f"forearm.{side}", f"hand.{side}"
        group(T(*sh, rz=s * A_POSE))
        mb.capsule(0.07, 0.18, M["dark"], 0, -0.17, 0, bone=ua)
        for i in range(2):
            mb.torus(0.07, 0.01, M["rib"], 0, -0.26 - i * 0.025, 0, PI / 2, bone=ua, n=14, m=6)
        group(T(*sh, rz=s * A_POSE) @ T(0, -ARM_L1, 0))
        mb.sph(0.065, M["shell2"], 0, 0, 0, bone=fa, n=12, rings=8)
        mb.rbox(0.15, 0.22, 0.16, 0.06, M["shell"], 0, -0.13, 0, bone=fa)
        mb.rbox(0.155, 0.04, 0.165, 0.015, M["team"], 0, -0.06, 0, bone=fa, seg=1)   # TEAM 4: forearm band
        mb.cylY(0.055, 0.06, 0.08, M["rib"], 0, -0.255, 0, bone=hd, n=12)            # wrist cuff
        mb.rbox(0.13, 0.12, 0.15, 0.05, M["dark"], 0, -ARM_L2, 0, bone=hd)            # big glove
        mb.rbox(0.05, 0.07, 0.06, 0.02, M["dark"], -s * 0.075, -ARM_L2 + 0.01, -0.03, bone=hd, seg=1)  # thumb

    return mb.build("Mk2_Body", coll), mb.parts


# ------------------------------------------------------------------ helmets (origin = top of the neck)
HELMETS = ["slot", "dome", "porthole", "mast", "bulwark", "hare"]


def build_helmet(kind, M, coll):
    h = L.MeshBuilder(base=SFIT)
    sh, sh2, dk, mt, team, glass, visor = (M[k] for k in ("shell", "shell2", "dark", "metal", "team", "glass", "visor"))
    if kind == "slot":
        h.rbox(0.4, 0.38, 0.42, 0.11, sh, 0, 0.2, 0, seg=3)
        h.rbox(0.42, 0.1, 0.3, 0.04, sh2, 0, 0.36, 0.04)                 # brow ridge
        h.rbox(0.1, 0.03, 0.44, 0.012, team, 0, 0.395, 0.0, seg=1)       # TEAM 1: helmet stripe
        h.rbox(0.32, 0.1, 0.06, 0.03, dk, 0, 0.22, -0.2)                 # slot recess
        h.rbox(0.27, 0.045, 0.02, 0.015, visor, 0, 0.22, -0.228, seg=1)  # glowing slit
        h.rbox(0.2, 0.09, 0.05, 0.03, dk, 0, 0.07, -0.2)                 # breather
        for x in (-0.05, 0, 0.05):
            h.box(0.018, 0.05, 0.01, mt, x, 0.07, -0.228)
        for s in (-1, 1):
            h.cylX(0.06, 0.05, dk, s * 0.215, 0.18, 0.02)
            h.cylX(0.035, 0.06, mt, s * 0.225, 0.18, 0.02)
    elif kind == "dome":
        h.rbox(0.38, 0.12, 0.38, 0.05, sh, 0, 0.06, 0)
        h.rbox(0.1, 0.025, 0.39, 0.01, team, 0, 0.115, 0, seg=1)         # TEAM 1: collar stripe
        h.sph(0.12, dk, 0, 0.24, 0.01, n=14, rings=8)                      # the head inside
        h.rbox(0.16, 0.035, 0.02, 0.012, visor, 0, 0.25, -0.115, seg=1)    # goggles through the glass
        h.sph(0.215, glass, 0, 0.24, 0, n=24, rings=14)
        h.torus(0.2, 0.025, mt, 0, 0.11, 0, PI / 2, n=28, m=6)
        for s in (-1, 1):
            h.cylX(0.04, 0.05, sh2, s * 0.2, 0.12, 0.02)
    elif kind == "porthole":
        br = M["brass"]
        h.sph(0.22, sh, 0, 0.21, 0, 1, 0.95, 1, n=22, rings=14)
        h.torus(0.115, 0.03, br, 0, 0.21, -0.19, n=24, m=8)
        h.disk(0.11, glass, 0, 0.21, -0.195)
        h.rbox(0.15, 0.04, 0.02, 0.015, visor, 0, 0.21, -0.2, seg=1)
        for s in (-1, 1):
            h.torus(0.055, 0.018, br, s * 0.205, 0.22, 0, 0, PI / 2, n=16, m=6)
        for i in range(6):
            a = i / 6 * 2 * PI
            h.sph(0.016, br, math.cos(a) * 0.145, 0.21 + math.sin(a) * 0.145, -0.17, n=8, rings=5)
        h.cylY(0.06, 0.07, 0.04, br, 0, 0.43, 0)
        h.torus(0.2, 0.012, team, 0, 0.21, 0, PI / 2, n=28, m=6)          # TEAM 1: equator band
    elif kind == "mast":
        h.rbox(0.38, 0.36, 0.42, 0.13, sh, 0, 0.2, 0, seg=3)
        h.rbox(0.1, 0.03, 0.43, 0.012, team, 0, 0.385, 0.0, seg=1)        # TEAM 1
        h.rbox(0.34, 0.12, 0.08, 0.05, dk, 0, 0.21, -0.18)
        h.rbox(0.3, 0.07, 0.02, 0.03, visor, 0, 0.21, -0.222, seg=1)
        h.rbox(0.12, 0.08, 0.06, 0.03, dk, 0, 0.07, -0.2)
        h.cylY(0.008, 0.012, 0.55, mt, 0.13, 0.62, 0.08, n=6)
        h.sph(0.02, M["accentGlow"], 0.13, 0.9, 0.08, n=8, rings=5)
        h.cylY(0.03, 0.03, 0.06, dk, 0.13, 0.37, 0.08, n=10)
        # dish ear: a shallow bowl facing out of the left side
        prof = [(0, -0.0), (0.04, 0.008), (0.08, 0.03), (0.075, 0.034), (0.038, 0.014), (0, 0.006)]
        h.lathe(prof, sh2, T(-0.23, 0.22, 0.02, 0, 0, PI / 2), n=16)
    elif kind == "bulwark":
        h.rbox(0.46, 0.36, 0.44, 0.06, sh, 0, 0.19, 0)
        h.rbox(0.48, 0.05, 0.46, 0.02, sh2, 0, 0.38, 0, seg=1)
        h.rbox(0.12, 0.012, 0.47, 0.005, team, 0, 0.41, 0, seg=1)          # TEAM 1
        h.rbox(0.34, 0.06, 0.05, 0.02, dk, 0, 0.23, -0.21, seg=1)
        h.rbox(0.3, 0.03, 0.02, 0.01, visor, 0, 0.23, -0.236, seg=1)
        for s in (-1, 1):
            h.rbox(0.08, 0.22, 0.3, 0.03, sh2, s * 0.25, 0.14, -0.02, seg=1)
            h.cylY(0.014, 0.014, 0.1, mt, s * 0.17, 0.45, -0.15, n=8)
            h.cylY(0.014, 0.014, 0.1, mt, s * 0.17, 0.45, 0.15, n=8)
            h.cylZ(0.014, 0.32, mt, s * 0.17, 0.5, 0, n=8)
        h.cylX(0.014, 0.34, mt, 0, 0.5, -0.15, n=8)
        h.cylX(0.014, 0.34, mt, 0, 0.5, 0.15, n=8)
    elif kind == "hare":
        h.rbox(0.4, 0.38, 0.42, 0.14, sh, 0, 0.2, 0, seg=3)
        h.rbox(0.1, 0.06, 0.43, 0.03, team, 0, 0.385, 0)                   # TEAM 1: crest stripe
        h.rbox(0.33, 0.14, 0.06, 0.06, glass, 0, 0.22, -0.195)
        h.rbox(0.33, 0.14, 0.04, 0.06, dk, 0, 0.22, -0.18)
        h.rbox(0.26, 0.04, 0.02, 0.02, visor, 0, 0.22, -0.226, seg=1)
        for s in (-1, 1):
            h.cylX(0.07, 0.05, dk, s * 0.215, 0.2, 0.02)
            h.rbox(0.05, 0.26, 0.11, 0.025, sh2, s * 0.17, 0.48, 0.05, 0, 0, -s * 0.22)
            h.rbox(0.052, 0.12, 0.06, 0.02, M["accent"], s * 0.18, 0.54, 0.05, 0, 0, -s * 0.22, seg=1)
    ob = h.build(f"Helmet_{kind.capitalize()}", coll)
    return ob


# ------------------------------------------------------------------ export
def export_glb(objs, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.hide_set(False)
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True,
                              export_yup=True, export_apply=False, export_skins=True,
                              export_animations=False)


# ------------------------------------------------------------------ review renders
def snapshot(objs, coll, loc, rot_z, remap=None):
    """Static copies (no rig) of the body + helmet for lineup renders."""
    out = []
    for src in objs:
        o = src.copy()
        o.data = src.data.copy()
        o.modifiers.clear()
        o.parent = None
        o.matrix_world = src.matrix_world.copy()
        o.hide_render = False
        coll.objects.link(o)
        if remap:
            for i, slot in enumerate(o.material_slots):
                if slot.material and slot.material.name in remap:
                    o.data.materials[i] = remap[slot.material.name]
        out.append(o)
    root = bpy.data.objects.new("snap", None)
    coll.objects.link(root)
    for o in out:
        o.parent = root
    root.location = loc
    root.rotation_euler = (0, 0, rot_z)
    return out + [root]


def variant(M, team=None, shields=1.0):
    """Material remap for a team colour and a shield level (1, 0.5 or 0)."""
    r = {}
    tag = f"{team or 'base'}_{shields}"
    if team:
        for k in ("team", "accent"):
            c = M[k].copy(); c.name = f"{M[k].name}_{tag}"; L.set_base(c, TEAMS[team]); r[M[k].name] = c
        c = M["accentGlow"].copy(); c.name = f"M_AccentGlow_{tag}"; L.set_emission(c, TEAMS[team], GLOW); r["M_AccentGlow"] = c
    if shields < 1:
        broken = shields <= 0
        g = M["shieldGlow"].copy(); g.name = f"M_ShieldGlow_{tag}"
        L.set_emission(g, BROKEN if broken else SHIELD, GLOW * (1.1 if broken else 0.35 + 0.65 * shields))
        r["M_ShieldGlow"] = g
        off = M["pack1"].copy(); off.name = f"M_PackOff_{tag}"
        L.set_emission(off, 0x1C1A22, 0.0); L.set_base(off, 0x1C1A22)
        for i, k in enumerate(("pack1", "pack2", "pack3")):
            r[M[k].name] = g if shields > i / 3 + 0.01 else off
        if broken:
            v = M["visor"].copy(); v.name = f"M_Visor_{tag}"; L.set_emission(v, SHIELD, GLOW * 0.5); r["M_Visor"] = v
    return r


def lineup_scene(name, figures, M, body, helmets, spacing=1.15, persp=False):
    """figures: list of dicts(helmet, rot, team, shields). Renders one row."""
    sc = bpy.context.scene
    coll = L.new_collection(f"Render_{name}")
    n = len(figures)
    width = (n - 1) * spacing
    for i, f in enumerate(figures):
        x = -width / 2 + i * spacing
        snapshot([body, helmets[f.get("helmet", "slot")]], coll, (x, 0, 0), f.get("rot", 0.0),
                 variant(M, f.get("team"), f.get("shields", 1.0)))
    L.floor(40, coll=coll)
    tgt = (0, 0, 0.95)
    span = max(width + 1.3, 2.5 * 1.6)
    L.area_light("Key", (-3.5, -5, 5), tgt, 1400, 0xFFF1DD, 4, coll)
    L.area_light("Fill", (5, -4, 2.5), tgt, 450, 0xC9D8FF, 5, coll)
    L.area_light("Rim", (1, 6, 4), tgt, 1100, 0x9FE8FF, 4, coll)
    if persp:
        L.camera("Cam", (2.4, -4.2, 1.55), (0, 0, 1.0), lens=50, coll=coll)
    else:
        cam = L.camera("Cam", (0, -20, 3.2), (0, 0, 0.92), ortho=span, coll=coll)
        sc.render.resolution_x = 1800
        sc.render.resolution_y = max(700, int(1800 * 2.3 / span))
        cam.data.ortho_scale = span
    L.render(os.path.join(ROOT, "renders", f"{name}.png"))
    bpy.data.collections.remove(coll)


def main():
    sc = L.reset_scene()
    M = make_materials()
    rig_coll = L.new_collection("Mk2")
    helm_coll = L.new_collection("Helmets")

    rig = build_armature(rig_coll)
    body, parts = build_body(M, rig_coll)
    body.parent = rig
    mod = body.modifiers.new("Armature", "ARMATURE")
    mod.object = rig

    helmets = {}
    for i, k in enumerate(HELMETS):
        ob = build_helmet(k, M, helm_coll)
        ob.location = L.p2b(0, 1.54, 0, scale=FIT)
        helmets[k] = ob
    bpy.context.view_layer.update()
    # Slot is the default and rides on the head bone in the character file
    slot = helmets["slot"]
    mw = slot.matrix_world.copy()
    slot.parent = rig
    slot.parent_type = "BONE"
    slot.parent_bone = "head"
    slot.matrix_world = mw
    bpy.context.view_layer.update()

    stats = {"body_tris": L.tri_count(body), "body_parts": parts,
             "helmet_tris": {k: L.tri_count(o) for k, o in helmets.items()},
             "height_m": round(max((body.matrix_world @ v.co).z for v in slot.data.vertices) +
                               slot.matrix_world.translation.z, 3)}
    stats["height_m"] = round(max((slot.matrix_world @ v.co).z for v in slot.data.vertices), 3)
    stats["materials"] = [m.name for m in body.data.materials]
    print("MK2_STATS", json.dumps(stats))
    with open(os.path.join(ROOT, "export", "spaceman_mk2_stats.json"), "w") as fh:
        json.dump(stats, fh, indent=2)

    # export: character, then one file per helmet at the origin
    export_glb([rig, body, slot], os.path.join(ROOT, "export", "godot", "spaceman_mk2.glb"))
    for k, ob in helmets.items():
        if k == "slot":
            tmp = ob.copy(); tmp.parent = None; tmp.matrix_world = Matrix.Identity(4)
            helm_coll.objects.link(tmp)
            export_glb([tmp], os.path.join(ROOT, "export", "godot", "helmets", "helmet_slot.glb"))
            bpy.data.objects.remove(tmp)
        else:
            keep = ob.location.copy(); ob.location = (0, 0, 0)
            export_glb([ob], os.path.join(ROOT, "export", "godot", "helmets", f"helmet_{k}.glb"))
            ob.location = keep
    for k, ob in helmets.items():
        if k != "slot":
            ob.hide_set(True); ob.hide_render = True

    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(ROOT, "blender", "source", "spaceman_mk2.blend"))

    if "norender" in ARGS:
        return
    L.setup_render(sc)
    # unparented, posable copies for renders need the helmets visible
    for ob in helmets.values():
        ob.hide_render = False
    body.hide_render = rig.hide_render = True
    for ob in helmets.values():
        ob.hide_render = True
    lineup_scene("mk2_turnaround", [
        {"rot": 0}, {"rot": -PI / 4}, {"rot": -PI / 2}, {"rot": PI}], M, body, helmets)
    lineup_scene("mk2_teams_shields", [
        {"rot": -0.35, "team": "tide"}, {"rot": -0.35, "team": "ember"},
        {"rot": PI - 0.5, "team": "ember", "shields": 1.0},
        {"rot": PI - 0.5, "team": "ember", "shields": 0.5},
        {"rot": PI - 0.5, "team": "ember", "shields": 0.0},
        {"rot": -0.35, "team": "ember", "shields": 0.0}], M, body, helmets)
    lineup_scene("mk2_helmets", [
        {"helmet": k, "rot": -0.5, "team": ("tide", "ember")[i % 2]} for i, k in enumerate(HELMETS)],
        M, body, helmets)
    lineup_scene("mk2_hero", [{"rot": -0.25, "team": "tide"}], M, body, helmets, persp=True)


main()
