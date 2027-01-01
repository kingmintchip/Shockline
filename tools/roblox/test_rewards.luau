-- Checks codes, daily and playtime rewards, the community's reward and badges without Studio: the real server Rewards, Codes,
-- Badges, Bolts, Cosmetics and Configs, on a pretend server with a pretend clock.
-- Usage: lune run tools/roblox/test_rewards.luau (from the repository's root)
local fs, luau, serde = require("@lune/fs"), require("@lune/luau"), require("@lune/serde")
local SRC = "roblox/src/"
local DAY = 86400
local START = 20822 * DAY + 3600 -- 2027-01-04, 1 in the morning (UTC)

local function check(ok, what)
	if not ok then
		error("FAILED: " .. what, 0)
	end
end
local function run(path: string, env)
	return luau.load(fs.readFile(SRC .. path), { debugName = path, environment = setmetatable(env, { __index = getfenv() }) })()
end
local HttpService = {
	JSONEncode = function(_, v) return serde.encode("json", v) end,
	JSONDecode = function(_, v) return serde.decode("json", v) end,
}
local Levels = run("shared/Levels.luau", {})
local Items = run("shared/Cosmetics.luau", { game = { GetService = function() return HttpService end } })
local Offers = run("shared/Shop.luau", { script = { Parent = { Cosmetics = Items, Levels = Levels, Seasons = run("shared/Seasons.luau", {}) } }, require = function(m) return m end })

local function newServer(o: any?)
	local options = o or {}
	local s: any = { now = START, clock = 100, data = {}, said = {}, told = {}, saves = 0, warned = {}, awards = {}, members = {}, has = {}, configs = options.configs, waiting = {} }
	local loaded, players, requests = {}, {}, {}
	local update
	local function resume(th, ...)
		local ok, err = coroutine.resume(th, ...)
		check(ok, tostring(err))
	end
	local task = {
		spawn = function(f, ...) resume(coroutine.create(f), ...) end,
		wait = function(t)
			table.insert(s.waiting, { at = s.clock + (t or 0), thread = coroutine.running() })
			return coroutine.yield()
		end,
	}
	function s.run(seconds)
		for _ = 1, seconds do
			s.clock += 1
			s.now += 1
			for i = #s.waiting, 1, -1 do
				if s.waiting[i].at <= s.clock then
					resume(table.remove(s.waiting, i).thread)
				end
			end
		end
	end
	local services = {
		HttpService = HttpService,
		Players = { GetPlayers = function() return players end, PlayerRemoving = { Connect = function() end } },
		ConfigService = { GetConfigAsync = function()
			check(not options.noConfigs, "refused")
			return { GetValue = function(_, key) return s.configs and s.configs[key] end, Refresh = function() end, UpdateAvailable = { Connect = function(_, f) update = f end } }
		end },
		BadgeService = {
			AwardBadgeAsync = function(_, user, id)
				check(not s.badgesDown, "badges are down")
				if s.has[`{user} {id}`] then
					return false
				end
				table.insert(s.awards, id)
				return true
			end,
			UserHasBadgeAsync = function(_, user, id) return s.has[`{user} {id}`] == true end,
		},
	}
	local R = run("shared/Rewards.luau", {})
	R.GROUP = options.group or 0
	for i, badge in R.BADGES do
		badge.id = if options.badges then 100 + i else nil
	end
	s.R = R
	local modules: any = { Levels = Levels, Shop = Offers, Rewards = R }
	local shared_ = { Levels = "Levels", Shop = "Shop", Rewards = "Rewards", Cosmetics = "Items", Characters = { Armor = "Armor", Hats = "Hats" }, Seasons = "Seasons" }
	services.ReplicatedStorage = { WaitForChild = function() return shared_ end }
	modules.Items = Items
	modules.Armor, modules.Hats, modules.Seasons = {}, {}, run("shared/Seasons.luau", {})
	modules.Config = { codes = options.codes, unlockAll = false }
	modules.Profile = {
		get = function(p) return s.data[p] end,
		onLoaded = function(f) table.insert(loaded, f) end,
		save = function() s.saves += 1; return true end,
	}
	modules.Remotes = { Rewards = { FireClient = function(_, p, ...) table.insert(s.said, { p, ... }) end }, Equip = {}, Emote = {} }
	modules.Suspicion = { listen = function(remote, f) requests[remote] = f end }
	modules.Units = { state = {}, isPlayer = function(u) return not u.bot end }
	local names = setmetatable({}, { __index = function(_, k) return "server " .. k end })
	local function load(name)
		return run(`server/{name}.luau`, {
			game = { GetService = function(_, n) return services[n] end }, script = { Parent = names }, task = task,
			require = function(m) return modules[string.gsub(m, "^server ", "")] end,
			os = { time = function() return math.floor(s.now) end, clock = function() return s.clock end },
			warn = function(m) table.insert(s.warned, m) end,
		})
	end
	-- the shared Rewards and Cosmetics have the same names as the server's, so the server's are only seen by each other
	modules.Events = load("Events")
	s.tell = modules.Events.tell
	modules.Events.on("reward", function(_, kind, which) table.insert(s.told, `{kind} {which}`) end)
	modules.Bolts = load("Bolts")
	modules.Cosmetics = load("Cosmetics")
	modules.Configs = load("Configs")
	modules.Codes = load("Codes")
	local Rewards, Badges = load("Rewards"), load("Badges")
	modules.Cosmetics.start()
	modules.Bolts.start()
	Rewards.start()
	modules.Codes.start()
	Badges.start()
	modules.Configs.start()
	s.Badges = Badges
	function s.join(name)
		local at = {}
		local p: any = { Name = name, UserId = name, GetAttribute = function(_, k) return at[k] end, SetAttribute = function(_, k, v) at[k] = v end }
		p.IsInGroupAsync = function() check(not s.groupsDown, "groups are down"); return s.members[p] == true end
		table.insert(players, p)
		return p
	end
	function s.load(p, more: any?)
		s.data[p] = { currency = 0, currencyEarned = 0, currencyGiven = 0, xp = 0, streak = 0, stats = { matches = 0, wins = 0, kills = 0 },
			owned = {}, equipped = {}, codes = {}, badges = {}, rewards = { day = 0, days = 0, playDay = 0, played = 0, group = false } }
		for k, v in more or {} do s.data[p][k] = v end
		for _, f in loaded do task.spawn(f, p) end
	end
	function s.ask(p, ...) requests[modules.Remotes.Rewards](p, ...) end
	-- types in a code, and returns the answer
	function s.code(p, text)
		s.clock += 2
		s.ask(p, "code", text)
		local last = s.said[#s.said]
		check(last[1] == p and last[2] == "code", "no answer")
		return last[3], last[4]
	end
	function s.update(configs) s.configs = configs; update() end
	function s.shown(p) return serde.decode("json", p:GetAttribute("Rewards")) end
	return s
end

local function test(name, f)
	f()
	print("ok  " .. name)
end

test("a code gives its Bolts or item once, however it is typed", function()
	local s = newServer({ configs = { Codes = "LAUNCH=100, minty = carbine_mint" } })
	local p = s.join("p")
	check(s.code(p, "LAUNCH") == "wait", "before the data is in")
	s.load(p)
	local what, got = s.code(p, " launch ")
	check(what == "ok" and got == 100 and s.data[p].currency == 100 and p:GetAttribute("Bolts") == 100 and s.saves == 1, "Bolts")
	check(s.data[p].currencyGiven == 100, "would count as earned in the match")
	check(s.code(p, "Lau nch") == "used" and s.data[p].currency == 100, "twice")
	what, got = s.code(p, "MINTY")
	check(what == "ok" and got == "carbine_mint" and s.data[p].owned.carbine_mint, "item")
	check(s.code(p, "NOPE") == "wrong" and s.code(p, "") == "wrong" and s.code(p, string.rep("A", 5000)) == "wrong", "wrong")
	check(table.concat(s.told, ",") == "code LAUNCH,code MINTY", "analytics: " .. table.concat(s.told, ","))
	local q = s.join("q")
	s.load(q, { owned = { carbine_mint = true } })
	what, got = s.code(q, "minty")
	check(what == "ok" and got == 200 and s.data[q].currency == 200, "someone who has it gets its price")
end)

test("codes end after their last day, and change without a new build", function()
	local s = newServer({ configs = { Codes = "TODAY=50 until 2027-01-04, OLD=50 until 2027-01-03, LEAP=5 until 2028-02-29" } })
	local p, q = s.join("p"), s.join("q")
	s.load(p); s.load(q)
	check(s.code(p, "OLD") == "over" and s.code(p, "TODAY") == "ok" and s.code(p, "LEAP") == "ok", "dates")
	s.now = START - 3600 + DAY - 1
	check(s.code(q, "TODAY") == "ok", "the last second")
	s.now += 1
	s.load(q)
	check(s.code(q, "TODAY") == "over", "a second too late")
	s.update({ Codes = "NEW=5" })
	check(s.code(p, "NEW") == "ok" and s.code(q, "LEAP") == "wrong", "after a change")
	s.update({})
	check(s.code(q, "NEW") == "wrong", "none left")
end)

test("mistakes in the list are left out and logged once", function()
	local bad = { "FREE", "A-B=5", "X=0", "X=99999", "X=1.5", "X=nothing", "X=helmet_night", "X=blade_confetti", "X=trim_starter", "X=5 until soon", "X=5 until 2027-02-29", "X=5 until 2027-13-01", "ABCDEFGHIJKLMNOPQRSTUVWXYZ=5" }
	local s = newServer({ configs = { Codes = table.concat(bad, ",") .. ", GOOD=5,," } })
	local p = s.join("p")
	s.load(p)
	check(#s.warned == #bad, `{#s.warned} warnings for {#bad} mistakes`)
	check(s.code(p, "X") == "wrong" and s.code(p, "GOOD") == "ok", "left out")
	s.update(s.configs)
	check(#s.warned == #bad, "logged again")
	s = newServer({ codes = "TEST=7", configs = { Codes = "LIVE=5" } })
	p = s.join("p"); s.load(p)
	check(s.code(p, "TEST") == "ok" and s.code(p, "LIVE") == "wrong", "the attribute goes first")
	s = newServer({ noConfigs = true })
	p = s.join("p"); s.load(p)
	check(s.code(p, "LIVE") == "wrong" and #s.warned == 1, "without configs")
end)

test("nobody can guess quickly, and nonsense does nothing", function()
	local s = newServer({ configs = { Codes = "A=5" } })
	local p = s.join("p")
	s.load(p)
	s.ask(p, "code", "B"); s.ask(p, "code", "A")
	check(s.said[2][3] == "slow" and s.data[p].currency == 0, "too quick")
	local n = #s.said
	s.ask(p); s.ask(p, "code"); s.ask(p, "code", {}); s.ask(p, 5, "A"); s.ask(p, "playtime")
	check(#s.said == n and s.data[p].currency == 0, "nonsense")
end)

test("the daily reward: once a day, in order, and a missed day costs nothing", function()
	local s = newServer()
	local p = s.join("p")
	s.ask(p, "daily")
	s.load(p)
	check(s.shown(p)[1] == true and s.shown(p)[2] == 0, "ready")
	local sum = 0
	for i = 1, 9 do
		s.ask(p, "daily"); s.ask(p, "daily")
		sum += s.R.DAILY[(i - 1) % 7 + 1]
		check(s.data[p].currency == sum and s.shown(p)[1] == false and s.shown(p)[2] == i, "day " .. i)
		s.now += if i == 3 then 5 * DAY else DAY
		s.run(6)
		check(s.shown(p)[1] == true, "the next day isn't shown")
	end
	check(s.told[7] == "daily 7" and s.told[8] == "daily 1", "starts again")
end)

test("playtime counts fighting only, pays each step once, and starts again each day", function()
	local s = newServer()
	local p, idle = s.join("p"), s.join("idle")
	s.load(p); s.load(idle)
	local function fight(minutes)
		for _ = 1, minutes do
			s.tell("shot", p, "carbine")
			s.tell("hurt", idle, p, "x", "body")
			s.run(60)
		end
	end
	fight(9)
	check(s.data[p].currency == 0, "too soon")
	fight(2)
	check(s.data[p].currency == 5 and s.shown(p)[3] >= 10, "ten minutes")
	fight(40)
	check(s.data[p].currency == 30 and s.data[p].currencyGiven == 30, "all three, got " .. s.data[p].currency)
	s.run(600)
	check(s.data[p].rewards.played < 54 * 60 and s.data[idle].rewards.played == 0, "standing about counts")
	s.now += DAY
	s.run(6)
	check(s.shown(p)[3] == 0, "yesterday's minutes")
	fight(11)
	check(s.data[p].currency == 35, "the next day")
	s.tell("shot", { bot = true }, "carbine")
end)

test("the community's reward needs a community, membership, and Roblox to answer", function()
	local s = newServer()
	local p = s.join("p")
	s.load(p); s.members[p] = true
	s.ask(p, "group")
	check(not s.data[p].owned.trim_crew and #s.said == 0, "without a community")
	s = newServer({ group = 77 })
	p = s.join("p"); s.load(p)
	s.ask(p, "group")
	check(s.said[1][3] == false and not s.data[p].owned.trim_crew, "not a member")
	s.members[p] = true; s.groupsDown = true
	s.ask(p, "group")
	check(not s.data[p].owned.trim_crew, "no answer")
	s.groupsDown = false
	s.ask(p, "group"); s.ask(p, "group")
	check(s.data[p].owned.trim_crew and s.shown(p)[4] == true and #s.told == 1, "a member")
	check(Items.items[s.R.GROUP_ITEM] and not Items.items[s.R.GROUP_ITEM].free, "no such item")
	for _, offer in Offers.offers do
		check(not table.find(offer.items, s.R.GROUP_ITEM), "it is also sold")
	end
end)

test("badges: none without ids, each once, also for what was earned before", function()
	local s = newServer()
	local p = s.join("p")
	s.load(p, { stats = { matches = 5, wins = 5, kills = 500 } })
	check(#s.awards == 0 and next(s.data[p].badges) == nil, "without ids")
	s = newServer({ badges = true })
	for _, badge in s.R.BADGES do
		check(s.Badges.earned[badge.key], "nothing earns " .. badge.key)
	end
	p = s.join("p")
	s.load(p)
	check(#s.awards == 0, "for nothing")
	s.tell("finished", nil)
	s.data[p].stats.matches = 1 -- as Career does, right after
	s.run(2)
	check(#s.awards == 1 and s.data[p].badges.first_match, "a first match")
	s.data[p].stats.wins, s.data[p].streak = 3, 3
	s.badgesDown = true
	s.tell("finished", nil); s.run(2)
	check(#s.awards == 1 and not s.data[p].badges.first_win, "Roblox didn't answer")
	s.badgesDown = false
	s.tell("finished", nil); s.run(2)
	check(#s.awards == 3 and s.data[p].badges.first_win and s.data[p].badges.streak3, "tried again")
	local q = s.join("q")
	s.has["q 101"] = true
	s.load(q, { stats = { matches = 90, wins = 0, kills = 100 }, xp = 99999 })
	check(#s.awards == 5 and s.data[q].badges.first_match and s.data[q].badges.kills100 and s.data[q].badges.level10, "earned before")
	s.tell("finished", nil); s.run(2)
	check(#s.awards == 5, "asked again")
end)

print("all good")
