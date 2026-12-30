-- Player analytics: sends what players do to Roblox, to read in the Creator Hub under Analytics. README.md says which
-- question each event answers. Roblox only takes events from the published game. Set the AnalyticsLog attribute on the
-- Main script to print them to the server log instead, in Studio too.
--
-- Roblox allows 120 events a minute plus 20 for each player online, over all servers. So nothing is sent as it happens
-- in a fight: guns are added up and sent once per player per match.
-- Every event says what the player is on (phone, tablet, computer or console). Their client tells us (client Device.luau), so
-- events wait for that, but never longer than WAIT.
local AnalyticsService = game:GetService("AnalyticsService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Config = require(script.Parent.Config)
local Events = require(script.Parent.Events)
local Host = require(script.Parent.Host)
local Modes = require(script.Parent.Modes)
local Remotes = require(script.Parent.Remotes)
local Suspicion = require(script.Parent.Suspicion)
local World = require(script.Parent.World)

local Analytics = {}

local WAIT = 10 -- seconds
local FRAMES_GAP = 25 -- seconds between two reports of the frame rate; clients send one a match, after 30 seconds or more
local DEVICES = { phone = true, tablet = true, computer = true, console = true }
-- How far someone got, in order. New players' first visits make the funnel "Onboarding" out of these; for everyone, the last
-- one reached goes with the event for leaving.
local STAGES = { "Joined", "Landed on a map", "Fired", "Hit someone", "Finished a match", "Started another match" }
local SHOP = { "Opened", "Looked at an item", "Asked to buy", "Bought" }

type Use = { shots: number, hits: number, kills: number }
type Record = {
	joined: number, -- os.clock
	device: string?,
	ready: boolean, -- events may go out
	waiting: { () -> () },
	stage: number,
	match: string?, -- the id of the match they are in
	over: boolean, -- they have finished one, and not started another yet
	guns: { [string]: Use }, -- in this match, by the weapon's name
	shop: string?, -- the id of this visit to the shop
	framesAt: number, -- when they last said how smoothly a match ran
}
local records: { [Player]: Record } = {}
local live = not RunService:IsStudio()
local warned = false

local function deliver(method: string, p: Player, ...)
	if Config.analyticsLog then
		local words = {}
		for i = 1, select("#", ...) do
			local v = select(i, ...)
			table.insert(words, if type(v) == "table" then HttpService:JSONEncode(v) else tostring(v))
		end
		print(`[Analytics] {method} {p.Name}: {table.concat(words, ", ")}`)
	elseif live then
		local ok, err = pcall((AnalyticsService :: any)[method], AnalyticsService, p, ...)
		if not ok and not warned then -- say it once, not at every event
			warned = true
			warn(`[Shockline] Roblox didn't take an analytics event: {err}`)
		end
	end
end

local function fields(a: string?, b: string?, c: string?): { [string]: string }
	local K = Enum.AnalyticsCustomFieldKeys
	return { [K.CustomField01.Name] = a, [K.CustomField02.Name] = b, [K.CustomField03.Name] = c } :: any
end

local function flush(r: Record)
	r.ready = true
	for _, fn in r.waiting do
		fn()
	end
	r.waiting = {}
end

-- Runs `fn` with their device once we know it.
local function whenReady(p: Player, fn: (device: string) -> ())
	local r = records[p]
	if not r then
		return
	end
	local function go()
		fn(r.device or "unknown")
	end
	if r.ready then
		go()
	else
		table.insert(r.waiting, go)
	end
end

-- Until their data says otherwise, as in the rest of the game.
local function isNew(p: Player): boolean
	return p:GetAttribute("NewPlayer") ~= false
end

local function reach(p: Player, stage: number)
	local r = records[p]
	if not r or stage <= r.stage then
		return
	end
	r.stage = stage
	whenReady(p, function(device)
		if isNew(p) then
			deliver("LogOnboardingFunnelStepEvent", p, stage, STAGES[stage], fields(device))
		end
	end)
end

local function custom(p: Player, name: string, value: number, b: string?, c: string?)
	whenReady(p, function(device)
		deliver("LogCustomEvent", p, name, value, fields(device, b, c))
	end)
end

-- ---------------------------------------------------------------- guns
local function useOf(p: Player, how: string): Use?
	local r = records[p]
	if not r then
		return nil
	end
	local name = string.match(how, "^(.-) %(") or how -- without "(headshot)" and the like
	local use = r.guns[name]
	if not use then
		use = { shots = 0, hits = 0, kills = 0 }
		r.guns[name] = use
	end
	return use
end

local function sendGuns(p: Player, r: Record)
	local mode = Modes.title(Modes.id) -- with its party rules
	for name, use in r.guns do
		for event, n in { WeaponShots = use.shots, WeaponHits = use.hits, WeaponKills = use.kills } do
			if n > 0 then
				custom(p, event, n, name, mode)
			end
		end
	end
	r.guns = {}
end

-- ---------------------------------------------------------------- matches
-- "Match" has two steps, started and finished, so the drop between them is the players who left before the end. Matches in
-- private servers are left out, since their owner can cut one short.
local function step(p: Player, id: string, n: number, name: string)
	local mode, map = Modes.title(Modes.id), World.map.title
	if not Host.isPrivate() then
		whenReady(p, function(device)
			deliver("LogFunnelStepEvent", p, "Match", id, n, name, fields(device, mode, map))
		end)
	end
end

local function onLanded(u)
	local r = records[u]
	if r and not r.match then
		local id = HttpService:GenerateGUID(false)
		r.match = id
		reach(u, if r.stage >= 5 then 6 else 2)
		step(u, id, 1, "Started")
		if r.over then
			r.over = false
			custom(u, "AnotherMatch", 1)
		end
	end
end

local function onOver(finished: boolean)
	for p, r in records do
		if r.match then
			if finished then
				step(p, r.match, 2, "Finished")
				reach(p, 5)
				r.over = true
				custom(p, "FinishedMatch", 1)
			end
			sendGuns(p, r)
			r.match = nil
		end
	end
end

-- ---------------------------------------------------------------- the shop
-- For server Shop.luau to call: 1 opened, 2 looked at an item, 3 asked to buy it, 4 bought it. Makes the funnel "Shop", and an
-- event for each item.
function Analytics.shop(p: Player, n: number, item: string?)
	local r = records[p]
	if not r then
		return
	end
	if n == 1 or not r.shop then
		r.shop = HttpService:GenerateGUID(false)
	end
	local id = r.shop
	whenReady(p, function(device)
		deliver("LogFunnelStepEvent", p, "Shop", id, n, SHOP[n], fields(device))
	end)
	if item then
		custom(p, "ShopItem", 1, SHOP[n], item)
	end
end

-- ---------------------------------------------------------------- coming and going
local function join(p: Player)
	if records[p] then
		return
	end
	local r: Record = { joined = os.clock(), device = nil, ready = false, waiting = {}, stage = 0, match = nil, over = false, guns = {}, shop = nil, framesAt = -math.huge }
	records[p] = r
	reach(p, 1)
	task.spawn(function()
		local giveUp = os.clock() + WAIT
		while not r.ready and os.clock() < giveUp and not (r.device and p:GetAttribute("NewPlayer") ~= nil) do
			task.wait(0.25)
		end
		if not r.ready then
			flush(r)
		end
	end)
end

local function leave(p: Player)
	local r = records[p]
	if not r then
		return
	end
	flush(r) -- there is no more time to wait
	sendGuns(p, r)
	custom(p, "Left", math.floor(os.clock() - r.joined), if isNew(p) then "new" else "returning", STAGES[r.stage])
	records[p] = nil
end

function Analytics.start()
	Suspicion.listen(Remotes.Device, function(p: Player, device: any)
		local r = records[p]
		if r and not r.device and type(device) == "string" and DEVICES[device] then
			r.device = device
		end
	end)
	Suspicion.listen(Remotes.Frames, function(p: Player, average: any, low: any)
		local r = records[p]
		if not r or os.clock() - r.framesAt < FRAMES_GAP then
			return
		end
		for event, rate in { FrameRate = average, FrameRateLow = low } do
			if type(rate) == "number" and rate > 0 and rate < 1000 then -- not NaN either
				r.framesAt = os.clock()
				custom(p, event, math.floor(rate + 0.5), World.map.title, Modes.title(Modes.id))
			end
		end
	end)
	Events.on("landed", onLanded)
	Events.on("shot", function(u, id: string)
		local use = useOf(u, (T.Weapons[id] or T.Projectiles[id]).name)
		if use then
			use.shots += 1
			reach(u, 3)
		end
	end)
	Events.on("hurt", function(victim, attacker, how: string)
		local use = if attacker ~= victim then useOf(attacker, how) else nil
		if use then
			use.hits += 1
			reach(attacker, 4)
		end
	end)
	Events.on("killed", function(victim, killer, how: string)
		local use = if killer and killer ~= victim then useOf(killer, how) else nil
		if use then
			use.kills += 1
		end
	end)
	Events.on("finished", function()
		onOver(true)
	end)
	Events.on("skipped", function()
		onOver(false)
	end)
	Events.on("level", function(p: Player, level: number)
		custom(p, "LevelReached", level, tostring(level))
	end)
	Events.on("challenge", function(p: Player, id: string)
		custom(p, "ChallengeDone", 1, id)
	end)
	Events.on("crown", function(p: Player)
		custom(p, "CrownKept", 1)
	end)
	Events.on("rival", function(p: Player, human: boolean)
		custom(p, "RivalBeaten", 1, if human then "player" else "bot")
	end)
	Events.on("reward", function(p: Player, kind: string, which: any)
		custom(p, "RewardClaimed", 1, kind, tostring(which))
	end)
	-- the Creator Hub's Economy page: where Bolts come from and what they go on
	Events.on("bolts", function(p: Player, amount: number, balance: number, why: string, item: string?)
		local flow = if amount > 0 then Enum.AnalyticsEconomyFlowType.Source else Enum.AnalyticsEconomyFlowType.Sink
		local Kinds = Enum.AnalyticsEconomyTransactionType
		local kind = if amount < 0 then Kinds.Shop elseif why == "daily" or why == "playtime" then Kinds.TimedReward else Kinds.Gameplay
		whenReady(p, function(device)
			deliver("LogEconomyEvent", p, flow, "Bolts", math.abs(amount), balance, kind.Name, item or why, fields(device))
		end)
	end)
	Players.PlayerAdded:Connect(join)
	Players.PlayerRemoving:Connect(leave)
	for _, p in Players:GetPlayers() do
		join(p)
	end
end

return Analytics
