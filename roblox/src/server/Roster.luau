-- Who is in the match: players joining and leaving at any time, bots filling the empty slots, and fair teams.
local Players = game:GetService("Players")

local Bots = require(script.Parent.Bots)
local Combat = require(script.Parent.Combat)
local Config = require(script.Parent.Config)
local Lobby = require(script.Parent.Lobby)
local Match = require(script.Parent.Match)
local Modes = require(script.Parent.Modes)
local Profile = require(script.Parent.Profile)
local Spawns = require(script.Parent.Spawns)
local Units = require(script.Parent.Units)

local Roster = {}

local humans: { Player } = {} -- in the order they joined
local bots = {} -- number -> bot. The number picks the name, so two bots never share one.

local function botCount(): number
	local n = 0
	for _ in bots do
		n += 1
	end
	return n
end

local function teamSize(list, team: number): number
	local n = 0
	for _, u in list do
		if Units.teamIndex(u) == team then
			n += 1
		end
	end
	return n
end

-- How many more fighters Ember has than Tide.
local function emberLead(): number
	return teamSize(humans, 1) + teamSize(bots, 1) - teamSize(humans, 2) - teamSize(bots, 2)
end

local function addBot()
	local i = 1
	while bots[i] do
		i += 1
	end
	local base = Bots.NAMES[(i - 1) % #Bots.NAMES + 1]
	local name = if i > #Bots.NAMES then `{base} {(i - 1) // #Bots.NAMES + 1}` else base
	local team = if Modes.now.team then (if emberLead() > 0 then 2 else 1) else nil
	local u = { IsBot = true, DisplayName = name, Name = name, UserId = -i, Character = nil, TeamIndex = team }
	bots[i] = u
	Units.add(u)
	Bots.add(u, base)
	task.spawn(Spawns.spawn, u)
end

-- Takes out the bot that will be missed least: from `team` if it has one, then the fewest kills.
local function removeBot(team: number?)
	local worst, worstScore = nil, math.huge
	for i, u in bots do
		local score = Units.state[u].kills + (if team and u.TeamIndex ~= team then 1000 else 0)
		if score < worstScore then
			worst, worstScore = i, score
		end
	end
	if worst then
		local u = bots[worst]
		bots[worst] = nil
		Units.removeCharacter(u)
		Units.remove(u)
		Bots.remove(u)
	end
end

-- Brings the number of bots, and the teams, back in line with who is here.
local function fill()
	local want = math.clamp(Modes.slots() - #humans, 0, Config.maxBots)
	while botCount() > want do
		removeBot(if not Modes.now.team then nil elseif emberLead() >= 0 then 1 else 2)
	end
	while botCount() < want do
		addBot()
	end
	-- Uneven teams: a bot leaves the bigger side and another joins the smaller one.
	while Modes.now.team do
		local lead = emberLead()
		local big = if lead > 0 then 1 else 2
		if math.abs(lead) < 2 or teamSize(bots, big) == 0 then
			break
		end
		removeBot(big)
		addBot()
	end
	Units.syncBoard()
end

local function smallerTeam(): number
	return if teamSize(humans, 1) > teamSize(humans, 2) then 2 else 1
end

local function join(p: Player)
	if Units.state[p] then
		return
	end
	Profile.open(p)
	if Modes.now.team then
		Units.setTeam(p, smallerTeam())
	end
	Units.add(p)
	Units.addLeaderstats(p)
	table.insert(humans, p)
	p.CharacterAdded:Connect(function(char)
		local hum = char:WaitForChild("Humanoid") :: Humanoid
		hum.Died:Connect(function()
			local st = Units.state[p]
			if st and st.alive then
				Combat.kill(p, nil, "Fell") -- fell out of the world or reset
			elseif st and p:GetAttribute("InLobby") then
				Lobby.died(p)
			end
		end)
	end)
	fill()
	if Match.over then
		task.spawn(Lobby.send, p)
	else
		task.spawn(Spawns.spawn, p) -- straight into the match
	end
end

local function leave(p: Player)
	Profile.close(p) -- first, while the score is still there
	local i = table.find(humans, p)
	if i then
		table.remove(humans, i)
	end
	Units.remove(p)
	Bots.remove(p)
	fill()
end

-- As a match starts: everyone gets a side (or none, in free-for-all). Players keep theirs from one team match to the
-- next, unless others leaving put the sides two apart; then whoever joined last switches.
function Roster.newMatch()
	if not Modes.now.team then
		for _, list in { humans, bots } do
			for _, u in list do
				Units.setTeam(u, nil)
			end
		end
		fill()
		return
	end
	for _, p in humans do
		if not Units.teamIndex(p) then
			Units.setTeam(p, smallerTeam())
		end
	end
	while math.abs(teamSize(humans, 1) - teamSize(humans, 2)) >= 2 do
		local small = smallerTeam()
		for i = #humans, 1, -1 do
			if Units.teamIndex(humans[i]) ~= small then
				Units.setTeam(humans[i], small)
				break
			end
		end
	end
	for _, u in bots do
		if not Units.teamIndex(u) then
			Units.setTeam(u, if emberLead() > 0 then 2 else 1)
		end
	end
	fill()
end

function Roster.start()
	Players.PlayerAdded:Connect(join)
	Players.PlayerRemoving:Connect(leave)
	for _, p in Players:GetPlayers() do
		join(p)
	end
	fill()
end

return Roster
