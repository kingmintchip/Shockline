-- Checks the leaderboards and win streaks (roblox/src/server/Boards.luau) without Studio, on pretend servers that share
-- pretend data stores and a pretend clock.
-- Usage: lune run tools/roblox/test_boards.luau (from the repository's root)
local fs, luau, serde = require("@lune/fs"), require("@lune/luau"), require("@lune/serde")
local SRC = "roblox/src/"

local function check(ok, what)
	if not ok then
		error("FAILED: " .. what, 0)
	end
end
local function run(path: string, env)
	for k, v in { math = math, table = table, string = string, type = type, tostring = tostring, tonumber = tonumber, next = next, pcall = pcall } do
		env[k] = v
	end
	return luau.load(fs.readFile(SRC .. path), { debugName = path, environment = env })()
end
local Levels = run("shared/Levels.luau", {})

local WEEK = 7 * 86400
local now = 20822 * 86400 + 3600 -- a Monday, 1 in the morning (UTC)
local stores: { [string]: { [string]: number } } = {}
local reads, writes, down = 0, 0, false

local function newServer(o: any?)
	local options = o or {}
	local s: any = { state = {}, team = {}, data = {}, score = {}, pending = {}, warned = 0, attributes = {}, asked = 0, listeners = {} }
	local loaded, removing, waiting = nil :: any, nil :: any, {}
	local list = {}
	local function resume(thread, ...)
		local ok, err = coroutine.resume(thread, ...)
		check(ok, tostring(err))
	end
	local clock = 100
	function s.run(seconds)
		now += seconds
		clock += seconds
		for i = #waiting, 1, -1 do
			if waiting[i].at <= clock then
				resume(table.remove(waiting, i).thread)
			end
		end
	end
	local services = {
		DataStoreService = { GetOrderedDataStore = function(_, name)
			check(#name <= 50, "store name too long")
			stores[name] = stores[name] or {}
			local store = stores[name]
			return {
				SetAsync = function(_, key, n)
					check(not down, "outage")
					check(n == math.floor(n) and n > 0, "not a count")
					writes += 1
					store[key] = n
				end,
				GetSortedAsync = function(_, ascending, size)
					check(not down, "outage")
					reads += 1
					local page = {}
					for key, value in store do
						table.insert(page, { key = key, value = value })
					end
					table.sort(page, function(a, b) return a.value > b.value end)
					check(ascending == false, "worst first")
					return { GetCurrentPage = function() return table.move(page, 1, size, 1, {}) end }
				end,
			}
		end },
		HttpService = { JSONEncode = function(_, t) return serde.encode("json", t) end },
		Players = { GetPlayers = function() return list end, PlayerRemoving = { Connect = function(_, f) removing = f end } },
		ReplicatedStorage = { WaitForChild = function() return { Tuning = "Tuning", Levels = "Levels" } end },
		RunService = { IsStudio = function() return options.studio == true end },
		UserService = { GetUserInfosByUserIdsAsync = function(_, ids)
			s.asked += #ids
			local out = {}
			for i, id in ids do
				out[i] = { Id = id, DisplayName = "Name" .. id, Username = "u" .. id }
			end
			return out
		end },
	}
	s.Match = { began = clock, trails = function(p) return s.behind == p end }
	local modules: any = {
		Tuning = { FairPlay = { kickAt = 30 } }, Levels = Levels, Match = s.Match,
		Events = { on = function(name, f) s.listeners[name] = f end },
		Host = { isPrivate = function() return options.private == true end },
		Suspicion = { score = function(p) return s.score[p] or 0 end },
		Units = {
			state = s.state, isPlayer = function(u) return not u.IsBot end, teamIndex = function(u) return s.team[u] end,
			syncBoard = function() end, showCareer = function() end,
		},
		Profile = {
			get = function(p) return s.data[p] end, onLoaded = function(f) loaded = f end, isSaving = function() return not options.blank end,
			addStat = function(p, stat, n)
				local at = if s.data[p] then s.data[p].stats else s.pending[p]
				at[stat] = (at[stat] or 0) + n
			end,
		},
	}
	function s.tell(name, ...)
		resume(coroutine.create(s.listeners[name]), ...)
	end
	run("server/Boards.luau", {
		game = { GetService = function(_, n) return services[n] end }, script = { Parent = setmetatable({}, { __index = function(_, k) return k end }) },
		require = function(m) return modules[m] end, warn = function() s.warned += 1 end,
		workspace = { SetAttribute = function(_, k, v) s.attributes[k] = v end },
		os = { time = function() return now end, clock = function() return clock end },
		task = {
			spawn = function(f, ...) resume(coroutine.create(f), ...) end, defer = function(f) f() end,
			wait = function(t)
				table.insert(waiting, { at = clock + t, thread = coroutine.running() })
				coroutine.yield()
			end,
		},
	}).start()
	function s.join(id: number, saved: any?, late: boolean?)
		local at = {}
		local p: any = { UserId = id, DisplayName = "P" .. id, GetAttribute = function(_, k) return at[k] end, SetAttribute = function(_, k, v) at[k] = v end }
		s.state[p], s.team[p], s.pending[p] = {}, 1, {}
		table.insert(list, p)
		if not late then
			s.load(p, saved)
		end
		return p
	end
	function s.load(p, saved: any?)
		local data = saved or { stats = { boardWins = 0, boardKills = 0 }, week = { id = 0, wins = 0, kills = 0 }, streak = 0 }
		for k, n in s.pending[p] do
			data.stats[k] += n
		end
		s.data[p] = data
		loaded(p)
	end
	function s.leave(p, shutdown: boolean?)
		s.tell("left", p, shutdown)
		removing(p)
		s.state[p] = nil
		table.remove(list, table.find(list, p))
		return s.data[p]
	end
	s.bot = { IsBot = true, UserId = -1, DisplayName = "Bishop" }
	s.state[s.bot], s.team[s.bot] = {}, 2
	-- one whole match: `kills` for p, and who wins
	function s.play(p, kills: number, winner: any)
		s.start(p, kills)
		s.finish(winner)
	end
	function s.start(p, kills: number)
		s.Match.began = clock
		s.tell("landed", p)
		s.tell("hurt", s.bot, p)
		for _ = 1, kills do
			s.tell("killed", s.bot, p)
		end
	end
	function s.finish(winner)
		s.tell("finished", winner)
		s.run(10)
	end
	function s.boards() return serde.decode("json", s.attributes.Leaderboards) end
	return s
end
local function test(name, f)
	table.clear(stores)
	reads, writes, down = 0, 0, false
	f()
	print("ok  " .. name)
end

test("wins and kills reach all four boards, and other servers see them", function()
	local a = newServer()
	local p = a.join(11)
	a.play(p, 3, 1)
	a.play(p, 2, 2)
	local b = a.boards()
	for kind, n in { weekWins = 1, allWins = 1, weekKills = 5, allKills = 5 } do
		check(#b[kind] == 1 and b[kind][1].id == 11 and b[kind][1].n == n and b[kind][1].name == "P11", kind)
	end
	check(p:GetAttribute("Wins") == 1 and serde.decode("json", p:GetAttribute("Standing")).weekKills == 5, "own numbers")
	local other = newServer()
	check(other.boards().allKills[1].name == "Name11" and other.asked == 1, "another server")
end)

test("only players who took part count, and never bots, suicides, private servers or sure cheats", function()
	local s = newServer()
	local p, idle, cheat = s.join(1), s.join(2), s.join(3)
	s.start(p, 1)
	s.tell("landed", idle)
	s.tell("killed", p, p)
	s.tell("killed", p, s.bot)
	s.score[cheat] = 30
	s.tell("landed", cheat); s.tell("hurt", s.bot, cheat); s.tell("killed", s.bot, cheat)
	s.score[cheat] = 0 -- fades, or is forgotten as they leave
	s.finish(1)
	check(s.data[p].stats.boardKills == 1 and s.data[p].stats.boardWins == 1, "p")
	check(s.data[idle].stats.boardWins == 0 and s.data[cheat].stats.boardWins == 0 and s.data[cheat].stats.boardKills == 0, "idle or cheat")
	local private = newServer({ private = true })
	local q = private.join(4, { stats = { boardWins = 5, boardKills = 9 }, week = { id = 0, wins = 0, kills = 0 }, streak = 2 })
	private.play(q, 4, 2)
	check(private.data[q].stats.boardKills == 9 and private.data[q].streak == 2, "private")
end)

test("streaks: win, draw, loss, coming late, leaving and shutdown", function()
	local s = newServer()
	local p = s.join(1)
	local function streak(n, what) check(s.data[p].streak == n, `{what}: {s.data[p].streak}`) end
	s.play(p, 1, 1); s.play(p, 1, 1); streak(2, "two wins")
	check(p:GetAttribute("WinStreak") == 2, "attribute")
	s.play(p, 1, nil); streak(2, "draw")
	s.Match.began = 0; s.tell("landed", p); s.tell("hurt", s.bot, p); s.finish(2); streak(2, "came late, lost")
	s.play(p, 1, p); streak(3, "free-for-all win")
	s.play(p, 1, s.bot); streak(0, "loss")
	s.play(p, 1, 1); s.start(p, 2)
	s.behind = p
	check(s.leave(p, true).streak == 1, "shutdown")
	p = s.join(2); s.play(p, 1, 1); s.start(p, 2)
	s.behind = nil
	local left = s.leave(p)
	check(left.streak == 1 and left.stats.boardKills == 3 and stores.Board_allKills["2"] == 3, "left while level")
	p = s.join(3); s.play(p, 1, 1); s.start(p, 0)
	s.behind = p
	check(s.leave(p).streak == 0, "left while behind")
end)

test("a new week starts from nothing, all time goes on", function()
	local s = newServer()
	local p = s.join(1)
	s.play(p, 4, 1)
	local before = now
	s.run(WEEK)
	s.play(p, 2, 1)
	local b = s.boards()
	check(b.weekKills[1].n == 2 and b.allKills[1].n == 6 and b.weekWins[1].n == 1, "new week")
	local week = Levels.week(before)
	check(stores[`Board_weekKills_{week}`]["1"] == 4 and stores[`Board_weekKills_{week + 1}`]["1"] == 2, "a store for each week")
end)

test("what happens before the data arrives is not lost", function()
	local s = newServer()
	local p = s.join(1, nil, true)
	s.play(p, 2, 1)
	check(writes == 0 and p:GetAttribute("Wins") == nil, "wrote without data")
	s.load(p, { stats = { boardWins = 7, boardKills = 40 }, week = { id = 0, wins = 0, kills = 0 }, streak = 3 })
	check(s.data[p].streak == 4 and p:GetAttribute("Wins") == 8 and s.data[p].stats.boardKills == 42, "merged")
end)

test("eight places, best first, and few requests", function()
	stores.Board_allKills = {}
	for id = 101, 130 do
		stores.Board_allKills[tostring(id)] = id
	end
	local s = newServer()
	check(reads == 4, "reads at the start")
	local p = s.join(1, { stats = { boardWins = 0, boardKills = 126 }, week = { id = 0, wins = 0, kills = 0 }, streak = 0 })
	s.play(p, 2, 2)
	s.play(p, 0, 2)
	check(reads == 4, "read again too soon: " .. reads)
	local b = s.boards().allKills
	check(#b == 8 and b[1].n == 130 and b[3].n == 128 and b[3].id == 1 and b[4].id == 128, "order")
	s.run(120)
	s.play(p, 0, 2)
	check(reads == 8 and s.asked == 8, `reads {reads}, names {s.asked}`)
end)

test("outages, blank data and Studio", function()
	local s = newServer()
	local p = s.join(1)
	s.play(p, 3, 1)
	down = true
	s.run(200)
	s.play(p, 3, 1)
	check(s.warned == 1 and s.boards().allKills[1].n == 6, "boards must survive an outage")
	down = false
	s.play(p, 0, 2)
	check(stores.Board_allKills["1"] == 6, "made good")
	writes, reads = 0, 0
	local blank = newServer({ blank = true })
	local q = blank.join(1)
	blank.play(q, 1, 1)
	check(writes == 0 and reads == 0 and blank.boards().allKills[1].n == 1, "blank data written")
	local studio = newServer({ studio = true })
	studio.play(studio.join(1), 1, 1)
	check(stores.Board_allKills["1"] == 6 and stores.Board_allKillsStudio["1"] == 1, "Studio wrote to the real boards")
end)

print("all good")
