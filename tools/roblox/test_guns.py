"""Check roblox/src/shared/Weapons/Guns.luau without Studio: fake what Studio's importer does to shockline_guns.glb (its own
scale, a quarter turn, colours lost) and make sure the guns come out right.
Needs lune (https://github.com/lune-org/lune) for Roblox's CFrame maths and instances.
Usage: python3 tools/roblox/test_guns.py [path to lune]
"""
import json, os, subprocess, sys, tempfile

from export_guns import OUT_GLB, ROOT
from export_map import read_glb

LUAU = r'''
local roblox, fs, serde = require("@lune/roblox"), require("@lune/fs"), require("@lune/serde")
local luau, process = require("@lune/luau"), require("@lune/process")
local root, data = process.args[1], serde.decode("json", fs.readFile(process.args[2]))
local Vector3, CFrame, Instance, Enum, Color3 = roblox.Vector3, roblox.CFrame, roblox.Instance, roblox.Enum, roblox.Color3
local CF = setmetatable({ identity = CFrame.new() }, { __index = CFrame })
local V3 = setmetatable({ zero = Vector3.new() }, { __index = Vector3 })
local function load(path, env)
	env.Vector3, env.CFrame, env.Instance, env.Enum, env.Color3 = V3, CF, Instance, Enum, Color3
	return luau.load(fs.readFile(root .. path), { debugName = path, environment = env })()
end
local RIG = load("/roblox/src/shared/Weapons/GunRig.luau", {})
local S = 1 / 0.28

local function run(scale, quarter, baked, drop)
	local game = Instance.new("DataModel")
	local ws = game:GetService("Workspace")
	local warned = {}
	local Guns = load("/roblox/src/shared/Weapons/Guns.luau", {
		game = game, workspace = ws, warn = function(m) table.insert(warned, m) end,
		script = { Parent = { GunRig = "rig", Parent = { Tuning = "tuning" } } },
		require = function(w) return if w == "rig" then RIG else { S = S } end,
	})
	local import = Instance.new("Model")
	import.Name = "shockline_guns"
	import.Parent = ws
	local turn = CFrame.new(5, 3, -8) * CFrame.Angles(0, quarter * math.pi / 2, 0)
	for _, m in data do
		if m.name == drop then continue end
		local p = Instance.new("MeshPart")
		p.Name = m.name
		local size = Vector3.new(m.size[1], m.size[2], m.size[3]) * scale
		local at = turn * (Vector3.new(m.center[1], m.center[2], m.center[3]) * scale)
		-- the turn can sit in the part's CFrame, or be baked into the mesh itself
		p.CFrame = if baked then CFrame.new(at.X, at.Y, at.Z) else CFrame.new(at.X, at.Y, at.Z) * turn.Rotation
		p.Size = if baked and quarter % 2 == 1 then Vector3.new(size.Z, size.Y, size.X) else size
		p.Parent = import
	end
	local ok = Guns.install()
	return ok, game, warned
end

local worst, count = 0, 0
for _, scale in { 1, 3.5714, 0.1 } do
	for quarter = 0, 3 do
		for _, baked in { true, false } do
			local ok, game, warned = run(scale, quarter, baked, nil)
			assert(ok, "install failed: " .. tostring(warned[1]))
			local models = game:GetService("ReplicatedStorage"):FindFirstChild("ShocklineModels")
			for id, g in RIG.guns do
				local model = models:FindFirstChild(id)
				assert(model.PrimaryPart.Name == "Grip")
				if g.points.Muzzle then -- grenades have none
					local muzzle = model.PrimaryPart:FindFirstChild("Muzzle").CFrame.Position
					assert(math.abs(muzzle.Z - g.points.Muzzle[3] * S) < 1e-3 and muzzle.Z < 0, "muzzle is off")
				end
				for _, m in data do
					if string.split(m.name, "__")[1] ~= id then continue end
					local p = model:FindFirstChild(string.sub(m.name, #id + 3))
					local want = Vector3.new(m.center[1] - g.layout, m.center[2], m.center[3]) * S
					-- The piece's box in gun space after its own rotation: catches a wrong turn even when centres match.
					local r = p.CFrame.Rotation
					local box = r * Vector3.new(p.Size.X, 0, 0) + r * Vector3.new(0, p.Size.Y, 0) + r * Vector3.new(0, 0, p.Size.Z)
					local wantBox = Vector3.new(m.size[1], m.size[2], m.size[3]) * S
					box = Vector3.new(math.abs(box.X), math.abs(box.Y), math.abs(box.Z))
					worst = math.max(worst, (p.CFrame.Position - want).Magnitude / S, (box - wantBox).Magnitude / S)
					-- Which way the mesh itself faces: the part's rotation on top of any baked turn must cancel out.
					local facing = r * (if baked then CFrame.Angles(0, quarter * math.pi / 2, 0) else CFrame.new())
					assert((facing.LookVector - Vector3.new(0, 0, -1)).Magnitude < 1e-3, m.name .. " faces the wrong way")
					local c = RIG.paints[p:GetAttribute("Mat")].color
					assert(p.Color == Color3.fromRGB(c[1], c[2], c[3]), m.name .. " has the wrong colour")
					count += 1
				end
			end
		end
	end
end
assert(worst < 0.0005, `pieces are up to {worst} m off`)
local ok, game, warned = run(1, 2, false, "pistol__Slide__GunCeramic")
local models = game:GetService("ReplicatedStorage"):FindFirstChild("ShocklineModels")
assert(ok and #warned == 1, "a missing piece should be reported")
assert(models:FindFirstChild("carbine") and not models:FindFirstChild("pistol"), "only the gun it belongs to is left out")
print(`ok: {count} pieces checked over 24 import variations, worst error {string.format("%.6f", worst)} m; a gun with a missing piece is reported and left out`)
'''


def main():
    lune = sys.argv[1] if len(sys.argv) > 1 else "lune"
    j, _ = read_glb(OUT_GLB)
    pieces = []
    for m in j["meshes"]:
        a = j["accessors"][m["primitives"][0]["attributes"]["POSITION"]]
        pieces.append({"name": m["name"], "center": [(x + y) / 2 for x, y in zip(a["min"], a["max"])],
                       "size": [y - x for x, y in zip(a["min"], a["max"])]})
    with tempfile.TemporaryDirectory() as d:
        script, data = os.path.join(d, "test.luau"), os.path.join(d, "pieces.json")
        open(script, "w").write(LUAU)
        json.dump(pieces, open(data, "w"))
        sys.exit(subprocess.run([lune, "run", script, ROOT, data]).returncode)


if __name__ == "__main__":
    main()
