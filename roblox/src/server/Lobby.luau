-- The lobby: a room away from the arena where players wait between matches, in third person, with the last match's
-- scores on one wall and the leaderboards on two more (client Boards.luau draws those). Requiring this builds it. Bots don't come here; they leave the map until the next match.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Match = require(script.Parent.Match)
local Modes = require(script.Parent.Modes)
local Newcomers = require(script.Parent.Newcomers)
local Spawns = require(script.Parent.Spawns)
local Units = require(script.Parent.Units)
local S = T.S

local Lobby = {}

local CENTER = Vector3.new(0, 60, 700) * S -- far enough out that neither place can see the other
local HALF_X, HALF_Z = 11 * S, 8 * S
local WALL = 5 * S
local ROWS = 8 -- places shown on the wall

local root = Instance.new("Folder")
root.Name = "ShocklineLobby"
root:SetAttribute("Center", CENTER) -- for the practice targets (client Range.luau)

local function block(size: Vector3, offset: Vector3, color: Color3, neon: boolean?, name: string?): Part
	local p = Instance.new("Part")
	p.Name = name or "Part"
	p.Anchored = true
	p.Size = size
	p.CFrame = CFrame.new(CENTER + offset)
	p.Color = color
	p.Material = if neon then Enum.Material.Neon else Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.Parent = root
	return p
end

local NAVY, CREAM = Color3.fromRGB(28, 32, 58), Color3.fromRGB(235, 228, 214)
local EMBER, TIDE = T.Teams[1].color, T.Teams[2].color
block(Vector3.new(HALF_X * 2, 2, HALF_Z * 2), Vector3.new(0, -1, 0), CREAM)
block(Vector3.new(HALF_X, 0.2, HALF_Z), Vector3.new(0, 0.1, 0), NAVY)
local screen = block(Vector3.new(HALF_X * 2, WALL, 1), Vector3.new(0, WALL / 2, -HALF_Z - 0.5), NAVY)
block(Vector3.new(HALF_X * 2, WALL, 1), Vector3.new(0, WALL / 2, HALF_Z + 0.5), NAVY)
block(Vector3.new(1, WALL, HALF_Z * 2), Vector3.new(-HALF_X - 0.5, WALL / 2, 0), EMBER, false, "WeekWall")
block(Vector3.new(1, WALL, HALF_Z * 2), Vector3.new(HALF_X + 0.5, WALL / 2, 0), TIDE, false, "AllTimeWall")
block(Vector3.new(HALF_X * 2, 0.4, 0.4), Vector3.new(0, 0.4, -HALF_Z + 0.2), EMBER, true)
block(Vector3.new(HALF_X * 2, 0.4, 0.4), Vector3.new(0, 0.4, HALF_Z - 0.2), TIDE, true)
-- An unseen lid, so nobody jumps out.
block(Vector3.new(HALF_X * 2, 1, HALF_Z * 2), Vector3.new(0, WALL + 0.5, 0), CREAM).Transparency = 1

local gui = Instance.new("SurfaceGui")
gui.Face = Enum.NormalId.Back -- the side that faces the room
gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
gui.PixelsPerStud = 25
gui.Parent = screen

local function line(y: number, height: number, color: Color3): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Position = UDim2.fromScale(0.1, y)
	l.Size = UDim2.fromScale(0.8, height)
	l.Font = Enum.Font.GothamBold
	l.TextScaled = true
	l.TextColor3 = color
	l.Text = ""
	l.Parent = gui
	return l
end

local title = line(0.06, 0.18, T.Teams[1].color)
title.Text = "SHOCKLINE"
local rows = {}
for i = 1, ROWS do
	rows[i] = line(0.27 + (i - 1) * 0.08, 0.065, CREAM)
end
root.Parent = workspace

local function showScores()
	title.Text = workspace:GetAttribute("Result") or "SHOCKLINE"
	title.TextColor3 = if Modes.now.team and title.Text == T.Teams[2].name .. " wins" then T.Teams[2].color else T.Teams[1].color
	local top = Units.standings()
	for i, row in rows do
		local s = top[i]
		local hill = if Modes.isTimed() and s then `{s.hill} s {if Modes.now.points == "wire" then "with the core" else "on the hill"}   ` else ""
		row.Text = if s then `{i}.  {s.unit.DisplayName}   {hill}{s.kills} / {s.deaths}` else ""
	end
end

-- Puts a player in the lobby.
function Lobby.send(p: Player)
	local st = Units.state[p]
	if not st or not p.Parent then
		return
	end
	st.alive = false -- nothing can hurt, heal or score you here
	p:SetAttribute("Practice", Newcomers.isFirstLife(p)) -- shoot targets while you wait
	p:SetAttribute("InLobby", true)
	if p.Character then
		Units.byChar[p.Character] = nil
	end
	p:LoadCharacter()
	local char = p.Character
	if not char or not p:GetAttribute("InLobby") then
		return -- left, or the match started while the character loaded
	end
	local spot = Vector3.new((math.random() - 0.5) * HALF_X, 0, (math.random() * 0.5 + 0.1) * HALF_Z)
	char:WaitForChild("Humanoid")
	Spawns.paint(p, char)
	Spawns.place(char, CENTER + spot, CENTER - Vector3.new(0, 0, HALF_Z)) -- facing the scores
end

-- The match is over and the scores have been seen: players to the lobby, bots off the map.
function Lobby.open()
	showScores()
	for u, st in Units.state do
		if Units.isPlayer(u) then
			if not u:GetAttribute("InLobby") then
				task.spawn(Lobby.send, u)
			end
		else
			st.alive = false
			Units.removeCharacter(u)
		end
	end
end

-- Someone who resets in the lobby comes straight back to it.
function Lobby.died(p: Player)
	task.delay(1, function()
		if p.Parent and p:GetAttribute("InLobby") and Match.over then
			Lobby.send(p)
		end
	end)
end

return Lobby
