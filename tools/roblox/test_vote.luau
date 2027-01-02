-- Checks which maps the vote offers (server/Vote.luau) without Studio: lune run tools/roblox/test_vote.luau [src folder]
local fs, luau, process = require("@lune/fs"), require("@lune/luau"), require("@lune/process")
local ROOT = process.args[1] or "roblox/src/"
local source = fs.readFile(ROOT .. "server/Vote.luau")

-- A new server with `n` maps. Returns what each of `votes` votes offers, and how often each map was played.
local function server(n, votes, party)
	local maps, shown, later = {}, nil, nil
	for i = 1, n do maps[i] = { name = tostring(i), title = tostring(i), look = { skyGrad = {}, ground = 0 } } end
	local world = { map = maps[math.random(n)], playable = function() return table.clone(maps) end }
	world.load = function(name) world.map = maps[tonumber(name)] end
	local modes = { id = "slayer", regular = function() return { "ffa", "slayer", "hill", "hillffa" } end, title = function(id) return id end }
	local match = {}
	local parent = { Config = { lobbyTime = 15, vote = true }, Host = { isPrivate = function() return false end }, Match = match, Modes = modes,
		Playlist = { cards = function() return if party then 2 else 0 end, modes = function() return { "wire", "wireffa", "a", "b", "c" } end },
		Remotes = {}, Suspicion = {}, World = world }
	local vote = luau.load(source, { debugName = "Vote", environment = {
		game = { GetService = function() return { JSONEncode = function(_, v) return v end } end },
		workspace = { SetAttribute = function(_, _, v) shown = v end },
		script = { Parent = parent }, require = function(m) return m end, task = { delay = function(_, fn) later = fn end },
		Random = { new = function() return { NextInteger = function(_, a, b) return math.random(a, b) end } end },
	} })()
	local log = {}
	for v = 1, votes do
		local before, mode = world.map.name, modes.id
		vote.open()
		log[v] = { before = before }
		for i, c in shown.choices do
			log[v][i] = c.map
			assert(n == 1 or c.map ~= before or c.mode ~= mode, "the match just played")
		end
		later() -- nobody votes, so one of the three at random
		modes.id = match.nextMode
	end
	return log
end

-- Over many servers: how often a vote offers a map from the vote before, or the one just played; the longest a map stays away;
-- and how evenly maps come up in a server's first vote.
local function measure(n)
	local again, same, total, longest, first = 0, 0, 0, 0, {}
	for _ = 1, 2000 do
		local log, last = server(n, 20, true), {}
		for v, trio in log do
			local repeated = false
			for i = 1, 3 do
				if v > 1 and table.find(log[v - 1], trio[i]) then repeated = true end
				if trio[i] == trio.before then same += 1 end
				if v == 1 then first[trio[i]] = (first[trio[i]] or 0) + 1 end
				last[trio[i]] = v
			end
			for i = 1, n do longest = math.max(longest, v - (last[tostring(i)] or 0)) end
			if v > 1 then total += 1; if repeated then again += 1 end end
		end
	end
	local low, high = math.huge, 0
	for i = 1, n do low, high = math.min(low, first[tostring(i)] or 0), math.max(high, first[tostring(i)] or 0) end
	print(`{n} maps: {math.round(100 * again / total)}% of votes repeat a map from the vote before, {math.round(100 * same / (2000 * 20))}% offer the one just played, a map stays away {longest} votes at most, first votes offer each map {low} to {high} times`)
	return again, same, longest, low, high
end

local again, same, longest, low, high = measure(12)
if not process.args[1] then
	assert(again == 0 and same == 0, "a map came straight back")
	assert(longest <= 7, "a map stayed away too long")
	assert(low > 400 and high < 600, "first votes favour some maps") -- 500 each on average
	for n = 1, 7 do server(n, 200, true); server(n, 200, false) end -- few maps still work
	print("ok")
end
