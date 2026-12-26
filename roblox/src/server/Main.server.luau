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
--   Weapons   ammo, fire rate, melee, throwing grenades, checking hits
--   Projectiles  Comets, Bounce Orbs and grenades in the air, and their blasts
--   Cleaver   the Ion Cleaver's slashes and lunges
--   Pickups   power weapons, grenades, health packs and dropped guns
--   Bots      how bots think
local RunService = game:GetService("RunService")

local Config = require(script.Parent.Config)
require(script.Parent.Remotes) -- first, so clients that are already waiting find them
local World = require(script.Parent.World)
local Units = require(script.Parent.Units)
local Match = require(script.Parent.Match)
local Bots = require(script.Parent.Bots)
local Spawns = require(script.Parent.Spawns)
local Combat = require(script.Parent.Combat)
local Weapons = require(script.Parent.Weapons)
local Projectiles = require(script.Parent.Projectiles)
local Cleaver = require(script.Parent.Cleaver)
local Pickups = require(script.Parent.Pickups)
local Lobby = require(script.Parent.Lobby)
local Roster = require(script.Parent.Roster)

Match.onLobby = Lobby.open
Match.onNewMatch = function()
	Projectiles.clear()
	Pickups.reset()
	Roster.balance()
	Spawns.all()
end
Weapons.start()
Cleaver.start()
Bots.init({
	state = Units.state,
	map = World.map,
	mapRoot = World.root,
	tier = Config.botTier,
	isFoe = Units.isFoe,
	isPaused = function(): boolean
		return Match.over
	end,
	held = Units.held,
	setSlot = Units.setSlot,
	fire = Weapons.botFire,
	throw = Weapons.throw,
	slash = Cleaver.botSlash,
	reload = Weapons.reload,
	melee = Weapons.melee,
	pickup = Pickups.wanted,
	threat = Projectiles.threat,
})
Pickups.start()

RunService.Heartbeat:Connect(function(dt)
	local now = os.clock()
	Combat.step(now, dt)
	Pickups.step(now)
	Projectiles.step(dt)
	Cleaver.step(now)
	Match.step(now)
end)

Roster.start()
task.spawn(Combat.watchFalls)
