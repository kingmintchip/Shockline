-- Levels and challenges: what earns XP and Bolts, how much each level takes, what levels give, and what there is to do each day and
-- week. The server counts (server Progress.luau); clients only show it (client Progress.luau).
-- Everything here is for show. Nothing earned may change a fight.
local Levels = {}

Levels.XP = {
	kill = 5,
	match = 100, -- finishing one you took part in
	win = 50, -- on top of that
	daily = 100, -- for each daily challenge
	weekly = 400,
}

-- Bolts, to spend in the shop: about 20 a match, so the cheapest things in it (200) take some ten matches, or fewer with
-- challenges.
Levels.BOLTS = {
	match = 15,
	win = 10, -- on top of that
	daily = 10,
	weekly = 50,
}

-- XP from level n to n + 1: 200 at first, 50 more each time, and never more than 600. A match gives about 150 to 200, so
-- level 5 is one evening and level 20 about fifty matches, fewer with challenges.
function Levels.needed(level: number): number
	return math.min(600, 150 + 50 * level)
end

-- The level this much XP makes, how far into it you are, and what the next one takes.
function Levels.of(xp: number): (number, number, number)
	local level, left = 1, xp
	while left >= Levels.needed(level) do
		left -= Levels.needed(level)
		level += 1
	end
	return level, left, Levels.needed(level)
end

-- [level] = what it gives, by its id in Cosmetics.luau
Levels.REWARDS = {
	[3] = "trim_gold",
	[5] = "helmet_dome",
	[8] = "trim_mint",
	[12] = "trim_violet",
	[15] = "helmet_porthole",
	[20] = "trim_pearl",
}

-- The next level above this one that gives something, and what. nil after the last.
function Levels.nextReward(level: number): (number?, string?)
	local best: number? = nil
	for at in Levels.REWARDS do
		if at > level and (not best or at < best) then
			best = at
		end
	end
	return best, if best then Levels.REWARDS[best] else nil
end

-- `count` is what the server counts towards it (server Progress.luau). Ids are saved, so don't reuse one for something else.
export type Challenge = { id: string, count: string, goal: number, text: string }

-- Each day has one challenge from each of these lists, the same for everyone, and each week likewise. The lists have
-- different lengths on purpose, so the same three rarely meet twice.
local DAILY: { { Challenge } } = {
	{
		{ id = "d_match3", count = "match", goal = 3, text = "Finish 3 matches" },
		{ id = "d_win1", count = "win", goal = 1, text = "Win a match" },
		{ id = "d_kill25", count = "kill", goal = 25, text = "Get 25 kills" },
	},
	{
		{ id = "d_carbine10", count = "carbine", goal = 10, text = "Get 10 Carbine kills" },
		{ id = "d_melee5", count = "melee", goal = 5, text = "Get 5 melee kills" },
		{ id = "d_power5", count = "power", goal = 5, text = "Get 5 power weapon kills" },
		{ id = "d_pistol8", count = "pistol", goal = 8, text = "Get 8 Mag Pistol kills" },
		{ id = "d_grenade3", count = "grenade", goal = 3, text = "Get 3 grenade kills" },
	},
	{
		{ id = "d_shield20", count = "shield", goal = 20, text = "Break 20 shields" },
		{ id = "d_head5", count = "head", goal = 5, text = "Get 5 headshot kills" },
		{ id = "d_streak2", count = "streak", goal = 2, text = "3 kills in one life, twice" },
		{ id = "d_field5", count = "field", goal = 5, text = "Get 5 field weapon kills" },
	},
}
local WEEKLY: { { Challenge } } = {
	{
		{ id = "w_match12", count = "match", goal = 12, text = "Finish 12 matches" },
		{ id = "w_win6", count = "win", goal = 6, text = "Win 6 matches" },
	},
	{
		{ id = "w_kill120", count = "kill", goal = 120, text = "Get 120 kills" },
		{ id = "w_shield100", count = "shield", goal = 100, text = "Break 100 shields" },
		{ id = "w_head30", count = "head", goal = 30, text = "Get 30 headshot kills" },
	},
	{
		{ id = "w_power25", count = "power", goal = 25, text = "Get 25 power weapon kills" },
		{ id = "w_melee20", count = "melee", goal = 20, text = "Get 20 melee kills" },
		{ id = "w_hill180", count = "hill", goal = 180, text = "Hold a hill or core 3 minutes" },
		{ id = "w_grenade12", count = "grenade", goal = 12, text = "Get 12 grenade kills" },
		{ id = "w_streak10", count = "streak", goal = 10, text = "3 kills in one life, 10 times" },
	},
}

local DAY = 86400

-- Days and weeks change at midnight UTC, weeks on Mondays (day 0, in 1970, was a Thursday).
function Levels.day(time: number): number
	return time // DAY
end

function Levels.week(time: number): number
	return (time // DAY + 3) // 7
end

-- Seconds until the next day, and until the next week.
function Levels.resets(time: number): (number, number)
	return DAY - time % DAY, 7 * DAY - (time + 3 * DAY) % (7 * DAY)
end

local function pick(lists: { { Challenge } }, turn: number): { Challenge }
	local out = {}
	for i, list in lists do
		out[i] = list[turn % #list + 1]
	end
	return out
end

function Levels.daily(day: number): { Challenge }
	return pick(DAILY, day)
end

function Levels.weekly(week: number): { Challenge }
	return pick(WEEKLY, week)
end

return Levels
