-- Gives players Roblox badges for milestones. The list and their ids are in shared/Rewards.luau; one without an id is skipped.
-- What earns a badge is read from the saved data, so someone who earned it before it existed gets it when they next join or
-- finish a match. Badges Roblox has given are remembered there too, so we don't ask it again and again.
local BadgeService = game:GetService("BadgeService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local Levels = require(Shared.Levels)
local R = require(Shared.Rewards)
local Events = require(script.Parent.Events)
local Profile = require(script.Parent.Profile)

local Badges = {}

local EARNED: { [string]: (data: any) -> boolean } = {
	first_match = function(data) return data.stats.matches >= 1 end,
	first_win = function(data) return data.stats.wins >= 1 end,
	streak3 = function(data) return data.streak >= 3 end,
	kills100 = function(data) return data.stats.kills >= 100 end,
	level10 = function(data) return (Levels.of(data.xp)) >= 10 end,
}
Badges.earned = EARNED

local asking: { [Player]: boolean } = {}

-- True once they have it, also if they had it already.
local function award(p: Player, id: number): boolean
	local ok, given = pcall(function()
		return (BadgeService :: any):AwardBadgeAsync(p.UserId, id)
	end)
	if ok and given then
		return true
	end
	local ok2, has = pcall(function()
		return BadgeService:UserHasBadgeAsync(p.UserId, id)
	end)
	return ok2 and has == true
end

local function check(p: Player)
	if asking[p] then
		return
	end
	asking[p] = true
	for _, badge in R.BADGES do
		local data = Profile.get(p)
		if data and badge.id and not data.badges[badge.key] and EARNED[badge.key](data) and award(p, badge.id) then
			data = Profile.get(p) -- it may have been loaded afresh meanwhile
			if data then
				data.badges[badge.key] = true
			end
		end
	end
	asking[p] = nil
end

function Badges.start()
	Profile.onLoaded(check)
	Events.on("finished", function()
		task.wait(1) -- the match is added to their stats right after this
		for _, p in Players:GetPlayers() do
			task.spawn(check, p)
		end
	end)
end

return Badges
