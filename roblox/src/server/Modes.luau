-- Which mode is being played (the rules themselves are in Tuning.Modes), and which party rules are on top of it
-- (Tuning.Party). It changes only as a new match starts.
-- A mode goes by its id, and party rules are added with a +: "slayer", "hill+orbit", "slayer+grabbag+bighead+confetti".
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Party = require(Shared.Party)
local Config = require(script.Parent.Config)

local Modes = {}

Modes.id = "slayer"
Modes.now = T.Modes.slayer

-- Takes an id apart: the mode, and the party rules in their usual order. nil if any part of it doesn't exist.
local function parse(id: string): (string?, { string })
	local words = string.split(string.gsub(string.lower(id), "%s", ""), "+")
	local mode = table.remove(words, 1) :: string
	local rules = {}
	for _, rule in T.Party.order do
		local at = table.find(words, rule)
		if at then
			table.remove(words, at)
			table.insert(rules, rule)
		end
	end
	return if T.Modes[mode] and #words == 0 then mode else nil, rules
end

-- The same id however it was written, or nil if there is no such mode or rule.
function Modes.clean(id: string): string?
	local mode, rules = parse(id)
	return if mode then table.concat({ mode, table.unpack(rules) }, "+") else nil
end

-- What to call it: "Grab Bag Low Orbit Team Slayer + Big Head".
function Modes.title(id: string): string
	local mode, rules = parse(id)
	local name = T.Modes[mode :: string].name
	for i = #rules, 1, -1 do
		local rule = T.Party[rules[i]]
		if rule.front then
			name = `{rule.name} {name}`
		end
	end
	for _, id2 in rules do
		if not T.Party[id2].front then
			name ..= ` + {T.Party[id2].name}`
		end
	end
	return name
end

-- Clients read the Mode, Goal, ScoreLimit and Rules attributes on workspace.
function Modes.set(id: string)
	local clean = Modes.clean(id)
	if not clean then
		warn(`[Shockline] No mode called "{id}" in Tuning.Modes and Tuning.Party. Playing Team Slayer.`)
		clean = "slayer"
	end
	local mode, rules = parse(clean :: string)
	Modes.id = clean :: string
	Modes.now = T.Modes[mode :: string]
	workspace:SetAttribute("Mode", Modes.title(Modes.id))
	workspace:SetAttribute("Goal", Modes.now.goal)
	workspace:SetAttribute("ScoreLimit", Modes.now.limit)
	workspace:SetAttribute("Rules", if #rules > 0 then table.concat(rules, "+") else nil)
	workspace.Gravity = Party.gravity()
end

-- Does time spent on something score, instead of kills?
function Modes.isTimed(): boolean
	return Modes.now.points ~= "kills"
end

-- How many fighters a match is filled up to.
function Modes.slots(): number
	return Config.slots or Modes.now.slots
end

-- The modes that aren't party modes, in no particular order.
function Modes.regular(): { string }
	local list = {}
	for id, mode in T.Modes do
		if not mode.party then
			table.insert(list, id)
		end
	end
	return list
end

-- The first match: whatever the settings say, or any regular mode, so that a new server isn't always the same.
local regular = Modes.regular()
Modes.set(Config.mode or regular[math.random(#regular)])

return Modes
