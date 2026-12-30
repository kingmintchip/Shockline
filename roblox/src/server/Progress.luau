-- Levels and challenges on the server: XP and Bolts for playing, three challenges a day and three a week, and cosmetics at some levels.
-- The numbers and texts are in shared/Levels.luau. Bots count as opponents, so an empty server still gets you somewhere.
-- Saved as `xp` and `challenges` (server Profile.luau). Clients read two attributes on the player, nil until loaded:
--   Level     anyone's
--   Progress  JSON: { xp, bolts (all they ever earned by playing), day, week, daily = { [challenge id] = count }, weekly = the same }
-- A match that is under way keeps its players' counts here, so what they earn before their data arrives is added then.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Catalogue = require(Shared.Cosmetics)
local Levels = require(Shared.Levels)
local Bolts = require(script.Parent.Bolts)
local Cosmetics = require(script.Parent.Cosmetics)
local Events = require(script.Parent.Events)
local Profile = require(script.Parent.Profile)
local Units = require(script.Parent.Units)

local Progress = {}

local SHOW_EVERY = 1 -- seconds between two updates to a player's screen
local STREAK = 3 -- kills in one life

-- What a kill counts towards, by how it was made (as the kill feed says it, without what is in brackets).
local KINDS: { [string]: string } = { Melee = "melee" }
for id, d in T.Weapons do
	KINDS[d.name] = if d.kind == "core" then "melee" elseif d.power then "power" elseif table.find(T.Loadout, id) then id else "field"
end
for kind in T.Grenades.max do
	KINDS[T.Projectiles[kind].name] = "grenade"
end

type Early = { xp: number, bolts: number, counts: { [string]: number } }
local early: { [Player]: Early } = {} -- earned before the data came
type Life = { kills: number, hill: number, fought: boolean }
local lives: { [Player]: Life } = {} -- kills since they last died, part of a second on the hill, and whether they took part in this match
local stale: { [Player]: boolean } = {} -- their screen is out of date

local function lifeOf(p: Player): Life
	local l = lives[p]
	if not l then
		l = { kills = 0, hill = 0, fought = false }
		lives[p] = l
	end
	return l
end

-- Today's and this week's counts. Yesterday's are dropped.
local function current(data)
	local c, now = data.challenges, os.time()
	local day, week = Levels.day(now), Levels.week(now)
	if c.day ~= day then
		c.day, c.daily = day, {}
	end
	if c.week ~= week then
		c.week, c.weekly = week, {}
	end
	return c
end

local function show(p: Player, data)
	local c = current(data)
	p:SetAttribute("Level", (Levels.of(data.xp)))
	p:SetAttribute("Progress", HttpService:JSONEncode({ xp = data.xp, bolts = data.currencyEarned - data.currencyGiven, day = c.day, week = c.week, daily = c.daily, weekly = c.weekly }))
end

-- Everything up to this level. Granting twice does no harm, so rewards added to a level later reach those already past it.
local function reward(p: Player, level: number)
	for at, item in Levels.REWARDS do
		if at <= level then
			Cosmetics.grant(p, item)
		end
	end
end

-- Adds XP and Bolts, and whatever they were earned for. `counts` are in the names that Levels.luau's challenges use.
local function add(p: Player, xp: number, counts: { [string]: number }, bolts: number?)
	local data = Profile.get(p)
	if not data then
		local e = early[p] or { xp = 0, bolts = 0, counts = {} }
		early[p] = e
		e.xp += xp
		e.bolts += bolts or 0
		for what, n in counts do
			e.counts[what] = (e.counts[what] or 0) + n
		end
		return
	end
	Bolts.earn(p, bolts or 0, "match")
	local before = Levels.of(data.xp)
	local c = current(data)
	for _, term in {
		{ list = Levels.daily(c.day), done = c.daily, xp = Levels.XP.daily, bolts = Levels.BOLTS.daily },
		{ list = Levels.weekly(c.week), done = c.weekly, xp = Levels.XP.weekly, bolts = Levels.BOLTS.weekly },
	} do
		for _, ch in term.list do
			local had, n = term.done[ch.id] or 0, counts[ch.count]
			if n and had < ch.goal then
				term.done[ch.id] = math.min(ch.goal, had + n)
				if had + n >= ch.goal then
					xp += term.xp
					Bolts.earn(p, term.bolts, "challenge")
					Events.tell("challenge", p, ch.id)
				end
			end
		end
	end
	data.xp += xp
	local level = Levels.of(data.xp)
	if level > before then
		reward(p, level)
		Events.tell("level", p, level)
	end
	stale[p] = true
end

-- For what else a match gives (Crown.luau, Rivals.luau).
function Progress.earn(p: Player, xp: number, bolts: number)
	add(p, xp, {}, bolts)
end

-- ", 3 of 10 for the Regent helmet", or what they have just unlocked. Nothing once they have it, or while their data isn't in.
function Progress.towards(p: Player, stat: string, prize: { goal: number, item: string }): string
	local data = Profile.get(p)
	local n = if data then data.stats[stat] else math.huge
	if n > prize.goal then
		return ""
	end
	local item = Catalogue.items[prize.item]
	local name = `{item.name} {if item.slot == "pistol" then "Mag Pistol" else item.slot}`
	return if n == prize.goal then `. Unlocked: {name}!` else `. {n} of {prize.goal} for the {name}`
end

local function onLoaded(p: Player)
	local data = Profile.get(p)
	reward(p, (Levels.of(data.xp)))
	local e = early[p]
	early[p] = nil
	if e then
		add(p, e.xp, e.counts, e.bolts)
	end
	show(p, data)
end

local function onKilled(victim, killer, how: string)
	if Units.isPlayer(victim) then
		lifeOf(victim).kills = 0
	end
	if not killer or killer == victim or not Units.isPlayer(killer) then
		return
	end
	local counts = { kill = 1 }
	local by, note = string.match(how, "^(.-) %((.+)%)$")
	local kind = KINDS[by or how]
	if kind then
		counts[kind] = 1
	end
	if note == "headshot" then
		counts.head = 1
	end
	local life = lifeOf(killer)
	life.kills += 1
	if life.kills == STREAK then
		counts.streak = 1
	end
	add(killer, Levels.XP.kill, counts)
end

local function onHurt(victim, attacker, _how: string, kind: string)
	if attacker and attacker ~= victim and Units.isPlayer(attacker) then
		lifeOf(attacker).fought = true
		if kind == "pop" then
			add(attacker, 0, { shield = 1 })
		end
	end
end

local function onHill(u, seconds: number)
	if not Units.isPlayer(u) then
		return
	end
	local life = lifeOf(u)
	life.fought = true
	life.hill += seconds
	if life.hill >= 1 then
		local whole = math.floor(life.hill)
		life.hill -= whole
		add(u, 0, { hill = whole })
	end
end

local function clear()
	for _, l in lives do
		l.kills, l.hill, l.fought = 0, 0, false
	end
end

-- Only for those who did something in it, so standing idle earns nothing.
local function onFinished(winner)
	for u in Units.state do
		if Units.isPlayer(u) and lifeOf(u).fought then
			local won = winner ~= nil and (u == winner or Units.teamIndex(u) == winner)
			add(u, Levels.XP.match + (if won then Levels.XP.win else 0), { match = 1, win = if won then 1 else nil }, Levels.BOLTS.match + (if won then Levels.BOLTS.win else 0))
			Events.tell("played", u)
		end
	end
	clear()
end

function Progress.start()
	Profile.onLoaded(onLoaded)
	Events.on("killed", onKilled)
	Events.on("hurt", onHurt)
	Events.on("hill", onHill)
	Events.on("finished", onFinished)
	Events.on("skipped", clear)
	Players.PlayerRemoving:Connect(function(p)
		lives[p] = nil
		stale[p] = nil
		task.delay(300, function() -- their data may still be on its way
			early[p] = nil
		end)
	end)
	task.spawn(function()
		local day = Levels.day(os.time())
		while true do
			task.wait(SHOW_EVERY)
			local today = Levels.day(os.time())
			if today ~= day then -- new challenges for everyone
				day = today
				for _, p in Players:GetPlayers() do
					stale[p] = true
				end
			end
			for p in stale do
				local data = Profile.get(p)
				if data then
					show(p, data)
				end
			end
			table.clear(stale)
		end
	end)
end

return Progress
