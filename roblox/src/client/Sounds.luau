-- What each sound is: only data. Audio.luau plays them, and SoundIds.luau has the uploaded files.
--   files   the recordings to pick from; the name itself if left out
--   volume  1 is a gun in your own hands (volumes follow src/game.js)
--   range   metres at which it is half as loud, from someone else; 12 if left out
--   vary    how much the pitch wanders each time, 0.03 if left out
--   dry     a cue in your helmet: no echo from the map
export type Sound = { files: { string }?, volume: number, range: number?, vary: number?, dry: boolean? }

local Sounds = {}

local function takes(name: string, count: number): { string }
	local list = {}
	for i = 1, count do
		list[i] = `{name}_{i}`
	end
	return list
end

Sounds.list = {
	-- shots, by weapon id
	carbine = { files = takes("carbine", 4), volume = 0.9 },
	pistol = { files = takes("pistol", 4), volume = 0.9 },
	scatter = { files = takes("scatter", 3), volume = 1, range = 15 },
	rail = { files = takes("rail", 3), volume = 1, range = 20 },
	orb = { files = takes("orb", 2), volume = 0.9 },
	rocket = { files = takes("rocket", 2), volume = 1, range = 15 },
	arc = { files = takes("arc", 4), volume = 0.65 },
	marksman = { files = takes("marksman", 3), volume = 0.9, range = 16 },
	saucer = { volume = 0.8 },
	chill = { volume = 0.35, vary = 0.12, range = 8 },
	carbineTail = { files = takes("carbineTail", 2), volume = 0.75 },
	arcEnd = { files = takes("arcEnd", 1), volume = 0.7 },

	-- handling
	magOut = { volume = 0.5, range = 4 },
	magIn = { volume = 0.6, range = 4 },
	slide = { volume = 0.6, range = 4 },
	shell = { volume = 0.55, range = 4 },
	pump = { volume = 0.65, range = 5 },
	cell = { volume = 0.6, range = 4 },
	round = { volume = 0.65, range = 5 },
	core = { volume = 0.6, range = 4 },
	swap = { volume = 0.45, range = 3 },
	empty = { volume = 0.5 },
	throw = { volume = 0.55, range = 5 },

	-- melee and the Ion Cleaver
	whoosh = { volume = 0.6, range = 5 },
	lunge = { volume = 0.6, range = 6 },
	melee = { files = takes("melee", 3), volume = 1 },
	meleeKill = { files = takes("meleeKill", 2), volume = 1 },
	bladeWind = { volume = 0.6, range = 7 },
	bladeCharge = { volume = 0.6, range = 8 },
	bladeStrike = { volume = 0.85, range = 8 },
	bladeKill = { volume = 1 },

	-- in the air, and bursting
	bounce = { volume = 0.6, range = 7, vary = 0.08 },
	orbBounce = { volume = 0.7, range = 9 },
	ricochet = { volume = 0.6, range = 9, vary = 0.08 },
	discHit = { volume = 0.7 },
	explosion = { files = takes("explosion", 3), volume = 1.2, range = 20 },
	pulse = { volume = 1, range = 16 },

	-- hits, shields and deaths
	hitShield = { volume = 0.5, range = 6, vary = 0.05 },
	hitBody = { volume = 0.55, range = 6, vary = 0.05 },
	head = { volume = 0.6, dry = true },
	hurt = { volume = 0.7, vary = 0.06 },
	shieldPop = { volume = 0.9 },
	shieldCharge = { volume = 0.5, vary = 0, dry = true },
	alarm = { volume = 0.28, vary = 0, dry = true },
	kill = { volume = 0.65, vary = 0, dry = true },
	death = { volume = 0.7 },
	gib = { volume = 1 },
	melt = { volume = 0.9 },

	-- moving about, and cues
	pickup = { volume = 0.6 },
	health = { volume = 0.6 },
	land = { volume = 0.5 },
	pad = { volume = 0.6, range = 7 },
	lanesOn = { volume = 0.45 },
	lanesOff = { volume = 0.45 },
} :: { [string]: Sound }

-- What follows once a gun has been quiet for this many seconds: the room ringing on, the coils winding down.
Sounds.after = {
	carbine = { sound = "carbineTail", wait = 0.12 },
	arc = { sound = "arcEnd", wait = 0.15 },
} :: { [string]: { sound: string, wait: number } }

-- Reloads: { how far in (0 to 1), sound }, to match the hands in GunAnim.luau. Unknown guns use the Carbine's.
Sounds.reload = {
	carbine = { { 0.23, "magOut" }, { 0.62, "magIn" } },
	pistol = { { 0.21, "magOut" }, { 0.50, "magIn" }, { 0.69, "slide" } },
	rail = { { 0.21, "magOut" }, { 0.66, "cell" } },
	scatter = { { 0.25, "shell" }, { 0.45, "shell" }, { 0.65, "shell" }, { 0.81, "pump" } },
	rocket = { { 0.60, "round" } },
	orb = { { 0.61, "core" } },
	arc = { { 0.19, "magOut" }, { 0.62, "cell" } },
	marksman = { { 0.25, "magOut" }, { 0.65, "magIn" } },
	saucer = { { 0.20, "magOut" }, { 0.64, "round" } },
	chill = { { 0.19, "magOut" }, { 0.65, "cell" } },
} :: { [string]: { { any } } }

-- What a burst sounds like, by kind (T.Projectiles, or "cut" for the Ion Cleaver).
Sounds.boom = {
	comet = { "explosion" }, frag = { "explosion" }, orb = { "explosion", "shieldPop" }, pulse = { "pulse" }, disc = { "discHit" }, cut = { "bladeKill" },
} :: { [string]: { string } }

Sounds.bounce = { frag = "bounce", pulse = "bounce", orb = "orbBounce", disc = "ricochet" } :: { [string]: string }

-- How each map rings, after SPACES in src/audio.js: seconds of echo, how loud it is (dB), and the highest pitch it keeps.
Sounds.spaces = {
	confetti = { decay = 1.8, wet = -14, high = 7000 }, -- tiled hall: bright and roomy
	gunmetal = { decay = 0.9, wet = -13, high = 9000 }, -- tight chrome shaft: short and ringing
	starlite = { decay = 0.8, wet = -19, high = 5000 }, -- open desert night: nearly dry
} :: { [string]: { decay: number, wet: number, high: number } }
Sounds.ambience = 0.3 -- volume of each map's own loop, amb_<map>

return Sounds
