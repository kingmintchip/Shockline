-- Voting: in the lobby, players pick the next match from three choices of map and mode.
-- Clients draw it (client Vote.luau) from the Vote attribute on workspace, as JSON:
--   { choices = { { map, title, mode, colors } x3 }, counts = { votes for each }, picked = the winner once voting closes }
-- Voting closes a few seconds before the match, to build the map and give everyone's device time to load it.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local MapBuilder = require(Shared.MapBuilder)
local Config = require(script.Parent.Config)
local Match = require(script.Parent.Match)
local Modes = require(script.Parent.Modes)
local Remotes = require(script.Parent.Remotes)
local Suspicion = require(script.Parent.Suspicion)
local World = require(script.Parent.World)

local Vote = {}

local CHOICES = 3
local LOAD_TIME = math.min(5, Config.lobbyTime / 3)

local choices = {}
local votes: { [Player]: number } = {}
local open = false

local function shuffle(list)
	for i = #list, 2, -1 do
		local j = math.random(i)
		list[i], list[j] = list[j], list[i]
	end
	return list
end

-- Three choices, as different as they can be: every map and every mode comes up once if there are three of each.
-- Never the match just played.
local function deal()
	local maps = {}
	for _, map in World.maps do
		if MapBuilder.hasVisual(map) then
			table.insert(maps, map)
		end
	end
	if #maps == 0 then
		maps = table.clone(World.maps) -- nothing imported: they all show as plain boxes
	end
	local modes = {}
	for id in T.Modes do
		table.insert(modes, id)
	end
	table.sort(modes)
	local again
	repeat
		shuffle(maps)
		shuffle(modes)
		choices = {}
		again = false
		for i = 1, CHOICES do
			local map, mode = maps[(i - 1) % #maps + 1], modes[(i - 1) % #modes + 1]
			choices[i] = { map = map, mode = mode }
			again = again or (map == World.map and mode == Modes.id)
		end
	until not again or #maps * #modes <= CHOICES
end

local function count(): { number }
	local counts = table.create(CHOICES, 0)
	for _, i in votes do
		counts[i] += 1
	end
	return counts
end

local function show(picked: number?)
	local list = {}
	for i, c in choices do
		local look = c.map.look
		list[i] = { map = c.map.name, title = c.map.title, mode = T.Modes[c.mode].name, colors = { look.skyGrad[1], look.skyGrad[3], look.ground } }
	end
	workspace:SetAttribute("Vote", HttpService:JSONEncode({ choices = list, counts = count(), picked = picked }))
end

-- Most votes wins; a tie, or no votes at all, is drawn at random.
local function close()
	open = false
	local counts = count()
	local most = math.max(table.unpack(counts))
	local top = {}
	for i, n in counts do
		if n == most then
			table.insert(top, i)
		end
	end
	local picked = top[math.random(#top)]
	show(picked)
	Match.nextMode = choices[picked].mode
	World.load(choices[picked].map.name)
end

-- As the lobby opens.
function Vote.open()
	if not Config.vote then
		return
	end
	votes = {}
	deal()
	open = true
	show()
	task.delay(Config.lobbyTime - LOAD_TIME, close)
end

-- As a match begins.
function Vote.clear()
	workspace:SetAttribute("Vote", nil)
end

function Vote.start()
	Suspicion.listen(Remotes.Vote, function(p: Player, i: number)
		if open and type(i) == "number" and choices[i] and votes[p] ~= i then
			votes[p] = i -- voting again changes your vote
			show()
		end
	end)
	Players.PlayerRemoving:Connect(function(p)
		if votes[p] then
			votes[p] = nil
			if open then
				show()
			end
		end
	end)
end

return Vote
