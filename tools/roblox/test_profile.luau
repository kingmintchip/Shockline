-- Checks saved data (roblox/src/server/Profile.luau) without Studio:  lune run tools/roblox/test_profile.luau
-- Runs the real module on several pretend servers that share one pretend data store, on a pretend clock, and makes things
-- go wrong: quick rejoins, crashes, outages, requests that fail after they went through, and shutdowns.
local fs, luau, serde = require("@lune/fs"), require("@lune/luau"), require("@lune/serde")
local SOURCE = fs.readFile("roblox/src/server/Profile.luau")

-- ---------------------------------------------------------------- pretend clock
local clock, order, queue = 1000, 0, {}
local current: any = nil -- the server whose code is running
local function at(t, server, thread, ...)
	order += 1
	table.insert(queue, { t = t, n = order, server = server, thread = thread, args = table.pack(...) })
end
local function resume(server, thread, ...)
	if server and server.dead then
		return
	end
	local before = current
	current = server
	local ok, err = coroutine.resume(thread, ...)
	current = before
	if not ok then
		error(debug.traceback(thread, tostring(err)), 0)
	end
end
local function wait(seconds: number)
	at(clock + seconds, current, coroutine.running())
	coroutine.yield()
end
local function run(seconds: number)
	local stop = clock + seconds
	while true do
		local best
		for i, e in queue do
			if e.t <= stop and (not best or e.t < queue[best].t or (e.t == queue[best].t and e.n < queue[best].n)) then
				best = i
			end
		end
		if not best then
			break
		end
		local e = table.remove(queue, best)
		clock = math.max(clock, e.t)
		resume(e.server, e.thread, table.unpack(e.args, 1, e.args.n))
	end
	clock = stop
end

-- ---------------------------------------------------------------- pretend data store
local rng = 7
local function random(): number
	rng = (rng * 1103515245 + 12345) % 2147483648
	return rng / 2147483648
end
local stored, writes = {}, 0
local down = false -- every request fails
local failBefore, failAfter = 0, 0 -- chances of failing before and after the change goes through
local function latency()
	wait(0.05 + random() * 0.6)
end
local STORE = {
	GetAsync = function(_, key)
		latency()
		return stored[key]
	end,
	UpdateAsync = function(_, key, change)
		latency()
		if down or random() < failBefore then
			error("502: pretend outage")
		end
		local old = stored[key]
		local new, ids = change(old and serde.decode("json", old))
		if new ~= nil then
			assert(#ids == 1, "no user id")
			stored[key] = serde.encode("json", new)
			writes += 1
		end
		latency()
		if random() < failAfter then
			error("500: failed, but the change went through")
		end
	end,
}

-- ---------------------------------------------------------------- pretend servers and players
local ids = 0
local function newServer(options: any?)
	local o = options or {}
	local server: any = { dead = false, warnings = {}, onShutdown = nil }
	local services = {
		DataStoreService = { GetDataStore = function(_, name)
			if o.noAccess then
				error("403: StudioAccessToApisNotAllowed")
			end
			assert(name == if o.studio then "PlayersStudio" else "Players")
			return STORE
		end },
		HttpService = { GenerateGUID = function()
			ids += 1
			return "guid" .. ids
		end },
		RunService = { IsStudio = function()
			return o.studio == true
		end },
	}
	local source = if o.newer then SOURCE:gsub("local VERSION = 1", "local VERSION = 2"):gsub("= {} %-%- %[n%] turns", "= { function(d) d.xp += 5 end } -- [n] turns") else SOURCE
	server.Profile = luau.load(source, { environment = {
		game = { GetService = function(_, n) return services[n] end, BindToClose = function(_, f) server.onShutdown = f end },
		task = {
			wait = wait,
			spawn = function(f, ...)
				resume(current, if type(f) == "function" then coroutine.create(f) else f, ...)
			end,
		},
		os = { time = function() return math.floor(clock) end, clock = function() return clock end },
		warn = function(m) table.insert(server.warnings, m) end,
		math = math, table = table, pcall = pcall, error = error, type = type, tostring = tostring, next = next, assert = assert,
	} })()
	function server.call(f)
		resume(server, coroutine.create(f))
	end
	server.call(server.Profile.start)
	run(2)
	return server
end
local function newPlayer(id: number)
	local attributes, watching = {}, {}
	return { UserId = id, Name = "P" .. id,
		GetAttribute = function(_, k) return attributes[k] end,
		SetAttribute = function(_, k, v)
			local was = attributes[k]
			attributes[k] = v
			if v ~= was and watching[k] then
				watching[k]()
			end
		end,
		GetAttributeChangedSignal = function(_, k)
			return { Connect = function(_, f) watching[k] = f end }
		end }
end
local function join(server, id)
	local p: any = newPlayer(id)
	server.call(function() server.Profile.open(p) end)
	return p
end
local function leave(server, p)
	server.call(function() server.Profile.close(p) end)
end
local function add(server, p, stat, n)
	server.call(function() server.Profile.addStat(p, stat, n) end)
end
local function inStore(id)
	local v = stored["player_" .. id]
	return v and serde.decode("json", v)
end
local function check(ok, what)
	if not ok then
		error("FAILED: " .. what, 0)
	end
end
local passed = 0
local function test(name, f)
	stored, queue, down, failBefore, failAfter = {}, {}, false, 0, 0
	f()
	passed += 1
	print("ok  " .. name)
end

-- The real server Settings.luau and its rules on a pretend server. Returns what a client's message does.
local RULES = luau.load(fs.readFile("roblox/src/shared/Settings.luau"), { environment = { math = math, type = type, next = next } })()
local function withSettings(server, players)
	local receive
	local services = {
		HttpService = { JSONEncode = function(_, v) return serde.encode("json", v) end },
		Players = { PlayerAdded = { Connect = function() end }, GetPlayers = function() return players end },
		ReplicatedStorage = { WaitForChild = function() return { Settings = "rules" } end },
	}
	local modules = { rules = RULES, Profile = server.Profile, Remotes = {}, Suspicion = { listen = function(_, f) receive = f end } }
	server.call(luau.load(fs.readFile("roblox/src/server/Settings.luau"), { environment = {
		game = { GetService = function(_, n) return services[n] end },
		script = { Parent = { Profile = "Profile", Remotes = "Remotes", Suspicion = "Suspicion" } },
		require = function(name) return modules[name] end,
	} })().start)
	return function(p, new)
		server.call(function() receive(p, new) end)
	end
end

-- ---------------------------------------------------------------- the checks
test("settings survive a rejoin, are kept within limits, and wait for the data", function()
	local a = newServer()
	local p = join(a, 1)
	local send = withSettings(a, { p })
	send(p, { fov = 90 })
	check(p:GetAttribute("Settings") == nil, "told before loading")
	run(3)
	check(next(serde.decode("json", p:GetAttribute("Settings"))) == nil, "a new player has none")
	send(p, { fov = 999, mouse = 1.52, stick = 0 / 0, xp = 5, buttons = { Fire = { x = -2, y = 1e9, size = 1.5 }, Bogus = { x = 1, y = 1, size = 1 } } })
	leave(a, p)
	run(5)
	local b = newServer()
	p = join(b, 1)
	withSettings(b, { p })
	run(3)
	local got = serde.decode("json", p:GetAttribute("Settings"))
	check(got.fov == 105 and got.mouse == 1.5 and got.stick == nil and got.xp == nil, "limits")
	check(got.buttons.Fire.x == -2 and got.buttons.Fire.y == 30 and got.buttons.Bogus == nil, "buttons")
	for _, junk in { "x", 5, false } :: { any } do
		check(next(RULES.clean(junk)) == nil and next(RULES.clean({ buttons = junk, fov = junk ~= 5 and junk or nil })) == nil, "junk")
	end
end)
test("a new player is new until they finish a match, and everything survives a rejoin", function()
	local a = newServer()
	local p = join(a, 1)
	check(p:GetAttribute("NewPlayer") == nil, "NewPlayer known before loading")
	run(3)
	check(p:GetAttribute("NewPlayer") == true and p:GetAttribute("MatchesPlayed") == 0, "not new")
	add(a, p, "kills", 4)
	leave(a, p)
	run(5)
	p = join(a, 1)
	run(3)
	check(p:GetAttribute("NewPlayer") == true, "left before finishing a match: still new")
	add(a, p, "matches", 1)
	check(p:GetAttribute("NewPlayer") == true and p:GetAttribute("MatchesPlayed") == 1, "NewPlayer holds for the visit")
	a.call(function()
		local d = a.Profile.get(p)
		d.xp, d.owned.visor_gold, d.equipped.helmet = 250, true, "visor_gold"
	end)
	leave(a, p)
	run(5)
	check(inStore(1).lock == nil, "lock not let go")
	local b = newServer()
	p = join(b, 1)
	run(3)
	local d = b.Profile.get(p)
	check(p:GetAttribute("NewPlayer") == false, "still new")
	check(d.stats.kills == 4 and d.stats.matches == 1 and d.xp == 250 and d.owned.visor_gold and d.equipped.helmet == "visor_gold", "data lost")
end)

test("two quick joins in a row, to other servers, lose nothing", function()
	local a, b, c = newServer(), newServer(), newServer()
	local p = join(a, 1)
	run(3)
	add(a, p, "kills", 5)
	leave(a, p)
	local q = join(b, 1) -- at the same moment
	run(0.3)
	leave(b, q)
	local r = join(c, 1)
	add(c, r, "kills", 1)
	run(20)
	check(c.Profile.get(r).stats.kills == 6, `kills {c.Profile.get(r).stats.kills}, not 6`)
	leave(c, r)
	run(5)
	check(inStore(1).data.stats.kills == 6 and not inStore(1).lock, "not all saved")
end)

test("rejoining the same server at once works", function()
	local a = newServer()
	local p = join(a, 1)
	run(3)
	add(a, p, "deaths", 3)
	leave(a, p)
	local q = join(a, 1)
	run(8)
	check(a.Profile.get(q) and a.Profile.get(q).stats.deaths == 3, "data lost")
	check(a.Profile.get(p) == nil, "the old visit is still open")
end)

test("after a server crash, the lock runs out and at most a minute is lost", function()
	local a, b = newServer(), newServer()
	local p = join(a, 1)
	run(3)
	add(a, p, "kills", 5)
	run(62)
	add(a, p, "kills", 1)
	a.dead = true
	local q = join(b, 1)
	run(60)
	check(b.Profile.get(q) == nil, "took the lock from a server that could still be alive")
	add(b, q, "kills", 10)
	run(100)
	check(b.Profile.get(q).stats.kills == 15, "wrong total after a crash")
end)

test("an outage never wipes a save, and play during it still counts", function()
	local a = newServer()
	local p = join(a, 1)
	run(3)
	add(a, p, "kills", 7)
	leave(a, p)
	run(5)
	down = true
	p = join(a, 1)
	add(a, p, "kills", 2)
	run(100)
	check(a.Profile.get(p) == nil and p:GetAttribute("NewPlayer") == nil, "made something up")
	down = false
	run(40)
	check(a.Profile.get(p).stats.kills == 9 and p:GetAttribute("NewPlayer") == true, "not recovered")
end)

test("leaving during a failed load that took the lock after all lets go of it", function()
	local a = newServer()
	failAfter = 1
	local p = join(a, 1)
	run(1.5)
	leave(a, p) -- having earned nothing
	run(1)
	failAfter = 0
	run(10)
	check(not (inStore(1) and inStore(1).lock), "lock left behind")
end)

test("a server cut off for too long doesn't write over the one that took over", function()
	local a, b = newServer(), newServer()
	local p = join(a, 1)
	add(a, p, "kills", 2) -- before the data is in: must not come back when A loads again
	run(3)
	down = true
	run(200)
	down = false
	local q = join(b, 1)
	run(1.9)
	check(b.Profile.get(q), "couldn't take over")
	add(b, q, "kills", 3)
	b.call(function() check(b.Profile.save(q), "save failed") end)
	add(a, p, "kills", 50)
	local said: any = nil
	a.call(function() said = a.Profile.save(p) end)
	run(3)
	check(said == false and inStore(1).data.stats.kills == 3, "wrote over the new owner")
	leave(b, q)
	run(10)
	check(a.Profile.get(p).stats.kills == 3, "didn't start again from the true copy")
end)

test("shutdown saves a full server within Roblox's 30 seconds, through failures", function()
	local a = newServer()
	local ps = {}
	for i = 1, 16 do
		ps[i] = join(a, i)
	end
	run(3)
	for i, p in ps do
		add(a, p, "wins", i)
	end
	failBefore, failAfter = 0.2, 0.2
	local doneAt = nil
	local start = clock
	a.call(function()
		a.onShutdown()
		doneAt = clock
	end)
	run(30)
	check(doneAt and doneAt - start < 28, "too slow")
	for i = 1, 16 do
		check(inStore(i).data.stats.wins == i and not inStore(i).lock, "player " .. i .. " not saved")
	end
end)

test("saves from a newer version, or damaged ones, are left alone", function()
	local newer, a = newServer({ newer = true }), newServer()
	local p = join(newer, 1)
	run(3)
	leave(newer, p)
	stored.player_2 = '"junk"'
	run(3)
	local before = stored.player_1
	for i = 1, 2 do
		local q = join(a, i)
		add(a, q, "kills", 1)
		run(70)
		check(a.Profile.get(q) == nil, "read it anyway")
		leave(a, q)
	end
	run(5)
	check(stored.player_1 == before and stored.player_2 == '"junk"', "wrote over it")
end)

test("older saves are brought up to date, and keep fields this version doesn't know", function()
	stored.player_1 = serde.encode("json", { version = 1, data = { stats = { kills = 6 }, xp = 1, pet = "dog" } })
	local a = newServer({ newer = true })
	local p = join(a, 1)
	run(3)
	leave(a, p)
	run(3)
	local r = inStore(1)
	check(r.version == 2 and r.data.xp == 6 and r.data.stats.kills == 6 and r.data.stats.wins == 0 and r.data.pet == "dog", "not brought up to date")
end)

test("Studio without data store access plays on with a blank profile", function()
	local a = newServer({ studio = true, noAccess = true })
	local p = join(a, 1)
	check(p:GetAttribute("NewPlayer") == true and #a.warnings == 1, "no blank profile")
	add(a, p, "kills", 1)
	a.call(function() check(a.Profile.save(p) == false, "claimed to have saved") end)
	leave(a, p)
	run(5)
	check(next(stored) == nil, "wrote something")
end)

test("500 random visits across 4 servers with failing requests: every kill counted once", function()
	local servers = {}
	for i = 1, 4 do
		servers[i] = newServer()
	end
	failBefore, failAfter = 0.05, 0.05
	local earned, here = {}, {}
	for _ = 1, 500 do
		local id = math.floor(random() * 6) + 1
		if here[id] then
			leave(here[id].server, here[id].player)
			here[id] = nil
		end
		if random() < 0.8 then
			local server = servers[math.floor(random() * 4) + 1]
			here[id] = { server = server, player = join(server, id) }
		end
		for other, h in here do
			if h.server.Profile.get(h.player) and random() < 0.5 then
				local n = math.floor(random() * 4)
				add(h.server, h.player, "kills", n)
				earned[other] = (earned[other] or 0) + n
			end
		end
		run(random() * 12)
	end
	failBefore, failAfter = 0, 0
	for _, h in here do
		run(40)
		leave(h.server, h.player)
	end
	run(60)
	for id, n in earned do
		local got = inStore(id).data.stats.kills
		check(n > 20 and got == n, `player {id} earned {n} kills, saved {got}`)
	end
end)

print(`{passed} checks passed`)
