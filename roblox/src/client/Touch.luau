-- On-screen buttons for phones and tablets. Roblox's own thumbstick (left), jump button and drag-to-look stay as players
-- know them; ours sit in an arc around the jump button, inside the area that clears the notch.
-- Input.luau decides what each button does. Fire is special: the same thumb keeps turning the view while it is held, so it
-- must not swallow the touch the way a real button does.
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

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

for name, b in LAYOUT do
	local g: any = Instance.new(if name == "Fire" then "TextLabel" else "TextButton")
	g.Name = name
	g.AnchorPoint = Vector2.new(0.5, 0.5)
	g.BackgroundColor3 = Color3.fromRGB(20, 24, 40)
	g.BackgroundTransparency = 0.55
	g.BorderSizePixel = 0
	g.Font = Enum.Font.GothamBold
	g.Text = b.text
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

local function layout()
	local area, corner = gui.AbsoluteSize, gui.AbsolutePosition
	if area.X < 1 then
		return
	end
	local small = math.min(camera.ViewportSize.X, camera.ViewportSize.Y) <= 500
	local size = if small then 70 else 120
	local middle = area - Vector2.new(size * 0.5 + 25, size * 0.5 + 20)
	local jump = jumpButton()
	if jump and jump.AbsoluteSize.X > 1 then
		size = jump.AbsoluteSize.X
		middle = jump.AbsolutePosition + jump.AbsoluteSize / 2 - corner
	end
	for name, b in LAYOUT do
		local g: any = shapes[name]
		local w = b.size * size
		local at = middle + Vector2.new(b.x, b.y) * size
		at = Vector2.new(math.clamp(at.X, w / 2, area.X - w / 2), math.clamp(at.Y, w / 2, area.Y - w / 2))
		g.Position = UDim2.fromOffset(at.X, at.Y)
		g.Size = UDim2.fromOffset(w, w)
		g.TextSize = math.floor(size * (if name == "Fire" then 0.24 else 0.16))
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
