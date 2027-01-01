-- Checks shared/Water.luau (Coralline's flooded pit and Cistern's channel) without Studio: lune run tools/roblox/test_water.luau
local fs, luau, roblox = require("@lune/fs"), require("@lune/luau"), require("@lune/roblox")
local Vector3, Instance = roblox.Vector3, roblox.Instance
local S = 1 / 0.28
local workspace = Instance.new("DataModel"):GetService("Workspace")
local env = { Vector3 = Vector3, Instance = Instance, workspace = workspace, script = { Parent = { Tuning = "Tuning" } },
	require = function() return { S = S } end }
local function load(path, e) return luau.load(fs.readFile(path), { debugName = path, environment = e or {} })() end
local Water = load("roblox/src/shared/Water.luau", env)
local root = Instance.new("Folder")
root.Name = "ShocklineMap"
root.Parent = workspace

local char = Instance.new("Model")
local body = Instance.new("Part")
body.Name, body.Size, body.Parent = "HumanoidRootPart", Vector3.new(2, 2, 1), char
local hum = Instance.new("Humanoid")
hum.HipHeight, hum.Parent = 2, char
local function stand(x, y, z) body.Position = Vector3.new(x, y, z) * S + Vector3.new(0, 3, 0) end -- feet there, in metres

stand(0, -1, 5)
assert(Water.pace(hum) == 1, "a map without water")
Water.build(load("roblox/src/shared/Maps/Coralline.luau"), root)
for _, c in { { "on the pit's floor", 0, -1, 5, 0.5 }, { "a little under it", 0, -1.1, 5, 0.5 }, { "jumping out", 0, 0, 5, 1 },
	{ "on the ring floor", 0, 0, 8, 1 }, { "on the tower", 0, 2.5, 0, 1 }, { "in its corner", 6.9, -1, -6.9, 0.5 }, { "beside it", 7.1, -1, 0, 1 } } do
	stand(c[2], c[3], c[4])
	assert(Water.pace(hum) == c[5], `{c[1]}: pace {Water.pace(hum)}`)
	assert(Water.muffles(hum) == (c[5] < 1), `{c[1]}: muffled`)
end
stand(6, -1, 0)
assert(Water.wayOut(hum) == Vector3.new(1, 0, 0), "way out east")
stand(1, -1, -5)
assert(Water.wayOut(hum) == Vector3.new(0, 0, -1), "way out north")
stand(0, 0, 9)
assert(Water.wayOut(hum) == nil, "nowhere to leave")

root:FindFirstChild("Water"):Destroy()
Water.build(load("roblox/src/shared/Maps/Cistern.luau"), root)
for _, c in { { "in the channel", 0, -1.2, 7, 0.65 }, { "at its end", 4, -1.2, 22, 0.65 }, { "on a bridge", 0, 0, 12, 1 }, { "beside it", 6, 0, 7, 1 } } do
	stand(c[2], c[3], c[4])
	assert(Water.pace(hum) == c[5], `{c[1]}: pace {Water.pace(hum)}`)
	assert(not Water.muffles(hum), `{c[1]}: not muffled`)
end
stand(-1, -1.2, 22)
assert(Water.wayOut(hum) == Vector3.new(-1, 0, 0), "out by the side, not into the end wall")
print("ok")
