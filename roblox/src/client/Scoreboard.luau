-- The scoreboard: everyone in the match, bots included. It stands in for Roblox's player list, which can't show bots.
-- Hold Tab (or View on a controller), or tap the score in the corner. It opens by itself when a match ends.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")

local T = require(ReplicatedStorage:WaitForChild("Shockline").Tuning)

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local Scoreboard = {}

local WIDTH, ROW = 460, 28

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

-- One line: text on the left, then the points (Hill Hop's seconds on the hill), kills and deaths columns.
local function addRow(i: number, name: string, points: string, kills: string, deaths: string, color: Color3, mine: boolean?)
	local row = Instance.new("Frame")
	row.Position = UDim2.fromOffset(0, (i - 1) * ROW)
	row.Size = UDim2.new(1, 0, 0, ROW - 2)
	row.BackgroundColor3 = Color3.new(1, 1, 1)
	row.BackgroundTransparency = if mine then 0.85 else 1
	row.BorderSizePixel = 0
	row.Parent = rows
	local center = Enum.TextXAlignment.Center
	for _, cell in { { name, 0, 0.55, Enum.TextXAlignment.Left }, { points, 0.55, 0.15, center }, { kills, 0.7, 0.15, center }, { deaths, 0.85, 0.15, center } } do
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = 1
		l.Position = UDim2.new(cell[2], if cell[2] == 0 then 8 else 0, 0, 0)
		l.Size = UDim2.new(cell[3], if cell[2] == 0 then -8 else 0, 1, 0)
		l.Font = Enum.Font.GothamBold
		l.TextSize = 17
		l.TextColor3 = color
		l.TextXAlignment = cell[4]
		l.TextTruncate = Enum.TextTruncate.AtEnd
		l.Text = cell[1]
		l.Parent = row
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
	addRow(n, `{workspace:GetAttribute("Mode") or ""}, first to {workspace:GetAttribute("ScoreLimit") or 0}`, if hill then (if string.find(workspace:GetAttribute("Mode") or "", T.Modes.wire.name, 1, true) then "Core" else "Hill") else "", "Kills", "Deaths", grey)
	local function addUnit(s, place: number)
		n += 1
		addRow(n, `{place}.  {s.name}{if s.bot then "  (bot)" else ""}`, if s.hill then tostring(s.hill) else "", tostring(s.kills), tostring(s.deaths), white, s.id == player.UserId)
	end
	local scores = workspace:GetAttribute("TeamScore")
	if scores then
		local points = string.split(scores, " - ")
		for i, team in T.Teams do
			n += 1
			addRow(n, team.name, if hill then points[i] else "", if hill then "" else points[i], "", team.color)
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
	scale.Scale = math.min(1, (view.Y - 110) / height, (view.X - 20) / WIDTH) -- fit small phones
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
