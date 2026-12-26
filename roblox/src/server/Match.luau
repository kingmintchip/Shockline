-- Match flow: the score, the clock, winning, and starting the next match.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Config = require(script.Parent.Config)
local Remotes = require(script.Parent.Remotes)
local Units = require(script.Parent.Units)

local Match = {}

Match.over = false
-- Called when a new match begins. Main points it at Spawns.all (Spawns needs Match, so Match can't require it).
Match.onNewMatch = function() end

local teamScore = { 0, 0 }
local matchEnds = os.clock() + T.timeLimit
local lastClock = -1

workspace:SetAttribute("Mode", if Config.teamMode then "Team Slayer" else "Free-for-all")
workspace:SetAttribute("ScoreLimit", if Config.teamMode then T.teamScoreLimit else T.scoreLimit)

function Match.finish(text: string)
	if Match.over then
		return
	end
	Match.over = true
	Remotes.Hud:FireAllClients("center", text .. "\nNew match in 10 s", 10)
	task.delay(10, function()
		teamScore = { 0, 0 }
		for u, st in Units.state do
			st.kills, st.deaths = 0, 0
			Units.syncStats(u)
		end
		Match.over = false
		matchEnds = os.clock() + T.timeLimit
		if Config.teamMode then
			workspace:SetAttribute("TeamScore", "0 - 0")
		end
		Match.onNewMatch()
	end)
end

-- Credits a kill to `killer` (and their team).
function Match.addKill(killer)
	Units.state[killer].kills += 1
	Units.syncStats(killer)
	local ti = Units.teamIndex(killer)
	if ti then
		teamScore[ti] += 1
		workspace:SetAttribute("TeamScore", `{teamScore[1]} - {teamScore[2]}`)
	end
end

-- Ends the match if `killer` or their team has reached the score limit.
function Match.checkWin(killer)
	local limit = workspace:GetAttribute("ScoreLimit")
	local ti = Units.teamIndex(killer)
	if ti and teamScore[ti] >= limit then
		Match.finish(T.Teams[ti].name .. " wins")
	elseif not ti and Units.state[killer].kills >= limit then
		Match.finish(killer.DisplayName .. " wins")
	end
end

-- Every frame: the clock, and the result when time runs out.
function Match.step(now: number)
	local left = math.max(0, math.ceil(matchEnds - now))
	if left == lastClock then
		return
	end
	lastClock = left
	workspace:SetAttribute("TimeLeft", left)
	if left > 0 or Match.over then
		return
	end
	if Config.teamMode then
		Match.finish(if teamScore[1] == teamScore[2] then "Draw" elseif teamScore[1] > teamScore[2] then "Ember wins" else "Tide wins")
	else
		local top, topK = nil, -1
		for u, st in Units.state do
			if st.kills > topK then
				top, topK = u, st.kills
			end
		end
		Match.finish(if top then top.DisplayName .. " wins" else "Time")
	end
end

return Match
