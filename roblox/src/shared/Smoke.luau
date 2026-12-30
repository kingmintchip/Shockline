-- The engine test (Kosmograd): every so often a siren sounds, then smoke fills the trench for a few seconds. It hides
-- people from bots, aim help and team outlines, but doesn't stop shots, as in the browser game (smokeAt and sight in src/world.js).
-- A map with `smoke` in its data gets an unseen part, ShocklineMap.Smoke, as big as the cloud, with two attributes:
--   State   "clear", "siren" or "smoke"
--   Thick   whether it hides anything yet
-- The server sets them; the clients draw it (client Weather.luau) and make its sounds.
local T = require(script.Parent.Tuning)
local S = T.S

local Smoke = {}

local RISE, FADE = 1.5, 2.5 -- seconds it takes to thicken, and to clear
local NEAR = 2.5 * S -- inside the cloud you can still see this far

function Smoke.build(map, root: Instance)
	local data = map.smoke
	if not data then
		return
	end
	local lo, hi = Vector3.new(data.min[1], data.min[2], data.min[3]) * S, Vector3.new(data.max[1], data.max[2], data.max[3]) * S
	local p = Instance.new("Part")
	p.Name = "Smoke"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Transparency = 1
	p.Size = hi - lo
	p.Position = (lo + hi) / 2
	p:SetAttribute("State", "clear")
	p:SetAttribute("Thick", false)
	p.Parent = root
end

-- What the engine is doing `t` seconds into a match, and whether the smoke hides anything.
function Smoke.at(data, t: number): (string, boolean)
	local into = t % data.every - (data.every - data.lasts) -- seconds since it fired
	if into < -data.warn then
		return "clear", false
	elseif into < 0 then
		return "siren", false
	end
	return "smoke", math.min(into / RISE, (data.lasts - into) / FADE) >= 0.5
end

local function cloud(): BasePart?
	local root = workspace:FindFirstChild("ShocklineMap")
	return root and root:FindFirstChild("Smoke") :: BasePart?
end

-- Server, every frame. `t`: seconds into the match, or nil between matches, when the engine rests.
function Smoke.step(map, t: number?)
	local p = map.smoke and cloud()
	if not p then
		return
	end
	local state, thick = "clear", false
	if t then
		state, thick = Smoke.at(map.smoke, t)
	end
	if p:GetAttribute("State") ~= state then
		p:SetAttribute("State", state)
	end
	if p:GetAttribute("Thick") ~= thick then
		p:SetAttribute("Thick", thick)
	end
end

-- Whether smoke hides `b` from eyes at `a`.
function Smoke.hides(a: Vector3, b: Vector3): boolean
	local p = cloud()
	if not p or not p:GetAttribute("Thick") then
		return false
	end
	local half = p.Size / 2
	local from, way = a - p.Position, b - a
	-- the stretch of the line, 0 to 1, that is in the cloud
	local enter, leave = 0, 1
	for _, axis in { "X", "Y", "Z" } do
		local at, d, h = (from :: any)[axis], (way :: any)[axis], (half :: any)[axis]
		if math.abs(d) < 1e-6 then
			if math.abs(at) > h then
				return false
			end
		else
			local t0, t1 = (-h - at) / d, (h - at) / d
			enter, leave = math.max(enter, math.min(t0, t1)), math.min(leave, math.max(t0, t1))
		end
	end
	if enter >= leave then
		return false
	end
	-- one of you is in it: you see a little way. Neither is: nothing shows through.
	return (enter > 0 and leave < 1) or way.Magnitude >= NEAR
end

return Smoke
