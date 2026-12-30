-- Checks shared/Smoke.luau (Kosmograd's engine test) without Studio: lune run tools/roblox/test_smoke.luau
local fs, luau, roblox = require("@lune/fs"), require("@lune/luau"), require("@lune/roblox")
local Vector3, Instance = roblox.Vector3, roblox.Instance
local S = 1 / 0.28
local game = Instance.new("DataModel")
local workspace = game:GetService("Workspace")
local env = { Vector3 = Vector3, Instance = Instance, workspace = workspace, script = { Parent = { Tuning = "Tuning" } },
	require = function() return { S = S } end }
local function load(path, e) return luau.load(fs.readFile(path), { debugName = path, environment = e or {} })() end
local Smoke = load("roblox/src/shared/Smoke.luau", env)
local map = load("roblox/src/shared/Maps/Kosmograd.luau")
local root = Instance.new("Folder")
root.Name = "ShocklineMap"
root.Parent = workspace
Smoke.build(map, root)
local cloud = root:FindFirstChild("Smoke")
local function is(got, want, what) assert(got == want, `{what}: got {got}, not {want}`) end

-- the cycle: siren at 77 s, smoke from 80 to 90. What it hides grows from the north end from 0.9 s in, and ends 1.25 s before it clears
for _, c in { { 0, "clear", 0 }, { 76.9, "clear", 0 }, { 77.1, "siren", 0 }, { 80.8, "smoke", 0 }, { 82.05, "smoke", 0.5 }, { 83.2, "smoke", 1 },
	{ 88.7, "smoke", 1 }, { 88.8, "smoke", 0 }, { 90.1, "clear", 0 }, { 167.5, "siren", 0 }, { 175, "smoke", 1 } } do
	Smoke.step(map, c[1])
	is(cloud:GetAttribute("State"), c[2], `state at {c[1]} s`)
	is(cloud:GetAttribute("Reach"), c[3], `reach at {c[1]} s`)
end

local function hides(ax, ay, az, bx, by, bz) return Smoke.hides(Vector3.new(ax, ay, az) * S, Vector3.new(bx, by, bz) * S) end
local cases = {
	{ "across the trench", true, -6, 1, 0, 6, 1, 0 }, { "across it, over the smoke", false, -6, 5, 0, 6, 5, 0 },
	{ "beside it", false, -6, 1, -8, -6, 1, 8 }, { "in from outside", true, -6, 1, 0, 0, 0, 0 }, { "out from inside", true, 0, 0, 0, 6, 1, 0 },
	{ "both in it, close", false, 0, 0, 0, 0, 0, 2 }, { "both in it, far", true, 0, 0, 0, 0, 0, 6 },
	{ "close, over its edge", false, -3.5, 1, 0, -2.5, 1, 0 }, { "stops short of it", false, -20, 1, 0, -4, 1, 0 },
}
for _, c in cases do is(hides(table.unpack(c, 3, 8)), c[2], c[1]) end
Smoke.step(map, 82.05) -- halfway down the trench
is(hides(-6, 1, -5, 6, 1, -5), true, "across the north half, halfway")
is(hides(-6, 1, 5, 6, 1, 5), false, "across the south half, halfway")
is(hides(0, 0, 12, 0, 0, 5), false, "both in the south half, halfway")
is(hides(0, 0, 12, 0, 0, -5), true, "into the north half, halfway")
Smoke.step(map, nil)
is(cloud:GetAttribute("State"), "clear", "state between matches")
for _, c in cases do is(hides(table.unpack(c, 3, 8)), false, c[1] .. ", once clear") end
Smoke.step({}, 85) -- a map without an engine
print("ok")
