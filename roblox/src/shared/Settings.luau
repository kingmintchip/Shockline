-- The settings players can change and save, and what each may be. The client uses this for its sliders, the server to check
-- what it is asked to store.
local Settings = {}

export type Range = { normal: number, min: number, max: number, step: number }

-- Speeds multiply the player's own Roblox sensitivity.
Settings.numbers = {
	mouse = { normal = 1, min = 0.2, max = 3, step = 0.05 },
	stick = { normal = 1, min = 0.2, max = 3, step = 0.05 },
	touch = { normal = 1, min = 0.2, max = 3, step = 0.05 },
	zoomed = { normal = 1, min = 0.2, max = 3, step = 0.05 }, -- on top of those, while zoomed
	fov = { normal = 78, min = 60, max = 105, step = 1 }, -- up and down, in degrees; `normal` is Tuning.fov
	volume = { normal = 1, min = 0, max = 1, step = 0.05 }, -- 1 is as loud as the browser game
	music = { normal = 1, min = 0, max = 1, step = 0.05 }, -- the lobby's, on top of the volume; 0 is off
	rumble = { normal = 1, min = 0, max = 1, step = 0.05 }, -- how hard a controller vibrates; 0 is off
} :: { [string]: Range }

-- The on-screen buttons, and how far they can go: from the jump button's middle, and wide, both in jump button widths.
Settings.buttons = { "Fire", "Zoom", "Swap", "Melee", "Reload", "Throw", "Kind", "Crouch" }
Settings.buttonReach = 30
Settings.buttonSize = { normal = 1, min = 0.5, max = 2.2, step = 0.1 } :: Range

-- The nearest value a setting can have, or nil if `v` isn't a number.
function Settings.fit(range: Range, v: any): number?
	if type(v) ~= "number" or v ~= v then
		return nil
	end
	local steps = math.round((math.clamp(v, range.min, range.max) - range.min) / range.step)
	return math.min(range.max, math.round((range.min + steps * range.step) * 100) / 100)
end

local function place(v: any): number?
	return if type(v) == "number" and v == v
		then math.round(math.clamp(v, -Settings.buttonReach, Settings.buttonReach) * 100) / 100
		else nil
end

-- A copy with only what we know, all of it within limits. Safe on anything a client sends.
function Settings.clean(from: any): { [string]: any }
	local to = {}
	if type(from) ~= "table" then
		return to
	end
	for name, range in Settings.numbers do
		to[name] = Settings.fit(range, from[name])
	end
	if type(from.buttons) == "table" then
		local buttons = {}
		for _, name in Settings.buttons do
			local b = from.buttons[name]
			if type(b) == "table" then
				local x, y, size = place(b.x), place(b.y), Settings.fit(Settings.buttonSize, b.size)
				if x and y and size then
					buttons[name] = { x = x, y = y, size = size }
				end
			end
		end
		if next(buttons) then
			to.buttons = buttons
		end
	end
	return to
end

return Settings
