-- Shockline Roblox test: starts the server side of the match. The work is in the modules beside this script:
--   Config    match settings, from this script's attributes (Mode, Map, Slots, Bots, BotDifficulty...)
--   Remotes   messages between server and clients
--   World     the map
--   Modes     which mode is on: Team Slayer, Hill Hop or free-for-all
--   Units     everyone who fights (players and bots), and their teams
--   Match     score, clock, winning, and the phases: playing, results, lobby
--   Hill      the moving zone in Hill Hop
--   Vote      picking the next map and mode in the lobby
--   Host      the same, for the owner of a private server
--   Friends   who came together, and joining friends in other servers
--   Newcomers  the first minutes: a quick first fight and easier bots
--   Spawns    where and how a unit comes in
--   Lobby     the room players wait in between matches
--   Roster    joining and leaving, bots in the empty slots, even teams
--   Profile   each player's saved data
--   Settings  keeping each player's settings with it
--   Career    what a match adds to it
--   Cosmetics  the skins, helmets and trims they own and wear
--   Events    tells the next two what happens in a match
--   Progress  levels, and the daily and weekly challenges
--   Analytics  statistics for Roblox's Creator Hub
--   Combat    shields, health, damage, deaths
--   Weapons   ammo, fire rate, melee, throwing grenades, checking hits
--   Projectiles  Comets, Bounce Orbs and grenades in the air, and their blasts
--   Cleaver   the Ion Cleaver's slashes and lunges
--   Pickups   power weapons, grenades, health packs and dropped guns
--   Guard     players who move impossibly
--   Rewind    where everyone was in the last second, to check hits fairly
--   Suspicion counts and logs what looks like cheating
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
local Guard = require(script.Parent.Guard)
local Rewind = require(script.Parent.Rewind)
local Friends = require(script.Parent.Friends)
local Hill = require(script.Parent.Hill)
local Host = require(script.Parent.Host)
local Lobby = require(script.Parent.Lobby)
local Newcomers = require(script.Parent.Newcomers)
local Roster = require(script.Parent.Roster)
local Profile = require(script.Parent.Profile)
local Settings = require(script.Parent.Settings)
local Career = require(script.Parent.Career)
local Cosmetics = require(script.Parent.Cosmetics)
local Progress = require(script.Parent.Progress)
local Analytics = require(script.Parent.Analytics)
local Vote = require(script.Parent.Vote)

Match.onLobby = function()
	Lobby.open()
	Vote.open()
end
Match.onNewMatch = function()
	Projectiles.clear()
	Vote.clear()
	Pickups.reset()
	Hill.start()
	Roster.newMatch()
	Spawns.all()
end
Profile.start()
Career.start()
Cosmetics.start()
Progress.start()
Analytics.start()
Settings.start()
Weapons.start()
Cleaver.start()
Bots.init({
	state = Units.state,
	tier = Config.botTier,
	isFoe = Units.isFoe,
	isEasy = Newcomers.isEasy,
	hill = Hill.spot,
	inHill = Hill.contains,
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
World.onLoad(function()
	Bots.setMap(World.root)
end)
Pickups.start()
Vote.start()
Host.start()
Friends.start()
Hill.start()

RunService.Heartbeat:Connect(function(dt)
	local now = os.clock()
	Rewind.step(now)
	Guard.step(now, dt)
	Combat.step(now, dt)
	Pickups.step(now)
	Projectiles.step(dt)
	Weapons.step(now)
	Cleaver.step(now)
	Hill.step(now, dt)
	Match.step(now)
end)

Roster.start()
task.spawn(Combat.watchFalls)
