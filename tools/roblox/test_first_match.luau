-- Checks what a new server plays first (server/Modes.luau and World.luau) without Studio: lune run tools/roblox/test_first_match.luau
local fs, luau, roblox = require("@lune/fs"), require("@lune/luau"), require("@lune/roblox")
local ROOT = "roblox/src/"
local function run(path, env) return luau.load(fs.readFile(ROOT .. path .. ".luau"), { debugName = path, environment = env })() end

local MAPS = { "confetti", "gunmetal", "halcyon", "starlite", "kosmograd", "coralline" }
local T = {
	Modes = { ffa = { name = "Free-for-all" }, slayer = { name = "Team Slayer" }, hill = { name = "Hill Hop" }, hillffa = { name = "Free-for-all Hill Hop" }, wire = { name = "Live Wire", party = true } },
	Party = { order = { "orbit" }, orbit = { name = "Low Orbit", front = true } },
}
-- `config`: the settings on the Main script. `looks`: the maps whose look has been imported.
local function start(config, looks)
	local attributes = {}
	local children = {}
	for i, name in MAPS do children[i] = { name = name } end
	local shared = { Tuning = T, Party = { gravity = function() return 1 end }, Weapons = {}, Characters = {}, MapBuilder = {
		hasVisual = function(map) return looks[map.name] == true end, build = function() return {} end } }
	shared.Weapons.Guns, shared.Characters.Armor, shared.Spaceman = { install = function() end }, { install = function() end }, { install = function() end }
	shared.Maps = { GetChildren = function() return children end, Confetti = children[1] }
	local env = {
		game = { GetService = function() return { WaitForChild = function() return shared end } end },
		workspace = { SetAttribute = function(_, k, v) attributes[k] = v end },
		script = { Parent = { Config = config } }, require = function(m) return m end, warn = function() error("a warning") end,
		Random = { new = function() return { NextInteger = function(_, a, b) return math.random(a, b) end } end },
		Enum = { CameraMode = {} },
	}
	return run("server/Modes", env).id, run("server/World", env).map.name
end
local function draw(config, looks)
	local modes, maps = {}, {}
	for _ = 1, 300 do
		local mode, map = start(config, looks)
		modes[mode], maps[map] = true, true
	end
	local function names(set)
		local list = {}
		for name in set do table.insert(list, name) end
		table.sort(list)
		return table.concat(list, " ")
	end
	return names(modes) .. " | " .. names(maps)
end
local function is(got, want) assert(got == want, `got {got}, not {want}`) end

is(draw({}, { confetti = true, gunmetal = true, kosmograd = true }), "ffa hill hillffa slayer | confetti gunmetal kosmograd") -- never a party mode, or a map without its look
is(draw({}, {}), "ffa hill hillffa slayer | confetti coralline gunmetal halcyon kosmograd starlite") -- nothing imported: all of them, as plain boxes
is(draw({ mode = "hill+orbit", map = "starlite" }, { confetti = true }), "hill+orbit | starlite") -- the settings win
print("ok")
