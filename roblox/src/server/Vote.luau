-- Voting: in the lobby, players pick the next match from three choices of map and mode.
-- Clients draw it (client Vote.luau) from the Vote attribute on workspace, as JSON:
-- In a private server whose owner has picked, that is the only choice, already picked, and `host` is their name.
--   { choices = { { map, title, mode, colors } x3 }, counts = { votes for each }, picked = the winner once voting closes }
-- Voting closes a few seconds before the match, to build the map and give everyone's device time to load it.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")

local Config = require(script.Parent.Config)
local Host = require(script.Parent.Host)
local Match = require(script.Parent.Match)
local Modes = require(script.Parent.Modes)
local Playlist = require(script.Parent.Playlist)
local Remotes = require(script.Parent.Remotes)
local Suspicion = require(script.Parent.Suspicion)
local World = require(script.Parent.World)

local Vote = {}

local CHOICES = 3
local LOAD_TIME = math.min(5, Config.lobbyTime / 3)

local choices = {}
local votes: { [Player]: number } = {}
local open = false

local random = Random.new()
local votesHeld = 0
local offered: { [any]: { times: number, last: number } } = {} -- for each map: how often it has been on offer, and in which vote last

local function shuffle(list)
	for i = #list, 2, -1 do
		local j = random:NextInteger(1, i)
		list[i], list[j] = list[j], list[i]
	end
	return list
end

-- The three modes on offer. Party modes take the first of the places, two unless the configs say otherwise
-- (server Playlist.luau), and regular ones the rest.
local function dealModes(): { string }
	local modes, party = Modes.regular(), Playlist.modes()
	table.sort(modes)
	shuffle(modes)
	shuffle(party)
	local playing = table.find(party, Modes.id)
	if playing then
		table.insert(party, table.remove(party, playing) :: string) -- last in line
	end
	local list = {}
	for i = 1, math.min(Playlist.cards(), #party) do
		list[i] = party[i]
	end
	for i = 1, CHOICES - #list do
		table.insert(list, modes[(i - 1) % #modes + 1])
	end
	return shuffle(list)
end

-- The maps in the order to offer them. Like a shuffled deck: those that have been on offer least come first, in random order,
-- so every map gets its turn. The one just played and those in the last vote go to the back.
local function dealMaps(): { any }
	local maps = shuffle(World.playable())
	local rank = {}
	for i, map in maps do
		local o = offered[map]
		local recent = o ~= nil and o.last == votesHeld
		rank[map] = (if map == World.map then 2e6 elseif recent then 1e6 else 0) + (if o then o.times else 0) * 1000 + i
	end
	table.sort(maps, function(a, b)
		return rank[a] < rank[b]
	end)
	return maps
end

-- Three choices, as different as they can be: every map and every mode comes up once if there are enough of each.
-- Never the match just played.
local function deal()
	local maps
	local again
	repeat
		maps = dealMaps()
		local modes = dealModes()
		choices = {}
		again = false
		for i = 1, CHOICES do
			local map, mode = maps[(i - 1) % #maps + 1], modes[i]
			choices[i] = { map = map, mode = mode }
			again = again or (map == World.map and mode == Modes.id)
		end
	until not again or #maps == 1
	votesHeld += 1
	for _, c in choices do
		local o = offered[c.map] or { times = 0, last = 0 }
		if o.last ~= votesHeld then -- with fewer than three maps, one is there twice
			offered[c.map] = { times = o.times + 1, last = votesHeld }
		end
	end
end

local function count(): { number }
	local counts = table.create(#choices, 0)
	for _, i in votes do
		counts[i] += 1
	end
	return counts
end

local function show(picked: number?)
	local list = {}
	for i, c in choices do
		local look = c.map.look
		list[i] = { map = c.map.name, title = c.map.title, mode = Modes.title(c.mode), colors = { look.skyGrad[1], look.skyGrad[3], look.ground } }
	end
	workspace:SetAttribute("Vote", HttpService:JSONEncode({ choices = list, counts = count(), picked = picked, host = if Host.pick then Host.name() else nil }))
end

-- Puts up what there is to choose from: the owner's pick, or three choices to vote on.
local function offer()
	votes = {}
	if Host.pick then
		choices = { Host.pick }
		show(1)
	else
		deal()
		show()
	end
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
	local picked = top[random:NextInteger(1, #top)]
	show(picked)
	Match.nextMode = choices[picked].mode
	World.load(choices[picked].map.name)
end

-- As the lobby opens.
function Vote.open()
	if not Config.vote and not Host.isPrivate() then
		return
	end
	open = true
	offer()
	task.delay(Config.lobbyTime - LOAD_TIME, close)
end

-- As a match begins.
function Vote.clear()
	workspace:SetAttribute("Vote", nil)
end

function Vote.start()
	Host.onPick = function()
		if open then
			offer()
		end
	end
	Suspicion.listen(Remotes.Vote, function(p: Player, i: number)
		if open and not Host.pick and type(i) == "number" and choices[i] and votes[p] ~= i then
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
