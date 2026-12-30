"""Render the stand-in avatars that test_armor.py posed, to see the armor before it goes into Studio. Roblox's own
lighting looks different. Needs Blender's Python module (pip install bpy).
Usage: python3 tools/roblox/test_armor.py lune OUT && python3 tools/roblox/preview_armor.py OUT
"""
import json, math, os, sys

import bpy
import numpy as np
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from export_armor import HELMETS_GLB as HELMETS
from export_armor import OUT_GLB as ARMOR
from export_guns import OUT_GLB as GUNS
from export_map import read_glb
from export_spaceman import acc

OUT = sys.argv[1]
FLIP = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))  # Roblox Y up to Blender Z up
# skin, shirt, trousers: the kind of colours that fight with the trim
LOOKS = {"classic": ("f2c93a", "2a5cb8", "4a8f3a"), "tall": ("8d5a3b", "c23b3b", "2d2d38"), "slender": ("e8b998", "7a4bb0", "26304a"),
         "heavy": ("6b4430", "e0e0e0", "5a4632"), "tiny": ("f0c8a8", "f08a24", "3a6ea8"), "lanky": ("b98a62", "2f9a8a", "8a8a8a")}


def lin(c):
    return tuple(x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c)


def material(color, kind):
    key = f"{kind}_{'_'.join(f'{c:.3f}' for c in color)}"
    m = bpy.data.materials.get(key)
    if not m:
        m = bpy.data.materials.new(key)
        m.use_nodes = True
        b = m.node_tree.nodes["Principled BSDF"]
        b.inputs["Base Color"].default_value = (*lin(color), 1)
        b.inputs["Roughness"].default_value = 0.5
        if kind == "Neon":
            b.inputs["Emission Color"].default_value = (*lin(color), 1)
            b.inputs["Emission Strength"].default_value = 1.6
        elif kind == "Metal":
            b.inputs["Metallic"].default_value, b.inputs["Roughness"].default_value = 0.9, 0.35
    return m


def meshes():
    """Every piece as a mesh one unit big, centred, as Roblox treats a MeshPart."""
    out = {}
    for path in (ARMOR, HELMETS, GUNS):
        j, binc = read_glb(path)
        for m in j["meshes"]:
            prim = m["primitives"][0]
            P = acc(j, binc, prim["attributes"]["POSITION"]).astype(float)
            lo, hi = P.min(0), P.max(0)
            me = bpy.data.meshes.new(m["name"])
            me.from_pydata(((P - (lo + hi) / 2) / (hi - lo)).tolist(), [], acc(j, binc, prim["indices"]).reshape(-1, 3).tolist())
            me.shade_smooth()
            me.normals_split_custom_set_from_vertices(acc(j, binc, prim["attributes"]["NORMAL"]).tolist())
            out[m["name"]] = me
    return out


def place(coll, fig, at, turn, lib, bare=False):
    skin, shirt, legs = (tuple(int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)) for h in LOOKS[fig["shape"]])
    base = Matrix.Translation(at) @ Matrix.Rotation(turn, 4, "Z") @ FLIP
    for p in fig["parts"]:
        if p["kind"] == "Hitbox" or (p["hidden"] and not bare) or (bare and p["kind"] == "Armor"):
            continue
        c = p["cf"]
        M = Matrix(((c[3], c[4], c[5], c[0]), (c[6], c[7], c[8], c[1]), (c[9], c[10], c[11], c[2]), (0, 0, 0, 1)))
        M.translation *= 0.28
        size = Vector(p["size"])
        if p["kind"] == "body":
            bpy.ops.mesh.primitive_cube_add(size=1)
            ob = bpy.context.object
            ob.data.transform(Matrix.Diagonal((*size, 1)))
            bev = ob.modifiers.new("b", "BEVEL")
            bev.width, bev.segments = min(size) * 0.2, 3
            color = shirt if "UpperTorso" in p["name"] or "UpperArm" in p["name"] else legs if "Leg" in p["name"] or "LowerTorso" in p["name"] else skin
            ob.data.materials.append(material(color, "SmoothPlastic"))
            for f in ob.data.polygons:
                f.use_smooth = True
            ob.matrix_world = base @ M
        elif p["kind"] in ("block", "ball", "can"):  # a kill effect or a hat
            if p["kind"] == "ball":
                bpy.ops.mesh.primitive_uv_sphere_add(radius=0.5)
                bpy.ops.object.shade_smooth()
            elif p["kind"] == "can":  # lies along x, as in Roblox
                bpy.ops.mesh.primitive_cylinder_add(radius=0.5, depth=1, vertices=48, rotation=(0, math.pi / 2, 0))
                bpy.ops.object.transform_apply(rotation=True)
            else:
                bpy.ops.mesh.primitive_cube_add(size=1)
            ob = bpy.context.object
            ob.data.materials.append(material(p["color"], p["material"]))
            ob.matrix_world = base @ M @ Matrix.Diagonal((*size, 1))
        else:
            name = p["name"] if p["kind"] == "Armor" else f"{fig['gun']}__{p['name']}"
            me = lib[name].copy()
            me.materials.append(material(p["color"], p["material"]))
            ob = bpy.data.objects.new(name, me)
            coll.objects.link(ob)
            ob.matrix_world = base @ M @ Matrix.Diagonal((*size, 1))


def shot(name, figs, eye, target, lens, size, bare=False, bg=(0.35, 0.38, 0.45)):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    lib = meshes()
    for fig, at, turn in figs:
        place(sc.collection, fig, at, turn, lib, bare)
    bpy.ops.mesh.primitive_plane_add(size=200)
    bpy.context.object.data.materials.append(material((0.55, 0.55, 0.6), "SmoothPlastic"))
    w = bpy.data.worlds.new("w"); w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (*bg, 1)
    sc.world = w
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy, sun.data.angle, sun.rotation_euler = 3, 0.1, (0.7, 0.35, 0.4)
    sc.collection.objects.link(sun)
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    cam.data.lens, cam.location = lens, eye
    cam.rotation_euler = (Vector(target) - Vector(eye)).to_track_quat("-Z", "Y").to_euler()
    sc.collection.objects.link(cam)
    sc.camera = cam
    sc.render.engine, sc.cycles.samples, sc.cycles.use_denoising = "CYCLES", 24, True
    sc.cycles.max_bounces = 3
    sc.view_settings.view_transform = "Standard"
    sc.render.resolution_x, sc.render.resolution_y = size
    sc.render.image_settings.file_format, sc.render.image_settings.quality = "JPEG", 90
    sc.render.filepath = os.path.join(OUT, name + ".jpg")
    bpy.ops.render.render(write_still=True)


def main():
    scene = json.load(open(os.path.join(OUT, "scene.json")))
    get = lambda shape, gun, pose: next(f for f in scene if (f["shape"], f["gun"], f["pose"]) == (shape, gun, pose))
    shapes = list(dict.fromkeys(f["shape"] for f in scene))
    want = sys.argv[2:] or ["shapes", "backs", "poses", "weapons", "far", "helmets", "hats", "trims", "emotes", "kills"]
    # the models face -Z in Roblox, which is +Y in Blender; the camera looks along +Y, so turn them round
    row = lambda turn: [(get(s, "carbine" if i % 2 == 0 else "pistol", "aim"), ((i - 2.5) * 1.55, 0, 0), turn) for i, s in enumerate(shapes)]
    if "shapes" in want:
        shot("shapes", row(math.pi - 0.45), (0, -11, 2.0), (0, 0, 0.92), 42, (1800, 640))
    if "backs" in want:
        shot("backs", row(-0.4), (0, -11, 2.0), (0, 0, 0.92), 42, (1800, 640))
    if "poses" in want:
        figs = [(get(s, g, p), ((k - 2.5) * 1.6, r * 3.2, 0), (0.6 if p in ("hurt", "broken") else math.pi / 2 + 0.75)) for r, (s, g) in enumerate((("classic", "carbine"), ("tall", "pistol")))
                for k, p in enumerate(("aim", "down", "mag", "strike", "hurt", "broken"))]
        shot("poses", figs, (0, -13, 5.2), (0, 1.4, 0.7), 42, (1800, 1000))
    if "weapons" in want:
        figs = [(get("classic", g, p), ((k % 4 - 1.5) * 1.9, -(k // 4) * 2.6, 0), math.pi / 2 + 0.75) for k, (g, p) in enumerate((
            ("rail", "aim"), ("scatter", "aim"), ("rocket", "aim"), ("orb", "aim"), ("carbine", "throw"), ("carbine", "thrown"), ("blade", "aim"), ("blade", "slash"),
            ("arc", "aim"), ("marksman", "aim"), ("saucer", "aim"), ("chill", "aim")))]
        shot("weapons", figs, (0, -15.5, 5.6), (0, -2.4, 0.8), 42, (1800, 1300))
    if "far" in want:  # the browser game's 78 degree view, 25 m away on a 1080p screen, cropped
        shot("far", [(f, (x * 1.2, 0, 0), t) for (f, (x, _, _), t) in row(math.pi - 0.45)], (0, -25, 1.62), (0, 0, 1.0), 25, (960, 300))

    items = lambda *ids: [(get(("classic", "tall")[i % 2], "none", id), ((i - (len(ids) - 1) / 2) * 1.5, 0, 0), math.pi - 0.45) for i, id in enumerate(ids)]
    if "helmets" in want:
        figs = [(f, (x * 0.62, 0, 0), t) for f, (x, _, _), t in items("helmet_mast", "helmet_bulwark", "helmet_hare")]
        shot("helmets", figs, (0, -6, 1.75), (0, 0, 1.55), 62, (1500, 800))
    if "hats" in want:
        for hat in ("hat_propeller", "hat_flowers", "hat_rain"):
            on = items(*(f"{h}+{hat}" for h in ("helmet_night", "helmet_dome", "helmet_porthole", "helmet_mast", "helmet_bulwark", "helmet_hare")))
            shot(hat, [(f, (x * 0.62, 0, 0), t) for f, (x, _, _), t in on], (0, -11, 2.1), (0, 0, 1.75), 62, (1800, 520))
    if "trims" in want:
        shot("trims", items("trim_rose", "trim_midnight", "trim_starter"), (0, -9, 1.7), (0, 0, 0.92), 50, (1500, 900))
    for id in ("emote_starter", "emote_robot", "emote_dance", "emote_wave"):
        if "emotes" in want or id in want:
            shot(id, [(get("classic", "none", f"{id}_{k}"), ((k - 2.5) * 1.75, 0, 0), math.pi - 0.3) for k in range(6)], (0, -13, 2.2), (0, 0, 1.1), 42, (1800, 520))
    if "kills" in want:
        figs = [(get("classic", "none", id), ((i - 1) * 2.6, 0, 1.3), 0) for i, id in enumerate(("kill_confetti", "kill_bubbles", "kill_sparkle"))]
        shot("kills", figs, (0, -12, 1.8), (0, 0, 1.3), 50, (1800, 700), bg=(0.12, 0.12, 0.2))


main()
