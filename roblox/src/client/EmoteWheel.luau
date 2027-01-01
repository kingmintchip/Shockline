-- The emote wheel: pick one of your emotes to play, in the lobby or after a match. T, Y on a controller, or the button at the
-- right edge opens it; with only one emote, that plays at once. The number keys pick, too.
-- Which emote is worn, and so plays by itself when you win, is chosen in the locker.
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Cosmetics = require(ReplicatedStorage:WaitForChild("Shockline").Cosmetics)
local Emotes = require(script.Parent.Emotes)
local Menus = require(script.Parent.Menus)
local Preview = require(script.Parent.Preview)
local Progress = require(script.Parent.Progress)

local player = Players.LocalPlayer

local EmoteWheel = {}

local CARD = Vector2.new(96, 104)
local BESIDE = "friends" -- this menu opens by itself in the lobby, so the wheel can be opened over it, which closes it
local MOST = 8 -- on the wheel at once
local NUMBERS = { "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight" }

local gui = Instance.new("ScreenGui")
gui.Name = "ShocklineEmotes"
gui.ResetOnSpawn = false
gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
gui.DisplayOrder = 8
gui.Parent = player:WaitForChild("PlayerGui")

local opener = Instance.new("TextButton")
opener.Name = "Open"
opener.AnchorPoint = Vector2.new(1, 0.5)
opener.Position = UDim2.new(1, -12, 0.5, 0)
opener.BackgroundColor3 = Menus.NAVY
opener.BackgroundTransparency = 0.3
opener.Font = Enum.Font.GothamBold
opener.TextColor3 = Menus.WHITE
opener.Selectable = false
opener.Visible = false
Menus.round(opener)
opener.Parent = gui

local wheel = Instance.new("Frame")
wheel.Name = "Wheel"
wheel.AnchorPoint = Vector2.new(0.5, 0.5)
wheel.Position = UDim2.fromScale(0.5, 0.5)
wheel.BackgroundTransparency = 1
wheel.Visible = false
wheel.Parent = gui
local scale = Instance.new("UIScale")
scale.Parent = wheel
-- Frees the mouse, which first person otherwise holds in the middle, as in Menus.luau.
local free = Instance.new("TextButton")
free.Name = "FreeMouse"
free.Modal = true
free.Text = ""
free.BackgroundTransparency = 1
free.Size = UDim2.fromOffset(0, 0)
free.Selectable = false
free.Parent = wheel

local mine: { string } = {} -- your emotes, by name

-- Where the server plays them (server Cosmetics.emote).
local function allowed(): boolean
	return player:GetAttribute("Practice") ~= true and (player:GetAttribute("InLobby") == true or workspace:GetAttribute("Phase") == "Results")
end

function EmoteWheel.isOpen(): boolean
	return wheel.Visible
end

local function close()
	if not wheel.Visible then
		return
	end
	wheel.Visible = false
	local selected = GuiService.SelectedObject
	if selected and selected:IsDescendantOf(wheel) then
		GuiService.SelectedObject = nil
	end
	for _, d in wheel:GetChildren() do
		if d ~= free and d ~= scale then
			d:Destroy()
		end
	end
end

local function pick(id: string)
	close()
	Emotes.ask(id)
end

local function open()
	local radius = math.max(110, CARD.Magnitude / 2 / math.sin(math.pi / #mine)) -- far enough out that neighbours don't touch
	local side = 2 * radius + CARD.Y
	wheel.Size = UDim2.fromOffset(side, side)
	scale.Scale = math.min(1, (workspace.CurrentCamera.ViewportSize.Y - 70) / side)
	local first
	for i, id in mine do
		local angle = (i - 1) / #mine * 2 * math.pi -- from the top, clockwise
		local b = Menus.makeButton("emote_" .. i, "", false, function()
			pick(id)
		end)
		b.AnchorPoint = Vector2.new(0.5, 0.5)
		b.Position = UDim2.new(0.5, math.sin(angle) * radius, 0.5, -math.cos(angle) * radius)
		b.Size = UDim2.fromOffset(CARD.X, CARD.Y)
		b.BackgroundColor3 = Menus.NAVY
		b.BackgroundTransparency = 0.1
		local picture = Preview.new(CARD.X - 12, CARD.Y - 32)
		picture.view.Position = UDim2.fromOffset(6, 6)
		picture.view.Active = false
		picture:show(Preview.items({ id }))
		picture.view.Parent = b
		local name = Instance.new("TextLabel")
		name.BackgroundTransparency = 1
		name.Position = UDim2.new(0, 4, 1, -24)
		name.Size = UDim2.new(1, -8, 0, 20)
		name.Font = Enum.Font.GothamBold
		name.TextSize = 12
		name.TextColor3 = Menus.WHITE
		name.Text = Cosmetics.items[id].name
		name.Parent = b
		b.Parent = wheel
		first = first or b
	end
	local shut = Menus.makeButton("close", "Close", false, close)
	shut.AnchorPoint = Vector2.new(0.5, 0.5)
	shut.Position = UDim2.fromScale(0.5, 0.5)
	shut.Size = UDim2.fromOffset(72, 44)
	shut.Parent = wheel
	wheel.Visible = true
	if UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then
		GuiService.SelectedObject = first
	end
end

function EmoteWheel.toggle()
	if wheel.Visible then
		close()
		return
	elseif not allowed() or (Menus.isOpen() and not Menus.isOpen(BESIDE)) then
		return
	end
	Menus.close()
	if #mine == 0 then
		Progress.say("No emotes yet. The shop has some for Bolts.")
	elseif #mine == 1 then
		Emotes.ask(mine[1])
	else
		open()
	end
end

-- Every frame: gone once a match starts or a menu opens.
function EmoteWheel.step()
	local ok = allowed()
	if not ok or Menus.isOpen() then
		close()
	end
	opener.Visible = ok and (not Menus.isOpen() or Menus.isOpen(BESIDE)) and not wheel.Visible and #mine > 0
end

local function placeOpener()
	local using = UserInputService.PreferredInput
	local touch = using == Enum.PreferredInput.Touch
	opener.Size = UDim2.fromOffset(if touch then 76 else 112, if touch then 44 else 32)
	opener.TextSize = if touch then 12 else 14
	opener.Text = "Emotes" .. (if touch then "" elseif using == Enum.PreferredInput.Gamepad then "  (Y)" else "  [T]")
end

function EmoteWheel.start()
	local function owned()
		mine = {}
		for i, id in Cosmetics.choices(player, "emote") or {} do
			if i <= MOST then
				mine[i] = id
			end
		end
	end
	player:GetAttributeChangedSignal("Owned"):Connect(owned)
	owned()
	opener.Activated:Connect(EmoteWheel.toggle)
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(placeOpener)
	placeOpener()
	UserInputService.InputBegan:Connect(function(input: InputObject)
		if not wheel.Visible or UserInputService:GetFocusedTextBox() then
			return
		elseif input.KeyCode == Enum.KeyCode.ButtonB then
			close()
			return
		end
		local n = table.find(NUMBERS, input.KeyCode.Name)
		if n and mine[n] then
			task.defer(pick, mine[n]) -- after Vote.luau has seen that this press was for the wheel
		end
	end)
end

return EmoteWheel
