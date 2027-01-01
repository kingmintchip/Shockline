-- Checks shared/Goo.luau (Whirligig Works' flooding vat) without Studio: lune run tools/roblox/test_goo.luau
local fs, luau, roblox = require("@lune/fs"), require("@lune/luau"), require("@lune/roblox")
local Vector3, Instance = roblox.Vector3, roblox.Instance
local S = 1 / 0.28
local workspace = Instance.new("DataModel"):GetService("Workspace")
local clock = 1000
roblox.implementMethod("Workspace", "GetServerTimeNow", function() return clock end)
local env = { Vector3 = Vector3, Instance = Instance, workspace = workspace, script = { Parent = { Tuning = "Tuning" } },
	require = function() return { S = S } end }
local function load(path, e) return luau.load(fs.readFile(path), { debugName = path, environment = e or {} })() end
local Goo = load("roblox/src/shared/Goo.luau", env)
local MAP = load("roblox/src/shared/Maps/WhirligigWorks.luau")
local root = Instance.new("Folder")
root.Name = "ShocklineMap"
root.Parent = workspace

local char = Instance.new("Model")
local body = Instance.new("Part")
body.Name, body.Size, body.Parent = "HumanoidRootPart", Vector3.new(2, 2, 1), char
local hum = Instance.new("Humanoid")
hum.HipHeight, hum.Parent = 2, char
local function stand(x, y, z) body.Position = Vector3.new(x, y, z) * S + Vector3.new(0, 3, 0) end -- feet there, in metres
local function at(t) clock = 1000 + t; Goo.step(MAP, t) end

stand(0, -2.5, 0)
assert(Goo.pace(hum) == 1 and not Goo.danger(), "a map without goo")
Goo.build(MAP, root)
Goo.step(MAP, nil)
clock = 1045
assert(Goo.pace(hum) == 1 and Goo.burn(hum) == 0 and not Goo.danger(), "dry between matches")

-- { seconds, state, how full }
for _, c in { { 0, "dry", 0 }, { 34.9, "dry", 0 }, { 35.1, "klaxon", 0 }, { 38.8, "goo", 0.5 }, { 42, "goo", 1 }, { 49.3, "goo", 0.5 }, { 50.1, "dry", 0 }, { 92, "goo", 1 } } do
	local state, full = Goo.at(MAP.goo, c[1])
	assert(state == c[2] and math.abs(full - c[3]) < 0.01, `{c[1]} s: {state}, {full}`)
end
-- { where, x, y, z, seconds, burns }
for _, c in { { "vat floor, dry", 0, -2.5, 0, 20, false }, { "vat floor, klaxon", 0, -2.5, 0, 36, false }, { "vat floor, flooded", 0, -2.5, 0, 42, true },
	{ "a little under the floor", 0, -2.6, 0, 42, true }, { "jumping, still in it", 0, -1, 0, 42, true }, { "jumping clear", 0, -0.6, 0, 42, false },
	{ "half full, over it", 0, -1.4, 0, 38.8, false }, { "in the corner", 6.9, -2.5, -4.9, 42, true }, { "on the ramp", -8, -2, 2.75, 42, false },
	{ "on the rim", 4, 3, -6.75, 42, false }, { "factory floor", 0, 0, 9, 42, false } } do
	at(c[5])
	stand(c[2], c[3], c[4])
	assert(Goo.burn(hum) == (if c[6] then 32 else 0), `{c[1]}: burns {Goo.burn(hum)}`)
	assert(Goo.pace(hum) == (if c[6] then 0.55 else 1), `{c[1]}: pace {Goo.pace(hum)}`)
end

-- bots: shun the vat from the klaxon on, and leave by the nearest way
at(20)
local v = Goo.version
stand(0, -2.5, 0)
assert(next(Goo.costs) == nil and Goo.wayOut(hum) == nil, "nothing to fear yet")
at(36)
assert(Goo.version == v + 1 and Goo.costs.Vat > 1, "shuns the vat")
local function near(got, x, z) return got and (got - Vector3.new(x, 0, z).Unit).Magnitude < 0.01 end
stand(-5, -2.5, 0)
assert(near(Goo.wayOut(hum), -1.6, 2.75), "to the west ramp")
stand(-6.5, -2.5, 2.75)
assert(near(Goo.wayOut(hum), -1, 0), "up the west ramp")
stand(3, -2.5, 1)
assert(near(Goo.wayOut(hum), 0, 1), "to the south pad")
stand(-9, -1, 2.75)
assert(Goo.wayOut(hum) == nil, "out already")
at(51)
assert(Goo.version == v + 2 and next(Goo.costs) == nil, "drained")
print("ok")
