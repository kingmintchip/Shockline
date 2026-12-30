"""Render the first-person guns as ViewModel.luau poses them, frame by frame, to check hands and animations before Studio.
Runs the real GunAnim.luau in lune. Roblox's own lighting looks different. Needs lune and Blender's Python module
(pip install bpy) and Pillow.
Usage: python3 tools/roblox/preview_guns.py LUNE OUT.jpg GUN MOVE [TIMES] [WIDTH]
  MOVE is rest, reload, fire, melee, throw, slash or backslash. TIMES are fractions of the move, such as 0,0.25,0.5.
  WIDTH is the width of each frame in pixels, 640 if left out.
"""
import json, math, os, subprocess, sys, tempfile

import bpy
from mathutils import Matrix
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from export_guns import OUT_GLB, ROOT
from export_map import paint, read_glb
from export_spaceman import acc

LUAU = r'''
local roblox, fs, serde = require("@lune/roblox"), require("@lune/fs"), require("@lune/serde")
local luau, process = require("@lune/luau"), require("@lune/process")
local root, gun, move = process.args[1], process.args[2], process.args[3]
local CFrame, Vector3 = roblox.CFrame, roblox.Vector3
local CF = setmetatable({ identity = CFrame.new() }, { __index = CFrame })
local function load(path, env)
	env.CFrame, env.Vector3 = CF, Vector3
	return luau.load(fs.readFile(root .. path), { debugName = path, environment = env })()
end
local RIG = load("/roblox/src/shared/Weapons/GunRig.luau", {}).guns[gun]
local Anim = load("/roblox/src/client/GunAnim.luau", { require = function() return { S = 1 } end,
	game = { GetService = function() return { WaitForChild = function() return {} end } end } })
local out = {}
for _, word in string.split(process.args[4], ",") do
	local t = tonumber(word)
	local place = CFrame.new(RIG.view[1], RIG.view[2], RIG.view[3])
	local pose, hide = {}, {}
	if move == "reload" then
		pose = Anim.reload(gun, t)
		for piece, from in Anim.loads do hide[piece] = t < from end
	elseif move == "fire" then pose = Anim.fire(gun, t)
	elseif move == "melee" then pose = Anim.melee(gun, t)
	elseif move == "throw" then pose = Anim.throw(t)
	elseif move == "slash" then place *= Anim.slash(t * Anim.slashTime, 1)
	elseif move == "backslash" then place *= Anim.slash(t * Anim.slashTime, -1) end
	place *= pose.Gun or CFrame.new()
	if RIG.turn then place *= CFrame.Angles(math.rad(RIG.turn[1]), math.rad(RIG.turn[2]), math.rad(RIG.turn[3])) end
	local pieces = {}
	for _, p in RIG.pieces do
		pieces[p.piece] = { cf = { (place * (pose[p.piece] or CFrame.new())):GetComponents() }, hidden = hide[p.piece] or false }
	end
	table.insert(out, pieces)
end
print(serde.encode("json", { layout = RIG.layout, frames = out }))
'''


def lin(c):
    return tuple((x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4) for x in c)


def main():
    lune, out, gun, move = sys.argv[1:5]
    times = sys.argv[5] if len(sys.argv) > 5 else "0"
    width = int(sys.argv[6]) if len(sys.argv) > 6 else 640
    height = width * 9 // 16
    with tempfile.NamedTemporaryFile("w", suffix=".luau") as f:
        f.write(LUAU); f.flush()
        data = json.loads(subprocess.run([lune, "run", f.name, ROOT, gun, move, times], check=True, capture_output=True, text=True).stdout)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    j, binc = read_glb(OUT_GLB)
    parts = []
    for m in j["meshes"]:
        owner, piece, mat = m["name"].split("__")
        if owner != gun:
            continue
        prim = m["primitives"][0]
        P = acc(j, binc, prim["attributes"]["POSITION"]).astype(float) - [data["layout"], 0, 0]
        me = bpy.data.meshes.new(m["name"])
        me.from_pydata(P.tolist(), [], acc(j, binc, prim["indices"]).reshape(-1, 3).tolist())
        me.shade_smooth()
        me.normals_split_custom_set_from_vertices(acc(j, binc, prim["attributes"]["NORMAL"]).tolist())
        look = paint(j["materials"][prim["material"]])
        b = bpy.data.materials.new(mat); b.use_nodes = True
        n = b.node_tree.nodes["Principled BSDF"]
        col = (*lin([c / 255 for c in look["color"]]), 1)
        n.inputs["Base Color"].default_value, n.inputs["Roughness"].default_value = col, 0.45
        n.inputs["Alpha"].default_value = look.get("alpha", 1)
        if look["neon"]:
            n.inputs["Emission Color"].default_value, n.inputs["Emission Strength"].default_value = col, 1.0
        me.materials.append(b)
        ob = bpy.data.objects.new(m["name"], me)
        sc.collection.objects.link(ob)
        parts.append((ob, piece))
    w = bpy.data.worlds.new("w"); w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (0.42, 0.5, 0.62, 1)
    sc.world = w
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy, sun.rotation_euler = 2.5, (-0.9, 0.4, 0.2)  # the scene keeps Roblox's Y up
    sc.collection.objects.link(sun)
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    cam.data.sensor_fit, cam.data.angle, cam.data.clip_start = "VERTICAL", math.radians(78), 0.03
    sc.collection.objects.link(cam)  # a Blender camera already looks down -Z with +Y up, as Roblox's does
    sc.camera = cam
    sc.render.engine, sc.cycles.samples, sc.cycles.use_denoising, sc.cycles.max_bounces = "CYCLES", 12, True, 3
    sc.view_settings.view_transform = "Standard"
    sc.render.resolution_x, sc.render.resolution_y = width, height
    sc.render.image_settings.file_format = "PNG"
    shots = []
    with tempfile.TemporaryDirectory() as d:
        for i, frame in enumerate(data["frames"]):
            for ob, piece in parts:
                c = frame[piece]["cf"]
                ob.matrix_world = Matrix(((c[3], c[4], c[5], c[0]), (c[6], c[7], c[8], c[1]), (c[9], c[10], c[11], c[2]), (0, 0, 0, 1)))
                ob.hide_render = frame[piece]["hidden"]
            sc.render.filepath = os.path.join(d, f"{i}.png")
            bpy.ops.render.render(write_still=True)
            shots.append(Image.open(sc.render.filepath).convert("RGB"))
    wide = min(3, len(shots))
    sheet = Image.new("RGB", (width * wide, height * math.ceil(len(shots) / wide)))
    for i, s in enumerate(shots):
        sheet.paste(s, (width * (i % wide), height * (i // wide)))
    sheet.save(out, quality=88)


main()
