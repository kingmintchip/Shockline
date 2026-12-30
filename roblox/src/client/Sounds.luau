-- What makes which sound: only data. Audio.luau plays them, Recordings.luau has how loud each one is, and SoundIds.luau has
-- the uploaded files. The sounds, and when and how loud they play, are the browser game's (src/audio.js, src/game.js).
local Sounds = {}

-- How loud everyone else's are right beside you, where that isn't 1.
Sounds.others = { explosion = 1.2, carbineTail = 0.6, shieldPop = 0.8, death = 0.6, bounce = 0.7 } :: { [string]: number }

-- What a burst sounds like, by kind (T.Projectiles, or "cut" for the Ion Cleaver), and how loud.
Sounds.boom = {
	comet = { explosion = 1 }, frag = { explosion = 1 }, disc = { discHit = 1 }, cut = { meleeKill = 1, bladeKill = 1 },
	orb = { explosion = 0.83, shieldPop = 1 },
	pulse = { explosion = 0.46, shieldPop = 1 }, -- not in the browser game: its small blast, and a shield breaking
} :: { [string]: { [string]: number } }

Sounds.bounce = { frag = "bounce", pulse = "bounce", orb = "orbBounce", disc = "ricochet" } :: { [string]: string }

return Sounds
