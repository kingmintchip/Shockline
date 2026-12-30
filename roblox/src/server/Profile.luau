-- Each player's saved data, kept in a Roblox data store.
--   * Loading never holds anyone up: they play at once, and what they earn meanwhile is added when their data arrives.
--     (Lost only if they leave again before it does and are already playing on another server.)
--   * Only one server at a time may write a player's data. It holds a lock, refreshed by every save. A quick rejoin
--     waits for the last server to let go; a crashed server's lock runs out by itself.
--   * Data that failed to load is never written over.
--   * Saved every minute, after each match, on leaving and at shutdown. A server crash loses a minute at most.
-- In Studio without access to data stores, everyone gets a blank profile that lasts until Stop.
-- Players get two attributes once their data is in (nil until then):
--   NewPlayer      true if they had never finished a match when they joined
--   MatchesPlayed  how many they have finished
local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")

local Profile = {}

-- What a new player has. To add something, add it here with its starting value: older saves get it when they load.
-- Only a change of meaning (a rename, new units) needs a new VERSION and a step in UPGRADES.
local VERSION = 1
local START = {
	stats = { matches = 0, wins = 0, kills = 0, deaths = 0, boardWins = 0, boardKills = 0, crowns = 0, rivals = 0 }, -- the last four: Boards.luau, Crown.luau and Rivals.luau
	week = { id = 0, wins = 0, kills = 0 }, -- Boards.luau: the board totals as this week began
	streak = 0, -- Boards.luau: wins in a row
	xp = 0,
	challenges = { day = 0, daily = {}, week = 0, weekly = {} }, -- Progress.luau: how far along, by challenge id
	currency = 0, -- Bolts.luau: what they have now
	currencyEarned = 0, -- and all they ever got
	currencyGiven = 0, -- the part of that from codes and rewards
	rewards = { day = 0, days = 0, playDay = 0, played = 0, group = false }, -- Rewards.luau: the last day claimed, how many days in all, and seconds played on playDay
	codes = {}, -- Codes.luau: [code] = true for those they used
	season = { id = "", year = 0, matches = 0, found = false }, -- Seasons.luau: the last season they played in
	badges = {}, -- Badges.luau: [key] = true for those Roblox has given them
	-- Cosmetics.luau
	owned = {}, -- [item id] = true
	equipped = {}, -- [slot] = item id
	-- Shop.luau
	receipts = {}, -- [Roblox's purchase id] = offer id, for every Robux purchase delivered
	paying = {}, -- [offer id] = true while Roblox says it was bought and the receipt hasn't come
	settings = {}, -- what they changed from normal (shared Settings.luau)
}
local UPGRADES: { [number]: (any) -> () } = {} -- [n] turns version n's data into version n + 1's

local AUTOSAVE = 60
local LOCK_LASTS = 150 -- seconds without a save before another server may take over; more than two autosaves
local RETRY_LOCKED = 2
local RETRY_MAX = 30
local CLOSE_TRIES = 5 -- attempts at a leaving player's last save, before giving up
local SHUTDOWN_WAIT = 25 -- Roblox allows 30

type Session = {
	player: Player,
	key: string,
	id: string, -- signs our lock
	data: any, -- nil until loaded
	pending: { [string]: number }, -- stats earned before that
	busy: boolean, -- a save is under way
	closing: boolean, -- the player has left
}

local sessions: { [Player]: Session } = {}
local open: { [Session]: boolean } = {} -- every session not finished with, players who left included
local store: any = nil
local blankOnly = false

-- Called once as a player leaves (or the server shuts down), just before their last save.
Profile.onClose = function(_: Player, _shutdown: boolean?) end

-- Calls `fn` each time a player's data has arrived: once after joining, and again if it had to be loaded afresh. Call this
-- before players join.
local onLoaded: { (Player) -> () } = {}
function Profile.onLoaded(fn: (Player) -> ())
	table.insert(onLoaded, fn)
end

local function copy(t)
	if type(t) ~= "table" then
		return t
	end
	local c = {}
	for k, v in t do
		c[k] = copy(v)
	end
	return c
end

local function fillIn(data, start)
	for k, v in start do
		if data[k] == nil then
			data[k] = copy(v)
		elseif type(v) == "table" and type(data[k]) == "table" then
			fillIn(data[k], v)
		end
	end
end

-- Runs one UpdateAsync. `change` gets what is stored and returns what to store, or nil to leave it alone.
local function update(s: Session, change: (any) -> any): (boolean, string?)
	local ok, err = pcall(function()
		store:UpdateAsync(s.key, function(old)
			local new = change(old)
			if new == nil then
				return nil
			end
			return new, { s.player.UserId } -- the user id lets Roblox handle requests to erase someone's data
		end)
	end)
	return ok, if ok then nil else tostring(err)
end

local function loaded(s: Session, data)
	fillIn(data, START)
	for stat, n in s.pending do
		data.stats[stat] = (data.stats[stat] or 0) + n
	end
	s.pending = {}
	s.data = data
	if s.player:GetAttribute("NewPlayer") == nil then
		s.player:SetAttribute("NewPlayer", data.stats.matches == 0)
	end
	s.player:SetAttribute("MatchesPlayed", data.stats.matches)
	if not s.closing then
		for _, fn in onLoaded do
			task.spawn(fn, s.player)
		end
	end
end

-- One try at taking the lock and reading the data: "ok", "locked", "refused" (we can't read this) or "error".
local function tryLoad(s: Session): (string, string?)
	local result, data = "error", nil
	local ok, err = update(s, function(old)
		data = nil
		if old ~= nil and (type(old) ~= "table" or type(old.data) ~= "table" or type(old.version) ~= "number" or old.version > VERSION) then
			result = "refused" -- damaged, or written by a newer version of the game
			return nil
		end
		local now = os.time()
		if old and old.lock and old.lock.id ~= s.id and now - old.lock.at < LOCK_LASTS then
			result = "locked"
			return nil
		end
		data = if old then copy(old.data) else {}
		for v = if old then old.version else VERSION, VERSION - 1 do
			UPGRADES[v](data)
		end
		result = "ok"
		return { version = VERSION, data = data, lock = { id = s.id, at = now } }
	end)
	if not ok then
		return "error", err
	end
	if result == "ok" then
		loaded(s, data)
	end
	return result
end

-- Writes the data and refreshes the lock, or gives the lock up if `letGo`. False means it wasn't written, and why.
local function trySave(s: Session, letGo: boolean): (boolean, string?)
	local lost = false
	local snapshot = copy(s.data)
	local ok, err = update(s, function(old)
		lost = type(old) ~= "table" or not old.lock or old.lock.id ~= s.id
		if lost then
			return nil
		end
		return { version = VERSION, data = snapshot, lock = if letGo then nil else { id = s.id, at = os.time() } }
	end)
	if not ok then
		return false, err
	elseif lost then
		return false, "lost"
	end
	return true
end

local function save(s: Session, letGo: boolean): (boolean, string?)
	while s.busy do
		task.wait(0.1)
	end
	if not s.data then
		return false, "not loaded"
	end
	s.busy = true
	local ok, err = trySave(s, letGo)
	s.busy = false
	return ok, err
end

local function finish(s: Session)
	open[s] = nil
	if sessions[s.player] == s then
		sessions[s.player] = nil
	end
end

local function lastSave(s: Session)
	for try = 1, CLOSE_TRIES do
		local ok, err = save(s, true)
		if ok or err == "lost" then -- lost here usually means an earlier try went through after all
			break
		elseif try == CLOSE_TRIES then
			warn(`[Shockline] Could not save {s.player.Name} on leaving: {err}`)
		else
			task.wait(2 ^ (try - 1))
		end
	end
	finish(s)
end

local function load(s: Session)
	local errors, triesLeft = 0, CLOSE_TRIES
	while true do
		if s.closing then
			-- left before their data came: worth going on only to add what they earned, or if a failed try may have
			-- taken the lock after all, which would keep them waiting on their next server
			triesLeft -= 1
			if triesLeft < 0 or (next(s.pending) == nil and errors == 0) then
				finish(s)
				return
			end
		end
		local result, err = tryLoad(s)
		if result == "ok" then
			break
		elseif result == "refused" then
			warn(`[Shockline] {s.player.Name}'s saved data can't be read by this version of the game. Nothing will be saved for them here.`)
			finish(s)
			return
		elseif result == "locked" then
			task.wait(RETRY_LOCKED)
		else
			errors += 1
			if errors == 1 then
				warn(`[Shockline] Could not load {s.player.Name}, trying again: {err}`)
			end
			task.wait(math.min(2 ^ errors, RETRY_MAX))
		end
	end
	if s.closing then
		lastSave(s)
	end
end

local function saveOpen(s: Session): boolean
	local ok, err = save(s, false)
	if ok then
		return true
	end
	if err == "lost" and not s.closing and s.data then
		-- We couldn't save for so long that another server took over. Theirs is the true copy now: start again from it.
		warn(`[Shockline] Another server took over {s.player.Name}'s data. Loading it again.`)
		s.data = nil
		task.spawn(load, s)
	elseif err ~= "lost" and err ~= "not loaded" then
		warn(`[Shockline] Could not save {s.player.Name}, will try again: {err}`)
	end
	return false
end

-- Starts loading a player who has joined. Returns at once.
function Profile.open(p: Player)
	local s: Session = {
		player = p, key = `player_{p.UserId}`, id = HttpService:GenerateGUID(false),
		data = nil, pending = {}, busy = false, closing = false,
	}
	sessions[p] = s
	if blankOnly then
		loaded(s, {})
		return
	end
	open[s] = true
	task.spawn(load, s)
	task.spawn(function()
		while true do
			task.wait(AUTOSAVE)
			if s.closing or not open[s] then
				return
			end
			if s.data then
				saveOpen(s)
			end
		end
	end)
end

-- Saves a player for the last time and lets go of their data. Safe to call twice.
function Profile.close(p: Player, shutdown: boolean?)
	local s = sessions[p]
	if not s or s.closing then
		return
	end
	Profile.onClose(p, shutdown)
	s.closing = true
	if blankOnly then
		sessions[p] = nil
	elseif s.data then
		task.spawn(lastSave, s)
	end -- otherwise `load` is still running, and finishes the job
end

-- A player's data, to read or change; changes go out with the next save. nil if it hasn't loaded: don't sell or grant
-- anything then.
function Profile.get(p: Player): any
	local s = sessions[p]
	return s and s.data
end

-- Adds to one of the stats, whether or not the data has loaded yet.
function Profile.addStat(p: Player, stat: string, n: number)
	local s = sessions[p]
	if not s or n == 0 then
		return
	end
	if s.data then
		s.data.stats[stat] = (s.data.stats[stat] or 0) + n
		if stat == "matches" then
			p:SetAttribute("MatchesPlayed", s.data.stats.matches)
		end
	else
		s.pending[stat] = (s.pending[stat] or 0) + n
	end
end

-- Saves now and waits for the answer. True only once the data is safely stored, so a purchase can be confirmed on it.
function Profile.save(p: Player): boolean
	local s = sessions[p]
	return s ~= nil and not blankOnly and not s.closing and s.data ~= nil and saveOpen(s)
end

-- False if there is no data store, so that everyone's data is a blank stand-in.
function Profile.isSaving(): boolean
	return not blankOnly
end

function Profile.start()
	-- Studio gets its own store, so tests never touch real players' data.
	local studio = RunService:IsStudio()
	local ok, err = pcall(function()
		store = DataStoreService:GetDataStore(if studio then "PlayersStudio" else "Players")
		if studio then
			store:GetAsync("access_check")
		end
	end)
	if not ok then
		blankOnly = true -- the match must go on
		warn(`[Shockline] Nothing will be saved: can't reach data stores. ({err})`)
	end
	game:BindToClose(function()
		for p in table.clone(sessions) do
			Profile.close(p, true)
		end
		local giveUp = os.clock() + SHUTDOWN_WAIT
		while next(open) ~= nil and os.clock() < giveUp do
			task.wait(0.1)
		end
	end)
end

return Profile
