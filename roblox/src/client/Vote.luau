-- The vote for the next match (server Vote.luau): three cards along the bottom of the screen in the lobby. On a touch
-- screen they are a short list, between the thumbstick and the jump button, which folds up to your pick once you have voted.
-- Tap that to see all three again.
-- Click or tap one, press 1, 2 or 3, or use left, up and right on a controller's D-pad.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Remotes = ReplicatedStorage:WaitForChild("Shockline"):WaitForChild("Remotes")

local EmoteWheel = require(script.Parent.EmoteWheel)
local Touch = require(script.Parent.Touch)

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local Vote = {}

local CARDS, WIDTH, HEIGHT, GAP = 3, 220, 132, 14
local ROW, ROW_GAP, ROW_WIDTH = 46, 5, 320 -- on a touch screen
local NAVY, CYAN, WHITE = Color3.fromRGB(20, 24, 40), Color3.fromRGB(120, 240, 255), Color3.new(1, 1, 1)
local KEYS = {
	[Enum.KeyCode.One] = 1, [Enum.KeyCode.Two] = 2, [Enum.KeyCode.Three] = 3,
	[Enum.KeyCode.DPadLeft] = 1, [Enum.KeyCode.DPadUp] = 2, [Enum.KeyCode.DPadRight] = 3,
}

local mine: number? = nil -- your vote
local unfolded = false -- on touch: showing all three again after a vote
local state = nil -- what the server last said, or nil when there is no vote

local gui = Instance.new("ScreenGui")
gui.Name = "ShocklineVote"
gui.ResetOnSpawn = false
gui.Enabled = false
gui.DisplayOrder = 4
gui.Parent = player:WaitForChild("PlayerGui")

local panel = Instance.new("Frame")
panel.AnchorPoint = Vector2.new(0.5, 1)
panel.BackgroundTransparency = 1
panel.Parent = gui
local scale = Instance.new("UIScale")
scale.Parent = panel

local function label(parent: Instance, y: number, height: number, size: number): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Position = UDim2.fromOffset(10, y)
	l.Size = UDim2.new(1, -20, 0, height)
	l.Font = Enum.Font.GothamBold
	l.TextSize = size
	l.TextColor3 = WHITE
	l.TextTruncate = Enum.TextTruncate.AtEnd
	l.Parent = parent
	return l
end

-- Party modes have long names, which shrink to fit on two lines.
local function modeLabel(parent: Instance): TextLabel
	local l = label(parent, 40, 32, 20)
	l.TextWrapped = true
	l.TextScaled = true
	local limit = Instance.new("UITextSizeConstraint")
	limit.MaxTextSize = 20
	limit.Parent = l
	return l
end

local heading = label(panel, 0, 28, 22)
heading.TextStrokeTransparency = 0.5

local function isTouch(): boolean
	return UserInputService.PreferredInput == Enum.PreferredInput.Touch
end

-- On touch, the only card worth showing: the one that won, or your vote. nil for all of them.
local function only(): number?
	return if not isTouch() then nil elseif state.picked then state.picked elseif unfolded then nil else mine
end

local function send(i: number)
	if state and not state.picked and isTouch() and mine then
		unfolded = not unfolded -- a tap on your pick opens the list, and any tap in the list closes it
		if mine == i then
			Vote.draw()
		end
	end
	if state and not state.picked and mine ~= i then
		mine = i
		Remotes.Vote:FireServer(i)
		Vote.draw()
	end
end

local cards = {}
for i = 1, CARDS do
	local b = Instance.new("TextButton")
	b.Name = "Choice" .. i
	b.BackgroundColor3 = NAVY
	b.BackgroundTransparency = 0.1
	b.AutoButtonColor = true
	b.Text = ""
	b.Selectable = false -- the D-pad votes directly, so the stick stays free for walking about
	b.Parent = panel
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = b
	local edge = Instance.new("UIStroke")
	edge.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	edge.Color = CYAN
	edge.Parent = b
	-- three stripes in the map's own colours
	local stripes = {}
	for k = 1, 3 do
		local s = Instance.new("Frame")
		s.BorderSizePixel = 0
		s.Parent = b
		stripes[k] = s
	end
	b.Activated:Connect(function()
		send(i)
	end)
	cards[i] = { button = b, edge = edge, stripes = stripes, mode = modeLabel(b), map = label(b, 70, 22, 16), votes = label(b, 98, 22, 16) }
end

local function put(g: GuiObject, x: number, y: number, w: number, h: number)
	g.Position, g.Size = UDim2.fromOffset(x, y), UDim2.fromOffset(w, h)
end

local function layCards()
	local w, h = CARDS * WIDTH + (CARDS - 1) * GAP, HEIGHT + 34
	heading.TextSize = 22
	panel.Position, panel.Size = UDim2.new(0.5, 0, 1, -24), UDim2.fromOffset(w, h)
	scale.Scale = math.min(1, (camera.ViewportSize.X - 24) / w, camera.ViewportSize.Y * 0.4 / h) -- fit small windows
	for i, card in cards do
		put(card.button, (i - 1) * (WIDTH + GAP), 34, WIDTH, HEIGHT)
		for k, s in card.stripes do
			put(s, 10 + (k - 1) * (WIDTH - 20) / 3, 12, (WIDTH - 20) / 3, 26)
		end
		put(card.mode, 10, 40, WIDTH - 20, 32)
		put(card.map, 10, 70, WIDTH - 20, 22)
		put(card.votes, 10, 98, WIDTH - 20, 22)
		card.map.TextSize, card.votes.TextSize = 16, 16
		card.votes.TextXAlignment = Enum.TextXAlignment.Center
	end
end

local function layList()
	local left, right = Touch.gap()
	local w = math.min(ROW_WIDTH, right - left - 20)
	heading.TextSize = 16
	panel.Position = UDim2.new(0, (left + right) / 2, 1, -8)
	local one = only()
	panel.Size = UDim2.fromOffset(w, 28 + (if one then 1 else CARDS) * (ROW + ROW_GAP))
	scale.Scale = 1
	for i, card in cards do
		put(card.button, 0, 30 + (if one then 0 else i - 1) * (ROW + ROW_GAP), w, ROW)
		for k, s in card.stripes do
			put(s, 10 + (k - 1) * 8, 9, 8, ROW - 18)
		end
		put(card.mode, 42, 3, w - 112, 26) -- room for two lines you can still read: party modes have long names
		put(card.map, 42, 29, w - 112, 14)
		card.map.TextSize = 13
		put(card.votes, w - 68, 12, 58, 22)
		card.votes.TextSize = 14
		card.votes.TextXAlignment = Enum.TextXAlignment.Right
	end
end

function Vote.draw()
	gui.Enabled = state ~= nil and player:GetAttribute("InLobby") == true and player:GetAttribute("Practice") ~= true
	if not state then
		return
	end
	local touch, one = isTouch(), only()
	if touch then
		layList()
	else
		layCards()
	end
	local picked = state.picked
	heading.Text = if picked then `Next: {state.choices[picked].mode} on {state.choices[picked].title}` elseif one then "Your vote. Tap to change it" else "Vote for the next match"
	for i, card in cards do
		local c = state.choices[i]
		card.button.Visible = c ~= nil and (one == nil or one == i)
		if not c then
			continue -- the owner of a private server has picked: one card
		end
		card.mode.Text = c.mode
		card.map.Text = c.title
		local n = state.counts[i]
		local votes = `{n} {if n == 1 then "vote" else "votes"}`
		card.votes.Text = if state.host then `{state.host}'s pick` elseif touch then votes else `[{i}]   {votes}`
		for k, s in card.stripes do
			local rgb = c.colors[k]
			s.BackgroundColor3 = Color3.fromRGB(rgb // 65536, rgb // 256 % 256, rgb % 256)
		end
		local on = if picked then picked == i else mine == i
		card.edge.Thickness = if on then 4 else 1
		card.edge.Transparency = if on then 0 else 0.6
		card.votes.TextColor3 = if on then CYAN else WHITE
		card.button.BackgroundTransparency = if picked and not on then 0.6 else 0.1
	end
end

local function onVote()
	local json = workspace:GetAttribute("Vote")
	local ok, new = pcall(function()
		return HttpService:JSONDecode(json)
	end)
	new = if json and ok then new else nil
	if new == nil or state == nil or new.picked then
		mine, unfolded = nil, false -- a new vote
	end
	state = new
	Vote.draw()
end

function Vote.start()
	workspace:GetAttributeChangedSignal("Vote"):Connect(onVote)
	player:GetAttributeChangedSignal("InLobby"):Connect(Vote.draw)
	player:GetAttributeChangedSignal("Practice"):Connect(Vote.draw)
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(Vote.draw)
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(Vote.draw)
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		local i = KEYS[input.KeyCode]
		if i and gui.Enabled and not processed and not EmoteWheel.isOpen() then -- the wheel uses the same keys
			send(i)
		end
	end)
	onVote()
end

return Vote
