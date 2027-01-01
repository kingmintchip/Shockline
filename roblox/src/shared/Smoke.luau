-- The engine test (Kosmograd): every so often a siren sounds, then smoke fills the trench for a few seconds. It hides
-- people from bots, aim help and team outlines, but doesn't stop shots, as in the browser game (smokeAt and sight in src/world.js).
-- A map with `smoke` in its data gets an unseen part, ShocklineMap.Smoke, as big as the cloud, with two attributes:
--   State   "clear", "siren" or "smoke"
--   Reach   how much of the trench it hides, 0 to 1 from the north end
-- The server sets them; the clients draw it (client Weather.luau) and make its sounds.
local T = require(script.Parent.Tuning)
local S = T.S

local Smoke = {}

Smoke.ROLL = 2.2 -- seconds the cloud takes to roll down the trench from the engine, at its north end
local LAG = 0.9 -- seconds from its first puffs somewhere until you can't see through them
local FADE = 2.5 -- seconds it takes to clear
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
	p:SetAttribute("Reach", 0)
	p.Parent = root
end

-- What the engine is doing `t` seconds into a match, and how much of the trench its smoke hides.
function Smoke.at(data, t: number): (string, number)
	local into = t % data.every - (data.every - data.lasts) -- seconds since it fired
	if into < -data.warn then
		return "clear", 0
	elseif into < 0 then
		return "siren", 0
	end
	if data.lasts - into < FADE / 2 then
		return "smoke", 0
	end
	return "smoke", math.floor(math.clamp((into - LAG) / Smoke.ROLL, 0, 1) * 10) / 10 -- in steps, to send it less often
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
	local state, reach = "clear", 0
	if t then
		state, reach = Smoke.at(map.smoke, t)
	end
	if p:GetAttribute("State") ~= state then
		p:SetAttribute("State", state)
	end
	if p:GetAttribute("Reach") ~= reach then
		p:SetAttribute("Reach", reach)
	end
end

-- Whether smoke hides `b` from eyes at `a`.
function Smoke.hides(a: Vector3, b: Vector3): boolean
	local p = cloud()
	local reach = p and p:GetAttribute("Reach") or 0
	if not p or reach <= 0 then
		return false
	end
	local half = p.Size / 2 * Vector3.new(1, 1, reach)
	local from, way = a - (p.Position - Vector3.new(0, 0, p.Size.Z / 2 * (1 - reach))), b - a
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
