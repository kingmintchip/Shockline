-- Match flow. A server goes round these phases forever, and nobody has to rejoin:
--   Playing   the match, until someone reaches the score limit or the clock runs out
--   Results   everyone holds still while the final scores show
--   Lobby     players wait together in the lobby room, then the next match starts
-- Clients follow along through workspace attributes: Phase, TimeLeft (in this phase), Result, WinnerId, Mode, ScoreLimit,
-- TeamScore and Board.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Config = require(script.Parent.Config)
local Units = require(script.Parent.Units)

local Match = {}

Match.phase = "Playing"
Match.over = false -- true whenever the phase isn't Playing: no shooting, damage, scoring or respawns
-- Called as the lobby opens and as a new match begins. Main sets them (those modules need Match, so Match can't require them).
Match.onLobby = function() end
Match.onNewMatch = function() end

local teamScore = { 0, 0 }
local phaseEnds = 0
local lastClock = -1

local function showTeamScore()
	if Config.teamMode then
		workspace:SetAttribute("TeamScore", `{teamScore[1]} - {teamScore[2]}`)
	end
end

local function setPhase(phase: string, seconds: number)
	Match.phase = phase
	Match.over = phase ~= "Playing"
	phaseEnds = os.clock() + seconds
	lastClock = seconds
	workspace:SetAttribute("TimeLeft", seconds)
	workspace:SetAttribute("Phase", phase)
end

workspace:SetAttribute("Mode", if Config.teamMode then "Team Slayer" else "Free-for-all")
workspace:SetAttribute("ScoreLimit", if Config.teamMode then T.teamScoreLimit else T.scoreLimit)
showTeamScore()
setPhase("Playing", T.timeLimit)

-- Ends the match. `winner` is the winning unit in free-for-all.
local function finish(text: string, winner)
	workspace:SetAttribute("Result", text)
	workspace:SetAttribute("WinnerId", if winner then winner.UserId else nil)
	setPhase("Results", Config.resultsTime)
end

local function startMatch()
	teamScore = { 0, 0 }
	showTeamScore()
	for _, st in Units.state do
		st.kills, st.deaths = 0, 0
	end
	for u in Units.state do
		Units.syncStats(u)
	end
	setPhase("Playing", T.timeLimit)
	Match.onNewMatch()
end

local function timeUp()
	if Config.teamMode then
		finish(if teamScore[1] == teamScore[2] then "Draw" elseif teamScore[1] > teamScore[2] then "Ember wins" else "Tide wins")
		return
	end
	local top = Units.standings()
	local first, second = top[1], top[2]
	if not first or (second and first.kills == second.kills and first.deaths == second.deaths) then
		finish("Draw")
	else
		finish(first.unit.DisplayName .. " wins", first.unit)
	end
end

-- Credits a kill to `killer` (and their team).
function Match.addKill(killer)
	Units.state[killer].kills += 1
	Units.syncStats(killer)
	local ti = Units.teamIndex(killer)
	if ti then
		teamScore[ti] += 1
		showTeamScore()
	end
end

-- Ends the match if `killer` or their team has reached the score limit.
function Match.checkWin(killer)
	if Match.over then
		return
	end
	local limit = workspace:GetAttribute("ScoreLimit")
	local ti = Units.teamIndex(killer)
	if ti and teamScore[ti] >= limit then
		finish(T.Teams[ti].name .. " wins")
	elseif not ti and Units.state[killer].kills >= limit then
		finish(killer.DisplayName .. " wins", killer)
	end
end

-- Every frame: the clock, and the next phase when it runs out.
function Match.step(now: number)
	local left = math.max(0, math.ceil(phaseEnds - now))
	if left ~= lastClock then
		lastClock = left
		workspace:SetAttribute("TimeLeft", left)
	end
	if now < phaseEnds then
		return
	end
	if Match.phase == "Playing" then
		timeUp()
	elseif Match.phase == "Results" then
		setPhase("Lobby", Config.lobbyTime)
		Match.onLobby()
	else
		startMatch()
	end
end

return Match
