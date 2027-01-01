-- Checks the crown and rivals (roblox/src/server/Crown.luau and Rivals.luau) without Studio, with pretend players and bots.
-- Usage: lune run tools/roblox/test_crown.luau (from the repository's root)
local fs, luau = require("@lune/fs"), require("@lune/luau")
local SRC = "roblox/src/"

local function check(ok, what)
	if not ok then
		error("FAILED: " .. what, 0)
	end
end
local source = fs.readFile(SRC .. "shared/Tuning.luau")
local first = source:find("T.Crown = ", 1, true) :: number
local T = luau.load("local T = {}\n" .. source:sub(first, (source:find("-- Game modes. slots:", 1, true) :: number) - 1) .. "\nreturn T")() :: any

local function signal()
	local fns = {}
	return { Connect = function(_, f) table.insert(fns, f) end, fire = function(...) for _, f in fns do f(...) end end }
end

local function newServer(file: string)
	local s: any = { state = {}, said = {}, earned = {}, granted = {}, told = {}, listeners = {} }
	local loaded: any
	local Players = { list = {}, PlayerAdded = signal(), PlayerRemoving = signal(), GetPlayers = function(self) return self.list end }
	s.Units = {
		state = s.state, crown = nil, syncBoard = function() end,
		isPlayer = function(u) return not u.IsBot end,
		isFoe = function(a, b) return a ~= b and (a.team == nil or a.team ~= b.team) end,
		hud = function(u, kind, text)
			if not u.IsBot then
				check(kind == "say", kind)
				table.insert(s.said, u.DisplayName .. ": " .. text)
			end
		end,
	}
	local modules: any = {
		Tuning = T, Units = s.Units,
		Cosmetics = { grant = function(p, id) s.granted[p.DisplayName .. " " .. id] = true return true end, hat = function() end },
		Events = { on = function(name, f) s.listeners[name] = f end, tell = function(name, p, note)
			table.insert(s.told, { name, p, note })
			if name == "note" and not p.IsBot then -- goes on their card (Recap.luau)
				table.insert(s.said, p.DisplayName .. ": " .. note.text)
			end
		end },
		Profile = {
			get = function(p) return p.data end, onLoaded = function(f) loaded = f end,
			addStat = function(p, stat, n) if p.data then p.data.stats[stat] += n end end,
		},
		Progress = {
			earn = function(p, xp, bolts) s.earned[p] = (s.earned[p] or 0) + bolts; check(xp > 0, "xp") end,
		},
	}
	local env = {
		game = { GetService = function(_, n) return if n == "Players" then Players else { WaitForChild = function() return { Tuning = "Tuning" } end } end },
		script = { Parent = setmetatable({}, { __index = function(_, k) return k end }) },
		require = function(m) return modules[m] end, task = { defer = function(f) f() end },
		table = table, math = math, tostring = tostring,
	}
	local module: any = luau.load(fs.readFile(SRC .. "server/" .. file), { debugName = file, environment = env })()
	module.start()
	function s.body(u)
		local at = {}
		u.Character = { SetAttribute = function(_, k, v) at[k] = v end, crowned = function() return at.Crown == true end }
	end
	function s.join(name: string, bot: boolean?, saved: any?)
		local at = {}
		local u: any = { DisplayName = name, IsBot = bot, UserId = #name * (if bot then -1 else 1), CharacterAdded = signal() }
		u.SetAttribute = function(_, k, v) at[k] = v end
		u.at = at
		s.state[u] = { kills = 0 }
		s.body(u)
		if not bot then
			table.insert(Players.list, u)
			Players.PlayerAdded.fire(u)
			u.data = saved or { stats = { crowns = 0, rivals = 0 } }
			loaded(u)
		end
		return u
	end
	function s.leave(u)
		s.state[u] = nil
		if s.Units.crown == u then
			s.Units.crown = nil
		end
		if not u.IsBot then
			Players.PlayerRemoving.fire(u)
		end
	end
	function s.kill(a, b, times: number?)
		for _ = 1, times or 1 do
			if a and s.state[a] and a ~= b then
				s.state[a].kills += 1
			end
			s.listeners.killed(b, a, "Carbine")
			s.body(b)
			s.listeners.landed(b)
		end
	end
	function s.land(u) s.listeners.landed(u) end
	function s.finish()
		table.clear(s.said)
		s.listeners.finished(nil)
		for _, st in s.state do
			st.kills = 0
		end
	end
	function s.heard(text: string): boolean
		for _, line in s.said do
			if line:find(text, 1, true) then
				return true
			end
		end
		return false
	end
	return s
end
local function test(name, f)
	f()
	print("ok  " .. name)
end

-- ---------------------------------------------------------------- the crown
test("the crown: taken, stolen, dropped, kept", function()
	local s = newServer("Crown.luau")
	local a, b, bot = s.join("A"), s.join("BB"), s.join("Bot", true)
	check(s.Units.crown == nil, "someone starts with it")
	s.kill(a, bot)
	check(s.Units.crown == a and a.Character.crowned(), "first kill")
	s.kill(a, bot)
	check(s.Units.crown == a, "still theirs")
	local body = a.Character
	s.kill(b, a)
	check(s.Units.crown == b and b.Character.crowned() and not body.crowned() and not a.Character.crowned(), "stolen")
	check(s.heard("BB: You stole A's crown") and s.heard("A: BB stole your crown"), "said so")
	s.finish()
	check(s.earned[b] == T.Crown.bolts and not s.earned[a] and b.data.stats.crowns == 1, "reward")
	local lobby = { SetAttribute = function(self, k, v) self[k] = v end } :: any
	b.CharacterAdded.fire(lobby)
	check(lobby.Crown == true, "worn in the lobby")
	table.clear(s.said)
	s.land(b); s.land(b)
	check(#s.said == 1 and s.heard("You still have the crown"), "reminded once a match")
	s.finish()
	check(s.earned[b] == T.Crown.bolts, "rewarded for standing about")
	s.kill(b, b)
	check(s.Units.crown == nil, "a fall drops it")
	s.kill(nil, a)
	check(s.Units.crown == nil, "nobody's kill")
	s.kill(bot, a)
	check(s.Units.crown == bot, "bots may have it")
	s.finish()
	s.leave(bot)
	s.kill(a, b)
	check(s.Units.crown == a, "free again once they leave")
end)

test("the crown: its item, now or on the next visit", function()
	local s = newServer("Crown.luau")
	local a, bot = s.join("A", false, { stats = { crowns = T.Crown.goal - 1, rivals = 0 } }), s.join("Bot", true)
	check(not s.granted["A " .. T.Crown.item], "too soon")
	s.kill(a, bot)
	s.finish()
	check(s.granted["A " .. T.Crown.item], "granted")
	s.join("BB", false, { stats = { crowns = T.Crown.goal, rivals = 0 } })
	check(s.granted["BB " .. T.Crown.item], "granted on joining")
end)

-- ---------------------------------------------------------------- rivals
test("rivals: chosen, level, lost, settled", function()
	local s = newServer("Rivals.luau")
	local a, b, bot = s.join("A"), s.join("BB"), s.join("Bot", true)
	s.kill(b, a, 2); s.kill(bot, a, 5); s.kill(a, b, 1)
	s.finish()
	check(a.at.Rival == b.UserId and s.heard("A: New rival: BB got you 2 times, you got them 1"), "a player before a bot")
	check(b.at.Rival == nil, "one-sided")
	table.clear(s.said)
	s.land(a); s.land(a)
	check(#s.said == 1 and s.heard("Your rival: BB"), "reminded once")
	s.kill(a, b); s.kill(b, a)
	check(s.heard("A: You 1, BB 1"), "the count")
	s.finish()
	check(a.at.Rival == b.UserId and s.heard("level at 1") and not s.earned[a], "level")
	s.kill(b, a, 2)
	s.finish()
	check(a.at.Rival == b.UserId and s.heard("beat you 2 to 0") and not s.earned[a], "lost")
	s.finish()
	check(a.at.Rival == b.UserId and not s.heard("A: BB"), "never met")
	s.kill(a, b, 3); s.kill(b, a, 2)
	s.finish()
	check(a.at.Rival == nil and s.earned[a] == T.Rivals.bolts and a.data.stats.rivals == 1 and s.heard("Settled! You beat BB 3 to 2"), "settled")
	s.finish()
	check(a.at.Rival == bot.UserId, "then the next one, and not the one just beaten")
	s.kill(a, bot)
	s.finish()
	check(s.earned[a] == T.Rivals.bolts + T.Rivals.botBolts, "a bot gives less")
end)

test("rivals: nobody for one death, for someone you beat, or once they leave", function()
	local s = newServer("Rivals.luau")
	local a, b, bot = s.join("A"), s.join("BB"), s.join("Bot", true)
	s.kill(b, a); s.kill(bot, a, 2); s.kill(a, bot, 3)
	s.finish()
	check(a.at.Rival == nil, "no rival yet")
	s.kill(b, a)
	s.finish()
	check(a.at.Rival == b.UserId, "adds up over matches")
	a.team, b.team = 1, 1
	table.clear(s.said)
	s.land(a)
	check(#s.said == 0, "not while on your side")
	s.leave(b)
	s.land(a)
	s.finish()
	check(a.at.Rival == nil, "left")
	s.leave(a)
	s.finish()
end)

test("rivals: a match cut short doesn't count", function()
	local s = newServer("Rivals.luau")
	local a, b = s.join("A"), s.join("BB")
	s.kill(b, a, 2)
	s.finish()
	s.kill(a, b)
	s.listeners.skipped()
	s.finish()
	check(a.at.Rival == b.UserId and not s.earned[a], "settled by a skipped match")
end)

print("all good")
