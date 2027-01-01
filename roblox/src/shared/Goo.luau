-- The vat that floods (Whirligig Works): every so often a klaxon sounds, then goo fills the vat for a few seconds. It slows
-- whoever is in it and burns them, shield first, as in the browser game (gooLevel and inGoo in src/world.js).
-- A map with `goo` in its data gets an unseen part, ShocklineMap.Goo, that fills the vat. Its attributes say how the cycle goes, and
-- Began when the match did (workspace:GetServerTimeNow), or nothing between matches, when the vat stays dry. So everyone works out
-- the goo's height for themselves. The server burns people and slows the bots (Combat, Bots); players slow themselves (client
-- Movement.luau), and client Factory.luau draws it and makes its sounds.
local T = require(script.Parent.Tuning)
local S = T.S

local Goo = {}

local LABEL = "Vat"
local SHUN = 25 -- for pathfinding, while it floods: a way through the vat counts as this many times longer
local FEET = 0.05 * S -- feet this little under the surface are still dry
local LOW = 0.2 * S -- feet a little below its floor still count
local ABOVE = 0.5 * S -- this near over the goo's top is still in the vat, for bots
local NEAR_EXIT = 0.8 * S
local CYCLE = { "every", "lasts", "warn", "rise", "fall", "pace", "dps" }

Goo.version = 0 -- goes up when what bots should plan for changes
Goo.costs = {} :: { [string]: number }
local exits: { { foot: Vector3, on: Vector3 } } = {}

function Goo.build(map, root: Instance)
	exits, Goo.costs = {}, {}
	local data = map.goo
	if not data then
		return
	end
	local lo, hi = Vector3.new(data.min[1], data.min[2], data.min[3]) * S, Vector3.new(data.max[1], data.max[2], data.max[3]) * S
	local p = Instance.new("Part")
	p.Name = "Goo"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Transparency = 1
	p.Size = hi - lo
	p.Position = (lo + hi) / 2
	for _, k in CYCLE do
		p:SetAttribute(k, data[k])
	end
	local modifier = Instance.new("PathfindingModifier")
	modifier.Label = LABEL
	modifier.Parent = p
	p.Parent = root
	for _, e in data.exits do
		table.insert(exits, { foot = Vector3.new(e[1], 0, e[2]) * S, on = Vector3.new(e[3], 0, e[4]) * S })
	end
end

function Goo.vat(): BasePart?
	local root = workspace:FindFirstChild("ShocklineMap")
	return root and root:FindFirstChild("Goo") :: BasePart?
end

-- What the vat is doing `t` seconds into a match, and how full it is, 0 to 1. `data` holds the cycle's numbers.
function Goo.at(data, t: number): (string, number)
	local into = t % data.every - (data.every - data.lasts) -- seconds since it began to fill
	if into < -data.warn then
		return "dry", 0
	elseif into < 0 then
		return "klaxon", 0
	end
	return "goo", math.clamp(math.min(into / data.rise, (data.lasts - into) / data.fall), 0, 1)
end

local cycle, cycleOf = nil :: any, nil :: BasePart? -- the vat's own numbers, read once

-- The same, right now.
function Goo.now(vat: BasePart?): (string, number)
	local began = vat and vat:GetAttribute("Began")
	if not vat or not began then
		return "dry", 0
	end
	if cycleOf ~= vat then
		cycle, cycleOf = vat:GetAttributes(), vat
	end
	return Goo.at(cycle, workspace:GetServerTimeNow() - began)
end

-- Server, every frame. `t`: seconds into the match, or nil between matches.
function Goo.step(map, t: number?)
	local vat = map.goo and Goo.vat()
	if not vat then
		return
	end
	local began, want = vat:GetAttribute("Began"), if t then workspace:GetServerTimeNow() - t else nil
	if (began == nil) ~= (want == nil) or began and want and math.abs(began - want) > 0.2 then
		vat:SetAttribute("Began", want)
	end
	local cost = if Goo.danger() then SHUN else nil
	if Goo.costs[LABEL] ~= cost then
		Goo.costs = { [LABEL] = cost }
		Goo.version += 1
	end
end

-- Whether the vat is a bad place to be: from the klaxon until the goo has drained.
function Goo.danger(): boolean
	return Goo.now(Goo.vat()) ~= "dry"
end

local function over(vat: BasePart, feet: Vector3): boolean
	local off, half = feet - vat.Position, vat.Size / 2
	return math.abs(off.X) < half.X and math.abs(off.Z) < half.Z and off.Y > -half.Y - LOW and off.Y < half.Y + ABOVE
end

-- Whether a place is in the vat.
function Goo.holds(feet: Vector3): boolean
	local vat = Goo.vat()
	return vat ~= nil and over(vat, feet)
end

local function feetOf(hum: Humanoid): Vector3?
	local hrp = hum.Parent and hum.Parent:FindFirstChild("HumanoidRootPart") :: BasePart?
	return if hrp then hrp.Position - Vector3.new(0, hum.HipHeight + hrp.Size.Y / 2, 0) else nil
end

local function under(hum: Humanoid): BasePart?
	local vat = Goo.vat()
	local state, full = Goo.now(vat)
	local feet = if vat and state == "goo" then feetOf(hum) else nil
	if not vat or not feet or not over(vat, feet) then
		return nil
	end
	return if feet.Y < vat.Position.Y + vat.Size.Y * (full - 0.5) - FEET then vat else nil
end

-- How fast someone walks where they are, 0 to 1.
function Goo.pace(hum: Humanoid): number
	local vat = under(hum)
	return if vat then vat:GetAttribute("pace") else 1
end

-- How much it burns them, a second: 0 out of the goo.
function Goo.burn(hum: Humanoid): number
	local vat = under(hum)
	return if vat then vat:GetAttribute("dps") else 0
end

-- For bots: the way out (flat, one long) for someone in the vat when it is no place to be, or nil. To the nearest ramp or jump pad.
function Goo.wayOut(hum: Humanoid): Vector3?
	local feet = if Goo.danger() then feetOf(hum) else nil
	if not feet or not Goo.holds(feet) then
		return nil
	end
	local best, bestD = nil, math.huge
	for _, e in exits do
		local off = Vector3.new(e.foot.X - feet.X, 0, e.foot.Z - feet.Z)
		if off.Magnitude < bestD then
			best, bestD = if off.Magnitude < NEAR_EXIT then Vector3.new(e.on.X - feet.X, 0, e.on.Z - feet.Z) else off, off.Magnitude
		end
	end
	return if best and best.Magnitude > 0.1 then best.Unit else nil
end

return Goo
