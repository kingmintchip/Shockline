-- What a match adds to a player's saved stats: matches, wins, kills and deaths.
local Match = require(script.Parent.Match)
local Profile = require(script.Parent.Profile)
local Units = require(script.Parent.Units)

local Career = {}

local function addScore(p: Player)
	local st = Units.state[p]
	if st then
		Profile.addStat(p, "kills", st.kills)
		Profile.addStat(p, "deaths", st.deaths)
	end
end

-- The match is over. `winner` is the winning player or bot, or the winning team's number, or nil for a draw.
function Career.finished(winner)
	for u in Units.state do
		if Units.isPlayer(u) then
			addScore(u)
			Profile.addStat(u, "matches", 1)
			if winner ~= nil and (u == winner or Units.teamIndex(u) == winner) then
				Profile.addStat(u, "wins", 1)
			end
			task.spawn(Profile.save, u)
		end
	end
end

function Career.start()
	Match.onFinish = Career.finished
	-- Leaving mid-match keeps the kills and deaths so far. After the final whistle they are already counted.
	Profile.onClose = function(p: Player)
		if not Match.over then
			addScore(p)
		end
	end
end

return Career
