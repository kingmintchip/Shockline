-- The arena: builds the map and sets how characters move and spawn. Requiring this builds the first map, drawn at random; the vote
-- between matches swaps it for another (World.load).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterPlayer = game:GetService("StarterPlayer")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local MapBuilder = require(Shared.MapBuilder)
local Spaceman = require(Shared.Spaceman)
local Guns = require(Shared.Weapons.Guns)
local Armor = require(Shared.Characters.Armor)
local Config = require(script.Parent.Config)

local World = {}

-- Every map there is: the generated data in shared/Maps.
World.maps = {}
for _, m in Shared.Maps:GetChildren() do
	table.insert(World.maps, require(m))
end
World.map = nil :: any -- the map in play
World.root = nil :: any -- what MapBuilder made of it. A new folder for every map, so don't keep it: use onLoad.

local onLoad = {}

-- Runs `fn` for the map in play, and again each time another one is loaded.
function World.onLoad(fn: () -> ())
	table.insert(onLoad, fn)
	fn()
end

-- The maps worth offering: those whose look has been imported, or all of them (as plain boxes) if none has.
function World.playable(): { any }
	local maps = {}
	for _, map in World.maps do
		if MapBuilder.hasVisual(map) then
			table.insert(maps, map)
		end
	end
	return if #maps > 0 then maps else table.clone(World.maps)
end

-- Swaps the map. `name` is a map's `name` ("confetti", "starlite"...). Only call it while nobody is on the map.
function World.load(name: string)
	local pick = nil
	for _, map in World.maps do
		if map.name == name then
			pick = map
		end
	end
	if not pick then
		warn(`[Shockline] No map called "{name}" in Shared/Maps. Using Confetti.`)
		pick = require(Shared.Maps.Confetti)
	end
	if pick == World.map then
		return
	end
	World.map = pick
	World.root = MapBuilder.build(pick)
	for _, fn in onLoad do
		fn()
	end
end

-- The first match: whatever the settings say, or any map, so that a new server isn't always the same.
local first = World.playable()
World.load(Config.map or first[Random.new():NextInteger(1, #first)].name)

Armor.install() -- what players wear over their own avatar (if shockline_armor was imported)
Spaceman.install() -- bots are Mk2 robots (if spaceman_robot was imported)
Guns.install() -- the real guns for ViewModel to show (if shockline_guns was imported)
StarterPlayer.CharacterWalkSpeed = T.walkSpeed
StarterPlayer.CharacterUseJumpPower = true
StarterPlayer.CharacterJumpPower = T.jumpVel
StarterPlayer.CameraMode = Enum.CameraMode.LockFirstPerson
StarterPlayer.AutoJumpEnabled = false
Players.CharacterAutoLoads = false
Players.RespawnTime = T.respawnTime

return World
