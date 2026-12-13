"""VK-3 Carbine: game mesh, separate magazine, sockets, glTF export and renders.

    blender -b -P blender/scripts/build_carbine.py

Gun convention (same as models.js): the grip is the origin, the barrel points
down proto -Z (glTF +Z, the same way the character faces). Sockets are empties
that import into Godot as Node3D children: Muzzle, Sight, SupportHand,
MagWell, EjectPort.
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
PI = math.pi
FIT = 0.93


def gun_materials():
    m = L.material
    return {
        "C": m("M_GunCeramic", 0xEEE3CC, rough=0.42, metal=0.05),
        "C2": m("M_GunCeramicShade", 0xC9BC9F, rough=0.5, metal=0.05),
        "D": m("M_GunDark", 0x2B2833, rough=0.6, metal=0.4),
        "K": m("M_GunChrome", 0xD0D8E0, rough=0.2, metal=0.95),
        "Or": m("M_GunOrange", 0xE8742A, rough=0.45),
        "Cy": m("M_GunScreen", 0x3FF6FF, emissive=2.0),
    }


def build_carbine(G, coll):
    g = L.MeshBuilder()
    C, C2, D, K, Or, Cy = (G[k] for k in ("C", "C2", "D", "K", "Or", "Cy"))
    # receiver
    g.rbox(0.075, 0.12, 0.42, 0.025, C, 0, 0.04, -0.12)
    g.rbox(0.068, 0.05, 0.30, 0.012, D, 0, -0.025, -0.10, seg=1)            # lower receiver
    g.rbox(0.077, 0.02, 0.2, 0.008, Or, 0, 0.075, -0.06, seg=1)              # orange stripe
    for i in range(3):                                                       # side vents
        g.box(0.079, 0.012, 0.035, D, 0, 0.012, -0.2 - i * 0.045)
    g.box(0.006, 0.032, 0.075, D, 0.036, 0.05, -0.03)                        # eject port, right side
    g.rbox(0.079, 0.02, 0.05, 0.006, Cy, 0, 0.06, -0.2, seg=1)               # side ammo counter
    # carry handle loop + sights
    g.box(0.014, 0.075, 0.016, D, 0, 0.13, -0.24)
    g.box(0.014, 0.075, 0.016, D, 0, 0.13, 0.0)
    g.rbox(0.026, 0.022, 0.28, 0.008, D, 0, 0.17, -0.12, seg=1)
    g.torus(0.012, 0.004, K, 0, 0.196, -0.005, n=12, m=6)                     # rear aperture
    g.box(0.008, 0.012, 0.012, D, 0, 0.186, -0.005)
    g.rbox(0.042, 0.022, 0.008, 0.004, Cy, 0, 0.104, 0.045, -0.7, seg=1)      # rear ammo screen, faces the player
    # barrel
    g.cylZ(0.03, 0.2, D, 0, 0.03, -0.42, n=16)
    for z in (-0.36, -0.42, -0.48):
        g.torus(0.031, 0.006, K, 0, 0.03, z, n=16, m=6)
    g.box(0.008, 0.045, 0.008, D, 0, 0.075, -0.505)                         # front sight post
    g.cylZ(0.02, 0.08, K, 0, 0.03, -0.55, n=14)
    g.cylZ(0.026, 0.045, D, 0, 0.03, -0.6, n=14)                            # muzzle brake
    for s in (-1, 1):
        g.box(0.008, 0.012, 0.03, Or, s * 0.024, 0.03, -0.6)
    # foregrip, grip, trigger
    g.rbox(0.038, 0.09, 0.045, 0.014, D, 0, -0.035, -0.4, 0.15, seg=1)
    g.rbox(0.045, 0.13, 0.06, 0.015, D, 0, -0.07, 0.02, -0.25, seg=1)
    g.torus(0.035, 0.006, D, 0, -0.03, -0.045, 0, PI / 2, PI, arc=PI, n=12, m=6)   # trigger guard
    g.box(0.008, 0.03, 0.012, K, 0, -0.03, -0.045, 0.3)
    # stock
    g.rbox(0.06, 0.1, 0.18, 0.025, C, 0, 0.03, 0.17)
    g.rbox(0.062, 0.03, 0.08, 0.01, D, 0, 0.0, 0.19, seg=1)
    g.rbox(0.064, 0.115, 0.03, 0.01, D, 0, 0.03, 0.27, seg=1)                # butt pad
    g.rbox(0.062, 0.018, 0.12, 0.006, Or, 0, 0.083, 0.17, seg=1)
    body = g.build("Carbine", coll)

    mag = L.MeshBuilder(base=L.trs(0, -0.08, -0.17, 0.2))                   # origin = mag well
    mag.rbox(0.05, 0.16, 0.07, 0.015, D, 0, -0.03, 0)
    mag.rbox(0.054, 0.02, 0.074, 0.006, Or, 0, -0.115, 0, seg=1)
    mag.box(0.052, 0.012, 0.04, Cy, 0, -0.05, -0.0)
    mag_ob = mag.build("Carbine_Mag", coll)
    mag_ob.data.transform(Matrix.Translation(-L.p2b(0, -0.08, -0.17)))
    mag_ob.location = L.p2b(0, -0.08, -0.17)
    mag_ob.parent = body

    sockets = {"Muzzle": (0, 0.03, -0.63), "Sight": (0, 0.196, -0.005), "SupportHand": (0, -0.06, -0.4),
               "MagWell": (0, -0.08, -0.17), "EjectPort": (0.04, 0.05, -0.03)}
    for name, p in sockets.items():
        e = bpy.data.objects.new(f"Socket_{name}", None)
        e.empty_display_type = "ARROWS"
        e.empty_display_size = 0.05
        coll.objects.link(e)
        e.location = L.p2b(*p)
        e.parent = body
    return body, mag_ob


def main():
    sc = L.reset_scene()
    G = gun_materials()
    coll = L.new_collection("Carbine")
    body, mag = build_carbine(G, coll)
    stats = {"carbine_tris": L.tri_count(body) + L.tri_count(mag),
             "length_m": round(body.dimensions.y, 3)}
    print("CARBINE_STATS", json.dumps(stats))

    bpy.ops.object.select_all(action="DESELECT")
    for o in coll.objects:
        o.select_set(True)
    bpy.context.view_layer.objects.active = body
    out = os.path.join(ROOT, "export", "godot", "weapons", "carbine.glb")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", use_selection=True, export_yup=True)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(ROOT, "blender", "source", "carbine.blend"))

    # ---------------- renders: gun on its own
    L.setup_render(sc, 1800, 900)
    rc = L.new_collection("Render")
    L.floor(20, coll=rc).location.z = -0.25
    tgt = (0, -0.1, 0.0)
    L.area_light("Key", (-2.5, 1.5, 2.5), tgt, 260, 0xFFF1DD, 2.5, rc)
    L.area_light("Fill", (1.5, -2.5, 1.2), tgt, 90, 0xC9D8FF, 3, rc)
    L.area_light("Rim", (1.5, 2.5, 1.5), tgt, 200, 0x9FE8FF, 2, rc)
    cam = L.camera("Cam", (-4, -0.12, 0.0), (0, -0.12, 0.0), ortho=1.15, coll=rc)   # model's right side
    L.render(os.path.join(ROOT, "renders", "carbine_side.png"))
    cam.data.type = "PERSP"; cam.data.lens = 60
    cam.location = (-1.0, -1.25, 0.42); L.look_at(cam, (0, -0.15, 0.0))
    L.render(os.path.join(ROOT, "renders", "carbine_34.png"))

    # ---------------- render: Mk2 holding it (pose with IK, gun on the weapon_hold bone)
    src = os.path.join(ROOT, "blender", "source", "spaceman_mk2.blend")
    with bpy.data.libraries.load(src, link=False) as (fr, to):
        to.objects = [n for n in fr.objects if n in ("Mk2_Rig", "Mk2_Body", "Helmet_Slot")]
    mk = L.new_collection("Mk2")
    for o in to.objects:
        mk.objects.link(o)
        o.hide_render = False
    rig = bpy.data.objects["Mk2_Rig"]
    bpy.context.view_layer.update()

    def bone_world(name):
        return rig.matrix_world @ rig.pose.bones[name].matrix

    hold = L.p2b(0.13, 1.30, -0.27, scale=FIT)

    def gun_pt(x, y, z):  # gun-local proto point -> world, gun scaled with the character
        return hold + L.p2b(x, y, z, scale=FIT)

    gun_root = bpy.data.objects.new("CarbineHold", None)
    mk.objects.link(gun_root)
    gun_root.location = hold
    gun_root.scale = (FIT,) * 3
    for o in (body,):
        o.parent = gun_root
    targets = {}
    for side, p, pole in (("R", gun_pt(0, -0.06, 0.02), L.p2b(0.55, 0.95, 0.15, FIT)),
                          ("L", gun_pt(0, -0.07, -0.4), L.p2b(-0.6, 1.0, -0.1, FIT))):
        t = bpy.data.objects.new(f"IK_{side}", None); mk.objects.link(t); t.location = p
        pl = bpy.data.objects.new(f"Pole_{side}", None); mk.objects.link(pl); pl.location = pole
        targets[side] = (t, pl)
    bpy.context.view_layer.update()
    for o in [gun_root] + [x for pair in targets.values() for x in pair]:
        mw = o.matrix_world.copy()
        o.parent = rig; o.parent_type = "BONE"; o.parent_bone = "weapon_hold"
        o.matrix_world = mw
    # stance: chest yaws toward the gun side so the support hand can reach
    pb = rig.pose.bones["chest"]; pb.rotation_mode = "XYZ"; pb.rotation_euler = (0, -0.38, 0)
    rig.pose.bones["head"].rotation_mode = "XYZ"; rig.pose.bones["head"].rotation_euler = (0, 0.3, 0)
    for side, (t, pl) in targets.items():
        c = rig.pose.bones[f"forearm.{side}"].constraints.new("IK")
        c.target = t; c.pole_target = pl; c.chain_count = 2; c.pole_angle = -PI / 2
    bpy.context.view_layer.update()

    for o in rc.objects:
        if o.type == "CAMERA":
            continue
    cam.data.type = "PERSP"; cam.data.lens = 55
    cam.location = (-3.0, -2.0, 1.6); L.look_at(cam, (0.0, -0.1, 1.0))
    sc.render.resolution_x, sc.render.resolution_y = 1400, 1500
    for o in rc.objects:
        if o.name.startswith("RenderFloor"):
            o.location.z = 0
    L.area_light("Key2", (-3.5, -1.0, 3.5), (0, 0, 1), 500, 0xFFF1DD, 3, rc)
    L.area_light("Rim2", (1.5, 3.5, 3), (0, 0, 1), 700, 0x9FE8FF, 3, rc)
    L.render(os.path.join(ROOT, "renders", "mk2_carbine_hero.png"))
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(ROOT, "blender", "source", "mk2_carbine_pose.blend"))


if __name__ == "__main__":
    main()
