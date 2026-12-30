-- On-screen buttons for phones and tablets. Roblox's own thumbstick (left), jump button and drag-to-look stay as players
-- know them; ours sit in an arc around the jump button, inside the area that clears the notch, unless the player has moved
-- them (TouchEditor.luau).
-- Keep them few: they have pictures instead of words, and the ones that would do nothing right now are hidden (Input.luau).
-- Input.luau decides what each button does. Fire is special: the same thumb keeps turning the view while it is held, so it
-- must not swallow the touch the way a real button does.
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Rules = require(game:GetService("ReplicatedStorage"):WaitForChild("Shockline").Settings)
local Menus = require(script.Parent.Menus)
local Settings = require(script.Parent.Settings)

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local camera = workspace.CurrentCamera

local Touch = {}

-- Middle of each button from the middle of the jump button, and its width, both in jump button widths. `name` is what the
-- button editor calls it.
local LAYOUT = {
	Fire = { x = -1.35, y = -0.35, size = 1.15, name = "Fire" },
	Zoom = { x = 0, y = -1, size = 0.66, name = "Zoom" },
	Swap = { x = 0, y = -1.85, size = 0.66, name = "Swap guns" },
	Melee = { x = -0.85, y = -1.2, size = 0.66, name = "Melee" },
	Reload = { x = -2.35, y = -0.8, size = 0.66, name = "Reload" },
	Throw = { x = -1.8, y = -1.35, size = 0.66, name = "Throw" },
	Kind = { x = -2.6, y = -1.65, size = 0.6, name = "Next grenade" },
	Crouch = { x = -2.4, y = -0.05, size = 0.66, name = "Crouch" },
}
-- The pictures on them, drawn from plain shapes: { "bar", middle x, y, length, thickness, turn in degrees }, { "disc", x, y,
-- width } or { "ring", x, y, width }, all in button widths from the top left corner.
-- An arrow going round, clockwise.
local ROUND: { any } = { { "bar", 0.555, 0.235, 0.18, 0.065, 45 }, { "bar", 0.555, 0.345, 0.18, 0.065, -45 } }
for i = 0, 11 do
	local a = math.rad(-20 + i * 26) -- from the right, clockwise, leaving a gap at the arrowhead
	table.insert(ROUND, { "bar", 0.5 + 0.21 * math.cos(a), 0.5 + 0.21 * math.sin(a), 0.12, 0.065, math.deg(a) + 90 })
end
local GRENADE = { { "disc", 0.47, 0.55, 0.36 }, { "bar", 0.47, 0.34, 0.14, 0.1, 0 }, { "bar", 0.6, 0.36, 0.22, 0.05, 35 } }
local ICONS: { [string]: { any } } = {
	Fire = {
		{ "ring", 0.5, 0.5, 0.34 }, { "disc", 0.5, 0.5, 0.07 },
		{ "bar", 0.5, 0.28, 0.13, 0.045, 90 }, { "bar", 0.5, 0.72, 0.13, 0.045, 90 },
		{ "bar", 0.28, 0.5, 0.13, 0.045, 0 }, { "bar", 0.72, 0.5, 0.13, 0.045, 0 },
	},
	Zoom = { { "ring", 0.45, 0.45, 0.32 }, { "bar", 0.66, 0.66, 0.24, 0.08, 45 } },
	Swap = { -- a gun, with an arrow each way under it
		{ "bar", 0.5, 0.36, 0.5, 0.11, 0 }, { "bar", 0.76, 0.34, 0.14, 0.05, 0 }, { "bar", 0.36, 0.46, 0.2, 0.09, 110 }, { "bar", 0.55, 0.45, 0.14, 0.08, 80 },
		{ "bar", 0.5, 0.7, 0.4, 0.05, 0 }, { "bar", 0.34, 0.665, 0.12, 0.05, -45 }, { "bar", 0.34, 0.735, 0.12, 0.05, 45 },
		{ "bar", 0.66, 0.665, 0.12, 0.05, 45 }, { "bar", 0.66, 0.735, 0.12, 0.05, -45 },
	},
	Melee = { { "bar", 0.57, 0.43, 0.46, 0.1, -45 }, { "bar", 0.4, 0.6, 0.26, 0.06, 45 }, { "bar", 0.32, 0.68, 0.16, 0.08, -45 } },
	Reload = ROUND,
	Throw = GRENADE,
	Kind = GRENADE, -- the other kind, in its own colour
	Crouch = { -- someone on one knee
		{ "disc", 0.52, 0.27, 0.15 }, { "bar", 0.46, 0.45, 0.24, 0.11, 105 },
		{ "bar", 0.55, 0.56, 0.24, 0.085, 0 }, { "bar", 0.65, 0.67, 0.22, 0.085, 90 },
		{ "bar", 0.42, 0.64, 0.2, 0.085, 100 }, { "bar", 0.32, 0.75, 0.24, 0.075, 0 },
	},
}
local NAVY, WHITE = Color3.fromRGB(20, 24, 40), Color3.new(1, 1, 1)
local CYAN = Color3.fromRGB(120, 240, 255)

local gui = Instance.new("ScreenGui")
gui.Name = "ShocklineTouch"
gui.ResetOnSpawn = false
gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
gui.DisplayOrder = 2
gui.Enabled = false
gui.Parent = playerGui

Touch.buttons = {} :: { [string]: GuiButton } -- the ones that work like normal buttons
local shapes: { [string]: GuiObject } = {}
local fighting = true

-- The picture on a button. The parts of it that need a colour or a thickness are found again by their names.
local function drawIcon(g: GuiObject, name: string)
	for _, d in ICONS[name] do
		local kind, x, y, w = d[1], d[2], d[3], d[4]
		local f = Instance.new("Frame")
		f.Name = if kind == "ring" then "Ring" else "Ink"
		f.AnchorPoint = Vector2.new(0.5, 0.5)
		f.Position = UDim2.fromScale(x, y)
		f.Size = UDim2.fromScale(w, if kind == "bar" then d[5] else w)
		f.Rotation = if kind == "bar" then d[6] else 0
		f.BackgroundColor3 = WHITE
		f.BackgroundTransparency = if kind == "ring" then 1 else 0.1
		f.BorderSizePixel = 0
		local round = Instance.new("UICorner")
		round.CornerRadius = UDim.new(if kind == "bar" then 0.35 else 1, 0)
		round.Parent = f
		if kind == "ring" then
			local line = Instance.new("UIStroke")
			line.Name = "Line"
			line.Color = WHITE
			line.Transparency = 0.1
			line.Parent = f
		end
		f.Parent = g
	end
end

-- Colours the picture on a button.
function Touch.ink(g: GuiObject, color: Color3)
	for _, f in g:GetChildren() do
		if f.Name == "Ink" then
			(f :: Frame).BackgroundColor3 = color
		elseif f.Name == "Ring" then
			(f :: any).Line.Color = color
		end
	end
end

-- A round button. The editor makes its own with this, too.
function Touch.shape(class: string, name: string): any
	local g: any = Instance.new(class)
	g.Name = name
	g.AnchorPoint = Vector2.new(0.5, 0.5)
	g.BackgroundColor3 = NAVY
	g.BackgroundTransparency = 0.5 -- white pictures have to show on white floors, too
	g.BorderSizePixel = 0
	g.Text = ""
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = g
	local edge = Instance.new("UIStroke")
	edge.Name = "Edge"
	edge.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	edge.Color = CYAN
	edge.Transparency = 0.65
	edge.Thickness = 1
	edge.Parent = g
	drawIcon(g, name)
	return g
end

for name in LAYOUT do
	local g = Touch.shape(if name == "Fire" then "TextLabel" else "TextButton", name)
	if name ~= "Fire" then
		g.Selectable = false
		Touch.buttons[name] = g
	end
	g.Parent = gui
	shapes[name] = g
end
-- How many grenades you have, in the corner of Throw.
local count = Instance.new("TextLabel")
count.Name = "Count"
count.BackgroundTransparency = 1
count.AnchorPoint = Vector2.new(0.5, 0.5)
count.Position = UDim2.fromScale(0.77, 0.72)
count.Size = UDim2.fromScale(0.4, 0.4)
count.Font = Enum.Font.GothamBold
count.TextColor3 = WHITE
count.TextStrokeTransparency = 0.3
count.Parent = shapes.Throw

-- Lights a button up while what it does is on (zoom, crouch, firing).
function Touch.setLit(name: string, on: boolean)
	shapes[name].BackgroundColor3 = if on then CYAN else NAVY
end

-- Hides a button while it would do nothing. The others stay where they are, so a thumb can learn them.
function Touch.setUseful(name: string, on: boolean)
	shapes[name].Visible = on
end

-- What Throw would throw: its colour and how many you have. `other` is the colour of the kind you could change to.
function Touch.setGrenade(n: number, color: Color3, other: Color3)
	count.Text = tostring(n)
	Touch.ink(shapes.Throw, color)
	Touch.ink(shapes.Kind, other)
end

-- Makes one button glow, for a new player's tips (Onboarding.luau). nil for none.
local glowing: string? = nil
function Touch.setGlow(name: string?)
	if name == glowing then
		return
	end
	for _, change in { { glowing, false }, { name, true } } :: { any } do
		if change[1] then
			local edge = (shapes[change[1]] :: any).Edge
			edge.Thickness, edge.Transparency = if change[2] then 4 else 1, if change[2] then 0 else 0.65
		end
	end
	glowing = name
end

-- What the editor calls a button.
function Touch.nameOf(name: string): string
	return LAYOUT[name].name
end

-- ---------------------------------------------------------------- layout
local function jumpButton(): GuiObject?
	local touchGui = playerGui:FindFirstChild("TouchGui")
	local b = touchGui and touchGui:FindFirstChild("JumpButton", true)
	return if b and b:IsA("GuiObject") then b else nil
end

-- The area for buttons, the middle of the jump button in it, and how wide that is.
local function measure(): (Vector2, Vector2, number)
	local area = gui.AbsoluteSize
	local jump = jumpButton()
	if jump and jump.AbsoluteSize.X > 1 then
		return area, jump.AbsolutePosition + jump.AbsoluteSize / 2 - gui.AbsolutePosition, jump.AbsoluteSize.X
	end
	local small = math.min(camera.ViewportSize.X, camera.ViewportSize.Y) <= 500
	local size = if small then 70 else 120
	return area, area - Vector2.new(size * 0.5 + 25, size * 0.5 + 20), size
end

-- What a player can't cover: Roblox's thumbstick gets every touch in the left 40% of the lower two thirds, and the menu
-- button is in the top left corner, with the others beside it once it is open.
function Touch.stickArea(area: Vector2): (Vector2, Vector2)
	return Vector2.new(0, area.Y / 3), Vector2.new(area.X * 0.4, area.Y * 2 / 3)
end

-- What is free along the bottom of the screen, from the thumbstick's area to the jump button: its left and right edge.
function Touch.gap(): (number, number)
	local area, middle, size = measure()
	local _, stick = Touch.stickArea(area)
	return stick.X, middle.X - size / 2
end

-- The nearest place to `at` for a button `w` wide that is on screen and out of those.
local function fit(at: Vector2, w: number, area: Vector2): Vector2
	local half = w / 2
	local corner, size = Touch.stickArea(area)
	local x, y = math.clamp(at.X, half, math.max(half, area.X - half)), math.clamp(at.Y, half, math.max(half, area.Y - half))
	if x - half < size.X and y + half > corner.Y then
		local right, up = size.X + half - x, y + half - corner.Y
		if up < right and corner.Y >= w then
			y -= up
		else
			x += right
		end
	end
	if x - half < Menus.TOUCH_AREA.X and y - half < Menus.TOUCH_AREA.Y then
		x = Menus.TOUCH_AREA.X + half
	end
	return Vector2.new(x, y)
end

-- Where a button is: its middle, and its width.
function Touch.spot(name: string): (Vector2, number)
	local area, middle, size = measure()
	local b, mine = LAYOUT[name], Settings.get("buttons")[name]
	if mine then
		local w = b.size * mine.size * size
		return fit(middle + Vector2.new(mine.x, mine.y) * size, w, area), w
	end
	local w = b.size * size
	local at = middle + Vector2.new(b.x, b.y) * size
	return Vector2.new(math.clamp(at.X, w / 2, area.X - w / 2), math.clamp(at.Y, w / 2, area.Y - w / 2)), w
end

-- The player has moved a button, or changed how big it is next to its normal size. Kept in jump button widths from the jump
-- button, so it lands in the same place under the thumb on another device.
function Touch.move(name: string, at: Vector2, scale: number)
	local area, middle, size = measure()
	scale = Rules.fit(Rules.buttonSize, scale) :: number
	local off = (fit(at, LAYOUT[name].size * scale * size, area) - middle) / size
	local all = table.clone(Settings.get("buttons"))
	all[name] = { x = off.X, y = off.Y, size = scale }
	Settings.set("buttons", all)
end

function Touch.scaleOf(name: string): number
	local mine = Settings.get("buttons")[name]
	return if mine then mine.size else 1
end

-- Puts a button, or the editor's copy of it, in its place.
function Touch.put(name: string, g: any)
	local at, w = Touch.spot(name)
	g.Position = UDim2.fromOffset(at.X, at.Y)
	g.Size = UDim2.fromOffset(w, w)
	for _, f in g:GetChildren() do
		if f.Name == "Ring" then
			f.Line.Thickness = math.max(1.5, w * 0.05)
		elseif f.Name == "Count" then
			f.TextSize = math.floor(w * 0.32)
		end
	end
end

local function layout()
	if gui.AbsoluteSize.X < 1 then
		return
	end
	for name, g in shapes do
		Touch.put(name, g)
	end
end

local function refresh()
	gui.Enabled = fighting and UserInputService.PreferredInput == Enum.PreferredInput.Touch
	layout()
end

-- Only shown while there is a match to fight in.
function Touch.setFighting(on: boolean)
	fighting = on
	refresh()
end

-- ---------------------------------------------------------------- the fire button
local function onFireButton(at: Vector3): boolean
	local g = shapes.Fire
	local off = Vector2.new(at.X, at.Y) - (g.AbsolutePosition + g.AbsoluteSize / 2)
	return gui.Enabled and off.Magnitude <= g.AbsoluteSize.X / 2
end

-- Calls setTrigger(true) when a thumb lands on Fire and setTrigger(false) when that thumb lifts, wherever it is by then.
function Touch.start(setTrigger: (boolean) -> ())
	local thumb: InputObject? = nil
	UserInputService.TouchStarted:Connect(function(input, processed)
		if not processed and not thumb and onFireButton(input.Position) then
			thumb = input
			Touch.setLit("Fire", true)
			setTrigger(true)
		end
	end)
	UserInputService.TouchEnded:Connect(function(input)
		if input == thumb then
			thumb = nil
			Touch.setLit("Fire", false)
			setTrigger(false)
		end
	end)
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(refresh)
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)
	Settings.onChange(layout)
	-- Roblox makes its jump button when it first needs it, and moves it when the screen turns.
	local watched: GuiObject? = nil
	local function watch()
		local jump = jumpButton()
		if jump and jump ~= watched then
			watched = jump
			jump:GetPropertyChangedSignal("AbsolutePosition"):Connect(layout)
			jump:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)
			layout()
		end
	end
	playerGui.DescendantAdded:Connect(function(d)
		if d.Name == "JumpButton" then
			task.defer(watch)
		end
	end)
	watch()
	refresh()
end

return Touch
