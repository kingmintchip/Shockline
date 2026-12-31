-- Checks shared/Float.luau (Spindle's light atrium) and the jump pads in it without Studio: lune run tools/roblox/test_float.luau
local fs, luau, roblox = require("@lune/fs"), require("@lune/luau"), require("@lune/roblox")
local Vector3, Instance, Enum = roblox.Vector3, roblox.Instance, roblox.Enum
local S = 1 / 0.28
local workspace = Instance.new("DataModel"):GetService("Workspace")
local env = { Vector3 = setmetatable({ zero = Vector3.new() }, { __index = Vector3 }), Vector2 = roblox.Vector2, Color3 = roblox.Color3,
	Instance = Instance, Enum = Enum, workspace = workspace, script = { Parent = setmetatable({}, { __index = function(_, k) return k end }) } }
local loaded = {}
local function load(path, e) return luau.load(fs.readFile(path), { debugName = path, environment = e or {} })() end
env.require = function(k)
	loaded[k] = loaded[k] or load(`roblox/src/shared/{k}.luau`, env)
	return loaded[k]
end
local T, Float, Pads = env.require("Tuning"), env.require("Float"), env.require("Pads")
local map = load("roblox/src/shared/Maps/Spindle.luau")
local root = Instance.new("Folder")
root.Name = "ShocklineMap"
root.Parent = workspace

local function near(a, b, what) assert(math.abs(a - b) < 0.01, `{what}: {a}, wanted {b}`) end
local function at(x, y, z) return Vector3.new(x, y, z) * S end

near(Float.weight(at(0, 0, 0)), 1, "a map without such a room")
Float.build(map, root)
for _, c in { { "on the atrium floor", 0, -2, 0, 0.38 }, { "a little under it", 0, -2.1, 0, 0.38 }, { "on a balcony", 0, 2.75, 8.3, 0.38 },
	{ "at the edge", 8.9, 0, -8.9, 0.38 }, { "on the spine", -9.1, 2.75, 0, 1 }, { "in the ring", 0, 0, 15, 1 }, { "at a dock", -26, 1, 5, 1 } } do
	near(Float.weight(at(c[2], c[3], c[4])), c[5], c[1])
end
near(Float.weight(at(9.5, 0, 0), S), 0.38, "just outside, with room")
workspace:SetAttribute("Rules", "orbit")
near(Float.weight(at(0, 0, 0)), 0.38, "in Low Orbit: the lower one, not both")
near(Float.weight(at(0, 0, 15)), T.Party.orbit.gravity, "Low Orbit elsewhere")

-- Someone in the air: gravity as the engine applies it, and Float.lift before every step, at a phone's 30 frames a second.
local function apex(x, y, z, vy, rules)
	workspace:SetAttribute("Rules", rules)
	local all = env.require("Party").gravity()
	local body = { Position = at(x, y, z) + Vector3.new(0, 3, 0), Size = Vector3.new(2, 2, 1), AssemblyLinearVelocity = Vector3.new(0, vy, 0) }
	local hum = { HipHeight = 2, GetState = function() return Enum.HumanoidStateType.Freefall end }
	local top, dt = 0, 1 / 30
	for _ = 1, 300 do
		Float.lift(hum, body, dt)
		for _ = 1, 8 do
			body.AssemblyLinearVelocity -= Vector3.new(0, all * dt / 8, 0)
			body.Position += body.AssemblyLinearVelocity * dt / 8
		end
		top = math.max(top, (body.Position.Y - 3) / S - y)
	end
	return top
end
local function about(a, b, what) assert(math.abs(a - b) < 0.3, `{what}: {a} m, wanted about {b} m`) end
about(apex(0, 0, 15, T.jumpVel), 1.93, "a jump in the ring")
about(apex(0, -2, 0, T.jumpVel), 1.93 / 0.38, "a jump in the atrium")

-- The atrium's pads must take you 1.2 m over the height at which you start to drift, whatever the gravity.
local pads = 0
for _, m in map.markers do
	if m.kind == "JumpPad" and m.pos[2] < 0 then
		pads += 1
		for _, rules in { "", "orbit" } do
			workspace:SetAttribute("Rules", rules)
			local pad = { pos = at(m.pos[1], m.pos[2], m.pos[3]), rise = m.rise * S, push = Vector3.new(m.push[1], 0, m.push[2]), lift = false }
			about(apex(m.pos[1], m.pos[2], m.pos[3], Pads.speed(pad), rules), m.rise + 1.2, `a pad, rules "{rules}"`)
		end
	end
end
assert(pads == 4, "four pads in the atrium")
local standing = { HipHeight = 2, GetState = function() return Enum.HumanoidStateType.Running end }
local still = { Position = at(0, -2, 0) + Vector3.new(0, 3, 0), Size = Vector3.new(2, 2, 1), AssemblyLinearVelocity = Vector3.new(0, 0, 0) }
Float.lift(standing, still, 1 / 60)
assert(still.AssemblyLinearVelocity.Y == 0, "standing people aren't lifted")
print("ok")
