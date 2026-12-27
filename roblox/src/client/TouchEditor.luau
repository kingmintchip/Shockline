-- Moving the on-screen buttons: drag one to where your thumb wants it, tap one to make it bigger or smaller.
-- These are copies of the buttons, so nothing fires while you do it. Each change counts and is saved at once.
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Rules = require(game:GetService("ReplicatedStorage"):WaitForChild("Shockline").Settings)
local Menus = require(script.Parent.Menus)
local Settings = require(script.Parent.Settings)
local Touch = require(script.Parent.Touch)

local TouchEditor = {}

local gui: ScreenGui? = nil

function TouchEditor.open(done: () -> ())
	if gui then
		return
	end
	local screen = Instance.new("ScreenGui")
	screen.Name = "ShocklineTouchEditor"
	screen.ResetOnSpawn = false
	screen.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets -- the same area as the buttons themselves
	screen.DisplayOrder = 7
	screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling -- or the card would cover its own buttons
	screen.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	gui = screen

	local stick = Instance.new("TextLabel")
	stick.Name = "Stick"
	stick.BackgroundColor3 = Menus.NAVY
	stick.BackgroundTransparency = 0.6
	stick.BorderSizePixel = 0
	stick.Font = Enum.Font.GothamBold
	stick.TextSize = 14
	stick.TextColor3 = Menus.GREY
	stick.Text = "Thumbstick"
	stick.Parent = screen

	local copies: { [string]: any } = {}
	local picked: string? = nil
	local drag: { name: string, input: InputObject, from: Vector2, start: Vector2 }? = nil

	-- in the middle, where a button would hide who you are shooting at anyway
	local card = Instance.new("Frame")
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.36)
	card.Size = UDim2.fromOffset(300, 148)
	card.BackgroundColor3 = Menus.NAVY
	card.BackgroundTransparency = 0.1
	card.Active = true
	card.ZIndex = 2 -- over the copies, so Done can always be reached
	card.Parent = screen
	Menus.round(card)
	local hint = Instance.new("TextLabel")
	hint.BackgroundTransparency = 1
	hint.Position = UDim2.fromOffset(10, 4)
	hint.Size = UDim2.new(1, -20, 0, 36)
	hint.Font = Enum.Font.GothamBold
	hint.TextSize = 14
	hint.TextColor3 = Menus.WHITE
	hint.TextWrapped = true
	hint.Parent = card

	local function draw()
		local corner, size = Touch.stickArea(screen.AbsoluteSize)
		stick.Position, stick.Size = UDim2.fromOffset(corner.X, corner.Y), UDim2.fromOffset(size.X, size.Y)
		for name, g in copies do
			Touch.put(name, g)
			g.BackgroundColor3 = if name == picked then Menus.CYAN else Menus.NAVY
			g.TextColor3 = if name == picked then Menus.NAVY else Menus.WHITE
		end
		hint.Text = if picked then `{copies[picked].Text}: drag it, or change its size` else "Drag a button to move it"
	end

	local stop: () -> ()
	local connections: { RBXScriptConnection } = {}
	local function resize(by: number)
		if picked then
			local at = Touch.spot(picked)
			Touch.move(picked, at, Touch.scaleOf(picked) + by)
		end
	end
	local function close()
		for _, c in connections do
			c:Disconnect()
		end
		stop()
		screen:Destroy()
		gui = nil
		done()
	end
	for i, b in {
		{ "Smaller", function() resize(-Rules.buttonSize.step) end },
		{ "Bigger", function() resize(Rules.buttonSize.step) end },
		{ "Reset all", function() Settings.set("buttons", nil) end },
		{ "Done", close },
	} :: { any } do
		local button = Menus.makeButton(b[1], b[1], b[1] == "Done", b[2])
		button.Position = UDim2.fromOffset(10 + (i - 1) % 2 * 143, 44 + (i - 1) // 2 * 50)
		button.Size = UDim2.fromOffset(137, 44)
		button.Parent = card
	end

	for _, name in Rules.buttons do
		local g = Touch.shape("TextButton", name)
		g.AutoButtonColor = false
		g.BackgroundTransparency = 0.25
		g.InputBegan:Connect(function(input: InputObject)
			local kind = input.UserInputType
			if not drag and (kind == Enum.UserInputType.Touch or kind == Enum.UserInputType.MouseButton1) then
				local at = Touch.spot(name)
				picked = name
				drag = { name = name, input = input, from = Vector2.new(input.Position.X, input.Position.Y), start = at }
				draw()
			end
		end)
		g.Parent = screen
		copies[name] = g
	end

	table.insert(connections, UserInputService.InputChanged:Connect(function(input: InputObject)
		local d = drag
		if d and (input == d.input or (d.input.UserInputType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseMovement)) then
			Touch.move(d.name, d.start + Vector2.new(input.Position.X, input.Position.Y) - d.from, Touch.scaleOf(d.name))
		end
	end))
	table.insert(connections, UserInputService.InputEnded:Connect(function(input: InputObject)
		if drag and input == drag.input then
			drag = nil
		end
	end))
	stop = Settings.onChange(draw)
	table.insert(connections, screen:GetPropertyChangedSignal("AbsoluteSize"):Connect(draw))
	draw()
end

return TouchEditor
