-- Private servers: whoever owns the server picks its map and mode, and can start the next match at once.
-- The pick holds until they change it or leave; with none, everyone votes as on any other server.
-- Clients draw the owner's settings (client Social.luau) from the Private attribute on workspace, as JSON:
--   { owner, name, map, mode, maps = { { id, name } }, modes = { { id, name } } }
-- In Studio, set the Private attribute on the Main script to try it: the first player in is then the owner.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local T = require(ReplicatedStorage:WaitForChild("Shockline").Tuning)
local Config = require(script.Parent.Config)
local Match = require(script.Parent.Match)
local Modes = require(script.Parent.Modes)
local Playlist = require(script.Parent.Playlist)
local Remotes = require(script.Parent.Remotes)
local Suspicion = require(script.Parent.Suspicion)
local World = require(script.Parent.World)

local Host = {}

export type Pick = { map: any, mode: string }

Host.pick = nil :: Pick?
Host.onPick = function() end -- the pick has changed (Vote.luau sets this)

local private = Config.testPrivate or (game.PrivateServerId ~= "" and game.PrivateServerOwnerId ~= 0)

local function owner(): Player?
	if not private then
		return nil
	elseif Config.testPrivate then
		return Players:GetPlayers()[1]
	end
	return Players:GetPlayerByUserId(game.PrivateServerOwnerId)
end

-- Is this a private server?
function Host.isPrivate(): boolean
	return private
end

function Host.name(): string
	local p = owner()
	return if p then p.DisplayName else ""
end

-- The ids of every mode the owner can pick: the usual ones, then the party modes, on any day.
local function modeIds(): { string }
	local list = {}
	for id, mode in T.Modes do
		if not mode.party then
			table.insert(list, id)
		end
	end
	table.sort(list, function(a, b)
		return Modes.title(a) < Modes.title(b)
	end)
	return table.move(Playlist.modes(), 1, 99, #list + 1, list)
end

local function show()
	local p = owner()
	if not p then
		workspace:SetAttribute("Private", nil)
		return
	end
	local maps, modes = {}, {}
	for i, map in World.playable() do
		maps[i] = { id = map.name, name = map.title }
	end
	for i, id in modeIds() do
		modes[i] = { id = id, name = Modes.title(id) }
	end
	local pick = Host.pick
	workspace:SetAttribute("Private", HttpService:JSONEncode({
		owner = p.UserId, name = p.DisplayName, maps = maps, modes = modes,
		map = if pick then pick.map.name else nil, mode = if pick then pick.mode else nil,
	}))
end

local function setPick(pick: Pick?)
	Host.pick = pick
	show()
	Host.onPick()
end

-- What the owner can ask for:
--   "map", name   play this map, with the mode picked before, or the one being played
--   "mode", id    the same the other way round
--   "vote"        let everyone vote again
--   "start"       end this match and go to the next one
local function ask(p: Player, what: any, value: any)
	if p ~= owner() then
		return
	end
	local old: Pick = Host.pick or { map = World.map, mode = Modes.id }
	if what == "map" then
		for _, map in World.playable() do
			if map.name == value then
				setPick({ map = map, mode = old.mode })
			end
		end
	elseif what == "mode" then
		if type(value) == "string" and table.find(modeIds(), value) then
			setPick({ map = old.map, mode = value })
		end
	elseif what == "vote" then
		setPick(nil)
	elseif what == "start" then
		Match.skip()
	end
end

function Host.start()
	if not private then
		return
	end
	Suspicion.listen(Remotes.Host, ask)
	Playlist.onChange = show
	Players.PlayerAdded:Connect(show)
	Players.PlayerRemoving:Connect(function()
		task.defer(function() -- once they are gone from the list
			if Host.pick and not owner() then
				setPick(nil)
			else
				show()
			end
		end)
	end)
	show()
end

return Host
