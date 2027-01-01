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
	meleeWindup = 0.08, -- from the button to the blow
	-- Who a strike goes for, and the lunge that carries you to them if they are out of reach (fields as on the Cleaver).
	meleeLunge = {
		lungeRange = 4.2 * S, lockCone = 0.82, nearRange = 1.4 * S, nearCone = 0.5, hitRange = 2.3 * S, stopAt = 2.3 * 0.8 * S,
		lungeSpeed = 13 * S, lungeTime = 0.22, rise = 0.8 * S, flat = true,
	},

	respawnTime = 3.5,
	timeLimit = 600,

	healthPackRespawn = 30,
	pickupReach = 1.25 * S,
	swapHold = 0.35, -- seconds to hold E (or X on a controller) to swap for a gun at your feet
	dropTime = 30, -- a dropped gun is gone after this

	-- Jump pads (game.js padStep): straight up at 11.2 m/s, then drift 3.6 m/s toward the catwalk once 3 m up.
	padUp = 11.2 * S,
	padDrift = 3.6 * S,
	padRise = 3.0 * S,
	padRadius = 1.2 * S,
	stepUp = 14, -- studs/s: the fastest a body may be lifted onto a step or a ledge's edge. Ramps need 9
}

-- Aim help for sticks and thumbs, never for a mouse (game.js aimOverEnemy and magnetize). Angles in radians.
T.Assist = {
	slow = 0.55, -- how fast the view turns while on an enemy
	slowCone = 0.06, -- how close to them counts, plus half a metre at their distance
	range = 80 * S,
	bend = 0.035, -- shots this close to an enemy go to them, about 2 degrees
}

-- Weapons (config.js WEAPONS). Damage is per bullet. headMult only applies to an unshielded head.
--   kind: nil fires one ray a shot; "pellets" a cone of them; "projectile" something that flies (see T.Projectiles);
--         "blade" slashes
--   power: waits longer to come back on its pad (respawn, in seconds)
--   priority and botRange (studs): how bots choose
--   botPause: how much longer than the cooldown bots wait between shots, in seconds; otherwise it depends on their skill
--   botSpread: how far off bots may launch something that flies, in radians. Without it they hit with discs as often as with bullets
--   bleed: damage left over when a shield breaks goes on to health
--   shieldMult, healthMult: how much harder or softer it is on each
--   spinCooldown: the cooldown once it has spun up, after spinUp seconds on the trigger; it loses spinDown a second off it
--   chill: how much of the way to frozen each hit takes someone (see T.Chill)
--   rumble: how the controller shakes with each shot: how strong (0 to 1) and for how many milliseconds
T.Weapons = {
	carbine = {
		id = "carbine", name = "VK-3 Carbine", mode = "burst", burst = 3, burstGap = 0.065,
		cooldown = 0.46, damage = 7, headMult = 3.3, spread = 0.004, mag = 36, reserve = 108,
		reload = 1.9, zoom = 2, range = 200 * S, tracer = Color3.fromRGB(255, 210, 122),
		kick = 0.9, rumble = { 0.4, 50 }, priority = 3, botRange = { 6 * S, 45 * S },
	},
	pistol = {
		id = "pistol", name = "Mag Pistol", mode = "semi", burst = 1, burstGap = 0,
		cooldown = 0.2, damage = 15, headMult = 3.3, spread = 0.008, mag = 12, reserve = 48,
		reload = 1.4, zoom = 2, range = 200 * S, tracer = Color3.fromRGB(255, 233, 176),
		kick = 2.5, rumble = { 0.6, 80 }, priority = 2, botRange = { 3 * S, 32 * S },
	},
	scatter = {
		id = "scatter", name = "Scatter Cannon", mode = "auto", burst = 1, burstGap = 0, kind = "pellets", pellets = 9,
		cooldown = 0.9, damage = 13, bleed = true, spread = 0.075, mag = 6, reserve = 18,
		-- up to 2.5 m about 6 of the 9 pellets kill; half as strong by 9 m, chip damage past 13 m
		falloff = { { 2.5 * S, 1.6 }, { 5 * S, 1 }, { 13 * S, 0.2 } },
		reload = 2.2, zoom = 0, range = 200 * S, tracer = Color3.fromRGB(255, 179, 107),
		kick = 6, rumble = { 1, 220 }, priority = 4, botRange = { 0, 8 * S }, power = true, respawn = 45,
	},
	rail = {
		id = "rail", name = "Longshot Rail", mode = "semi", burst = 1, burstGap = 0, headInstakill = true, scope = true,
		cooldown = 0.9, damage = 85, spread = 0, hipSpread = 0.03, mag = 4, reserve = 8, -- hipSpread: when not zoomed in
		reload = 2.6, zoom = 5, range = 200 * S, tracer = Color3.fromRGB(255, 79, 216),
		kick = 4.5, rumble = { 0.9, 300 }, priority = 5, botRange = { 10 * S, 120 * S }, power = true, respawn = 60,
	},
	orb = {
		id = "orb", name = "Bounce Orb", mode = "semi", burst = 1, burstGap = 0, kind = "projectile", projectile = "orb",
		cooldown = 1.1, damage = 0, spread = 0, mag = 1, reserve = 2,
		reload = 1.6, zoom = 0, range = 200 * S, tracer = Color3.fromRGB(63, 246, 255),
		kick = 3.5, rumble = { 0.7, 160 }, priority = 5, botRange = { 5 * S, 26 * S }, power = true, respawn = 60,
	},
	rocket = {
		id = "rocket", name = "Comet Launcher", mode = "semi", burst = 1, burstGap = 0, kind = "projectile", projectile = "comet",
		cooldown = 0.85, damage = 0, spread = 0, mag = 2, reserve = 4,
		reload = 2.4, zoom = 2, range = 200 * S, tracer = Color3.fromRGB(255, 176, 96),
		kick = 5, rumble = { 1, 240 }, priority = 5, botRange = { 7 * S, 40 * S }, power = true, respawn = 60,
	},
	-- Fire or melee slashes. A foe in reach turns the crosshair red, and the slash then launches you at them.
	-- Every hit kills. mag is the battery: each slash uses a charge, and there is no reload.
	blade = {
		id = "blade", name = "Ion Cleaver", mode = "semi", burst = 1, burstGap = 0, kind = "blade",
		cooldown = 0.55, damage = 250, spread = 0, mag = 10, reserve = 0, reload = 0, zoom = 0, range = 6 * S,
		lungeRange = 6 * S, lungeSpeed = 17 * S, lungeTime = 0.4, hitRange = 2.4 * S, lockCone = 0.9, nearRange = 2.4 * S, nearCone = 0.75, cock = 0.075,
		stopAt = 2.4 * 0.75 * S, rise = 1.5 * S,
		tracer = Color3.fromRGB(255, 122, 42),
		kick = 0, rumble = { 0.5, 90 }, priority = 5, botRange = { 0, 6 * S }, power = true, respawn = 60,
	},

	-- The field weapons: on side pads, back sooner than the big ones.
	-- Close range. Spins up the longer you hold it and strips shields faster than anything, but is soft on health.
	arc = {
		id = "arc", name = "Arc Repeater", mode = "auto", burst = 1, burstGap = 0,
		cooldown = 0.085, spinCooldown = 0.06, spinUp = 1.5, spinDown = 2,
		damage = 4.2, shieldMult = 1.6, healthMult = 0.9, spread = 0.035, mag = 50, reserve = 150,
		reload = 1.8, zoom = 0, range = 200 * S, tracer = Color3.fromRGB(127, 246, 255),
		kick = 0.25, rumble = { 0.4, 60 }, priority = 3, botRange = { 0, 16 * S }, respawn = 30,
	},
	-- Long range. One careful shot at a time, for people who hit heads.
	marksman = {
		id = "marksman", name = "Coil Marksman", mode = "semi", burst = 1, burstGap = 0,
		cooldown = 0.42, damage = 16, headMult = 3.3, spread = 0.002, mag = 10, reserve = 30,
		reload = 2.0, zoom = 3, range = 200 * S, tracer = Color3.fromRGB(255, 168, 96),
		kick = 3.2, rumble = { 0.6, 110 }, priority = 3, botRange = { 12 * S, 70 * S }, respawn = 40,
	},
	-- Round corners. Discs fly flat, bounce off two walls and can come back at you; two hits kill.
	saucer = {
		id = "saucer", name = "Saucer Launcher", mode = "auto", burst = 1, burstGap = 0, kind = "projectile", projectile = "disc",
		cooldown = 0.5, damage = 0, spread = 0, mag = 6, reserve = 18,
		reload = 2.0, zoom = 0, range = 200 * S, tracer = Color3.fromRGB(255, 160, 64),
		kick = 2.6, rumble = { 0.5, 100 }, priority = 3, botRange = { 4 * S, 26 * S }, botPause = { 0.9, 1.6 }, botSpread = 0.1, respawn = 40,
	},
	-- Close range. A beam that slows whoever it is on, so they can't get away.
	chill = {
		id = "chill", name = "Chill Ray", mode = "auto", burst = 1, burstGap = 0, chill = 0.14,
		cooldown = 0.1, damage = 4, spread = 0.012, mag = 60, reserve = 120,
		reload = 1.9, zoom = 0, range = 15 * S, tracer = Color3.fromRGB(159, 232, 255),
		kick = 0.1, rumble = { 0.25, 50 }, priority = 3, botRange = { 0, 13 * S }, respawn = 30,
	},

	-- Not a gun: the core in the Live Wire mode, held in place of both guns. Fire or melee swings it, with a melee strike's
	-- reach and lunge.
	core = {
		id = "core", name = "Live Wire", mode = "auto", burst = 1, burstGap = 0, kind = "core",
		cooldown = 0.75, damage = 120, spread = 0, mag = 1, reserve = 0, reload = 0, zoom = 0, range = 4.2 * S,
		tracer = Color3.fromRGB(255, 240, 74), kick = 0, priority = 9, botRange = { 0, 2.5 * S },
	},
}
T.Loadout = { "carbine", "pistol" }

-- The Chill Ray's frost, 0 to 1 (chillHit and moveStep in game.js).
T.Chill = {
	slow = 0.55, -- how much of your speed is gone at 1
	hold = 0.35, -- seconds after the last hit before it thaws
	thaw = 0.9, -- a second
}

-- Everything that flies (shared/Projectiles.luau). bounce: speed kept off a wall; grip: speed kept along a floor it lands
-- on; bounces: how many before it bursts (nil: any number). near: bursts this close to a foe, once `arm` seconds old.
-- direct: no blast; it hurts the first body it touches by `damage`, and its owner too once it has bounced. reach is how
-- far from its middle it touches a body.
-- Blasts fall off with distance: damage * (floor + (1 - floor) * closeness). push and up are m/s in studs.
T.Projectiles = {
	comet = {
		name = "Comet Launcher", speed = 30 * S, gravity = 0, life = 4, size = 0.12 * S, contact = true, inherit = 0,
		radius = 5 * S, damage = 150, floor = 0.3, push = 14 * S, up = 4 * S, selfMult = 0.6, -- rocket jumps hurt, but rarely kill
		color = Color3.fromRGB(255, 176, 96), start = 0.8 * S,
	},
	orb = {
		name = "Bounce Orb", speed = 19 * S, gravity = 7 * S, life = 3.2, size = 0.2 * S, bounce = 0.78, grip = 1, bounces = 3,
		near = 2.6 * S, arm = 0.25, inherit = 0.3,
		radius = 4 * S, damage = 150, floor = 0.35, push = 8 * S, up = 3 * S, selfMult = 1,
		color = Color3.fromRGB(63, 246, 255), start = 0.7 * S,
	},
	disc = {
		name = "Saucer Launcher", speed = 34 * S, gravity = 0, life = 2, size = 0.15 * S, bounce = 1, grip = 1, bounces = 2, inherit = 0,
		direct = true, reach = 0.3 * S, damage = 58, push = 2.5 * S, selfMult = 0.5, -- your own disc coming back hurts half as much
		color = Color3.fromRGB(255, 160, 64), start = 0.6 * S,
	},
	frag = {
		name = "Frag", speed = 17 * S, lift = 3 * S, gravity = 15 * S, life = 2.2, size = 0.11 * S, bounce = 0.42, grip = 0.7,
		inherit = 0.5, radius = 6 * S, damage = 125, floor = 0, push = 12 * S, up = 4 * S, selfMult = 1,
		color = Color3.fromRGB(255, 160, 64), start = 0.5 * S,
	},
	-- The browser game has the Pulse's model but no rules for it, so these numbers are new. It empties shields and leaves
	-- health alone: throw it, then finish them with a headshot. GUESS: tune by feel.
	pulse = {
		name = "Pulse", speed = 17 * S, lift = 3 * S, gravity = 15 * S, life = 1.5, size = 0.11 * S, bounce = 0.42, grip = 0.7,
		inherit = 0.5, radius = 5 * S, damage = 110, floor = 0.3, push = 0, up = 0, selfMult = 1, shieldOnly = true,
		color = Color3.fromRGB(63, 246, 255), start = 0.5 * S,
	},
}

T.Grenades = {
	order = { "frag", "pulse" },
	start = { frag = 2, pulse = 0 },
	max = { frag = 4, pulse = 2 },
	perPickup = 2,
	respawn = 20,
	cooldown = 0.9,
}

-- Deaths (KICK in game.js, DEATH_FX in config.js): how hard a kill throws the body, in studs a second, and how often it
-- bursts the body or melts it instead. By weapon name, as in the kill feed.
T.Deaths = {
	kick = {
		["Ion Cleaver"] = 5 * S, ["Comet Launcher"] = 6 * S, ["Scatter Cannon"] = 5 * S, ["Longshot Rail"] = 4.5 * S,
		["Saucer Launcher"] = 2.5 * S, ["Coil Marksman"] = 2.5 * S,
		["Bounce Orb"] = 5 * S, ["Frag"] = 5 * S, ["Melee"] = 4 * S, ["Melee (from behind)"] = 4 * S,
	},
	otherKick = 1.6 * S,
	explode = { ["Comet Launcher"] = 0.75, ["Bounce Orb"] = 0.5, ["Scatter Cannon"] = 0.4, ["Longshot Rail"] = 0.35 },
	melt = { ["Ion Cleaver"] = 1 },
}

-- Cheat checks (server Guard, Rewind and Suspicion). Too tight and players on bad connections get sent back or lose hits;
-- too loose and cheats get through. Lengths in studs, times in seconds.
T.FairPlay = {
	-- movement
	speedSlack = 1.15, -- how much faster than walking is still fine
	speedRoom = 2 * S, -- how far ahead of that anyone may get
	stallTime = 0.75, -- after a stalled connection, this much walking may arrive at once
	hangTime = 1.5, -- someone who hangs in the air without moving is taken for a stalled connection for this long
	heightRoom = 1.4 * S, -- more in Low Orbit, as much as everyone stays longer in the air
	jumpSlack = 1.06, -- Roblox throws a jump up this much faster than JumpPower
	wallStall = 0.2, -- after a stall this long, a step through a corner is not held against them
	pushMin = 2, pushMax = 5, -- how long a blast may carry someone: at least, and at most
	frostRate = 0.7, -- how fast someone the Chill Ray hits has to slow down: this much more of T.Chill.slow each second
	padSlack = 1 * S,
	floatRoom = 1 * S, -- this near a room with light gravity (Spindle's atrium), someone may already float
	footWidth = 3, footSlack = 1.5, footLift = 2, -- a little wider than a body
	touchWidth = 3.5, slideFall = 4, -- someone touching a wall may fall as slowly as this, in studs a second
	settle = 1, settleReach = 10, -- after being placed: unchecked for this long, and then no further off than this plus walking
	-- shots
	fireSlack = 0.25, -- how early a shot may arrive. The rate over time stays exact.
	fireAhead = 1.6, -- shots that come faster than the gun fires are a strike once they add up to this much time
	swapTime = 0.25, -- between shots from two guns (client Weapons.swap)
	rewind = 1, -- a hit counts on anywhere the victim was in this time
	sampleEvery = 1 / 30,
	bodySlack = 2.5, -- how far off the hitbox a hit may be
	headSlack = 1, -- further off than this, a headshot counts as a body shot
	lineSlack = 0.5, -- how far a hit may be from the line of the shot
	eyeSlack = 6, eyeLead = 0.1, -- how far the shot may start from the head, plus this many seconds of movement
	facing = 0.87, -- 30 degrees: how far the body may point away from a shot that hit
	aimShots = 60, aimHits = 0.95, aimHeads = 0.75, aimRange = 8 * S, -- out of this many shots, more than this is not human
	-- strikes
	weights = {
		speed = 3, height = 3, wall = 3, blink = 0.5, -- movement
		rate = 0.5, line = 4, body = 0.5, eyes = 0.5, facing = 0.5, -- shots
		aim = 10, -- as much as reportAt: 60 shots take so long that a smaller score fades before the next strike
		flood = 2,
	},
	strikeGap = 0.25, -- strikes of one kind closer together than this count once
	fade = 0.1, -- how much score goes away each second
	reportAt = 10, kickAt = 30, scoreMax = 40,
	messageRate = 60, messageBurst = 150, -- messages a player may send, each second and at once
}

T.Teams = {
	{ name = "Ember", color = Color3.fromRGB(255, 106, 31) },
	{ name = "Tide", color = Color3.fromRGB(47, 164, 217) },
}

-- The crown and rivals (server Crown.luau and Rivals.luau). `goal` times earns `item`. What they give is only for show.
T.Crown = { bolts = 10, xp = 50, goal = 10, item = "helmet_regent" }
T.Rivals = {
	deaths = 2, -- to the same opponent, before they can become your rival
	bolts = 10, xp = 50,
	botBolts = 5, botXp = 25, -- for beating a bot
	goal = 10, item = "pistol_grudge",
}

-- Game modes. slots: how many fighters a match is filled up to with bots. points: what scores, "kills", "hill" or "wire".
-- party: only in the vote while party modes are on (T.Playlist).
T.Modes = {
	ffa = { name = "Free-for-all", team = false, slots = 6, points = "kills", limit = 15, goal = "First to 15 kills" },
	slayer = { name = "Team Slayer", team = true, slots = 8, points = "kills", limit = 50, goal = "First team to 50 kills" },
	hill = { name = "Hill Hop", team = true, slots = 8, points = "hill", limit = 100, goal = "Hold the hill for 100 seconds" },
	hillffa = { name = "Free-for-all Hill Hop", team = false, slots = 6, points = "hill", limit = 60, goal = "Hold the hill alone for 60 seconds" },
	wire = { name = "Live Wire", team = true, slots = 8, points = "wire", limit = 100, goal = "Hold the Live Wire for 100 seconds", party = true },
	wireffa = { name = "Free-for-all Live Wire", team = false, slots = 6, points = "wire", limit = 60, goal = "Hold the Live Wire for 60 seconds", party = true },
}

-- Party rules, laid over any mode by adding their ids to its own with a +: "slayer+grabbag+orbit" (shared/Party.luau).
-- As in the browser game (GRAB_BAG, LOW_ORBIT and FUNHOUSE in config.js). `front`: goes before the mode's name.
T.Party = {
	order = { "grabbag", "orbit", "bighead", "bighands", "bobble", "confetti" },
	grabbag = {
		name = "Grab Bag", front = true,
		-- two different guns each life, drawn by these weights, with their reserve times `reserve` (or `reserves`, for some)
		weights = {
			carbine = 1, pistol = 0.8, arc = 1, marksman = 1, scatter = 0.7, rail = 0.45, orb = 0.45, blade = 0.45, rocket = 0.45, saucer = 0.9,
			chill = 0.9,
		},
		reserve = 1.5, reserves = { orb = 2, blade = 1 },
		frags = { 1, 3 },
	},
	orbit = { name = "Low Orbit", front = true, gravity = 0.45, jump = 0.85 },
	bighead = { name = "Big Head", scale = 3, hit = 2.6 }, -- hit: how much bigger the part you can shoot is
	bighands = { name = "Big Hands", scale = 2.6, reach = 1.5, lunge = 1.3, push = 1.8 },
	bobble = {
		name = "Bobblehead", scale = 1.35, hit = 1.35,
		spring = 140, damp = 7, drive = 0.02, -- drive: how far the head leans for each m/s^2
		pop = 8.5 * S, -- how fast a helmet pops off
	},
	confetti = {
		name = "Confetti Kills", speed = 6.5 * S, maxAir = 12,
		puff = 24, -- scraps when a power weapon bursts a body in any mode, or a helmet pops off
		pieces = 70, most = 2100, -- the browser game has 220 a death and 30,000 in all, but here every scrap is a Part
		colors = {
			Color3.fromHex("ff3d8b"), Color3.fromHex("3ff6ff"), Color3.fromHex("ffe14a"), Color3.fromHex("7dff6a"), Color3.fromHex("ff8a2a"),
			Color3.fromHex("b47bff"), Color3.fromHex("ffffff"),
		},
	},
}

-- When party modes are in the vote, and which. These are only the defaults: the published game reads PartyWhen, PartyCards
-- and PartyPlaylist from its Configs page on Creator Hub, which needs no new build (server Playlist.luau).
T.Playlist = {
	when = "always", -- or "weekend", or "off"
	from = { 6, 17 }, -- a weekend, in UTC: Friday 17:00 (days count from Sunday, 1)
	to = { 2, 8 }, -- to Monday 08:00
	cards = 2, -- how many of the three choices are party modes; the rest are regular ones
	modes = {
		"slayer+grabbag", "ffa+grabbag", "slayer+orbit", "hill+orbit", "slayer+grabbag+orbit", "wire", "wireffa",
		"slayer+bighead+confetti", "hill+bobble+confetti", "slayer+bighands+confetti",
	},
}

-- Live Wire (config.js MODES.wire): a core lies on the map. Pick it up and your team scores a point a second, but you can't
-- shoot while you hold it, only swing it. In free-for-all it scores for you alone.
T.Wire = {
	reach = 1.4 * S,
	returnAfter = 15, -- seconds a dropped one lies there before it goes back
	color = Color3.fromRGB(255, 240, 74), -- while nobody has it
}

-- In a free-for-all, the hill or the core is green while it is yours and red while it is someone else's (stateColor in modes.js).
T.Held = { mine = Color3.fromRGB(109, 255, 138), theirs = Color3.fromRGB(255, 79, 106) }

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
