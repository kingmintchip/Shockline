-- Which mode is being played (the rules themselves are in Tuning.Modes). It changes only as a new match starts.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local T = require(ReplicatedStorage:WaitForChild("Shockline").Tuning)
local Config = require(script.Parent.Config)

local Modes = {}

Modes.id = "slayer"
Modes.now = T.Modes.slayer

-- Clients read the Mode, Goal and ScoreLimit attributes on workspace.
function Modes.set(id: string)
	if not T.Modes[id] then
		warn(`[Shockline] No mode called "{id}" in Tuning.Modes. Playing Team Slayer.`)
		id = "slayer"
	end
	Modes.id = id
	Modes.now = T.Modes[id]
	workspace:SetAttribute("Mode", Modes.now.name)
	workspace:SetAttribute("Goal", Modes.now.goal)
	workspace:SetAttribute("ScoreLimit", Modes.now.limit)
end

-- How many fighters a match is filled up to.
function Modes.slots(): number
	return Config.slots or Modes.now.slots
end

Modes.set(Config.mode)

return Modes
