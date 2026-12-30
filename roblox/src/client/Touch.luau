-- On-screen buttons for phones and tablets. Roblox's own thumbstick (left), jump button and drag-to-look stay as players
-- know them; ours sit in an arc around the jump button, inside the area that clears the notch, unless the player has moved
-- them (TouchEditor.luau).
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

-- Middle of each button from the middle of the jump button, and its width, both in jump button widths.
local LAYOUT = {
	Fire = { x = -1.4, y = -0.55, size = 1.2, text = "FIRE" },
	Zoom = { x = 0, y = -1.2, size = 0.8, text = "ZOOM" },
	Swap = { x = 0, y = -2.15, size = 0.8, text = "SWAP" },
	Melee = { x = -1.1, y = -1.75, size = 0.8, text = "MELEE" },
	Reload = { x = -2.35, y = -1.3, size = 0.8, text = "RELOAD" },
	Throw = { x = -2.2, y = -2.3, size = 0.8, text = "THROW" },
	Kind = { x = -3.15, y = -2, size = 0.6, text = "TYPE" }, -- which grenade is next
	Crouch = { x = -2.55, y = -0.2, size = 0.8, text = "CROUCH" },
}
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

-- A round button. The editor makes its own with this, too.
function Touch.shape(class: string, name: string): any
	local g: any = Instance.new(class)
	g.Name = name
	g.AnchorPoint = Vector2.new(0.5, 0.5)
	g.BackgroundColor3 = Color3.fromRGB(20, 24, 40)
	g.BackgroundTransparency = 0.55
	g.BorderSizePixel = 0
	g.Font = Enum.Font.GothamBold
	g.Text = LAYOUT[name].text
	g.TextColor3 = Color3.new(1, 1, 1)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = g
	local ring = Instance.new("UIStroke")
	ring.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	ring.Color = CYAN
	ring.Transparency = 0.3
	ring.Thickness = 2
	ring.Parent = g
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

-- Lights a button up while what it does is on (zoom, crouch, firing).
function Touch.setLit(name: string, on: boolean)
	shapes[name].BackgroundColor3 = if on then CYAN else Color3.fromRGB(20, 24, 40)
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
-- buttons are in the top left corner.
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
	g.TextSize = math.floor(w * (if name == "Kind" then 0.27 else 0.2))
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
