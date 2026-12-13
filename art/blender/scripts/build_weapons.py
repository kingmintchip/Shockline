"""The rest of the sandbox: Mag Pistol, Arc Repeater, Coil Marksman, Scatter Cannon, Longshot Rail,
Bounce Orb Launcher, plus the Pulse and Frag grenades. Also renders the full lineup with the Carbine.

    blender -b -P blender/scripts/build_weapons.py

Same conventions as build_carbine.py: grip at the origin, barrel along proto -Z (glTF +Z),
moving parts are separate nodes, sockets are Socket_* empties.
"""
import json
import math
import os
import sys

import bpy
from mathutils import Matrix

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import shk_lib as L  # noqa: E402
import build_carbine as BC  # noqa: E402

ROOT = BC.ROOT
PI = math.pi


def materials():
    G = BC.gun_materials()
    m = L.material
    G.update({
        "O": m("M_GunOrangeGlow", 0xFF8A2A, emissive=2.0),
        "Mg": m("M_GunMagentaGlow", 0xFF4FD8, emissive=2.5),
        "Cu": m("M_GunCopper", 0xC87A3A, rough=0.3, metal=0.9),
        "Orb": m("M_OrbCore", 0x3FF6FF, emissive=3.0),
        "Lens": m("M_GunLens", 0x9FF8FF, emissive=1.5),
        "Bore": m("M_GunBore", 0x050505, rough=0.9),
        "Glass": m("M_GunGlass", 0x9FE8FF, rough=0.05, metal=0.2, alpha=0.35),
    })
    return G


def part(name, coll, parent, origin, fn):
    """A separately animated piece: build with fn(builder) in gun space, re-centre on origin."""
    b = L.MeshBuilder()
    fn(b)
    ob = b.build(name, coll)
    o = L.p2b(*origin)
    ob.data.transform(Matrix.Translation(-o))
    ob.location = o
    ob.parent = parent
    return ob


def sockets(coll, parent, table):
    for name, p in table.items():
        e = bpy.data.objects.new(f"Socket_{name}", None)
        e.empty_display_type = "ARROWS"
        e.empty_display_size = 0.05
        coll.objects.link(e)
        e.location = L.p2b(*p)
        e.parent = parent


# ------------------------------------------------------------------ guns
def pistol(G, coll):
    C, C2, D, K, Or, Cy = (G[k] for k in ("C", "C2", "D", "K", "Or", "Cy"))
    g = L.MeshBuilder()
    g.rbox(0.045, 0.12, 0.055, 0.015, D, 0, -0.04, 0.01, -0.25, seg=1)             # grip
    g.torus(0.03, 0.005, D, 0, -0.015, -0.035, 0, PI / 2, PI, arc=PI, n=10, m=6)  # trigger guard
    g.box(0.007, 0.025, 0.01, K, 0, -0.015, -0.035, 0.3)
    g.rbox(0.05, 0.03, 0.2, 0.01, D, 0, 0.0, -0.07, seg=1)                         # frame
    g.cylZ(0.014, 0.05, K, 0, 0.065, -0.2, n=12)                                   # twin muzzles
    g.cylZ(0.014, 0.05, K, 0, 0.03, -0.2, n=12)
    g.disk(0.009, G["Bore"], 0, 0.065, -0.226)
    g.disk(0.009, G["Bore"], 0, 0.03, -0.226)
    g.rbox(0.063, 0.015, 0.03, 0.006, Cy, 0, 0.09, -0.05, seg=1)                   # rear readout
    g.box(0.008, 0.015, 0.008, D, 0, 0.096, -0.17)                                 # front sight
    body = g.build("Pistol", coll)
    part("Pistol_Slide", coll, body, (0, 0.05, -0.07), lambda b: (
        b.rbox(0.06, 0.08, 0.22, 0.02, C, 0, 0.05, -0.07),
        b.rbox(0.062, 0.015, 0.12, 0.006, Or, 0, 0.07, -0.03, seg=1),
        [b.box(0.064, 0.04, 0.006, D, 0, 0.05, 0.0 + i * 0.012) for i in range(3)]))
    part("Pistol_RingMag", coll, body, (0, -0.03, -0.12), lambda b: (
        b.torus(0.045, 0.014, D, 0, -0.03, -0.12, 0, PI / 2, n=20, m=8),
        b.torus(0.045, 0.004, Cy, 0.0145, -0.03, -0.12, 0, PI / 2, n=20, m=4)))
    sockets(coll, body, {"Muzzle": (0, 0.048, -0.23), "Sight": (0, 0.1, -0.05), "MagWell": (0, -0.03, -0.12),
                         "EjectPort": (0.03, 0.06, -0.05)})
    return body


def arc(G, coll):
    C, C2, D, K, Cy = (G[k] for k in ("C", "C2", "D", "K", "Cy"))
    g = L.MeshBuilder()
    g.rbox(0.085, 0.11, 0.3, 0.025, C, 0, 0.04, -0.05)
    g.rbox(0.087, 0.022, 0.16, 0.008, G["Or"], 0, 0.075, -0.02, seg=1)
    g.cylZ(0.045, 0.06, D, 0, 0.04, -0.23)
    g.cylZ(0.025, 0.2, D, 0, 0.04, -0.32)
    g.cylZ(0.05, 0.05, D, 0, 0.04, -0.43)
    for i in range(4):
        g.box(0.102, 0.008, 0.01, K, 0, 0.04, -0.415 - i * 0.012)
    g.disk(0.03, Cy, 0, 0.04, -0.456)                                              # emitter face
    g.rbox(0.04, 0.14, 0.05, 0.012, D, 0, -0.08, -0.12, 0.1, seg=1)                # battery
    g.box(0.042, 0.03, 0.03, Cy, 0, -0.06, -0.147, 0.1)                            # charge window
    g.rbox(0.045, 0.12, 0.055, 0.015, D, 0, -0.06, 0.05, -0.25, seg=1)
    g.torus(0.032, 0.005, D, 0, -0.025, -0.0, 0, PI / 2, PI, arc=PI, n=10, m=6)
    g.rbox(0.05, 0.08, 0.14, 0.02, C2, 0, 0.03, 0.17)
    g.box(0.01, 0.04, 0.01, D, 0, 0.11, -0.15)
    g.box(0.01, 0.04, 0.01, D, 0, 0.11, 0.05)
    g.box(0.012, 0.012, 0.21, D, 0, 0.13, -0.05)
    body = g.build("Arc", coll)
    part("Arc_Coils", coll, body, (0, 0.04, -0.33), lambda b: [
        b.torus(0.04, 0.012, Cy, 0, 0.04, -0.27 - i * 0.028, n=18, m=6) for i in range(5)])
    sockets(coll, body, {"Muzzle": (0, 0.04, -0.46), "Sight": (0, 0.14, -0.05), "MagWell": (0, -0.08, -0.12)})
    return body


def marksman(G, coll):
    C, D, K, Or, Cy, Cu, O = (G[k] for k in ("C", "D", "K", "Or", "Cy", "Cu", "O"))
    g = L.MeshBuilder()
    g.rbox(0.07, 0.11, 0.36, 0.02, C, 0, 0.04, -0.06)
    g.rbox(0.072, 0.018, 0.2, 0.006, Or, 0, 0.074, -0.02, seg=1)
    g.cylZ(0.016, 0.5, K, 0, 0.05, -0.48, n=12)
    g.cylZ(0.024, 0.05, D, 0, 0.05, -0.74, n=12)                                  # muzzle cap
    for i in range(3):
        g.torus(0.03, 0.012, Cu, 0, 0.05, -0.3 - i * 0.13, n=18, m=8)
        g.torus(0.022, 0.006, O, 0, 0.05, -0.3 - i * 0.13, n=16, m=4)
    # 3x scope
    g.cylZ(0.025, 0.14, D, 0, 0.14, -0.06, n=14)
    g.cylZ(0.031, 0.03, D, 0, 0.14, -0.14, n=14)
    g.disk(0.026, G["Lens"], 0, 0.14, -0.156)
    g.torus(0.026, 0.006, Cy, 0, 0.14, -0.13, n=14, m=4)
    g.disk(0.02, G["Lens"], 0, 0.14, 0.012)
    g.box(0.015, 0.04, 0.015, D, 0, 0.11, -0.03)
    g.box(0.015, 0.04, 0.015, D, 0, 0.11, -0.1)
    g.rbox(0.045, 0.12, 0.06, 0.015, D, 0, -0.06, 0.03, -0.25, seg=1)
    g.torus(0.034, 0.005, D, 0, -0.025, -0.02, 0, PI / 2, PI, arc=PI, n=10, m=6)
    g.rbox(0.055, 0.11, 0.2, 0.025, Or, 0, 0.02, 0.2)                              # orange stock
    g.rbox(0.057, 0.12, 0.03, 0.01, D, 0, 0.02, 0.3, seg=1)
    body = g.build("Marksman", coll)
    part("Marksman_Mag", coll, body, (0, -0.06, -0.12), lambda b: (
        b.rbox(0.05, 0.11, 0.06, 0.015, D, 0, -0.06, -0.12, 0.15, seg=1),
        b.box(0.052, 0.012, 0.03, Cy, 0, -0.07, -0.12, 0.15)))
    sockets(coll, body, {"Muzzle": (0, 0.05, -0.77), "Sight": (0, 0.14, 0.02), "Scope": (0, 0.14, -0.06),
                         "SupportHand": (0, -0.01, -0.25), "MagWell": (0, -0.06, -0.12)})
    return body


def scatter(G, coll):
    C, C2, D, K, Or, O = (G[k] for k in ("C", "C2", "D", "K", "Or", "O"))
    g = L.MeshBuilder()
    g.rbox(0.11, 0.13, 0.36, 0.03, C, 0, 0.04, -0.12)
    g.rbox(0.112, 0.022, 0.2, 0.008, Or, 0, 0.08, -0.1, seg=1)
    g.cylZ(0.035, 0.18, D, -0.03, 0.04, -0.37)
    g.cylZ(0.035, 0.18, D, 0.03, 0.04, -0.37)
    g.rbox(0.15, 0.1, 0.07, 0.025, D, 0, 0.04, -0.44)                              # wide muzzle block
    for x in (-0.035, 0.035):
        g.disk(0.028, G["Bore"], x, 0.04, -0.476)
    for i in range(3):                                                            # shell window
        g.cylZ(0.013, 0.05, O, 0.06, 0.05 - i * 0.03, 0.0, n=10)
    g.rbox(0.05, 0.13, 0.06, 0.015, D, 0, -0.06, 0.07, -0.25, seg=1)
    g.torus(0.034, 0.005, D, 0, -0.03, 0.03, 0, PI / 2, PI, arc=PI, n=10, m=6)
    g.rbox(0.07, 0.11, 0.2, 0.025, C, 0, 0.03, 0.14)
    g.rbox(0.072, 0.12, 0.03, 0.01, D, 0, 0.03, 0.25, seg=1)
    g.box(0.01, 0.025, 0.01, Or, 0, 0.115, -0.28)                                  # bead sight
    body = g.build("Scatter", coll)
    part("Scatter_Pump", coll, body, (0, -0.05, -0.28), lambda b: (
        b.rbox(0.09, 0.07, 0.14, 0.025, C2, 0, -0.05, -0.28),
        [b.box(0.092, 0.06, 0.008, D, 0, -0.05, -0.33 + i * 0.025) for i in range(4)]))
    sockets(coll, body, {"Muzzle": (0, 0.04, -0.48), "Sight": (0, 0.13, -0.28), "SupportHand": (0, -0.07, -0.28),
                         "EjectPort": (0.06, 0.03, 0.0)})
    return body


def rail(G, coll):
    C, C2, D, Mg = (G[k] for k in ("C", "C2", "D", "Mg"))
    g = L.MeshBuilder()
    g.rbox(0.075, 0.12, 0.42, 0.02, C, 0, 0.04, 0.0)
    g.rbox(0.077, 0.02, 0.24, 0.006, G["Or"], 0, 0.075, 0.03, seg=1)
    for y in (0.075, 0.005):
        g.rbox(0.05, 0.025, 0.62, 0.008, C2, 0, y, -0.5, seg=1)                    # open twin rails
    g.rbox(0.01, 0.04, 0.6, 0.004, Mg, 0, 0.04, -0.5, seg=1)                       # glowing gap
    for i in range(4):
        g.rbox(0.06, 0.1, 0.02, 0.006, D, 0, 0.04, -0.28 - i * 0.14, seg=1)
    g.rbox(0.06, 0.1, 0.04, 0.01, D, 0, 0.04, -0.82, seg=1)                        # rail tip block
    g.cylZ(0.03, 0.2, D, 0, 0.15, -0.03, n=14)                                     # scope
    g.torus(0.031, 0.007, Mg, 0, 0.15, -0.13, n=14, m=4)
    g.torus(0.031, 0.007, Mg, 0, 0.15, 0.07, n=14, m=4)
    g.disk(0.026, G["Lens"], 0, 0.15, -0.131)
    g.box(0.015, 0.04, 0.015, D, 0, 0.115, -0.03)
    g.rbox(0.045, 0.12, 0.06, 0.015, D, 0, -0.07, 0.07, -0.25, seg=1)
    g.torus(0.034, 0.005, D, 0, -0.03, 0.03, 0, PI / 2, PI, arc=PI, n=10, m=6)
    g.rbox(0.06, 0.13, 0.22, 0.03, C, 0, 0.02, 0.3)
    g.rbox(0.062, 0.04, 0.1, 0.01, D, 0, -0.02, 0.32, seg=1)
    body = g.build("Rail", coll)
    part("Rail_Cell", coll, body, (0, -0.06, -0.1), lambda b: (
        b.rbox(0.05, 0.13, 0.06, 0.015, D, 0, -0.06, -0.1, 0.1, seg=1),
        b.box(0.052, 0.05, 0.03, Mg, 0, -0.06, -0.104, 0.1)))
    sockets(coll, body, {"Muzzle": (0, 0.04, -0.85), "Sight": (0, 0.15, 0.07), "Scope": (0, 0.15, -0.03),
                         "SupportHand": (0, -0.02, -0.3), "MagWell": (0, -0.06, -0.1)})
    return body


def orb(G, coll):
    C, C2, D, Or, Cy = (G[k] for k in ("C", "C2", "D", "Or", "Cy"))
    g = L.MeshBuilder()
    # sphere chamber shell with side windows (the glowing core is a separate node so it can pulse/spin)
    g.sph(0.15, G["Glass"], 0, 0.06, -0.12, n=24, rings=14)                         # glass chamber
    g.cylY(0.11, 0.12, 0.03, C, 0, -0.08, -0.12, n=20)                             # chamber cradle
    g.cylY(0.12, 0.11, 0.03, C, 0, 0.2, -0.12, n=20)
    g.torus(0.15, 0.02, Or, 0, 0.06, -0.12, 0, PI / 2, n=28, m=8)
    g.cylZ(0.1, 0.1, D, 0, 0.06, -0.3, n=20)
    g.torus(0.09, 0.014, Cy, 0, 0.06, -0.355, n=20, m=6)
    g.disk(0.085, G["Lens"], 0, 0.06, -0.351)
    g.cylZ(0.07, 0.16, C2, 0, 0.06, 0.08, n=16)
    g.disk(0.07, D, 0, 0.06, 0.162)
    g.torus(0.08, 0.014, D, 0, 0.23, -0.12, 0, PI / 2, 0, arc=PI, n=14, m=6)       # top handle
    g.rbox(0.05, 0.13, 0.06, 0.015, D, 0, -0.1, 0.0, -0.25, seg=1)
    g.rbox(0.05, 0.12, 0.06, 0.015, D, 0, -0.09, -0.27, 0.1, seg=1)
    g.torus(0.034, 0.005, D, 0, -0.06, -0.04, 0, PI / 2, PI, arc=PI, n=10, m=6)
    for i in range(3):                                                            # orbs-left lights
        g.rbox(0.03, 0.018, 0.008, 0.004, Cy, -0.03 + i * 0.03, 0.12, 0.13, -0.6, seg=1)
    body = g.build("Orb", coll)
    part("Orb_Core", coll, body, (0, 0.06, -0.12), lambda b: b.sph(0.1, G["Orb"], 0, 0.06, -0.12, n=18, rings=10))
    sockets(coll, body, {"Muzzle": (0, 0.06, -0.36), "Sight": (0, 0.25, -0.12), "SupportHand": (0, -0.1, -0.27)})
    return body


def pulse_grenade(G, coll):
    C, D, Cy = G["C"], G["D"], G["Cy"]
    g = L.MeshBuilder()
    g.sph(0.055, C, 0, 0, 0, 1, 0.9, 1, n=18, rings=10)
    g.torus(0.056, 0.01, Cy, 0, 0, 0, PI / 2, n=24, m=6)                          # energy band
    for a in range(4):
        g.rbox(0.02, 0.05, 0.01, 0.004, Cy, 0.05 * math.cos(a * PI / 2), 0.02, 0.05 * math.sin(a * PI / 2),
               0, -a * PI / 2 + PI / 2, 0, seg=1)
    g.cylY(0.02, 0.025, 0.03, D, 0, 0.055, 0, n=12)                                # cap
    g.torus(0.014, 0.003, G["K"], 0.022, 0.07, 0, PI / 2, 0, 0, n=10, m=4)           # pull ring
    return g.build("Grenade_Pulse", coll)


def frag_grenade(G, coll):
    D, Or = G["D"], G["Or"]
    g = L.MeshBuilder()
    g.sph(0.05, D, 0, 0, 0, n=16, rings=10)
    for i in range(3):
        g.torus(0.051, 0.006, Or, 0, -0.025 + i * 0.025, 0, PI / 2, n=20, m=4)
    g.cylY(0.018, 0.022, 0.035, G["K"], 0, 0.055, 0, n=10)
    g.rbox(0.012, 0.05, 0.02, 0.004, G["K"], 0.022, 0.04, 0, 0, 0, -0.3, seg=1)     # spoon
    return g.build("Grenade_Frag", coll)


BUILDERS = {"pistol": pistol, "arc": arc, "marksman": marksman, "scatter": scatter, "rail": rail, "orb": orb,
            "grenade_pulse": pulse_grenade, "grenade_frag": frag_grenade}


def export(root, path):
    bpy.ops.object.select_all(action="DESELECT")
    stack = [root]
    while stack:
        o = stack.pop()
        o.select_set(True)
        stack.extend(o.children)
    bpy.context.view_layer.objects.active = root
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_yup=True)


def tris(root):
    t = L.tri_count(root) if root.type == "MESH" else 0
    return t + sum(tris(c) for c in root.children)


def main():
    sc = L.reset_scene()
    G = materials()
    roots, stats = {}, {}
    for key, fn in BUILDERS.items():
        coll = L.new_collection(key)
        root = fn(G, coll)
        roots[key] = root
        stats[key] = {"tris": tris(root), "length_m": round(root.dimensions.y, 3)}
        export(root, os.path.join(ROOT, "export", "godot", "weapons", f"{key}.glb"))
    coll = L.new_collection("carbine")
    roots["carbine"], _ = BC.build_carbine(G, coll)
    stats["carbine"] = {"tris": tris(roots["carbine"]), "length_m": round(roots["carbine"].dimensions.y, 3)}
    print("WEAPON_STATS", json.dumps(stats))
    with open(os.path.join(ROOT, "export", "weapons_stats.json"), "w") as fh:
        json.dump(stats, fh, indent=2)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(ROOT, "blender", "source", "weapons.blend"))

    # lineup: side profiles at the same scale, seen from the model's right, barrels pointing right
    L.setup_render(sc, 1800, 1500)
    order = ["carbine", "pistol", "arc", "marksman", "scatter", "rail", "orb"]
    rc = L.new_collection("Render")
    for i, k in enumerate(order):
        r = roots[k]
        col, row = i % 2, i // 2
        r.location = (0, -0.1 + col * 1.25 - 0.6, 1.25 - row * 0.55)
    roots["grenade_pulse"].location = (0, 0.55, -0.4)
    roots["grenade_frag"].location = (0, 0.8, -0.4)
    tgt = (0, 0.0, 0.45)
    L.area_light("Key", (-3, 1.5, 3.5), tgt, 380, 0xFFF1DD, 4, rc)
    L.area_light("Fill", (-3, -2.5, 0.5), tgt, 250, 0xC9D8FF, 4, rc)
    L.area_light("Rim", (2, 1, 2.5), tgt, 300, 0x9FE8FF, 3, rc)
    L.camera("Cam", (-6, 0.0, 0.45), (0, 0.0, 0.45), ortho=2.9, coll=rc)
    L.render(os.path.join(ROOT, "renders", "weapons_lineup.png"))
    # close 3/4 of the two new guns
    for k in order:
        roots[k].hide_render = True
        for c in roots[k].children_recursive:
            c.hide_render = True
    for g in ("grenade_pulse", "grenade_frag"):
        roots[g].hide_render = True
        for c in roots[g].children_recursive:
            c.hide_render = True
    for k, loc in (("marksman", (0, -0.2, 0.25)), ("orb", (0, 0.75, 0.2))):
        roots[k].location = loc
        roots[k].hide_render = False
        for c in roots[k].children_recursive:
            c.hide_render = False
    roots["grenade_pulse"].location = (0.3, 0.55, 0.0)
    for o in [roots["grenade_pulse"]] + list(roots["grenade_pulse"].children_recursive):
        o.hide_render = False
    cam = bpy.context.scene.camera
    cam.data.type = "PERSP"; cam.data.lens = 50
    cam.location = (-2.2, -1.0, 1.0); L.look_at(cam, (0, 0.05, 0.2))
    sc.render.resolution_x, sc.render.resolution_y = 1800, 1100
    L.render(os.path.join(ROOT, "renders", "weapons_new_34.png"))


if __name__ == "__main__":
    main()
