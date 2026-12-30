-- The party rules that are on (T.Party in Tuning.luau): Grab Bag, Low Orbit, and Funhouse's Big Head, Big Hands, Bobblehead
-- and Confetti Kills. They stack on any mode. The server says which in the Rules attribute on workspace, as "grabbag+orbit"
-- (server Modes.luau), and this reads it for both sides, so everyone plays by the same numbers.
local T = require(script.Parent.Tuning)
local P = T.Party
local S = T.S

local Party = {}

local HEAD_RADIUS = 0.21 * S -- the helmet sits on the neck, so a bigger one is also higher

local read: string? = nil
local on: { [string]: boolean } = {}
local melee = T.meleeLunge

function Party.has(rule: string): boolean
	local now = workspace:GetAttribute("Rules")
	if now ~= read then
		read = now
		on = {}
		for id in string.gmatch(now or "", "%a+") do
			on[id] = true
		end
		melee = T.meleeLunge
		if on.bighands then
			local big = P.bighands
			melee = table.clone(T.meleeLunge)
			melee.lungeRange *= big.lunge
			melee.hitRange *= big.reach
			melee.stopAt *= big.reach
		end
	end
	return on[rule] == true
end

-- ---------------------------------------------------------------- Low Orbit
-- Everything that falls is multiplied by this.
function Party.weight(): number
	return if Party.has("orbit") then P.orbit.gravity else 1
end

function Party.gravity(): number
	return T.gravity * Party.weight()
end

function Party.jumpVel(): number
	return T.jumpVel * (if Party.has("orbit") then P.orbit.jump else 1)
end

-- Jump pads throw slower by this much, so they land you in the same places.
function Party.padScale(): number
	return math.sqrt(Party.weight())
end

-- ---------------------------------------------------------------- Funhouse
-- A strike's reach and lunge: T.meleeLunge, or Big Hands' longer one.
function Party.melee()
	Party.has("bighands") -- so `melee` is up to date
	return melee
end

-- How much harder a strike shoves.
function Party.shove(): number
	return if Party.has("bighands") then P.bighands.push else 1
end

-- How much bigger heads are drawn, how much bigger they are to shoot, and how much higher their middle is, in studs.
function Party.head(): (number, number, number)
	local rule = if Party.has("bighead") then P.bighead elseif Party.has("bobble") then P.bobble else nil
	if not rule then
		return 1, 1, 0
	end
	return rule.scale, rule.hit, (rule.scale - 1) * HEAD_RADIUS
end

function Party.handScale(): number
	return if Party.has("bighands") then P.bighands.scale else 1
end

return Party
