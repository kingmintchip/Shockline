-- Checks the card after a match (roblox/src/server/Recap.luau) without Studio: what it adds up, and which goal it shows.
-- Usage: lune run tools/roblox/test_recap.luau (from the repository's root)
local fs, luau = require("@lune/fs"), require("@lune/luau")
local SRC = "roblox/src/"

local function check(ok, what)
	if not ok then
		error("FAILED: " .. what, 0)
	end
end
local function run(path, env)
	return luau.load(fs.readFile(SRC .. path), { debugName = path, environment = setmetatable(env, { __index = getfenv() }) })() :: any
end
local Levels = run("shared/Levels.luau", {})
local Items = run("shared/Cosmetics.luau", { game = { GetService = function() end } })
local Rules = run("shared/Seasons.luau", {})
local Events = run("server/Events.luau", { task = { spawn = function(f, ...) f(...) end } })

local DAY = 20822
local daily, weekly = Levels.daily(DAY), Levels.weekly(2975)
local data: { [any]: any }, sent: { any }, at = {}, {}, {}
local loaded, deferred
local units: any = { state = {}, isPlayer = function(u) return not u.bot end, teamIndex = function(u) return u.team end,
	hud = function(p, kind, card) check(kind == "recap", kind) check(not sent[p], "two cards") sent[p] = card end }
local modes = { now = { points = "kills" } }
local modules: any = {
	Tuning = { Crown = { goal = 10, item = "helmet_dome" }, Rivals = { goal = 10, item = "helmet_porthole" } },
	Cosmetics = Items, Levels = Levels, Seasons = Rules, Events = Events, Modes = modes, Units = units,
	Profile = { get = function(p) return data[p] end, onLoaded = function(f) loaded = f end },
}
local Recap = run("server/Recap.luau", {
	game = { GetService = function(_, n) return if n == "Players" then { PlayerRemoving = { Connect = function() end } } else { WaitForChild = function() return setmetatable({}, { __index = function(_, k) return k end }) end } end },
	script = { Parent = setmetatable({}, { __index = function(_, k) return k end }) }, require = function(m) return modules[m] end,
	workspace = { GetAttribute = function(_, k) return at[k] end }, task = { defer = function(f) deferred = f end },
})
Recap.start()

local function join(xp, o: any?)
	local p = { kills = 0 }
	data[p] = { xp = xp, currency = 100, streak = 0, owned = {}, stats = { crowns = 0, rivals = 0 }, season = { id = "", year = 0, matches = 0 }, challenges = { day = DAY, week = 2975, daily = {}, weekly = {} } }
	for k, v in o or {} do data[p][k] = v end
	units.state[p] = { kills = 0 }
	loaded(p)
	return p
end
local function earn(p, xp, bolts)
	data[p].xp += xp
	data[p].currency += bolts
	Events.tell("bolts", p, bolts, data[p].currency, "match")
end
-- `during`: what the other modules do as they hear of the end
local function finish(winner, during)
	table.clear(sent)
	Events.tell("finished", winner)
	during()
	check(next(sent) == nil, "too early")
	deferred()
end

-- ---------------------------------------------------------------- adding up
local a, b, idle = join(100), join(0), join(0)
earn(a, 10, 0)
data[a].currency += 40 -- the daily reward, in the middle of the match
Events.tell("bolts", a, 40, data[a].currency, "daily")
Events.tell("challenge", a, daily[1].id) -- the client says this one at once
units.state[a].kills, units.state[b].kills = 9, 11
finish(b, function()
	earn(a, 100, 15); Events.tell("played", a)
	earn(b, 150, 25); Events.tell("played", b)
	Events.tell("note", a, { icon = "crown", text = "You kept the crown!", bolts = 10 })
	Events.tell("challenge", a, daily[2].id)
	Events.tell("item", b, "trim_gold")
end)
local card = sent[a]
check(card.xp[1] == 100 and card.xp[2] == 210, "XP")
check(card.bolts[1] == 140 and card.bolts[2] == 155, `only the match's Bolts: {card.bolts[1]} to {card.bolts[2]}`)
check(#card.notes == 3 and card.notes[1].text == "So close! 2 kills from first" and card.notes[2].icon == "crown" and card.notes[3].text == daily[2].text and card.notes[3].bolts == Levels.BOLTS.daily, "notes")
check(#sent[b].notes == 0 and sent[b].new[1] == "trim_gold", "the winner's")
check(sent[idle] == nil, "someone who only watched")
finish(nil, function() Events.tell("played", a) end)
check(sent[a].xp[1] == 210 and sent[a].xp[2] == 210 and sent[a].bolts[1] == 155 and #sent[a].notes == 0, "starts afresh")
earn(a, 30, 0)
Events.tell("skipped")
finish(nil, function() Events.tell("played", a) end)
check(sent[a].xp[1] == 240, "a match cut short is left out")
print("ok  the card adds up one match, and nothing else")

-- ---------------------------------------------------------------- so close, by how much
local function noteFor(mine, theirs, o: any?)
	units.state[a].kills, units.state[b].kills = mine, theirs
	at.TeamScore = o and o.score
	a.team, b.team = o and o.team, o and 3 - o.team
	finish(if o then 3 - o.team else b, function() Events.tell("played", a) end)
	local n = sent[a].notes[1]
	at.TeamScore, a.team, b.team = nil, nil, nil
	return n and n.text
end
check(noteFor(10, 11) == "So close! 1 kill from first", "one")
check(noteFor(8, 11) == "So close! 3 kills from first" and noteFor(7, 11) == nil, "three, not four")
check(noteFor(11, 11) == nil, "level on kills")
check(noteFor(0, 0, { team = 2, score = "50 - 48" }) == "So close! Lost by 2 kills", "teams")
modes.now.points = "hill"
check(noteFor(0, 0, { team = 2, score = "50 - 48" }) == nil, "not kills")
modes.now.points = "kills"
data[a].streak = 3
finish(a, function() Events.tell("played", a) end)
check(sent[a].notes[1].text == "3 wins in a row!", "streak")
print("ok  close calls and streaks are true")

-- ---------------------------------------------------------------- the goal
local function goalOf(p, during: any?)
	finish(nil, function() if during then during() end Events.tell("played", p) end)
	return sent[p].goal
end
local g = goalOf(join(350), nil) -- level 2; level 3, the Gold trim, is at 450
check(g.text == "100 XP to the Gold Trim" and g.item == "trim_gold" and g.now == 350 and g.of == 450, g.text)
g = goalOf(join(500)) -- past it, 650 XP to level 5
check(g.item == "helmet_dome" and g.now == 50, "from the last reward, not from nothing")
g = goalOf(join(500, { stats = { crowns = 9, rivals = 1 } }))
check(g.text == "1 more crown for the Dome Helmet" and g.now == 9 and g.of == 10, g.text)
at.Season = "spring"
g = goalOf(join(0, { season = { id = "spring", year = 2027, matches = 7 } }))
check(g.text == "3 more matches for the Propeller cap", g.text)
g = goalOf(join(0, { season = { id = "spring", year = 2027, matches = 10 }, owned = { hat_propeller = true } }))
check(g == nil, "nothing begun, nothing shown")
at.Season = nil
local done = { [weekly[2].id] = weekly[2].goal - 2, [weekly[1].id] = weekly[1].goal }
g = goalOf(join(0, { challenges = { day = DAY, week = 2975, daily = {}, weekly = done } }))
check(g.text == `2 to go for +{Levels.BOLTS.weekly} Bolts: {weekly[2].text}` and g.item == nil, g.text)
g = goalOf(join(20000))
check(g.item == nil and g.text:match("^%d+ XP to level %d+$"), "past the last reward: " .. g.text)
local p = join(400)
g = goalOf(p, function() earn(p, 40, 0) end)
check(g.from == 400 and g.now == 440 and g.text == "10 XP to the Gold Trim", "how far this match brought it")
-- whatever they have, it is never over, never behind and always the truth
for i = 1, 3000 do
	local q = join(math.random(0, 12000), { stats = { crowns = math.random(0, 12), rivals = math.random(0, 12) } })
	for _, x in Recap.goals(data[q], { xp = data[q].xp - math.random(0, math.min(300, data[q].xp)), bolts = 0, stats = { crowns = 0, rivals = 0 }, season = 0, daily = {}, weekly = {} }) do
		check(x.from >= 0 and x.from <= x.now and x.now < x.of and x.now > 0, x.text)
		if x.icon == "xp" then
			local left = tonumber(x.text:match("^(%d+)"))
			local before, after = Levels.of(data[q].xp + left - 1), Levels.of(data[q].xp + left)
			check(after == before + 1 and (not x.item or Levels.REWARDS[after] == x.item), x.text)
		end
	end
end
print("ok  the goal is the closest one, and always true")
print("all good")
