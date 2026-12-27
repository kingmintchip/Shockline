-- The vote for the next match (server Vote.luau): three cards along the bottom of the screen in the lobby.
-- Click or tap one, press 1, 2 or 3, or use left, up and right on a controller's D-pad.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Remotes = ReplicatedStorage:WaitForChild("Shockline"):WaitForChild("Remotes")

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local Vote = {}

local CARDS, WIDTH, HEIGHT, GAP = 3, 220, 132, 14
local NAVY, CYAN, WHITE = Color3.fromRGB(20, 24, 40), Color3.fromRGB(120, 240, 255), Color3.new(1, 1, 1)
local KEYS = {
	[Enum.KeyCode.One] = 1, [Enum.KeyCode.Two] = 2, [Enum.KeyCode.Three] = 3,
	[Enum.KeyCode.DPadLeft] = 1, [Enum.KeyCode.DPadUp] = 2, [Enum.KeyCode.DPadRight] = 3,
}

local mine: number? = nil -- your vote
local state = nil -- what the server last said, or nil when there is no vote

local gui = Instance.new("ScreenGui")
gui.Name = "ShocklineVote"
gui.ResetOnSpawn = false
gui.Enabled = false
gui.DisplayOrder = 4
gui.Parent = player:WaitForChild("PlayerGui")

local panel = Instance.new("Frame")
panel.AnchorPoint = Vector2.new(0.5, 1)
panel.Position = UDim2.new(0.5, 0, 1, -24)
panel.Size = UDim2.fromOffset(CARDS * WIDTH + (CARDS - 1) * GAP, HEIGHT + 34)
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

local function send(i: number)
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
	b.Position = UDim2.fromOffset((i - 1) * (WIDTH + GAP), 34)
	b.Size = UDim2.fromOffset(WIDTH, HEIGHT)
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
		s.Position = UDim2.new((k - 1) / 3, if k == 1 then 10 else 0, 0, 12)
		s.Size = UDim2.new(1 / 3, if k == 2 then 0 else -10, 0, 26)
		s.Parent = b
		stripes[k] = s
	end
	b.Activated:Connect(function()
		send(i)
	end)
	cards[i] = { button = b, edge = edge, stripes = stripes, mode = modeLabel(b), map = label(b, 70, 22, 16), votes = label(b, 98, 22, 16) }
end

function Vote.draw()
	gui.Enabled = state ~= nil and player:GetAttribute("InLobby") == true and player:GetAttribute("Practice") ~= true
	if not state then
		return
	end
	local picked = state.picked
	heading.Text = if picked then `Next: {state.choices[picked].mode} on {state.choices[picked].title}` else "Vote for the next match"
	for i, card in cards do
		local c = state.choices[i]
		card.button.Visible = c ~= nil
		if not c then
			continue -- the owner of a private server has picked: one card
		end
		card.mode.Text = c.mode
		card.map.Text = c.title
		local n = state.counts[i]
		card.votes.Text = if state.host then `{state.host}'s pick` else `[{i}]   {n} {if n == 1 then "vote" else "votes"}`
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
	local size = panel.Size
	scale.Scale = math.min(1, (camera.ViewportSize.X - 24) / size.X.Offset, camera.ViewportSize.Y * 0.4 / size.Y.Offset) -- fit phones
end

local function onVote()
	local json = workspace:GetAttribute("Vote")
	local ok, new = pcall(function()
		return HttpService:JSONDecode(json)
	end)
	new = if json and ok then new else nil
	if new == nil or state == nil or new.picked then
		mine = nil -- a new vote
	end
	state = new
	Vote.draw()
end

function Vote.start()
	workspace:GetAttributeChangedSignal("Vote"):Connect(onVote)
	player:GetAttributeChangedSignal("InLobby"):Connect(Vote.draw)
	player:GetAttributeChangedSignal("Practice"):Connect(Vote.draw)
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		local i = KEYS[input.KeyCode]
		if i and gui.Enabled and not processed then
			send(i)
		end
	end)
	onVote()
end

return Vote
