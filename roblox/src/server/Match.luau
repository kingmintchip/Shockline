-- Match flow. A server goes round these phases forever, and nobody has to rejoin:
--   Playing   the match, until someone reaches the score limit or the clock runs out
--   Results   everyone holds still while the final scores show
--   Lobby     players wait together in the lobby room, then the next match starts
-- Clients follow along through workspace attributes: Phase, TimeLeft (in this phase), Result, WinnerId, TeamScore, Board, and
-- Mode, Goal and ScoreLimit (Modes.luau).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Config = require(script.Parent.Config)
local Modes = require(script.Parent.Modes)
local Units = require(script.Parent.Units)

local Match = {}

Match.phase = "Playing"
Match.began = 0 -- when this match started, by os.clock
Match.over = false -- true whenever the phase isn't Playing: no shooting, damage, scoring or respawns
Match.nextMode = nil :: string? -- what the players voted for; nil plays the same mode again
-- Called as the lobby opens and as a new match begins. Main sets them (those modules need Match, so Match can't require them).
Match.onLobby = function() end
Match.onNewMatch = function() end
-- Called as a match ends, with the winning unit, the winning team's number, or nil for a draw (server Career.luau).
Match.onSkip = function() end -- a match was cut short, with no winner (server Career.luau)
Match.onFinish = function(_winner) end

local teamScore = { 0, 0 }
local phaseEnds = 0
local lastClock = -1

-- "12 - 9", Ember's first; no TeamScore attribute at all in free-for-all.
local function showTeamScore()
	workspace:SetAttribute("TeamScore", if Modes.now.team then `{math.floor(teamScore[1])} - {math.floor(teamScore[2])}` else nil)
end

local function setPhase(phase: string, seconds: number)
	Match.phase = phase
	Match.over = phase ~= "Playing"
	phaseEnds = os.clock() + seconds
	if phase == "Playing" then
		Match.began = os.clock()
	end
	lastClock = seconds
	workspace:SetAttribute("TimeLeft", seconds)
	workspace:SetAttribute("Phase", phase)
end

showTeamScore()
setPhase("Playing", T.timeLimit)

-- Ends the match. `winner` is the winning unit in free-for-all, or the winning team's number.
local function finish(text: string, winner)
	workspace:SetAttribute("Result", text)
	workspace:SetAttribute("WinnerId", if type(winner) ~= "number" and winner then winner.UserId else nil)
	Units.syncBoard()
	setPhase("Results", Config.resultsTime)
	Match.onFinish(winner)
end

local function startMatch()
	if Match.nextMode then
		Modes.set(Match.nextMode)
		Match.nextMode = nil
	end
	teamScore = { 0, 0 }
	showTeamScore()
	for _, st in Units.state do
		st.kills, st.deaths, st.hill = 0, 0, 0
	end
	for u in Units.state do
		Units.syncStats(u)
	end
	setPhase("Playing", T.timeLimit)
	Match.onNewMatch()
end

local function timeUp()
	if Modes.now.team then
		local ember, tide = math.floor(teamScore[1]), math.floor(teamScore[2])
		finish(if ember == tide then "Draw" elseif ember > tide then "Ember wins" else "Tide wins",
			if ember == tide then nil elseif ember > tide then 1 else 2)
		return
	end
	local top = Units.standings()
	local first, second = top[1], top[2]
	if not first or (second and first.hill == second.hill and first.kills == second.kills and first.deaths == second.deaths) then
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
	if ti and Modes.now.points == "kills" then
		teamScore[ti] += 1
		showTeamScore()
	end
end

-- Gives the team of `holder` `seconds` for holding the hill or the core, and ends the match if that wins it. In free-for-all
-- what counts is the holder's own time, which is added up already.
function Match.addHillTime(holder, seconds: number)
	if Match.over then
		return
	end
	local team = Units.teamIndex(holder)
	if not team then
		if Units.state[holder].hill >= Modes.now.limit then
			finish(holder.DisplayName .. " wins", holder)
		end
		return
	end
	teamScore[team] += seconds
	showTeamScore()
	if teamScore[team] >= Modes.now.limit then
		finish(T.Teams[team].name .. " wins", team)
	end
end

-- Is this unit losing: their team is behind, or in free-for-all someone has more kills, or more time on the hill?
function Match.trails(u): boolean
	local ti = Units.teamIndex(u)
	if ti then
		return teamScore[ti] < teamScore[3 - ti]
	end
	local st = Units.state[u]
	local what = if Modes.isTimed() then "hill" else "kills"
	for _, other: any in Units.state do
		if st and other[what] > (st :: any)[what] then
			return true
		end
	end
	return false
end

-- Ends the match if `killer` or their team has reached the score limit.
function Match.checkWin(killer)
	if Match.over or Modes.now.points ~= "kills" then
		return
	end
	local limit = Modes.now.limit
	local ti = Units.teamIndex(killer)
	if ti and teamScore[ti] >= limit then
		finish(T.Teams[ti].name .. " wins", ti)
	elseif not ti and Units.state[killer].kills >= limit then
		finish(killer.DisplayName .. " wins", killer)
	end
end

-- Ends the match with no winner and goes straight to the lobby.
function Match.skip()
	if Match.phase ~= "Playing" then
		return
	end
	workspace:SetAttribute("Result", "Next match")
	workspace:SetAttribute("WinnerId", nil)
	Units.syncBoard()
	setPhase("Lobby", Config.lobbyTime)
	Match.onSkip()
	Match.onLobby()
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
