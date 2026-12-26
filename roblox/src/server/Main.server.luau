-- Shockline Roblox test: starts the server side of the match. The work is in the modules beside this script:
--   Config    match settings, from this script's attributes (TeamMode, Slots, Bots, BotDifficulty...)
--   Remotes   messages between server and clients
--   World     the map
--   Units     everyone who fights (players and bots), and their teams
--   Match     score, clock, winning, and the phases: playing, results, lobby
--   Spawns    where and how a unit comes in
--   Lobby     the room players wait in between matches
--   Roster    joining and leaving, bots in the empty slots, even teams
--   Combat    shields, health, damage, deaths
--   Weapons   ammo, fire rate, melee, checking hits
--   Pickups   health packs
--   Bots      how bots think
local RunService = game:GetService("RunService")

local Config = require(script.Parent.Config)
local Remotes = require(script.Parent.Remotes) -- first, so clients that are already waiting find them
local World = require(script.Parent.World)
local Units = require(script.Parent.Units)
local Match = require(script.Parent.Match)
local Bots = require(script.Parent.Bots)
local Spawns = require(script.Parent.Spawns)
local Combat = require(script.Parent.Combat)
local Weapons = require(script.Parent.Weapons)
local Pickups = require(script.Parent.Pickups)
local Lobby = require(script.Parent.Lobby)
local Roster = require(script.Parent.Roster)

Match.onLobby = Lobby.open
Match.onNewMatch = function()
	Pickups.reset()
	Roster.balance()
	Spawns.all()
end
Weapons.start()
Bots.init({
	state = Units.state,
	map = World.map,
	mapRoot = World.root,
	tier = Config.botTier,
	isFoe = Units.isFoe,
	isPaused = function(): boolean
		return Match.over
	end,
	unitFromPart = Units.fromPart,
	takeShot = Weapons.takeShot,
	reload = Weapons.reload,
	melee = Weapons.melee,
	damage = Combat.damage,
	shotFx = function(u, from: Vector3, to: Vector3, id: string)
		Remotes.ShotFx:FireAllClients(u.Character, from, to, id)
	end,
})
Pickups.start()

RunService.Heartbeat:Connect(function(dt)
	local now = os.clock()
	Combat.step(now, dt)
	Pickups.step(now)
	Match.step(now)
end)

Roster.start()
task.spawn(Combat.watchFalls)
