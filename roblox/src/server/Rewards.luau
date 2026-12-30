-- Hands out the daily reward, Bolts for playtime, and the reward for joining the community. The numbers are in
-- shared/Rewards.luau; codes are in Codes.luau. Days change at midnight UTC, like challenges and the shop.
-- The daily one waits to be claimed; playtime pays by itself. Clients read the player attribute Rewards, nil until their data
-- is in: JSON of { today's is ready, days claimed so far, minutes played today, has the community's reward }.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local Levels = require(Shared.Levels)
local R = require(Shared.Rewards)
local Bolts = require(script.Parent.Bolts)
local Codes = require(script.Parent.Codes)
local Cosmetics = require(script.Parent.Cosmetics)
local Events = require(script.Parent.Events)
local Profile = require(script.Parent.Profile)
local Remotes = require(script.Parent.Remotes)
local Suspicion = require(script.Parent.Suspicion)
local Units = require(script.Parent.Units)

local Rewards = {}

local EVERY = 5 -- seconds between counts of playtime
local STILL_PLAYING = 90 -- seconds after someone last did something in a fight that still count: a death, or a wait in the lobby
local TRY_GAP = 1 -- seconds between two codes from the same player, so nobody can guess through them all

local active: { [Player]: number } = {} -- os.clock when they last did something
local tried: { [Player]: number } = {}
local checking: { [Player]: boolean } = {}

local function say(p: Player, ...)
	Remotes.Rewards:FireClient(p, ...)
end

local function show(p: Player, r)
	local today = Levels.day(os.time())
	local minutes = if r.playDay == today then r.played // 60 else 0
	p:SetAttribute("Rewards", HttpService:JSONEncode({ r.day < today, r.days, minutes, r.group }))
end

-- Counts `seconds` of play, and pays for what that reaches.
local function played(p: Player, r, seconds: number)
	local before = r.played
	r.played += seconds
	for _, step in R.PLAYTIME do
		local at = step.minutes * 60
		if before < at and r.played >= at then
			Bolts.gift(p, step.bolts, "playtime")
			Events.tell("reward", p, "playtime", step.minutes)
			say(p, "playtime", step.bolts, step.minutes)
		end
	end
end

local function count()
	local today, now = Levels.day(os.time()), os.clock()
	for _, p in Players:GetPlayers() do
		local data = Profile.get(p)
		if data then
			local r = data.rewards
			if r.playDay ~= today then
				r.playDay, r.played = today, 0
			end
			if now - (active[p] or -math.huge) < STILL_PLAYING then
				played(p, r, EVERY)
			end
			show(p, r)
		end
	end
end

local function claimDaily(p: Player, r)
	local today = Levels.day(os.time())
	if r.day >= today then
		return
	end
	local n = R.nextDay(r.days)
	r.day = today
	r.days += 1
	Bolts.gift(p, R.DAILY[n], "daily")
	Events.tell("reward", p, "daily", n)
	show(p, r)
	say(p, "daily", R.DAILY[n])
	task.spawn(Profile.save, p)
end

local function claimGroup(p: Player)
	local data = Profile.get(p)
	if R.GROUP == 0 or checking[p] or not data or data.rewards.group then
		return
	end
	checking[p] = true
	local ok, member = pcall(function()
		return (p :: any):IsInGroupAsync(R.GROUP)
	end)
	checking[p] = nil
	data = Profile.get(p) -- it may have been loaded afresh meanwhile
	if not data or data.rewards.group then
		return
	elseif not ok or not member then
		say(p, "group", false) -- Roblox may take a minute to tell servers
		return
	end
	data.rewards.group = true
	Cosmetics.grant(p, R.GROUP_ITEM)
	Events.tell("reward", p, "group", R.GROUP_ITEM)
	show(p, data.rewards)
	say(p, "group", true)
	task.spawn(Profile.save, p)
end

-- Takes anything, since clients send it.
local function onRequest(p: Player, what: any, text: any)
	local data = Profile.get(p)
	if what == "code" and type(text) == "string" then
		local now = os.clock()
		if now - (tried[p] or -math.huge) < TRY_GAP then
			say(p, "code", "slow")
			return
		end
		tried[p] = now
		say(p, "code", Codes.use(p, text))
	elseif what == "daily" and data then
		claimDaily(p, data.rewards)
	elseif what == "group" then
		claimGroup(p)
	end
end

function Rewards.start()
	Profile.onLoaded(function(p: Player)
		show(p, Profile.get(p).rewards)
	end)
	local function did(u)
		if u and Units.isPlayer(u) then
			active[u] = os.clock()
		end
	end
	Events.on("shot", did)
	Events.on("hill", did)
	Events.on("hurt", function(_, attacker)
		did(attacker)
	end)
	Suspicion.listen(Remotes.Rewards, onRequest)
	Players.PlayerRemoving:Connect(function(p)
		active[p], tried[p], checking[p] = nil, nil, nil
	end)
	task.spawn(function()
		while true do
			task.wait(EVERY)
			count()
		end
	end)
end

return Rewards
