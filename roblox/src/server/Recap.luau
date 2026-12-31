-- What a match was worth to each player, in one message at its end: the XP and Bolts it gave, whatever else happened (the crown,
-- a rival, a challenge), the items it unlocked, and the reward they are closest to. client Recap.luau draws it as one card.
-- It only gathers: Progress, Crown, Rivals and Seasons hand things out, and tell it through Events while the match finishes.
--   note  (player, { icon, text, bolts })  a line for the card; icons are in client Icons.luau
--   item  (player, item id)                something new in their locker
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Catalogue = require(Shared.Cosmetics)
local Levels = require(Shared.Levels)
local Rules = require(Shared.Seasons)
local Events = require(script.Parent.Events)
local Modes = require(script.Parent.Modes)
local Profile = require(script.Parent.Profile)
local Units = require(script.Parent.Units)

local Recap = {}

local NEAR = 3 -- lost by this many kills or fewer is worth saying
local FOR_ITEM, FOR_MOVED = 0.2, 0.1 -- how much more a goal counts if it gives an item, and if this match brought it closer

export type Note = { icon: string, text: string, bolts: number? }
export type Goal = { text: string, from: number, now: number, of: number, item: string?, icon: string }

type Before = { xp: number, bolts: number, stats: { [string]: number }, season: number, daily: { [string]: number }, weekly: { [string]: number } }
local before: { [Player]: Before } = {} -- how they stood as this match began, and the Bolts it has given so far
type Card = { played: boolean, notes: { Note }, new: { string } }
local cards: { [Player]: Card }? = nil -- only while a match is finishing

local function start(p: Player)
	local data = Profile.get(p)
	before[p] = if data then {
		xp = data.xp, bolts = 0, stats = { crowns = data.stats.crowns, rivals = data.stats.rivals },
		season = data.season.matches, daily = table.clone(data.challenges.daily), weekly = table.clone(data.challenges.weekly),
	} else nil
end

local function cardOf(p: Player): Card?
	if cards and not cards[p] then
		cards[p] = { played = false, notes = {}, new = {} }
	end
	return if cards then cards[p] else nil
end

-- XP it takes to reach a level from nothing.
local function xpAt(level: number): number
	local sum = 0
	for l = 1, level - 1 do
		sum += Levels.needed(l)
	end
	return sum
end

-- Everything they are on the way to. All of it is true to the last XP: nothing here is rounded in our favour.
function Recap.goals(data, was: Before): { Goal }
	local list: { Goal } = {}
	local function add(icon: string, from: number, now: number, of: number, item: string?, text: (left: number) -> string)
		if now > 0 and now < of then
			table.insert(list, { icon = icon, from = math.clamp(from, 0, now), now = now, of = of, item = item, text = text(of - now) })
		end
	end
	-- the next level that gives something, or else just the next level
	local level = Levels.of(data.xp)
	local at, item = Levels.nextReward(level)
	local base = xpAt(level)
	if at and item then
		base = 0
		for l in Levels.REWARDS do
			if l <= level then
				base = math.max(base, xpAt(l))
			end
		end
	end
	local target = at or level + 1
	add("xp", was.xp - base, data.xp - base, xpAt(target) - base, item, function(left)
		return if item then `{left} XP to the {Catalogue.title(item)}` else `{left} XP to level {target}`
	end)
	for _, prize in { { stat = "crowns", icon = "crown", one = "crown", many = "crowns", rule = T.Crown }, { stat = "rivals", icon = "rival", one = "rival", many = "rivals", rule = T.Rivals } } do
		add(prize.icon, was.stats[prize.stat], data.stats[prize.stat], prize.rule.goal, prize.rule.item, function(left)
			return `{left} more {if left == 1 then prize.one else prize.many} for the {Catalogue.title(prize.rule.item)}`
		end)
	end
	local season = Rules.get(workspace:GetAttribute("Season"))
	if season and data.season.id == season.id and not data.owned[season.earn] then
		add("hat", was.season, data.season.matches, Rules.MATCHES, season.earn, function(left)
			return `{left} more {if left == 1 then "match" else "matches"} for the {Catalogue.title(season.earn)}`
		end)
	end
	local c = data.challenges
	for _, term in {
		{ list = Levels.daily(c.day), now = c.daily, was = was.daily, bolts = Levels.BOLTS.daily },
		{ list = Levels.weekly(c.week), now = c.weekly, was = was.weekly, bolts = Levels.BOLTS.weekly },
	} do
		for _, ch in term.list do
			add("challenge", term.was[ch.id] or 0, term.now[ch.id] or 0, ch.goal, nil, function(left)
				return `{left} to go for +{term.bolts} Bolts: {ch.text}`
			end)
		end
	end
	return list
end

-- The one closest to done. Items come first when it is close between two.
function Recap.closest(list: { Goal }): Goal?
	local best: Goal?, bestScore = nil, -1
	for _, g in list do
		local score = g.now / g.of + (if g.item then FOR_ITEM else 0) + (if g.now > g.from then FOR_MOVED else 0)
		if score > bestScore then
			best, bestScore = g, score
		end
	end
	return best
end

-- "2 kills from first", if they lost by that little.
local function near(p: Player, winner): string?
	if winner == nil or Modes.now.points ~= "kills" then
		return nil
	end
	local mine, theirs
	local team = Units.teamIndex(p)
	if team then
		local scores = string.split(workspace:GetAttribute("TeamScore") or "", " - ")
		mine, theirs = tonumber(scores[team]), tonumber(scores[3 - team])
	elseif Units.state[winner] then
		mine, theirs = Units.state[p].kills, Units.state[winner].kills
	end
	local by = if mine and theirs then theirs - mine else 0
	if by < 1 or by > NEAR then
		return nil
	end
	local kills = `{by} {if by == 1 then "kill" else "kills"}`
	return if team then `So close! Lost by {kills}` else `So close! {kills} from first`
end

local function send(p: Player, card: Card, winner)
	local data, was = Profile.get(p), before[p]
	if not data or not was or not Units.state[p] then
		return
	end
	local won = winner ~= nil and (p == winner or Units.teamIndex(p) == winner)
	local notes = card.notes
	if card.played then
		local close = if won then nil else near(p, winner)
		if close then
			table.insert(notes, 1, { icon = "close", text = close })
		elseif won and data.streak >= 2 then
			table.insert(notes, 1, { icon = "streak", text = `{data.streak} wins in a row!` })
		end
	end
	if not card.played and #notes == 0 and #card.new == 0 then
		return -- they only watched
	end
	Units.hud(p, "recap", {
		xp = { was.xp, data.xp },
		bolts = { data.currency - was.bolts, data.currency },
		notes = notes, new = card.new, goal = Recap.closest(Recap.goals(data, was)),
	})
end

local function onFinished(winner)
	cards = {}
	task.defer(function() -- once everyone else has handed out theirs
		local done = cards or {}
		cards = nil
		for u in Units.state do
			if Units.isPlayer(u) then
				if done[u] then
					send(u, done[u], winner)
				end
				start(u)
			end
		end
	end)
end

-- Before Progress, so it hears the end of a match first, and sees saved data before anything is added to it.
function Recap.start()
	Profile.onLoaded(start)
	Events.on("finished", onFinished)
	Events.on("skipped", function()
		for p in before do
			start(p)
		end
	end)
	Events.on("bolts", function(p: Player, n: number, _balance: number, why: string)
		if before[p] and (why == "match" or why == "challenge") then
			before[p].bolts += n
		end
	end)
	Events.on("played", function(p: Player)
		local card = cardOf(p)
		if card then
			card.played = true
		end
	end)
	Events.on("note", function(p: Player, note: Note)
		local card = cardOf(p)
		if card then
			table.insert(card.notes, note)
		end
	end)
	Events.on("item", function(p: Player, id: string)
		local card = cardOf(p)
		if card then
			table.insert(card.new, id)
		end
	end)
	Events.on("challenge", function(p: Player, id: string)
		local card, data = cardOf(p), Profile.get(p)
		if not card or not data then
			return -- in the middle of a match the client says it at once (client Progress.luau)
		end
		for _, term in { { list = Levels.daily(data.challenges.day), bolts = Levels.BOLTS.daily }, { list = Levels.weekly(data.challenges.week), bolts = Levels.BOLTS.weekly } } do
			for _, ch in term.list do
				if ch.id == id then
					table.insert(card.notes, { icon = "challenge", text = ch.text, bolts = term.bolts })
				end
			end
		end
	end)
	game:GetService("Players").PlayerRemoving:Connect(function(p)
		before[p] = nil
	end)
end

return Recap
