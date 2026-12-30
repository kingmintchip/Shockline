-- The experience's configs: values that can be changed for the published game without a new build, on its Configs page (Creator
-- Hub, or File > Open Configs in Studio). Servers pick up a change within a minute or so.
-- Used by Playlist.luau (party modes) and Codes.luau. Only servers can read them.
local ConfigService = game:GetService("ConfigService")

local Configs = {}

local RETRY = 60

local snapshot: any = nil -- once they have loaded
local warned: { [string]: boolean } = {}
local listeners: { () -> () } = {}

-- Logs a mistake in the configs once, not every time they are read.
function Configs.complain(text: string)
	if not warned[text] then
		warned[text] = true
		warn(`[Shockline] {text}`)
	end
end

-- Calls `fn` when they have loaded, and whenever they may have changed.
function Configs.onChange(fn: () -> ())
	table.insert(listeners, fn)
end

-- The value of a key, or nil if it isn't there, isn't of this type, or nothing has loaded.
function Configs.read(key: string, kind: string): any
	if not snapshot then
		return nil
	end
	local ok, value = pcall(function()
		return snapshot:GetValue(key)
	end)
	if not ok or value == nil then
		return nil
	elseif type(value) ~= kind then
		Configs.complain(`The config {key} should be a {kind}. Using the default.`)
		return nil
	end
	return value
end

local function changed()
	for _, fn in listeners do
		task.spawn(fn)
	end
end

local function load()
	while not snapshot do
		local ok, got = pcall(function()
			return (ConfigService :: any):GetConfigAsync()
		end)
		if ok then
			snapshot = got
		else
			Configs.complain(`The experience's configs didn't load, so party modes use the defaults and codes are off for now: {got}`)
			task.wait(RETRY)
		end
	end
	snapshot.UpdateAvailable:Connect(function()
		snapshot:Refresh()
		changed()
	end)
	changed()
end

function Configs.start()
	task.spawn(load)
end

return Configs
