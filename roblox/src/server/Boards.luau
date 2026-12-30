-- Leaderboards and win streaks: most wins and most kills, this week and of all time, on the walls of the lobby.
--   * What counts: matches on public servers that you took part in, bots included. Private servers don't count, since friends
--     could take turns there, and neither does a match in which the cheat checks were sure about you (T.FairPlay.kickAt).
--   * Win streak: a win adds one and a draw changes nothing. A loss ends it, unless you came in late. Leaving while you are
--     behind is a loss too, or nobody would ever lose a streak.
-- A player's own numbers are in their saved data (`stats.boardWins`, `stats.boardKills`, `week` and `streak`). The boards are
-- ordered data stores with a copy of them, so a write that fails is made good after the next match.
-- Clients read:
--   Leaderboards  on workspace, JSON: { weekWins = { { id, name, n } }, weekKills, allWins, allKills }, best first
--   Standing      on the player, JSON: their own number for each of those. nil until loaded, as are the next two
--   Wins, WinStreak  on the player, for the scoreboard
local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserService = game:GetService("UserService")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Levels = require(Shared.Levels)
local Events = require(script.Parent.Events)
local Host = require(script.Parent.Host)
local Match = require(script.Parent.Match)
local Profile = require(script.Parent.Profile)
local Suspicion = require(script.Parent.Suspicion)
local Units = require(script.Parent.Units)

local Boards = {}

local PLACES = 8 -- on each board; client Boards.luau has room for this many
local LATE = 60 -- seconds into a match; join later than this and losing it doesn't end your streak
local READ_AFTER = 4 -- seconds after a match, so that everyone's new numbers are in
local READ_EVERY = 120 -- at least this long between two reads: Roblox allows 2 a minute per player, and a read is 4

type Numbers = { weekWins: number, weekKills: number, allWins: number, allKills: number }
local KINDS = { "weekWins", "weekKills", "allWins", "allKills" }

type Entry = { id: number, n: number }
local tops: { [string]: { Entry } } = {} -- as last read, by board
local topsWeek = -1 -- the week those are from
local readAt = -math.huge
local names: { [number]: string } = {}
local warned = false

type Part = { from: number, fought: boolean, kills: number, cheated: boolean }
local parts: { [Player]: Part } = {} -- what each player did in this match
local early: { [Player]: { boolean } } = {} -- won or lost, from before their data came

local function thisWeek(): number
	return Levels.week(os.time())
end

-- ---------------------------------------------------------------- a player's own numbers
-- `week` holds what the totals were as the week began.
local function numbers(data): Numbers
	local s, w = data.stats, data.week
	if w.id ~= thisWeek() then
		w.id, w.wins, w.kills = thisWeek(), s.boardWins, s.boardKills
	end
	return { weekWins = s.boardWins - w.wins, weekKills = s.boardKills - w.kills, allWins = s.boardWins, allKills = s.boardKills }
end

local function show(p: Player)
	local data = Profile.get(p)
	if not data then
		return
	end
	p:SetAttribute("Standing", HttpService:JSONEncode(numbers(data)))
	p:SetAttribute("Wins", data.stats.boardWins)
	p:SetAttribute("WinStreak", data.streak)
	Units.showCareer(p)
end

local function addResult(p: Player, won: boolean)
	local data = Profile.get(p)
	if data then
		data.streak = if won then data.streak + 1 else 0
	else
		early[p] = early[p] or {}
		table.insert(early[p], won)
	end
end

-- ---------------------------------------------------------------- the boards
local function storeOf(kind: string, week: number): any
	local studio = if RunService:IsStudio() then "Studio" else "" -- tests stay off the real boards
	local name = if string.sub(kind, 1, 4) == "week" then `Board_{kind}_{week}{studio}` else `Board_{kind}{studio}`
	return DataStoreService:GetOrderedDataStore(name)
end

local function failed(err)
	if not warned then
		warned = true
		warn(`[Shockline] The leaderboards can't be reached, will keep trying: {err}`)
	end
end

local function write(p: Player)
	local data = Profile.get(p)
	if not data or not Profile.isSaving() then
		return -- a blank stand-in for their data must not replace their real numbers
	end
	local now, week = numbers(data), thisWeek()
	for _, kind in KINDS do
		if now[kind] > 0 then
			task.spawn(function()
				local ok, err = pcall(function()
					storeOf(kind, week):SetAsync(tostring(p.UserId), now[kind])
				end)
				if not ok then
					failed(err)
				end
			end)
		end
	end
end

local function read()
	local week = thisWeek()
	if not Profile.isSaving() or (os.clock() - readAt < READ_EVERY and week == topsWeek) then
		return
	end
	readAt = os.clock()
	local new = {}
	for _, kind in KINDS do
		local ok, err = pcall(function()
			local list = {}
			for i, e in storeOf(kind, week):GetSortedAsync(false, PLACES):GetCurrentPage() do
				list[i] = { id = tonumber(e.key), n = e.value }
			end
			new[kind] = list
		end)
		if not ok then
			failed(err)
			new[kind] = if week == topsWeek or string.sub(kind, 1, 3) == "all" then tops[kind] else nil
		end
	end
	tops, topsWeek = new, week
end

-- What a board shows: what was read, with the newest numbers of everyone who is here.
local function list(kind: string, here: { [number]: Numbers }): { Entry }
	local out = {}
	for id, n in here do
		if n[kind] > 0 then
			table.insert(out, { id = id, n = n[kind] })
		end
	end
	if string.sub(kind, 1, 3) == "all" or topsWeek == thisWeek() then
		for _, e in tops[kind] or {} do
			if not here[e.id] then
				table.insert(out, e)
			end
		end
	end
	table.sort(out, function(a, b)
		return if a.n ~= b.n then a.n > b.n else a.id < b.id
	end)
	return table.move(out, 1, PLACES, 1, {})
end

local function lists(): { [string]: { Entry } }
	local here = {}
	for _, p in Players:GetPlayers() do
		local data = Profile.get(p)
		if data then
			here[p.UserId] = numbers(data)
			names[p.UserId] = p.DisplayName
		end
	end
	local out = {}
	for _, kind in KINDS do
		out[kind] = list(kind, here)
	end
	return out
end

-- Asks Roblox for the names we don't have yet.
local function findNames()
	local missing, asked = {}, {}
	for _, entries in lists() do
		for _, e in entries do
			if not names[e.id] and not asked[e.id] and e.id > 0 then -- below 0: Studio's pretend players
				asked[e.id] = true
				table.insert(missing, e.id)
			end
		end
	end
	if #missing > 0 then
		pcall(function()
			for _, info in UserService:GetUserInfosByUserIdsAsync(missing) do
				names[info.Id] = info.DisplayName
			end
		end)
	end
end

local function publish()
	findNames()
	local out = lists()
	for _, entries in out do
		for i, e in entries do
			entries[i] = { id = e.id, name = names[e.id] or "Unknown player", n = e.n } :: any
		end
	end
	workspace:SetAttribute("Leaderboards", HttpService:JSONEncode(out))
end

-- ---------------------------------------------------------------- the match
local function partOf(p: Player): Part
	local r = parts[p]
	if not r then
		r = { from = os.clock(), fought = false, kills = 0, cheated = false }
		parts[p] = r
	end
	return r
end

local function onHurt(victim, attacker)
	if attacker and attacker ~= victim and Units.isPlayer(attacker) then
		partOf(attacker).fought = true
	end
end

local function onHill(u)
	if Units.isPlayer(u) then
		partOf(u).fought = true
	end
end

local function onKilled(victim, killer)
	if killer and killer ~= victim and Units.isPlayer(killer) then
		local r = partOf(killer)
		r.kills += 1
		r.cheated = r.cheated or Suspicion.score(killer) >= T.FairPlay.kickAt
	end
end

-- Adds a player's part in the match to their numbers. `won` is nil for a draw, or if it isn't over.
local function count(p: Player, won: boolean?)
	local r = parts[p]
	parts[p] = nil
	if not r or not r.fought or r.cheated or Host.isPrivate() then
		return
	end
	local data = Profile.get(p)
	if data then
		numbers(data) -- starts the new week first, if there is one
	end
	Profile.addStat(p, "boardKills", r.kills)
	if won then
		Profile.addStat(p, "boardWins", 1)
		addResult(p, true)
	elseif won == false and r.from - Match.began <= LATE then
		addResult(p, false)
	end
end

local function onFinished(winner)
	for u in Units.state do
		if Units.isPlayer(u) then
			count(u, if winner == nil then nil else u == winner or Units.teamIndex(u) == winner)
			show(u)
			write(u)
		end
	end
	table.clear(parts)
	Units.syncBoard()
	publish()
	task.wait(READ_AFTER)
	read()
	publish()
end

-- `shutdown`: the server is closing, which is nobody's fault.
local function onLeft(p: Player, shutdown: boolean?)
	count(p, if not shutdown and Match.trails(p) then false else nil)
	if not shutdown then
		write(p)
	end
end

local function onLoaded(p: Player)
	for _, won in early[p] or {} do
		addResult(p, won)
	end
	early[p] = nil
	show(p)
	Units.syncBoard()
	publish()
end

function Boards.start()
	Profile.onLoaded(onLoaded)
	Events.on("landed", function(u)
		if Units.isPlayer(u) then
			partOf(u) -- notes when they came in
		end
	end)
	Events.on("hurt", onHurt)
	Events.on("hill", onHill)
	Events.on("killed", onKilled)
	Events.on("finished", onFinished)
	Events.on("left", onLeft)
	Events.on("skipped", function()
		table.clear(parts)
	end)
	Players.PlayerRemoving:Connect(function(p)
		task.defer(function() -- after Roster has closed their data
			parts[p], early[p] = nil, nil
		end)
	end)
	task.spawn(function()
		read()
		publish()
	end)
end

return Boards
