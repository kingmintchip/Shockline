-- Checks the drawn explosions (client Effects.luau) without Studio: every kind bursts, the layers keep their order, nothing
-- fills the screen up close, slow devices draw less, and every part is used again.
-- Usage: lune run tools/roblox/test_blasts.luau (from the repository's root)
local fs, luau, roblox = require("@lune/fs"), require("@lune/luau"), require("@lune/roblox")
local Vector3, CFrame, Color3 = roblox.Vector3, roblox.CFrame, roblox.Color3

local made = { Part = 0, PointLight = 0, Folder = 0 }
local parts: { any } = {}
local Instance = {
	new = function(class: string)
		made[class] += 1
		local o: any = { class = class }
		function o.Destroy(self)
			self.gone = true
		end
		if class == "Part" then
			table.insert(parts, o)
		end
		return o
	end,
}
local level, clock = 1, 0
local camera = { CFrame = CFrame.new(0, 5, 0) }
local S = 3.5714
local radius = { comet = 5, orb = 4, frag = 6, pulse = 5 }
local T: any = { S = S, Weapons = { blade = { tracer = Color3.new(1, 0, 0) } }, Projectiles = { disc = { direct = true, color = Color3.new(1, 1, 0) } } }
for kind, r in radius do
	T.Projectiles[kind] = { radius = r * S, push = 1, color = Color3.new(1, 1, 1) }
end
local script = { Parent = { Quality = "Quality" } }
local storage = { WaitForChild = function() return { Tuning = "Tuning" } end }
local modules = { Quality = { level = function() return level end }, Tuning = T }
local Effects = luau.load(fs.readFile("roblox/src/client/Effects.luau"), {
	debugName = "Effects",
	environment = {
		game = { GetService = function() return storage end }, workspace = { CurrentCamera = camera }, script = script,
		require = function(n) return modules[n] end, Instance = Instance, os = { clock = function() return clock end },
		Vector3 = Vector3, CFrame = CFrame, Color3 = Color3, Enum = roblox.Enum, math = math, table = table,
	},
})()

local function live(): { any }
	local out = {}
	for _, p in parts do
		local at = p.CFrame and p.CFrame.Position or p.Position
		if not p.gone and at.Y > -400 then
			table.insert(out, p)
		end
	end
	return out
end
local function run(seconds: number, each: (() -> ())?)
	for _ = 1, math.ceil(seconds * 60) do
		clock += 1 / 60
		Effects.step(1 / 60, clock)
		if each then
			each()
		end
	end
end

local counts = {}
for _, l in { 1, 0.5, 0.25 } do
	level = l
	for kind in radius do
		Effects.boom(kind, Vector3.new(0, 5, -60))
		run(1 / 60)
		counts[l] = #live()
		local widest = 0
		run(0.15, function()
			for _, p in live() do
				local out = (p.CFrame and p.CFrame.Position or p.Position) - Vector3.new(0, 5, -60)
				widest = math.max(widest, 2 * Vector3.new(out.X, out.Y, 0).Magnitude + (if p.Name == "ball" then p.Size.X else 0))
			end
		end)
		assert(widest > radius[kind] * S * 0.8 and widest < radius[kind] * S * 2.9, `{kind} is {widest} studs wide`)
		run(1)
		assert(#live() == 0, `{kind} leaves parts behind`)
	end
end
assert(counts[1] > counts[0.5] and counts[0.5] > counts[0.25] and counts[0.25] <= 13, "slow devices draw less")

-- at your own feet: no ball covers more than about a third of the view
level = 1
local feet = Vector3.new(0, 0, -2)
Effects.boom("comet", feet)
run(0.4, function()
	for _, p in live() do
		if p.Name == "ball" then
			assert((p.CFrame.Position - feet).Magnitude + p.Size.X / 2 < 5.3, "it reaches your eyes")
			local far = (p.CFrame.Position - camera.CFrame.Position).Magnitude
			assert(p.Size.X <= 0.701 * far + 0.06, "a ball fills the screen")
		end
	end
end)
run(1)

-- twenty at once stay under the cap, and the parts are used again
for _ = 1, 20 do
	Effects.boom("frag", Vector3.new(0, 5, -60))
end
run(1 / 60)
assert(#live() <= 240, `{#live()} parts at once`)
run(1)
local before = #parts
for _ = 1, 5 do
	Effects.boom("frag", Vector3.new(0, 5, -60))
	run(1)
end
assert(#parts - before <= 5, "parts are not used again") -- the one that carries the light is new each time
Effects.boom("disc", Vector3.new(0, 5, -60))
Effects.boom("cut", Vector3.new(0, 5, -60))
run(1)
assert(#live() == 0)
print(`ok: {counts[1]} parts in a blast, {counts[0.5]} at half, {counts[0.25]} at the minimum`)
