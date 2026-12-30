-- Rewards for coming back: a daily one, playtime, joining the community, and badges. The numbers and ids; the server hands them
-- out (server Rewards.luau and Badges.luau), clients show them (client Rewards.luau).
-- Codes aren't here: they are on the experience's Configs page, so clients can't read them (server Codes.luau).
-- Everything here is for show. Nothing earned may change a fight.
local Rewards = {}

-- Bolts for the first, second... day you claim, then from the start again. Missing a day doesn't set you back.
Rewards.DAILY = { 10, 10, 10, 15, 15, 15, 40 }

-- Bolts for playing this many minutes in a day (UTC). Only time spent fighting counts.
Rewards.PLAYTIME = {
	{ minutes = 10, bolts = 5 },
	{ minutes = 25, bolts = 10 },
	{ minutes = 45, bolts = 15 },
}

-- The Roblox community that owns the game, and what its members get. 0 until there is one, which hides the reward.
Rewards.GROUP = 0
Rewards.GROUP_ITEM = "trim_crew"

-- Roblox badges. `id` is what Roblox calls it, from the Creator Hub; one without an id isn't given out yet, and players who
-- have earned it get it on their next visit once it has one. `key` is saved in players' data, so never rename or reuse one.
-- What earns each is in server Badges.luau.
Rewards.BADGES = {
	{ key = "first_match", name = "Welcome to Shockline", about = "Finish a match.", id = 2018912614253053 :: number? },
	{ key = "first_win", name = "First Win", about = "Win a match.", id = 2693610755215874 :: number? },
	{ key = "streak3", name = "On a Roll", about = "Win three matches in a row.", id = 3105010810916850 :: number? },
	{ key = "kills100", name = "Hundred Down", about = "Get 100 kills.", id = 3646167906482196 :: number? },
	{ key = "level10", name = "Regular", about = "Reach level 10.", id = 2309857014551858 :: number? },
}

-- Which of DAILY comes next for someone who has claimed this many.
function Rewards.nextDay(claimed: number): number
	return claimed % #Rewards.DAILY + 1
end

return Rewards
