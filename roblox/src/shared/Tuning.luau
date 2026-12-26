-- Shockline tuning for the Roblox test, copied from src/config.js in the browser game.
-- The browser game works in metres. Roblox works in studs; S turns metres into studs (1 stud = 0.28 m).
local S = 1 / 0.28

local T = {
	S = S,

	-- Movement (config.js T). Roblox's Humanoid has its own acceleration and air control, so feel will differ a little.
	gravity = 15 * S, -- 15 m/s^2: floaty high jumps that still fall fast
	jumpVel = 7.6 * S, -- apex about 1.9 m
	walkSpeed = 6.0 * S, -- 6 m/s, slower than modern shooters
	crouchSpeedMult = 0.5,
	crouchDrop = (1.62 - 1.05) * S, -- how far the eye drops when crouching
	fov = 78, -- vertical field of view, same as the browser default

	-- Shields and health
	maxShield = 70,
	maxHealth = 45, -- health does not regenerate; health packs only
	shieldDelay = 4.5, -- seconds after the last hit before shields recharge
	shieldRate = 35, -- per second
	headShieldMult = 1.1, -- precision weapons do +10% to shields on a head hit

	-- Melee
	meleeDamage = 72, -- bleeds through shields; from behind it kills outright
	meleeRange = 2.3 * S,
	meleeCooldown = 0.9,

	respawnTime = 3.5,
	timeLimit = 600,

	healthPackRespawn = 30,
	pickupReach = 1.25 * S,

	-- Jump pads (game.js padStep): straight up at 11.2 m/s, then drift 3.6 m/s toward the catwalk once 3 m up.
	padUp = 11.2 * S,
	padDrift = 3.6 * S,
	padRise = 3.0 * S,
	padRadius = 1.2 * S,
}

-- Aim help for sticks and thumbs, never for a mouse (game.js aimOverEnemy and magnetize). Angles in radians.
T.Assist = {
	slow = 0.55, -- how fast the view turns while on an enemy
	slowCone = 0.06, -- how close to them counts, plus half a metre at their distance
	range = 80 * S,
	bend = 0.035, -- shots this close to an enemy go to them, about 2 degrees
}

-- Weapons (config.js WEAPONS). Damage is per bullet. headMult only applies to an unshielded head.
T.Weapons = {
	carbine = {
		id = "carbine", name = "VK-3 Carbine", mode = "burst", burst = 3, burstGap = 0.065,
		cooldown = 0.46, damage = 7, headMult = 3.3, spread = 0.004, mag = 36, reserve = 108,
		reload = 1.9, zoom = 2, range = 200 * S, tracer = Color3.fromRGB(255, 210, 122),
		kick = 0.9,
	},
	pistol = {
		id = "pistol", name = "Mag Pistol", mode = "semi", burst = 1, burstGap = 0,
		cooldown = 0.2, damage = 15, headMult = 3.3, spread = 0.008, mag = 12, reserve = 48,
		reload = 1.4, zoom = 2, range = 200 * S, tracer = Color3.fromRGB(255, 233, 176),
		kick = 2.5,
	},
}
T.Loadout = { "carbine", "pistol" }

T.Teams = {
	{ name = "Ember", color = Color3.fromRGB(255, 106, 31) },
	{ name = "Tide", color = Color3.fromRGB(47, 164, 217) },
}

-- Game modes. slots: how many fighters a match is filled up to with bots. points: what scores, "kills" or "hill".
T.Modes = {
	ffa = { name = "Free-for-all", team = false, slots = 6, points = "kills", limit = 15, goal = "First to 15 kills" },
	slayer = { name = "Team Slayer", team = true, slots = 8, points = "kills", limit = 50, goal = "First team to 50 kills" },
	hill = { name = "Hill Hop", team = true, slots = 8, points = "hill", limit = 100, goal = "Hold the hill for 100 seconds" },
}

-- Hill Hop (config.js MODES.hill): stand in the zone with no enemies inside to score. It hops to a new spot on a timer.
T.Hill = {
	radius = 3.6 * S,
	height = 3.2 * S,
	moveEvery = 60, -- seconds
	minHop = 14 * S, -- the next spot is at least this far away
	color = Color3.fromRGB(63, 246, 255), -- while nobody holds it
}

-- Free-for-all: each player gets one of these for their suit trim.
T.FfaColors = {
	Color3.fromRGB(255, 106, 31), Color3.fromRGB(47, 164, 217), Color3.fromRGB(255, 90, 200), Color3.fromRGB(90, 232, 160),
	Color3.fromRGB(255, 214, 64), Color3.fromRGB(150, 110, 255), Color3.fromRGB(255, 70, 70), Color3.fromRGB(240, 240, 240),
}

return T
