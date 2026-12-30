-- Seasonal hats: says which season it is, counts the matches each player finishes in it, and hands out its hats. The seasons, the
-- numbers and the rules are in shared/Seasons.luau; server Cosmetics.luau puts the hats on.
-- Saved as `season`: { id, year, matches, found }, for the last season they played in. Coming back next year starts it afresh,
-- so a second hat can be found then.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local Catalogue = require(Shared.Cosmetics)
local Offers = require(Shared.Shop)
local Rules = require(Shared.Seasons)
local Config = require(script.Parent.Config)
local Cosmetics = require(script.Parent.Cosmetics)
local Events = require(script.Parent.Events)
local Profile = require(script.Parent.Profile)
local Units = require(script.Parent.Units)

local Seasons = {}

local LOOK_EVERY = 30 -- seconds between two looks at the calendar

local function now(): (Rules.Season?, number)
	local s, year = Rules.at(os.time())
	return Rules.get(Config.season) or s, year
end

-- Those they could find: not theirs yet, and not bought a moment ago.
local function left(data, s: Rules.Season): { string }
	local list = {}
	for _, hat in s.find do
		local coming = false
		for offer in data.paying do
			coming = coming or (Offers.offers[offer] ~= nil and table.find(Offers.offers[offer].items, hat) ~= nil)
		end
		if not data.owned[hat] and not coming then
			table.insert(list, hat)
		end
	end
	return list
end

-- They took part in a match that has just finished (server Progress.luau).
local function onPlayed(p: Player)
	local s, year = now()
	local data = Profile.get(p)
	if not s or not data then
		return
	end
	local mine = data.season
	if mine.id ~= s.id or mine.year ~= year then
		mine = { id = s.id, year = year, matches = 0, found = false }
		data.season = mine
	end
	mine.matches += 1
	if not data.owned[s.earn] then
		local name = Catalogue.items[s.earn].name
		if mine.matches >= Rules.MATCHES then
			Cosmetics.grant(p, s.earn)
			Units.hud(p, "say", `{s.name} hat earned: {name}! It's in your locker`)
		else
			Units.hud(p, "say", `{mine.matches} of {Rules.MATCHES} matches for the {name}`)
		end
	end
	local list = left(data, s)
	if not mine.found and #list > 0 and (mine.matches >= Rules.SURE or math.random() < Rules.CHANCE) then
		local hat = list[math.random(#list)]
		mine.found = true
		Cosmetics.grant(p, hat)
		Units.hud(p, "say", `You found a hat: {Catalogue.items[hat].name}! It's in your locker`)
	end
end

local function look()
	local s = now()
	local id = if s then s.id else nil
	if workspace:GetAttribute("Season") ~= id then
		workspace:SetAttribute("Season", id)
		for _, p in Players:GetPlayers() do
			Cosmetics.hat(p)
		end
	end
end

-- Before players' data arrives, so their hats are right from the start.
function Seasons.start()
	look()
	Events.on("played", onPlayed)
	task.spawn(function()
		while true do
			task.wait(LOOK_EVERY)
			look()
		end
	end)
end

return Seasons
