-- Who is in the match: players joining and leaving at any time, bots filling the empty slots, and fair teams.
local Players = game:GetService("Players")

local Bots = require(script.Parent.Bots)
local Combat = require(script.Parent.Combat)
local Config = require(script.Parent.Config)
local Friends = require(script.Parent.Friends)
local Lobby = require(script.Parent.Lobby)
local Match = require(script.Parent.Match)
local Modes = require(script.Parent.Modes)
local Newcomers = require(script.Parent.Newcomers)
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

-- ---------------------------------------------------------------- friends on one team
-- How many of the people `p` came with are on each side.
local function matesOn(p: Player): { number }
	local n = { 0, 0 }
	for _, q in humans do
		local team = Units.teamIndex(q)
		if team and Friends.together(p, q) then
			n[team] += 1
		end
	end
	return n
end

local function hasRoom(team: number): boolean
	return teamSize(humans, team) < math.ceil(Modes.slots() / 2)
end

-- With your friends if there is room, otherwise wherever there are fewer players.
local function teamFor(p: Player): number
	local mates = matesOn(p)
	local best = if mates[1] > mates[2] then 1 elseif mates[2] > mates[1] then 2 else nil
	return if best and hasRoom(best) then best else smallerTeam()
end

-- Brings friends on opposite sides together: into a free place, or by trading with someone who has no friends over there.
local function gather()
	for _, p in humans do
		local mates = matesOn(p)
		local here = Units.teamIndex(p) :: number
		local there = 3 - here
		if mates[there] <= mates[here] then
			continue
		elseif hasRoom(there) then
			Units.setTeam(p, there)
			continue
		end
		for i = #humans, 1, -1 do
			local q = humans[i]
			if Units.teamIndex(q) == there and matesOn(q)[there] == 0 and not Friends.together(p, q) then
				Units.setTeam(q, here)
				Units.setTeam(p, there)
				break
			end
		end
	end
end

-- Everyone on `p`'s side who came with them, or with someone who did, and so on.
local function groupOf(p: Player): { Player }
	local group = { p }
	local i = 1
	while group[i] do
		for _, q in humans do
			if Units.teamIndex(q) == Units.teamIndex(p) and Friends.together(group[i], q) and not table.find(group, q) then
				table.insert(group, q)
			end
		end
		i += 1
	end
	return group
end

-- While one side has two or more players extra, moves over the group that evens it out best, latest to join first. Friends
-- move together or not at all, so four friends stay a team even if only bots are left to play them.
local function evenOut()
	while true do
		local lead = teamSize(humans, 1) - teamSize(humans, 2)
		local extra = math.abs(lead)
		local big = if lead > 0 then 1 else 2
		local best, bestLeft = nil, extra
		for i = #humans, 1, -1 do
			if extra >= 2 and Units.teamIndex(humans[i]) == big then
				local group = groupOf(humans[i])
				local left = math.abs(extra - 2 * #group)
				if left < bestLeft then
					best, bestLeft = group, left
				end
			end
		end
		if not best then
			return
		end
		for _, p in best do
			Units.setTeam(p, 3 - big)
		end
	end
end

-- Tells each client which friends are on its side (client Round.luau reads With).
local function nameMates()
	for _, p in humans do
		local names = {}
		for _, q in humans do
			if Modes.now.team and Units.teamIndex(q) == Units.teamIndex(p) and Friends.together(p, q) then
				table.insert(names, q.DisplayName)
			end
		end
		p:SetAttribute("With", if #names > 0 then table.concat(names, ", ") else nil)
	end
end

-- ---------------------------------------------------------------- joining and leaving
local joining: { [Player]: boolean } = {}

local function join(p: Player)
	if Units.state[p] or joining[p] then
		return
	end
	joining[p] = true
	Profile.open(p) -- loads while we ask about friends
	Friends.meet(p) -- can take a moment
	joining[p] = nil
	if not p.Parent then
		Friends.left(p)
		return
	end
	Newcomers.join(p, p:GetAttribute("NewPlayer") ~= false)
	if p:GetAttribute("NewPlayer") == nil then -- their data is late: they count as new until it says otherwise
		p:GetAttributeChangedSignal("NewPlayer"):Once(function()
			if p:GetAttribute("NewPlayer") == false then
				Newcomers.join(p, false)
			end
		end)
	end
	if Modes.now.team then
		Units.setTeam(p, teamFor(p))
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
	nameMates()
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
	Friends.left(p)
	Newcomers.left(p)
	fill()
	nameMates()
end

-- As a match starts: everyone gets a side (or none, in free-for-all). Players keep theirs from one team match to the
-- next, unless friends ended up apart or the sides are two apart.
function Roster.newMatch()
	if not Modes.now.team then
		for _, list in { humans, bots } do
			for _, u in list do
				Units.setTeam(u, nil)
			end
		end
		fill()
		nameMates()
		return
	end
	for _, p in humans do
		if not Units.teamIndex(p) then
			Units.setTeam(p, teamFor(p))
		end
	end
	gather()
	evenOut()
	for _, u in bots do
		if not Units.teamIndex(u) then
			Units.setTeam(u, if emberLead() > 0 then 2 else 1)
		end
	end
	fill()
	nameMates()
end

function Roster.start()
	Players.PlayerAdded:Connect(join)
	Players.PlayerRemoving:Connect(leave)
	for _, p in Players:GetPlayers() do
		task.spawn(join, p)
	end
	fill()
end

return Roster
