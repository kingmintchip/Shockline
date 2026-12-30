-- Checks levels, challenges and analytics without Studio: the real shared/Levels.luau and server Events, Progress and
-- Analytics, on a pretend server with a pretend clock.
-- Usage: lune run tools/roblox/test_progress.luau (from the repository's root)
local fs, luau, serde, roblox = require("@lune/fs"), require("@lune/luau"), require("@lune/serde"), require("@lune/roblox")
local SRC = "roblox/src/"

local function check(ok, what)
	if not ok then
		error("FAILED: " .. what, 0)
	end
end
local function run(path: string, env)
	env.math, env.table, env.string, env.type, env.tostring, env.next, env.pcall, env.select = math, table, string, type, tostring, next, pcall, select
	return luau.load(fs.readFile(SRC .. path), { debugName = path, environment = env })()
end
local Levels = run("shared/Levels.luau", {})
local T = run("shared/Tuning.luau", { Color3 = roblox.Color3, Vector3 = roblox.Vector3, Enum = roblox.Enum })

-- ---------------------------------------------------------------- a pretend server
local DAY = 86400
local MONDAY = 20822 * DAY + 3600 -- a Monday, 1 in the morning (UTC)
local HttpService = {
	JSONEncode = function(_, t) return serde.encode("json", t) end,
	GenerateGUID = function() return tostring(math.random()) end,
}

local function newServer(o: any?)
	local options = o or {}
	local s: any = { now = MONDAY, clock = 0, data = {}, granted = {}, state = {}, team = {}, sent = {}, printed = {}, warned = 0, waiting = {} }
	local loaded = {}
	local added, removing = {}, {}
	local remote: any = {}
	local task = {
		spawn = function(f, ...)
			local ok, err = coroutine.resume(coroutine.create(f), ...)
			check(ok, tostring(err))
		end,
		wait = function(t)
			table.insert(s.waiting, { at = s.clock + (t or 0), thread = coroutine.running() })
			return coroutine.yield()
		end,
		delay = function() end,
	}
	function s.run(seconds)
		local stop = s.clock + seconds
		while s.clock < stop do
			s.clock += 0.25
			s.now += 0.25
			for i = #s.waiting, 1, -1 do
				local w = s.waiting[i]
				if w.at <= s.clock then
					table.remove(s.waiting, i)
					local ok, err = coroutine.resume(w.thread)
					check(ok, tostring(err))
				end
			end
		end
	end
	local list = {}
	local services = {
		HttpService = HttpService,
		ReplicatedStorage = { WaitForChild = function() return { Tuning = "Tuning", Levels = "Levels" } end },
		RunService = { IsStudio = function() return options.studio == true end },
		Players = {
			PlayerAdded = { Connect = function(_, f) table.insert(added, f) end },
			PlayerRemoving = { Connect = function(_, f) table.insert(removing, f) end },
			GetPlayers = function() return list end,
		},
		AnalyticsService = setmetatable({}, { __index = function(_, method)
			return function(_, p, ...)
				check(not options.refuses, "refused")
				table.insert(s.sent, { method, p.Name, ... })
			end
		end }),
	}
	local Host = { isPrivate = function() return options.private == true end }
	local modules: any = {
		Tuning = T, Levels = Levels,
		Cosmetics = { grant = function(p, id) s.granted[p] = s.granted[p] or {}; s.granted[p][id] = true; return true end },
		Profile = { get = function(p) return s.data[p] end, onLoaded = function(f) table.insert(loaded, f) end },
		Units = { state = s.state, isPlayer = function(u) return not u.IsBot end, teamIndex = function(u) return s.team[u] end },
		Config = { analyticsLog = options.log == true }, Host = Host, Modes = { id = "slayer", now = T.Modes.slayer, title = function() return T.Modes.slayer.name end }, World = { map = { title = "Confetti" } },
		Remotes = { Device = "Device", Frames = "Frames" }, Suspicion = { listen = function(r, f) remote[r] = f end },
	}
	local names = setmetatable({}, { __index = function(_, k) return k end })
	local function load(name)
		return run(`server/{name}.luau`, {
			game = { GetService = function(_, n) return services[n] end }, script = { Parent = names }, task = task,
			require = function(m) return modules[m] end, os = { time = function() return math.floor(s.now) end, clock = function() return s.clock end },
			print = function(m) table.insert(s.printed, m) end, warn = function() s.warned += 1 end,
			Enum = { AnalyticsEconomyFlowType = { Source = "in", Sink = "out" }, AnalyticsEconomyTransactionType = { Gameplay = { Name = "Gameplay" }, Shop = { Name = "Shop" }, TimedReward = { Name = "TimedReward" } }, AnalyticsCustomFieldKeys = { CustomField01 = { Name = "1" }, CustomField02 = { Name = "2" }, CustomField03 = { Name = "3" } } },
		})
	end
	modules.Events = load("Events")
	s.tell = modules.Events.tell
	modules.Bolts = load("Bolts")
	s.Bolts = modules.Bolts
	local Progress = load("Progress")
	s.Analytics = load("Analytics")
	modules.Bolts.start()
	Progress.start()
	s.Analytics.start()
	function s.join(name, bot: boolean?)
		local at = {}
		local u: any = { Name = name, IsBot = bot, GetAttribute = function(_, k) return at[k] end, SetAttribute = function(_, k, v) at[k] = v end }
		s.state[u] = {}
		if not bot then
			table.insert(list, u)
			for _, f in added do f(u) end
		end
		return u
	end
	function s.load(p, data: any?, new: boolean?)
		s.data[p] = data or { xp = 0, challenges = { day = 0, daily = {}, week = 0, weekly = {} } }
		s.data[p].currency, s.data[p].currencyEarned, s.data[p].currencyGiven = 0, 0, 0
		p:SetAttribute("NewPlayer", new ~= false)
		for _, f in loaded do f(p) end
	end
	function s.leave(p)
		for _, f in removing do f(p) end
		s.state[p] = nil
		table.remove(list, table.find(list, p))
	end
	function s.device(p, d) remote.Device(p, d) end
	function s.frames(p, ...) remote.Frames(p, ...) end
	return s
end
local function events(s, method, name: string?)
	local out = {}
	for _, e in s.sent do
		if e[1] == method and (not name or e[3] == name) then
			table.insert(out, e)
		end
	end
	return out
end

local function test(name, f)
	f()
	print("ok  " .. name)
end

-- ---------------------------------------------------------------- the tables
test("levels, resets and challenge lists add up", function()
	check(Levels.of(0) == 1 and Levels.of(199) == 1 and Levels.of(200) == 2, "level 2 at 200 XP")
	local total = 0
	for level = 1, 40 do
		check(Levels.of(total) == level and (level == 1 or Levels.of(total - 1) == level - 1), "level " .. level)
		total += Levels.needed(level)
	end
	local at, item = Levels.nextReward(5)
	check(at == 8 and item == "trim_mint" and Levels.nextReward(20) == nil, "next reward")
	local day, week = Levels.resets(MONDAY)
	check(day == DAY - 3600 and week == 7 * DAY - 3600, "resets")
	check(Levels.week(MONDAY) == Levels.week(MONDAY - 3601) + 1, "weeks start on Monday")
	check(Levels.week(MONDAY + week) == Levels.week(MONDAY) + 1 and Levels.week(MONDAY + week - 1) == Levels.week(MONDAY), "week ends")
	-- everything the server counts
	local counted = { kill = true, match = true, win = true, head = true, streak = true, shield = true, hill = true, melee = true, grenade = true, power = true, field = true, carbine = true, pistol = true }
	local seen = {}
	for turn = 0, 300 do
		for _, list in { Levels.daily(turn), Levels.weekly(turn) } do
			check(#list == 3, "three challenges")
			for _, c in list do
				check(counted[c.count], `nothing counts "{c.count}"`)
				check(seen[c.id] == nil or seen[c.id] == c, "id used twice: " .. c.id)
				seen[c.id] = c
			end
		end
	end
end)

test("the locker has every reward", function()
	local Catalogue = run("shared/Cosmetics.luau", { game = { GetService = function() return HttpService end } })
	for level, id in Levels.REWARDS do
		local item = Catalogue.items[id]
		check(item and not item.free, `level {level} gives {id}, which isn't there or is free`)
	end
end)

-- ---------------------------------------------------------------- playing
-- What today's or this week's challenge with this count is, moving the clock to a day that has it.
local function dayWith(s, count)
	for d = 0, 60 do
		for _, c in Levels.daily(Levels.day(MONDAY) + d) do
			if c.count == count then
				s.now = MONDAY + d * DAY
				return c
			end
		end
	end
	error("no day with " .. count)
end

test("kills, wins and taking part give XP; standing about, bots and suicides don't", function()
	local s = newServer()
	local p, idle, bot = s.join("p"), s.join("idle"), s.join("bot", true)
	s.team[p], s.team[idle], s.team[bot] = 1, 1, 2
	s.load(p)
	s.load(idle)
	s.data[p].challenges.daily, s.data[p].challenges.weekly = {}, {}
	s.tell("hurt", bot, p, "VK-3 Carbine", "shield")
	s.tell("killed", bot, p, "VK-3 Carbine")
	s.tell("killed", p, p, "Frag")
	s.tell("killed", p, nil, "Fell")
	s.tell("killed", p, bot, "VK-3 Carbine")
	check(s.data[p].xp == 5, "a kill is 5 XP, got " .. s.data[p].xp)
	s.tell("finished", 1)
	local extra = 0
	for _, c in Levels.daily(Levels.day(s.now)) do
		extra += if (s.data[p].challenges.daily[c.id] or 0) >= c.goal then Levels.XP.daily else 0
	end
	check(s.data[p].xp == 155 + extra, "a win is 150 XP, got " .. s.data[p].xp)
	check(s.data[idle].xp == 0, "XP for doing nothing")
	s.tell("finished", 1)
	check(s.data[p].xp == 155 + extra, "taking part carries over to the next match")
end)

test("each way to kill counts for its own challenge", function()
	for how, count in {
		["VK-3 Carbine (headshot)"] = "head", ["VK-3 Carbine"] = "carbine", ["Mag Pistol (headshot)"] = "pistol", ["Melee (from behind)"] = "melee",
		Melee = "melee", Frag = "grenade", ["Longshot Rail (headshot)"] = "power", ["Ion Cleaver"] = "power", ["Comet Launcher"] = "power",
		["Coil Marksman (headshot)"] = "field", ["Saucer Launcher"] = "field",
	} do
		local s = newServer()
		local p, bot = s.join("p"), s.join("bot", true)
		local c = dayWith(s, count)
		s.load(p)
		for _ = 1, 100 do -- far past the goal
			s.tell("killed", bot, p, how)
		end
		local d = s.data[p]
		check(d.challenges.daily[c.id] == c.goal, `{how} doesn't count for {count}`)
	end
end)

test("a challenge pays once, streaks need one life, and a new day starts new ones", function()
	local s = newServer()
	local p, bot = s.join("p"), s.join("bot", true)
	local c = dayWith(s, "streak")
	s.load(p)
	local function kills(n) for _ = 1, n do s.tell("killed", bot, p, "Pretend") end end
	kills(2); s.tell("killed", p, bot, "Pretend"); kills(2)
	check(not s.data[p].challenges.daily[c.id], "streak over two lives")
	kills(4)
	check(s.data[p].challenges.daily[c.id] == 1, "one streak in one life")
	s.tell("killed", p, bot, "Pretend"); kills(3)
	check(s.data[p].challenges.daily[c.id] == c.goal, "done")
	local xp = s.data[p].xp
	s.tell("killed", p, bot, "Pretend"); kills(3)
	check(s.data[p].xp <= xp + 15 + Levels.XP.daily, "paid twice")
	local week = s.data[p].challenges.week
	s.data[p].challenges.weekly.mark = 1
	s.run(2)
	local old = p:GetAttribute("Progress")
	s.now += DAY
	s.run(2)
	local new = serde.decode("json", p:GetAttribute("Progress"))
	check(old ~= p:GetAttribute("Progress") and new.day == Levels.day(s.now) and next(new.daily) == nil, "the screen still shows yesterday")
	check(new.week == Levels.week(s.now) and (new.weekly.mark == 1) == (new.week == week), "the week was dropped too soon")
end)

test("the hill counts in whole seconds, and shields only when they break", function()
	local s = newServer()
	local p, bot = s.join("p"), s.join("bot", true)
	local c = dayWith(s, "shield")
	for w = 0, 60 do
		if Levels.weekly(Levels.week(s.now + w * 7 * DAY))[3].count == "hill" and Levels.daily(Levels.day(s.now + w * 7 * DAY))[3].count == "shield" then
			s.now += w * 7 * DAY
			break
		end
	end
	s.load(p)
	for _ = 1, 610 do
		s.tell("hill", p, 1 / 60)
		s.tell("hill", bot, 1 / 60)
	end
	check(s.data[p].challenges.weekly.w_hill180 == 10, "hill seconds")
	for _, kind in { "shield", "body", "pop", "pop" } do
		s.tell("hurt", bot, p, "Frag", kind)
	end
	s.tell("hurt", p, p, "Frag", "pop")
	check(s.data[p].challenges.daily[c.id] == 2, "shields")
end)

test("what is earned before the data arrives is added, and levels hand out their rewards", function()
	local s = newServer()
	local p, bot = s.join("p"), s.join("bot", true)
	for _ = 1, 4 do
		s.tell("killed", bot, p, "Pretend")
	end
	check(not s.granted[p] and p:GetAttribute("Level") == nil, "too soon")
	local total = 0
	for level = 1, 4 do
		total += Levels.needed(level)
	end
	s.load(p, { xp = total - 20, challenges = { day = 0, daily = {}, week = 0, weekly = {} } })
	check(s.data[p].xp >= total and p:GetAttribute("Level") == 5, "early kills lost")
	check(s.granted[p].trim_gold and s.granted[p].helmet_dome and not s.granted[p].trim_mint, "rewards")
	check(#events(s, "LogCustomEvent", "LevelReached") == 0, "sent before we know the device")
end)

test("matches and challenges pay Bolts, once, and also before the data arrives", function()
	local s = newServer()
	local p, q, idle, bot = s.join("p"), s.join("q"), s.join("idle"), s.join("bot", true)
	s.team[p], s.team[q], s.team[idle], s.team[bot] = 1, 2, 1, 2
	local c = dayWith(s, "shield")
	for _, x in { p, q, idle } do s.device(x, "phone") end
	s.load(p)
	s.load(idle)
	s.tell("hurt", bot, p, "Frag", "body")
	s.tell("hurt", p, q, "Frag", "body")
	s.tell("finished", 1)
	local function challenges(d)
		local sum = 0
		for _, t in { { Levels.daily(d.challenges.day), d.challenges.daily, Levels.BOLTS.daily }, { Levels.weekly(d.challenges.week), d.challenges.weekly, Levels.BOLTS.weekly } } do
			for _, ch in t[1] do sum += if (t[2][ch.id] or 0) >= ch.goal then t[3] else 0 end
		end
		return sum
	end
	check(s.data[p].currency == 25 + challenges(s.data[p]), "a win gives 25, got " .. s.data[p].currency)
	check(s.data[idle].currency == 0, "Bolts for doing nothing")
	s.load(q)
	check(s.data[q].currency == 15 + challenges(s.data[q]) and q:GetAttribute("Bolts") == s.data[q].currency, "early Bolts lost")
	local before = s.data[p].currency
	for _ = 1, 100 do s.tell("hurt", bot, p, "Frag", "pop") end
	check(s.data[p].challenges.daily[c.id] == c.goal and s.data[p].currency >= before + Levels.BOLTS.daily and s.data[p].currency == 25 + challenges(s.data[p]), "a challenge pays once")
	s.run(2)
	check(serde.decode("json", p:GetAttribute("Progress")).bolts == s.data[p].currencyEarned, "shown")
	check(s.Bolts.spend(p, 10, "carbine_mint") and not s.Bolts.spend(p, 99999, "x"), "spending")
	local out = events(s, "LogEconomyEvent")
	local last = out[#out]
	check(last[3] == "out" and last[4] == "Bolts" and last[5] == 10 and last[6] == s.data[p].currency and last[8] == "carbine_mint", "economy event")
end)

-- ---------------------------------------------------------------- analytics
test("a new player's path, a match and their guns are reported with their device", function()
	local s = newServer()
	local p, bot = s.join("p"), s.join("bot", true)
	s.device(p, "toaster")
	s.device(p, "phone")
	s.run(1)
	check(#s.sent == 0, "sent before we know if they are new")
	s.load(p)
	s.run(1)
	s.tell("landed", p)
	s.tell("landed", p) -- a second life in the same match
	for _ = 1, 9 do s.tell("shot", p, "carbine") end
	s.tell("shot", p, "frag")
	s.tell("shot", bot, "carbine")
	for _ = 1, 4 do s.tell("hurt", bot, p, "VK-3 Carbine", "body") end
	s.tell("killed", bot, p, "VK-3 Carbine (headshot)")
	s.tell("finished", nil)
	s.tell("landed", p)
	local path = events(s, "LogOnboardingFunnelStepEvent")
	check(#path == 6, "steps: " .. #path)
	for i, e in path do
		check(e[3] == i and e[5]["1"] == "phone", "step " .. i)
	end
	local match = events(s, "LogFunnelStepEvent", "Match")
	check(#match == 3 and match[1][4] == match[2][4] and match[2][5] == 2 and match[3][4] ~= match[1][4], "match steps")
	check(match[1][7]["2"] == "Team Slayer" and match[1][7]["3"] == "Confetti", "mode and map")
	local function value(event, gun)
		for _, e in events(s, "LogCustomEvent", event) do
			if e[5]["2"] == gun then return e[4] end
		end
		return nil
	end
	check(value("WeaponShots", "VK-3 Carbine") == 9 and value("WeaponHits", "VK-3 Carbine") == 4 and value("WeaponKills", "VK-3 Carbine") == 1, "gun counts")
	check(value("WeaponShots", "Frag") == 1 and value("WeaponHits", "Frag") == nil, "grenades")
	s.run(8)
	s.leave(p)
	local left = events(s, "LogCustomEvent", "Left")
	check(#left == 1 and left[1][4] == 10 and left[1][5]["2"] == "new" and left[1][5]["3"] == "Started another match", "leaving")
end)

test("someone who quits in the first seconds is still counted, and returning players stay out of the funnel", function()
	local s = newServer()
	local p, q = s.join("p"), s.join("q")
	s.run(1)
	s.leave(p)
	check(s.sent[1][1] == "LogOnboardingFunnelStepEvent" and s.sent[1][5]["1"] == "unknown", "joined")
	check(events(s, "LogCustomEvent", "Left")[1][5]["3"] == "Joined", "left at once")
	local before = #s.sent
	s.load(q, nil, false)
	s.device(q, "console")
	s.run(1)
	s.tell("landed", q)
	s.leave(q)
	check(#events(s, "LogOnboardingFunnelStepEvent") == 1 and #s.sent == before + 2, "returning player")
	check(s.sent[#s.sent][5]["2"] == "returning", "marked as new")
end)

test("each match says how smoothly it ran, and nonsense is ignored", function()
	local s = newServer()
	local p = s.join("p")
	s.device(p, "phone"); s.load(p); s.run(1)
	for _, bad in { 0 / 0, -5, 1e9, "60" } do
		s.frames(p, bad, bad)
	end
	s.frames(p)
	check(#events(s, "LogCustomEvent", "FrameRate") == 0, "nonsense counted")
	s.frames(p, 47.6, 31.2); s.frames(p, 50, 40)
	local average, low = events(s, "LogCustomEvent", "FrameRate"), events(s, "LogCustomEvent", "FrameRateLow")
	check(#average == 1 and average[1][4] == 48 and #low == 1 and low[1][4] == 31, "one report at a time")
	check(low[1][5]["1"] == "phone" and low[1][5]["2"] == "Confetti", "device and map")
end)

test("the shop's funnel, private servers, Studio, and Roblox refusing", function()
	local s = newServer({ private = true })
	local p = s.join("p")
	s.device(p, "tablet"); s.load(p); s.run(1)
	s.tell("landed", p); s.tell("skipped")
	check(#events(s, "LogFunnelStepEvent") == 0, "private match counted")
	s.Analytics.shop(p, 1); s.Analytics.shop(p, 3, "helmet_dome"); s.Analytics.shop(p, 1)
	local shop = events(s, "LogFunnelStepEvent", "Shop")
	check(#shop == 3 and shop[1][4] == shop[2][4] and shop[3][4] ~= shop[1][4], "visits")
	check(events(s, "LogCustomEvent", "ShopItem")[1][5]["3"] == "helmet_dome", "item")

	for _, o in { { studio = true }, { studio = true, log = true }, { refuses = true } } do
		s = newServer(o)
		p = s.join("p")
		s.load(p); s.run(11); s.tell("landed", p); s.leave(p)
		check(#s.sent == 0 and (#s.printed > 0) == (o.log == true) and s.warned == (if o.refuses then 1 else 0), "sent, printed or warned wrongly")
	end
end)

print("all good")
