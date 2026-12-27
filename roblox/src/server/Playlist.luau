-- When party modes are in the vote, and which ones. Change it for the published game without a new build, on the
-- experience's Configs page (Creator Hub, or File > Open Configs in Studio). Servers pick up a change within a minute or so,
-- and use it from their next vote. A key that isn't there, or makes no sense, falls back to T.Playlist in Tuning.luau.
--   PartyWhen      text: weekend, always or off
--   PartyCards     number: how many of the three choices are party modes, 0 to 3
--   PartyPlaylist  text: the modes, with commas between them: slayer+grabbag, wire, hill+orbit+confetti (ids: Modes.luau)
-- In Studio, set the Party attribute on the Main script to always, weekend or off instead.
local ConfigService = game:GetService("ConfigService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local T = require(ReplicatedStorage:WaitForChild("Shockline").Tuning)
local Config = require(script.Parent.Config)
local Modes = require(script.Parent.Modes)
local D = T.Playlist

local Playlist = {}

Playlist.onChange = function() end -- the settings may have changed (Host.luau sets this)

local HOURS = { weekend = true, always = true, off = true }
local RETRY = 60

local snapshot: any = nil -- the experience's configs, once they have loaded
local warned: { [string]: boolean } = {} -- so a mistake is logged once, not at every vote

local function complain(text: string)
	if not warned[text] then
		warned[text] = true
		warn(`[Shockline] {text}`)
	end
end

local function read(key: string, kind: string): any
	if not snapshot then
		return nil
	end
	local ok, value = pcall(function()
		return snapshot:GetValue(key)
	end)
	if not ok or value == nil then
		return nil
	elseif type(value) ~= kind then
		complain(`The config {key} should be a {kind}. Using the default.`)
		return nil
	end
	return value
end

local function when(): string
	local set = Config.party or read("PartyWhen", "string")
	local value = if set then string.gsub(string.lower(set), "%s", "") else D.when
	if not HOURS[value] then
		complain(`PartyWhen can't be "{set}": use weekend, always or off. Using {D.when}.`)
		return D.when
	end
	return value
end

-- Is it the weekend? The same moment for every server, whatever its own clock says.
local function isWeekend(time: number): boolean
	local d = os.date("!*t", time)
	local hour = (d.wday - 1) * 24 + d.hour
	local from, to = (D.from[1] - 1) * 24 + D.from[2], (D.to[1] - 1) * 24 + D.to[2]
	return if from <= to then hour >= from and hour < to else hour >= from or hour < to
end

-- How many of the choices in a vote should be party modes right now.
function Playlist.cards(time: number?): number
	local now = when()
	if now == "off" or (now == "weekend" and not isWeekend(time or os.time())) then
		return 0
	end
	local set = read("PartyCards", "number") or D.cards
	return if set == set then math.clamp(math.floor(set), 0, 3) else D.cards
end

-- The party modes in play, whatever the day; none if they are turned off altogether.
function Playlist.modes(): { string }
	if when() == "off" then
		return {}
	end
	local list = {}
	local function add(ids: { string })
		for _, id in ids do
			local clean = Modes.clean(id)
			if not clean then
				complain(`PartyPlaylist has no such mode: "{id}". Leaving it out.`)
			elseif not table.find(list, clean) then
				table.insert(list, clean)
			end
		end
	end
	local set = read("PartyPlaylist", "string")
	if set and string.find(set, "%S") then
		add(string.split(set, ","))
	end
	if #list == 0 then
		add(D.modes)
	end
	return list
end

local function load()
	while not snapshot do
		local ok, got = pcall(function()
			return (ConfigService :: any):GetConfigAsync()
		end)
		if ok then
			snapshot = got
		else
			complain(`The experience's configs didn't load, so party modes use the defaults for now: {got}`)
			task.wait(RETRY)
		end
	end
	snapshot.UpdateAvailable:Connect(function()
		snapshot:Refresh()
		Playlist.onChange()
	end)
	Playlist.onChange()
end

function Playlist.start()
	task.spawn(load)
end

return Playlist
