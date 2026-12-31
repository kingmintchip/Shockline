-- Checks shared/Shutters.luau (Palmside's shop grates) without Studio: lune run tools/roblox/test_shutters.luau
local fs, luau, roblox = require("@lune/fs"), require("@lune/luau"), require("@lune/roblox")
local Instance = roblox.Instance
local S = 1 / 0.28
local game = Instance.new("DataModel")
local workspace = game:GetService("Workspace")
local inDoor = {} -- the doorways someone stands in
roblox.implementMethod("Workspace", "GetPartBoundsInBox", function(_, cf) return if inDoor[cf.Position.X] then { true } else {} end)
roblox.implementMethod("CollectionService", "GetTagged", function() return {} end)
local env = { Vector3 = roblox.Vector3, CFrame = roblox.CFrame, Instance = Instance, Color3 = roblox.Color3, Enum = roblox.Enum, workspace = workspace, game = game,
	OverlapParams = { new = function() return {} end }, script = { Parent = { Tuning = "Tuning" } }, require = function() return { S = S } end }
local function load(path, e) return luau.load(fs.readFile(path), { debugName = path, environment = e or {} })() end
local Shutters = load("roblox/src/shared/Shutters.luau", env)
local map = load("roblox/src/shared/Maps/PalmsideGalleria.luau")
local root = Instance.new("Folder")
root.Name = "ShocklineMap"
root.Parent = workspace
Shutters.build(map, root)
local folder = root:FindFirstChild("Shutters")
local function is(got, want, what) assert(got == want, `{what}: got {got}, not {want}`) end
local function down(k)
	local n = 0
	for _, g in folder:GetChildren() do
		if g:GetAttribute("Set") == k and g.CanCollide then n += 1 end
	end
	return n
end
is(#map.shutters.list, 16, "grates")
is(down(0), 0, "set 0 down as built")
is(down(1), 8, "set 1 down as built")

-- seconds, set that is up, warning, how many of set 0 and 1 stop bodies, whether bots plan through set 0 and 1
local inf = math.huge
for _, c in { { 0, 0, false, 0, 8, nil, inf }, { 40, 0, false, 0, 8, nil, inf }, { 42.6, 0, true, 0, 8, inf, inf }, { 45, 1, false, 0, 8, inf, nil },
	{ 46.4, 1, false, 0, 8, inf, nil }, { 46.6, 1, false, 8, 0, inf, nil }, { 87.5, 1, true, 8, 0, inf, inf }, { 91, 0, false, 8, 0, nil, inf },
	{ 91.6, 0, false, 0, 8, nil, inf }, { 0, 0, false, 0, 8, nil, inf } } do
	Shutters.step(map, c[1])
	is(folder:GetAttribute("Up"), c[2], `up at {c[1]} s`)
	is(folder:GetAttribute("Warn"), c[3], `warning at {c[1]} s`)
	is(down(0), c[4], `set 0 down at {c[1]} s`)
	is(down(1), c[5], `set 1 down at {c[1]} s`)
	-- while both sets are down for a moment, or about to be, the bots wait for neither: every shop has a way out next door
	if c[1] ~= 45 and c[1] ~= 46.4 and c[1] ~= 91 then is(Shutters.costs.Gate0, c[6], `way 0 at {c[1]} s`) is(Shutters.costs.Gate1, c[7], `way 1 at {c[1]} s`) end
end

local before = Shutters.version
Shutters.step(map, 1)
is(Shutters.version, before, "nothing changed, so bots keep their way")

-- someone in a doorway: that grate waits for them, the others don't
local x = folder:GetChildren()[1].CFrame.Position.X
inDoor[x] = true
Shutters.step(map, 47)
local waiting = 8 - down(0)
assert(waiting > 0 and waiting < 8, `{waiting} grates wait`)
inDoor[x] = nil
Shutters.step(map, 47.1)
is(down(0), 8, "once they have gone")
Shutters.step(map, nil)
is(down(0), 8, "between matches nothing moves")
Shutters.step(map, 0)
is(down(0) + down(1) * 10, 80, "a new match starts afresh")
Shutters.build({}, root) -- a map without shops
is(next(Shutters.costs), nil, "no costs on another map")
Shutters.step({}, 50)
print("ok")
