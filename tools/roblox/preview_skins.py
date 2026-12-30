"""Render the gun skins side by side, from the exported meshes and the colours in Cosmetics.luau. Roblox's own lighting looks
different. Needs lune, Blender's Python module (pip install bpy) and Pillow.
Usage: python3 tools/roblox/preview_skins.py LUNE OUT.jpg ITEM[,ITEM...] [COLUMNS] [WIDTH] [VIEW] [STEP]
  VIEW is side (the default), left or first (first person). STEP moves an animated pattern on by that many colours.
"""
import json, math, os, subprocess, sys, tempfile

import bpy
import numpy as np
from mathutils import Euler, Matrix, Vector
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from export_guns import OUT_GLB as GUNS, ROOT
from export_map import read_glb
from export_skins import OUT_GLB as SKINS
from export_spaceman import acc

LUAU = r'''
local fs, luau, serde = require("@lune/fs"), require("@lune/luau"), require("@lune/serde")
local root = require("@lune/process").args[1] .. "/roblox/src/shared/"
local function load(path)
	return luau.load(fs.readFile(root .. path), { environment = setmetatable({ game = { GetService = function() end } }, { __index = getfenv() }) })()
end
print(serde.encode("json", { items = load("Cosmetics.luau").items, guns = load("Weapons/GunRig.luau"), skins = load("Weapons/SkinRig.luau") }))
'''


def lin(c):
    return tuple(x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c)


def material(c):
    m = bpy.data.materials.new("m"); m.use_nodes = True
    n = m.node_tree.nodes["Principled BSDF"]
    col = (*lin([v / 255 for v in c["color"]]), 1)
    n.inputs["Base Color"].default_value = col
    n.inputs["Roughness"].default_value = 0.3 if c.get("metal") else 0.42
    n.inputs["Metallic"].default_value = 0.85 if c.get("metal") else 0
    if c.get("neon"):
        n.inputs["Emission Color"].default_value, n.inputs["Emission Strength"].default_value = col, 1.0
    return m


def main():
    lune, out, items = sys.argv[1], sys.argv[2], sys.argv[3].split(",")
    columns, width = (int(sys.argv[i]) if len(sys.argv) > i else d for i, d in ((4, 3), (5, 640)))
    view, step = sys.argv[6] if len(sys.argv) > 6 else "side", int(sys.argv[7]) if len(sys.argv) > 7 else 0
    height = width * 9 // 16
    with tempfile.NamedTemporaryFile("w", suffix=".luau") as f:
        f.write(LUAU); f.flush()
        data = json.loads(subprocess.run([lune, "run", f.name, ROOT], check=True, capture_output=True, text=True).stdout)
    files = [read_glb(p) for p in (GUNS, SKINS)]
    shots = []
    for item in items:
        look = data["items"][item]
        gun = look["slot"]
        rig = data["guns"]["guns"][gun]
        bpy.ops.wm.read_factory_settings(use_empty=True)
        sc = bpy.context.scene
        place = Matrix.Identity(4)
        if view == "first":
            place = Matrix.Translation(rig["view"])
            if "turn" in rig:
                place = place @ Euler([math.radians(a) for a in rig["turn"]], "XYZ").to_matrix().to_4x4()
        lo, hi = np.full(3, 9.0), np.full(3, -9.0)
        for (j, binc), owner, layout in zip(files, (gun, item), (rig["layout"], data["skins"].get(item, {}).get("layout", 0))):
            for m in j["meshes"]:
                who, piece, mat = m["name"].split("__")
                if who != owner or (piece.startswith("Hand") and view != "first"):
                    continue
                if owner == item:
                    if look.get("cycle"):
                        coat = look["cycle"][(ord(mat) - 65 + step) % len(look["cycle"])]
                    else:
                        coat = look["pattern"][mat]
                else:
                    coat = look["paints"].get(mat) or data["guns"]["paints"][mat]
                prim = m["primitives"][0]
                P = acc(j, binc, prim["attributes"]["POSITION"]).astype(float) - [layout, 0, 0]
                me = bpy.data.meshes.new(m["name"])
                me.from_pydata(P.tolist(), [], acc(j, binc, prim["indices"]).reshape(-1, 3).tolist())
                me.shade_smooth()
                if owner != item:
                    me.normals_split_custom_set_from_vertices(acc(j, binc, prim["attributes"]["NORMAL"]).tolist())
                me.materials.append(material(coat))
                ob = bpy.data.objects.new(m["name"], me)
                ob.matrix_world = place
                sc.collection.objects.link(ob)
                lo, hi = np.minimum(lo, P.min(0)), np.maximum(hi, P.max(0))
        w = bpy.data.worlds.new("w"); w.use_nodes = True
        w.node_tree.nodes["Background"].inputs[0].default_value = (0.36, 0.42, 0.52, 1)
        sc.world = w
        for energy, turn in ((2.6, (-0.9, 0.5, 0.2)), (1.0, (-0.5, -0.9, 0))):
            sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
            sun.data.energy, sun.data.angle, sun.rotation_euler = energy, 0.3, turn  # the scene keeps Roblox's Y up
            sc.collection.objects.link(sun)
        cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
        cam.data.clip_start = 0.02
        sc.collection.objects.link(cam)
        sc.camera = cam
        if view == "first":
            cam.data.sensor_fit, cam.data.angle = "VERTICAL", math.radians(70)
        else:
            cam.data.angle = math.radians(24)
            middle = Vector((lo + hi) / 2)
            away = Vector((-1 if view == "left" else 1, 0.42, -0.42)).normalized()
            size = max(hi[2] - lo[2], (hi[1] - lo[1]) * 16 / 9)
            back = away
            right = Vector((0, 1, 0)).cross(back).normalized()
            up = back.cross(right)
            cam.matrix_world = Matrix.Translation(middle + away * size * 2.55) @ Matrix((right, up, back)).transposed().to_4x4()
        sc.render.engine, sc.cycles.samples, sc.cycles.use_denoising, sc.cycles.max_bounces = "CYCLES", 16, True, 3
        sc.view_settings.view_transform = "Standard"
        sc.render.resolution_x, sc.render.resolution_y = width, height
        sc.render.image_settings.file_format = "PNG"
        with tempfile.TemporaryDirectory() as d:
            sc.render.filepath = os.path.join(d, "a.png")
            bpy.ops.render.render(write_still=True)
            shots.append(Image.open(sc.render.filepath).convert("RGB"))
    sheet = Image.new("RGB", (width * min(columns, len(shots)), height * math.ceil(len(shots) / columns)))
    for i, s in enumerate(shots):
        sheet.paste(s, (width * (i % columns), height * (i // columns)))
    sheet.save(out, quality=90)


main()
