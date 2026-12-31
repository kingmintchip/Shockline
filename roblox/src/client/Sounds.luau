-- What makes which sound: only data. Audio.luau plays them, Recordings.luau has how loud each one is, and SoundIds.luau has
-- the uploaded files. When they play is the browser game's (src/audio.js, src/game.js). The sounds themselves are Bank.luau's own once its
-- file is uploaded; until then, and for anything not in it, they are the browser game's recordings.
local Sounds = {}

-- How loud everyone else's are right beside you, where that isn't 1.
Sounds.others = { explosion = 1.2, carbineTail = 0.6, shieldPop = 0.8, death = 0.6, bounce = 0.7 } :: { [string]: number }

-- Your own that play louder than the browser game's (its recordings only, not Bank.luau's), by how many times. There, a swing is far under the guns and hard to hear.
Sounds.louder = { whoosh = 6, lunge = 4 } :: { [string]: number }

-- What a burst sounds like, by kind (T.Projectiles, or "cut" for the Ion Cleaver), and how loud.
Sounds.boom = {
	comet = { explosion = 1 }, frag = { explosion = 1 }, disc = { discHit = 1 }, cut = { meleeKill = 1, bladeKill = 1 },
	orb = { explosion = 0.83, shieldPop = 1 },
	pulse = { explosion = 0.46, shieldPop = 1 }, -- not in the browser game: its small blast, and a shield breaking
} :: { [string]: { [string]: number } }

Sounds.bounce = { frag = "bounce", pulse = "bounce", orb = "orbBounce", disc = "ricochet" } :: { [string]: string }

-- Kills in a row, each within this many seconds of the last, climb a scale: how many semitones up the second, third and so on play.
Sounds.SPREE = 8
Sounds.climb = { 0, 3, 5, 7, 10, 12 }

return Sounds
