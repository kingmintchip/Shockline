-- Checks how the game adapts to slow devices, and how it measures them, without Studio: client Quality.luau and Frames.luau.
-- Usage: lune run tools/roblox/test_quality.luau (from the repository's root)
local fs, luau = require("@lune/fs"), require("@lune/luau")

local bloom = { Enabled = true }
local sent: { { number } } = {}
local remotes = { Frames = { FireServer = function(_, ...) table.insert(sent, { ... }) end } }
local storage = { WaitForChild = function() return { WaitForChild = function() return remotes end } end }
local services = { Lighting = { FindFirstChild = function() return bloom end }, ReplicatedStorage = storage }
local function load(name: string): any
	return luau.load(fs.readFile(`roblox/src/client/{name}.luau`), {
		debugName = name,
		environment = { game = { GetService = function(_, n) return services[n] end }, math = math, table = table },
	})()
end

-- Runs for some seconds at a frame rate and returns how often the level changed.
local function play(q: any, rate: number, seconds: number): number
	local changes, last = 0, q.level()
	for _ = 1, rate * seconds do
		q.step(1 / rate)
		if q.level() ~= last then
			changes, last = changes + 1, q.level()
		end
	end
	return changes
end

local q = load("Quality")
q.start("computer")
assert(q.level() == 1 and play(q, 60, 60) == 0, "a fast computer keeps everything")
play(q, 20, 10)
assert(q.level() == 0.25 and not bloom.Enabled, "a slow one drops to the minimum, without bloom")
play(q, 60, 40)
assert(q.level() == 1 and bloom.Enabled, "and gets everything back")

q = load("Quality")
q.start("phone")
assert(q.level() == 0.5, "phones start at half")
assert(play(q, 35, 60) == 0, "and stay there at 35 frames a second")
play(q, 60, 20)
assert(q.level() == 1, "a fast phone gets everything")

-- a phone that is only fast enough with fewer effects
q = load("Quality")
q.start("phone")
local changes, last = 0, q.level()
for _ = 1, 600 * 50 do -- ten minutes
	q.step(if q.level() == 1 then 1 / 35 else 1 / 50)
	if q.level() ~= last then
		changes, last = changes + 1, q.level()
	end
end
assert(changes <= 12, `a phone on the edge goes back and forth {changes} times in ten minutes`)

local f = load("Frames")
local function match(rate: number, seconds: number)
	for _ = 1, rate * seconds + 1 do
		f.step(1 / rate, true)
	end
end
match(60, 10)
f.step(1 / 60, false)
assert(#sent == 0, "ten seconds say nothing")
match(60, 90)
f.step(20, true) -- the app was in the background
match(20, 10)
f.step(1 / 60, false)
f.step(1 / 60, false)
assert(#sent == 1, "one report a match")
assert(math.abs(sent[1][1] - 56) < 1 and math.abs(sent[1][2] - 20) < 1, `average {sent[1][1]}, low {sent[1][2]}`)
print("ok: slow devices get fewer effects without flickering, and each match reports its frame rate once")
