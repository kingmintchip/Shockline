-- Your settings: what they are now, and saving them. SettingsMenu.luau and TouchEditor.luau change them; Weapons, Aim and
-- Touch use them. What each can be is in shared Settings.luau.
-- You can change them before your saved ones have arrived: what you changed then wins over what was saved.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local Rules = require(Shared.Settings)
local Remotes = Shared:WaitForChild("Remotes")

local player = Players.LocalPlayer

local Settings = {}

local SAVE_AFTER = 1 -- seconds without another change

local values: { [string]: any } = {} -- only what differs from normal, so a better normal reaches everyone who left it alone
local touched: { [string]: boolean } = {} -- changed before the saved ones arrived
local loaded = false
local changes = 0
local listeners: { [() -> ()]: boolean } = {}

-- A number, or for "buttons" the places of those that were moved: { [name]: { x, y, size } }.
function Settings.get(name: string): any
	local v = values[name]
	if v ~= nil then
		return v
	end
	return if name == "buttons" then {} else Rules.numbers[name].normal
end

-- Calls fn whenever any setting has changed. Call what it returns to stop.
function Settings.onChange(fn: () -> ()): () -> ()
	listeners[fn] = true
	return function()
		listeners[fn] = nil
	end
end

local function changed()
	for fn in table.clone(listeners) do
		fn()
	end
end

local function saveSoon()
	changes += 1
	local mine = changes
	task.delay(SAVE_AFTER, function()
		if mine == changes and loaded then
			Remotes.Settings:FireServer(values)
		end
	end)
end

-- nil puts a setting back to normal.
function Settings.set(name: string, value: any)
	local range = Rules.numbers[name]
	if range then
		value = Rules.fit(range, value)
		if value == range.normal then
			value = nil
		end
	end
	if value == values[name] and type(value) ~= "table" then
		return
	end
	values[name] = value
	touched[name] = true
	changed()
	saveSoon()
end

function Settings.start()
	local function arrived()
		local json = player:GetAttribute("Settings")
		local ok, saved = pcall(function()
			return HttpService:JSONDecode(json)
		end)
		if loaded or not json or not ok then
			return
		end
		loaded = true
		for name, v in Rules.clean(saved) do
			if not touched[name] then
				values[name] = v
			end
		end
		changed()
		if next(touched) then
			saveSoon()
		end
	end
	player:GetAttributeChangedSignal("Settings"):Connect(arrived)
	arrived()
end

return Settings
