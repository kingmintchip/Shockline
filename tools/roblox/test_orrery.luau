-- Checks shared/Orrery.luau (Lumen Academy's planets) without Studio: lune run tools/roblox/test_orrery.luau
local fs, luau, roblox = require("@lune/fs"), require("@lune/luau"), require("@lune/roblox")
local Vector3, Instance = roblox.Vector3, roblox.Instance
local S = 1 / 0.28
local clock = 0
local rays = {} -- what the pretend raycast hits, one after the other
local env = { Vector3 = Vector3, Instance = Instance, Color3 = roblox.Color3, script = { Parent = {} }, require = function() return { S = S } end,
	workspace = { GetServerTimeNow = function() return clock end, Raycast = function() return table.remove(rays, 1) end } }
local function load(path, e) return luau.load(fs.readFile(path), { debugName = path, environment = e or {} })() end
local Orrery = load("roblox/src/shared/Orrery.luau", env)
local map = load("roblox/src/shared/Maps/LumenAcademy.luau")
local function near(got, want, what, slack) assert(math.abs(got - want) < (slack or 0.01), `{what}: {got}, not {want}`) end

local root, col = Instance.new("Folder"), Instance.new("Folder")
col.Name, col.Parent = "Collision", root
Orrery.build({}, root)
assert(#col:GetChildren() == 0, "a map without planets")
Orrery.step(root)
Orrery.build(map, root)
local planets = col:FindFirstChild("Orrery"):GetChildren()
assert(#planets == 4)
local function top(p) return (p.Position.Y + p.Size.Y / 2) / S end

-- a lap: 48 s. The first pair is up at the balcony (3 m) when it is east and west, the second at the observatory (6 m) north and south
clock = 0
Orrery.step(root)
near(top(planets[1]), 3.4, "blue, east") near(planets[1].Position.X / S, 6, "blue's x")
near(top(planets[3]), 6.4, "red, south") near(planets[3].Position.Z / S, 6, "red's z")
clock = 48 * 40000000 + 12 -- the server's clock is a big number
Orrery.step(root)
near(top(planets[1]), 0.9, "blue, south") near(planets[1].Position.Z / S, 6, "blue's z")
near(top(planets[3]), 3.4, "red, west") near(planets[3].Position.X / S, -6, "red's x")

-- all the way round: the speed matches the way it goes, and it never touches the map or comes within a hair of the balcony
for step = 0, 479 do
	local t = step / 10
	for i, p in planets do
		local at, v = Orrery.at(p, t)
		local later = Orrery.at(p, t + 0.001)
		near(((later - at) / 0.001 - v).Magnitude, 0, `speed of {i} at {t} s`, 0.05)
		local lo, hi = (at - p.Size / 2) / S, (at + p.Size / 2) / S
		for _, c in map.cols do
			local high = math.max(c[6], c[7], c[8], c[9])
			assert(not (lo.X < c[3] and hi.X > c[1] and lo.Z < c[4] and hi.Z > c[2] and lo.Y < high and hi.Y > c[5]), `planet {i} runs into the map at {t} s`)
		end
	end
end

-- shoved out from under one, not off it or beside it
clock = 12
Orrery.step(root)
local blue = planets[1] -- its top is at 0.9 m, at z = 6
local body, hum = Instance.new("Part"), Instance.new("Humanoid")
body.Size, hum.HipHeight = Vector3.new(2, 2, 1), 2
local function shoved(x, feet, z, v)
	body.Position = Vector3.new(x, feet, z) * S + Vector3.new(0, 3, 0)
	body.AssemblyLinearVelocity = v or Vector3.zero
	Orrery.shove(root, hum, body)
	return body.AssemblyLinearVelocity / S
end
near(shoved(0.2, 0, 6.6).Z, 3, "out to the south") near(shoved(0.2, 0, 6.6).X, 0, "and only south")
near(shoved(-0.9, 0, 6.2).X, -3 + blue.AssemblyLinearVelocity.X / S, "out to the west, faster than it follows")
near(shoved(0, 0, 6.6, Vector3.new(0, 0, 20) * S).Z, 20, "already fast enough")
for what, at in { ["riding it"] = { 0, 0.9, 6 }, ["climbing on"] = { 0, 0.5, 6 }, beside = { 0, 0, 7.4 }, ["well above"] = { 0, 3, 6 }, elsewhere = { 10, 0, 0 } } do
	near(shoved(at[1], at[2], at[3]).Magnitude, 0, what)
end
clock = 0
Orrery.step(root) -- now at 3.4 m in the east
near(shoved(6, 0, 0).Magnitude, 0, "walking under one that is high up")

-- what falls lands on the floor, not on a planet
local floor = { Instance = { Name = "Solid" }, Position = Vector3.new(0, 0, 0) }
rays = { { Instance = blue, Position = Vector3.new(0, 10, 0) }, floor }
assert(Orrery.floor(Vector3.new(0, 12, 0), 40, nil) == floor.Position)
rays = { { Instance = blue, Position = Vector3.new(0, 10, 0) } }
assert(Orrery.floor(Vector3.new(0, 12, 0), 40, nil) == nil)
print("ok")
