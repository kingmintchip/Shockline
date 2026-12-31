-- The lobby: a room away from the arena where players wait between matches, in third person, with the last match's
-- scores on one wall and the leaderboards on two more (client Boards.luau draws those).
-- The room is one of three (LobbyRooms), a different one every hour, the same on every server.
-- Requiring this builds it. Bots don't come here; they leave the map until the next match.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Config = require(script.Parent.Config)
local Events = require(script.Parent.Events)
local Match = require(script.Parent.Match)
local Modes = require(script.Parent.Modes)
local Newcomers = require(script.Parent.Newcomers)
local Spawns = require(script.Parent.Spawns)
local Units = require(script.Parent.Units)
local Kit = require(script.Parent.LobbyRooms.Kit)
local S = T.S

local Lobby = {}

local CENTER = Vector3.new(0, 60, 700) * S -- far enough out that neither place can see the other
-- In the order they take turns. The names are for the Lobby setting (Config.luau).
local ROOMS = {
	{ name = "rec", build = require(script.Parent.LobbyRooms.RecRoom) },
	{ name = "orbit", build = require(script.Parent.LobbyRooms.OrbitLounge) },
	{ name = "arcade", build = require(script.Parent.LobbyRooms.CosmicArcade) },
}
local TURN = 3600 -- seconds each
local ROWS = 8 -- places shown on the wall
local PLACES = 8 -- to arrive at: a full server
local places = 0 -- the last one used

local root = Instance.new("Folder")
root.Name = "ShocklineLobby"
root:SetAttribute("Center", CENTER) -- for the practice targets (client Range.luau)

local CREAM = Color3.fromRGB(235, 228, 214)

local gui = Instance.new("SurfaceGui")
gui.Face = Enum.NormalId.Back -- the side that faces the room
gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
gui.PixelsPerStud = 25
gui.LightInfluence = 0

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

-- Which room's turn it is, by its place in ROOMS.
local function turn(): number
	for i, room in ROOMS do
		if room.name == Config.lobby then
			return i
		end
	end
	local now = os.time()
	return (now // TURN + now // 86400) % #ROOMS + 1 -- the day counts too, or 8 o'clock would have the same room every evening
end

local built = 0
local function build()
	local now = turn()
	if now == built then
		return
	end
	built = now
	gui.Parent = nil
	root:ClearAllChildren()
	Kit.begin(root, CENTER)
	gui.Parent = ROOMS[now].build()
	root:SetAttribute("Room", ROOMS[now].name)
end
build()

-- The room changes as a match ends: nobody is in it, and while the scores show there is time for it to reach everyone.
Events.on("finished", function()
	for u in Units.state do
		if Units.isPlayer(u) and u:GetAttribute("InLobby") then
			return -- someone who hasn't landed in the match yet; next time, then
		end
	end
	build()
end)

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
	-- side by side behind the couch, in two rows
	places = places % PLACES + 1
	local spot = Vector3.new((places - (PLACES + 1) / 2) * 1.1, 0, if places % 2 == 0 then 4 else 4.8) * S
	char:WaitForChild("Humanoid")
	Spawns.paint(p, char)
	Spawns.place(char, CENTER + spot, CENTER + Vector3.new(spot.X, 0, -Kit.Z * S)) -- facing the scores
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
