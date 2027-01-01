-- The settings menu: a slider each for look speed, zoomed look speed, field of view, volume and the lobby's music, on a controller its vibration,
-- and on touch, moving the buttons.
-- Only the look speed of what you are playing with is shown. Changes count at once and save themselves (Settings.luau).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Rules = require(ReplicatedStorage:WaitForChild("Shockline").Settings)
local Menus = require(script.Parent.Menus)
local Rumble = require(script.Parent.Rumble)
local Settings = require(script.Parent.Settings)
local TouchEditor = require(script.Parent.TouchEditor)

local SettingsMenu = {}

local LABEL, VALUE = 150, 50 -- widths in a slider's row: its name, the number

local function speed(v: number): string
	return string.format("%.2f", v)
end

local SLIDERS = {
	mouse = { text = "Mouse speed", show = speed },
	stick = { text = "Stick speed", show = speed },
	touch = { text = "Look speed", show = speed },
	zoomed = { text = "Speed when zoomed", show = speed },
	fov = { text = "Field of view", show = function(v: number) return `{v}°` end },
	volume = { text = "Volume", show = function(v: number) return `{math.round(v * 100)}%` end },
	music = { text = "Lobby music", show = function(v: number) return `{math.round(v * 100)}%` end },
	rumble = { text = "Vibration", show = function(v: number) return `{math.round(v * 100)}%` end },
}

local paints: { () -> () } = {} -- one for each slider on screen
local drag: { input: InputObject, to: (x: number) -> () }? = nil

local function slider(name: string)
	local range, look = Rules.numbers[name], SLIDERS[name]
	-- the - and + buttons are square, and big enough for a thumb on touch
	local size = if UserInputService.PreferredInput == Enum.PreferredInput.Touch then 44 else 34
	local row = Menus.row(size)
	local function text(x: UDim, width: number, align: Enum.TextXAlignment): TextLabel
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = 1
		l.Position = UDim2.new(x, UDim.new())
		l.Size = UDim2.new(0, width, 1, 0)
		l.Font = Enum.Font.GothamBold
		l.TextSize = 14
		l.TextColor3 = Menus.WHITE
		l.TextXAlignment = align
		l.Parent = row
		return l
	end
	text(UDim.new(), LABEL, Enum.TextXAlignment.Left).Text = look.text
	local number = text(UDim.new(1, -VALUE), VALUE, Enum.TextXAlignment.Right)
	for i, sign in { "-", "+" } do -- these are how a controller does it, too
		local side = if i == 1 then -1 else 1
		local b = Menus.makeButton(`{name}_{if side < 0 then "less" else "more"}`, sign, false, function()
			Settings.set(name, Settings.get(name) + side * (if name == "fov" then 5 else 0.1))
			if name == "rumble" then
				Rumble.play("try")
			end
		end)
		b.Position = UDim2.new(if side < 0 then 0 else 1, if side < 0 then LABEL else -VALUE - size, 0, 0)
		b.Size = UDim2.new(0, size, 1, 0)
		b.Parent = row
	end
	-- the whole height of the row can be dragged, not just the thin bar
	local track = Instance.new("TextButton")
	track.Name = name .. "_track"
	track.BackgroundTransparency = 1
	track.Text = ""
	track.Selectable = false
	track.Position = UDim2.fromOffset(LABEL + size + 12, 0)
	track.Size = UDim2.new(1, -LABEL - VALUE - 2 * size - 24, 1, 0)
	track.Parent = row
	local bar = Instance.new("Frame")
	bar.AnchorPoint = Vector2.new(0, 0.5)
	bar.Position = UDim2.fromScale(0, 0.5)
	bar.Size = UDim2.new(1, 0, 0, 6)
	bar.BackgroundColor3 = Menus.BUTTON
	bar.BorderSizePixel = 0
	bar.Parent = track
	Menus.round(bar)
	local fill = Instance.new("Frame")
	fill.BackgroundColor3 = Menus.CYAN
	fill.BorderSizePixel = 0
	fill.Parent = bar
	Menus.round(fill)
	local knob = Instance.new("Frame")
	knob.AnchorPoint = Vector2.new(0.5, 0.5)
	knob.Size = UDim2.fromOffset(16, 16)
	knob.BackgroundColor3 = Menus.WHITE
	knob.BorderSizePixel = 0
	knob.Parent = bar
	Menus.round(knob)

	local function paint()
		local v = Settings.get(name)
		local at = (v - range.min) / (range.max - range.min)
		number.Text = look.show(v)
		fill.Size = UDim2.fromScale(at, 1)
		knob.Position = UDim2.fromScale(at, 0.5)
	end
	table.insert(paints, paint)
	paint()

	track.InputBegan:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			local function to(x: number)
				local at = math.clamp((x - track.AbsolutePosition.X) / math.max(1, track.AbsoluteSize.X), 0, 1)
				Settings.set(name, range.min + at * (range.max - range.min))
			end
			drag = { input = input, to = to }
			to(input.Position.X)
		end
	end)
end

local function draw(page: Menus.Page)
	table.clear(paints)
	local using = UserInputService.PreferredInput
	local touch = using == Enum.PreferredInput.Touch
	page.width = if touch then 440 else Menus.WIDE
	local mine = if touch then "touch" elseif using == Enum.PreferredInput.Gamepad then "stick" else "mouse"
	Menus.heading("Settings")
	slider(mine)
	slider("zoomed")
	slider("fov")
	slider("volume")
	slider("music")
	local pad = using == Enum.PreferredInput.Gamepad
	if pad then
		slider("rumble")
	end
	if touch then
		Menus.button("buttons", "Move buttons", false, function()
			Menus.setHidden(true)
			TouchEditor.open(function()
				Menus.setHidden(false)
			end)
		end, 1)
		page.y -= 44 -- beside it
	end
	Menus.button("normal", "Back to normal", false, function()
		for _, name in { mine, "zoomed", "fov", "volume", "music" } do
			Settings.set(name, nil)
		end
		if pad then
			Settings.set("rumble", nil)
		end
	end, if touch then 2 else nil)
end

Menus.add("settings", { title = "Settings", key = Enum.KeyCode.M, order = 2, draw = draw })

function SettingsMenu.start()
	Settings.onChange(function()
		for _, paint in paints do
			paint()
		end
	end)
	UserInputService.InputChanged:Connect(function(input: InputObject)
		local d = drag
		if d and (input == d.input or (d.input.UserInputType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseMovement)) then
			d.to(input.Position.X)
		end
	end)
	UserInputService.InputEnded:Connect(function(input: InputObject)
		if drag and input == drag.input then
			drag = nil
		end
	end)
end

return SettingsMenu
