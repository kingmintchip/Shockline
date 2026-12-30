-- Checks the seasons and how hats are handed out (roblox/src/shared/Seasons.luau and server/Seasons.luau) without Studio.
-- Usage: lune run tools/roblox/test_hats.luau (from the repository's root)
local fs, luau, DateTime = require("@lune/fs"), require("@lune/luau"), require("@lune/datetime")
local SRC = "roblox/src/"

local function check(ok, what)
	if not ok then
		error("FAILED: " .. what, 0)
	end
end
local function run(path, env)
	return luau.load(fs.readFile(SRC .. path), { debugName = path, environment = setmetatable(env, { __index = getfenv() }) })() :: any
end
local function when(year, month, day, hour)
	return DateTime.fromUniversalTime({ year = year, month = month, day = day, hour = hour, minute = 0, second = 0 }).unixTimestamp
end

local Rules = run("shared/Seasons.luau", {})
for _, t in { { 3, 19, 23, false }, { 3, 20, 0, true }, { 4, 1, 12, true }, { 4, 20, 23, true }, { 4, 21, 0, false }, { 12, 30, 12, false } } do
	local s, year = Rules.at(when(2027, t[1], t[2], t[3]))
	check((s ~= nil) == t[4] and year == 2027, `{t[1]}/{t[2]} at {t[3]}`)
end
local spring = Rules.get("spring")
check(Rules.day(spring) == "Mar 20" and Rules.day(spring, true) == "Apr 20", "days")
-- one that runs over New Year belongs to the year it began in
table.insert(Rules.list, { id = "winter", name = "Winter", from = { 12, 10 }, to = { 1, 7 }, earn = "", find = {} })
for _, t in { { 2026, 12, 9, nil }, { 2026, 12, 31, 2026 }, { 2027, 1, 7, 2026 }, { 2027, 1, 8, nil } } do
	local s, year = Rules.at(when(t[1], t[2], t[3], 12))
	check(if t[4] then s.id == "winter" and year == t[4] else s == nil, `winter on {t[2]}/{t[3]}`)
end
table.remove(Rules.list)
print("ok  a season starts and ends on its days, also over New Year")

local clock, luck, said, played, hatted = when(2027, 3, 25, 12), 1, {}, nil, 0
local tick
local at = {}
local p = {}
local data
local function fresh()
	data = { owned = {}, paying = {}, season = { id = "", year = 0, matches = 0, found = false } }
	said = {}
end
fresh()
local Offers = { offers = { hat_rain = { items = { "hat_rain", "year_rain" } } } }
local modules = {
	Cosmetics = { items = { hat_propeller = { name = "Propeller cap" }, hat_flowers = { name = "Flower crown" }, hat_rain = { name = "Rain hat" } } },
	Shop = Offers, Seasons = Rules, Config = {},
	Wardrobe = { grant = function(_, id) data.owned[id] = true return true end, hat = function() hatted += 1 end },
	Events = { on = function(name, f) check(name == "played", name) played = f end },
	Profile = { get = function() return data end },
	Units = { hud = function(_, _, text) table.insert(said, text) end },
}
local Server = run("server/Seasons.luau", {
	game = { GetService = function(_, n)
		return if n == "Players" then { GetPlayers = function() return { p } end } else { WaitForChild = function()
			return { Cosmetics = "Cosmetics", Shop = "Shop", Seasons = "Seasons" }
		end }
	end },
	script = { Parent = { Config = "Config", Cosmetics = "Wardrobe", Events = "Events", Profile = "Profile", Units = "Units" } },
	require = function(m) return modules[m] end,
	workspace = { GetAttribute = function(_, k) return at[k] end, SetAttribute = function(_, k, v) at[k] = v end },
	os = { time = function() return clock end, date = os.date },
	math = setmetatable({ random = function(n) return if n then 1 else luck end }, { __index = math }),
	task = { spawn = function(f) tick = coroutine.create(f) coroutine.resume(tick) end, wait = function() coroutine.yield() end },
})
Server.start()
check(at.Season == "spring" and hatted == 1, "spring is on")

local function hats()
	local n = 0
	for _ in data.owned do n += 1 end
	return n
end
for i = 1, 9 do played(p) end
check(hats() == 0 and said[3] == "3 of 10 matches for the Propeller cap", "counting")
played(p)
check(data.owned.hat_propeller and #said == 10 and said[10]:find("hat earned: Propeller cap"), "earned")
for i = 11, 29 do played(p) end
check(hats() == 1 and #said == 10, "quiet after that")
played(p)
check(hats() == 2 and said[11]:find("found a hat: Flower crown"), "certain by the 30th")
for i = 1, 60 do played(p) end
check(hats() == 2, "one a season")
print("ok  10 matches earn the first hat, and the 30th at the latest finds another")

clock = when(2028, 3, 25, 12)
luck = 0
played(p)
check(data.owned.hat_rain and data.season.matches == 1 and data.season.year == 2028, "the next year")
played(p)
check(hats() == 3, "nothing left to find")
fresh()
data.paying.hat_rain = 1
data.owned.hat_flowers = true
for i = 1, 40 do played(p) end
check(not data.owned.hat_rain, "found one that is being bought")
fresh()
data = nil
played(p) -- no data yet
fresh()
print("ok  it starts afresh each year, and never finds a hat you have or are buying")

clock = when(2028, 4, 21, 0)
coroutine.resume(tick)
check(at.Season == nil and hatted == 2, "over")
played(p)
check(hats() == 0 and #said == 0 and data.season.matches == 0, "nothing between seasons")
modules.Config.season = "spring"
coroutine.resume(tick)
check(at.Season == "spring", "the Studio setting")
print("ok  hats come off when the season ends")
print("all good")
