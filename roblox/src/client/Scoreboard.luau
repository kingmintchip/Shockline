-- The scoreboard: everyone in the match, bots included, with each player's win streak and wins of all time. It stands in for Roblox's player list, which can't show bots.
-- Hold Tab (or View on a controller), or tap the score in the corner. It opens by itself when a match ends.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")

local T = require(ReplicatedStorage:WaitForChild("Shockline").Tuning)

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local Scoreboard = {}

local WIDTH, ROW = 600, 28
local COLUMNS = { 0.42, 0.11, 0.11, 0.12, 0.12, 0.12 } -- how much of the width each gets

-- For the final scores on touch: kept free above for who won and the menu buttons, and below for messages (Progress.luau).
local TOP, BOTTOM = 54, 36

local held, tapped, pinned = false, false, false

local gui = Instance.new("ScreenGui")
gui.Name = "ShocklineScoreboard"
gui.ResetOnSpawn = false
gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
gui.DisplayOrder = 5
gui.Parent = player:WaitForChild("PlayerGui")

local panel = Instance.new("Frame")
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.Position = UDim2.fromScale(0.5, 0.5)
panel.BackgroundColor3 = Color3.fromRGB(20, 24, 40)
panel.BackgroundTransparency = 0.2
panel.BorderSizePixel = 0
panel.Visible = false
panel.Parent = gui
local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 10)
corner.Parent = panel
local scale = Instance.new("UIScale")
scale.Parent = panel

local rows = Instance.new("Frame")
rows.BackgroundTransparency = 1
rows.Position = UDim2.fromOffset(12, 10)
rows.Size = UDim2.new(1, -24, 1, -20)
rows.Parent = panel

-- One line: a name on the left, then the points (Hill Hop's seconds on the hill), kills, deaths, win streak and wins.
local function addRow(i: number, cells: { string }, color: Color3, mine: boolean?)
	local row = Instance.new("Frame")
	row.Position = UDim2.fromOffset(0, (i - 1) * ROW)
	row.Size = UDim2.new(1, 0, 0, ROW - 2)
	row.BackgroundColor3 = Color3.new(1, 1, 1)
	row.BackgroundTransparency = if mine then 0.85 else 1
	row.BorderSizePixel = 0
	row.Parent = rows
	local x = 0
	for c, words in cells do
		local inset = if c == 1 then 8 else 0
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = 1
		l.Position = UDim2.new(x, inset, 0, 0)
		l.Size = UDim2.new(COLUMNS[c], -inset, 1, 0)
		l.Font = Enum.Font.GothamBold
		l.TextSize = 17
		l.TextColor3 = color
		l.TextXAlignment = if c == 1 then Enum.TextXAlignment.Left else Enum.TextXAlignment.Center
		l.TextTruncate = Enum.TextTruncate.AtEnd
		l.Text = words
		l.Parent = row
		x += COLUMNS[c]
	end
end

local function draw()
	if not panel.Visible then
		return
	end
	rows:ClearAllChildren()
	local ok, board = pcall(function()
		return HttpService:JSONDecode(workspace:GetAttribute("Board") or "[]")
	end)
	if not ok then
		return
	end
	local grey, white = Color3.fromRGB(170, 176, 200), Color3.new(1, 1, 1)
	local n = 1
	local hill = board[1] ~= nil and board[1].hill ~= nil
	local mode = workspace:GetAttribute("Mode") or ""
	local points = if not hill then "" elseif string.find(mode, T.Modes.wire.name, 1, true) then "Core" else "Hill"
	addRow(n, { `{mode}, first to {workspace:GetAttribute("ScoreLimit") or 0}`, points, "Kills", "Deaths", "Streak", "Wins" }, grey)
	local function addUnit(s, place: number)
		n += 1
		addRow(n, {
			`{place}.  {if s.crown then "👑 " else ""}{s.name}{if s.id == player:GetAttribute("Rival") then "  (rival)" elseif s.bot then "  (bot)" else ""}`, if s.hill then tostring(s.hill) else "", tostring(s.kills), tostring(s.deaths),
			if s.streak then tostring(s.streak) else "", if s.wins then tostring(s.wins) else "",
		}, white, s.id == player.UserId)
	end
	local scores = workspace:GetAttribute("TeamScore")
	if scores then
		local totals = string.split(scores, " - ")
		for i, team in T.Teams do
			n += 1
			addRow(n, { team.name, if hill then totals[i] else "", if hill then "" else totals[i] }, team.color)
			local place = 0
			for _, s in board do
				if s.team == i then
					place += 1
					addUnit(s, place)
				end
			end
		end
	else
		for i, s in board do
			addUnit(s, i)
		end
	end
	local height = n * ROW + 20
	panel.Size = UDim2.fromOffset(WIDTH, height)
	local view = camera.ViewportSize
	local final = pinned and UserInputService.PreferredInput == Enum.PreferredInput.Touch
	local room = if final then gui.AbsoluteSize.Y - TOP - BOTTOM else view.Y - 110
	scale.Scale = math.min(1, room / height, (view.X - 20) / WIDTH) -- fit small phones
	panel.Position = UDim2.new(0.5, 0, 0.5, if final then (TOP - BOTTOM) / 2 else 0)
end

local function refresh()
	panel.Visible = held or tapped or pinned
	draw()
end

-- While Tab is down.
function Scoreboard.setHeld(on: boolean)
	held = on
	refresh()
end

-- Kept open, for the final scores.
function Scoreboard.setPinned(on: boolean)
	pinned = on
	tapped = false
	refresh()
end

function Scoreboard.start()
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false) -- it would sit on the score; our bars show health
	-- A clear button over the score in the corner (Hud's scoreText), for touch.
	local tap = Instance.new("TextButton")
	tap.AnchorPoint = Vector2.new(1, 0)
	tap.Position = UDim2.new(1, -24, 0, 4)
	tap.Size = UDim2.fromOffset(170, 44)
	tap.BackgroundTransparency = 1
	tap.Text = ""
	tap.Selectable = false
	tap.Parent = gui
	tap.Activated:Connect(function()
		tapped = not tapped
		refresh()
	end)
	for _, name in { "Board", "TeamScore", "Mode", "ScoreLimit" } do
		workspace:GetAttributeChangedSignal(name):Connect(draw)
	end
end

return Scoreboard
