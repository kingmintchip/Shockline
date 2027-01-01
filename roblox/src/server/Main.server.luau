-- Shockline Roblox test: starts the server side of the match. The work is in the modules beside this script:
--   Config    match settings, from this script's attributes (Mode, Map, Slots, Bots, BotDifficulty...)
--   Remotes   messages between server and clients
--   World     the map
--   Modes     which mode is on: Team Slayer, Hill Hop, free-for-all or Live Wire, and party rules on top
--   Configs   values from the Configs page, which change without a new build: party modes and codes
--   Playlist  when party modes are in the vote, and which: every vote, or as the experience's configs say
--   Units     everyone who fights (players and bots), and their teams
--   Match     score, clock, winning, and the phases: playing, results, lobby
--   Hill      the moving zone in Hill Hop
--   Wire      the core people carry in Live Wire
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
--   Bolts     the currency they earn by playing
--   Shop      selling items for Robux and Bolts, and delivering them
--   Rewards   daily and playtime Bolts, and the reward for joining the community
--   Codes     codes players type in for Bolts or an item
--   Badges    Roblox badges
--   Events    tells the next five what happens in a match
--   Recap     what a match was worth to each player, on one card
--   Progress  levels, and the daily and weekly challenges
--   Boards    leaderboards and win streaks
--   Crown     the crown: who wears it, and what for
--   Rivals    who you have a score to settle with
--   Seasons   which season it is, and its hats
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
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local T = require(ReplicatedStorage:WaitForChild("Shockline").Tuning)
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
local Configs = require(script.Parent.Configs)
local Playlist = require(script.Parent.Playlist)
local Profile = require(script.Parent.Profile)
local Settings = require(script.Parent.Settings)
local Career = require(script.Parent.Career)
local Cosmetics = require(script.Parent.Cosmetics)
local Recap = require(script.Parent.Recap)
local Progress = require(script.Parent.Progress)
local Boards = require(script.Parent.Boards)
local Crown = require(script.Parent.Crown)
local Rivals = require(script.Parent.Rivals)
local Seasons = require(script.Parent.Seasons)
local Analytics = require(script.Parent.Analytics)
local Bolts = require(script.Parent.Bolts)
local Shop = require(script.Parent.Shop)
local Rewards = require(script.Parent.Rewards)
local Codes = require(script.Parent.Codes)
local Badges = require(script.Parent.Badges)
local Vote = require(script.Parent.Vote)
local Wire = require(script.Parent.Wire)
local Goo = require(ReplicatedStorage.Shockline.Goo)
local Orrery = require(ReplicatedStorage.Shockline.Orrery)
local Shutters = require(ReplicatedStorage.Shockline.Shutters)
local Smoke = require(ReplicatedStorage.Shockline.Smoke)

Match.onLobby = function()
	Lobby.open()
	Vote.open()
end
Match.onNewMatch = function()
	Projectiles.clear()
	Vote.clear()
	Pickups.reset()
	Hill.start()
	Wire.start()
	Roster.newMatch()
	Spawns.all()
end
Seasons.start()
Profile.start()
Career.start()
Cosmetics.start()
Bolts.start()
Recap.start()
Progress.start()
Boards.start()
Crown.start()
Rivals.start()
Analytics.start()
Shop.start()
Rewards.start()
Codes.start()
Badges.start()
Settings.start()
Weapons.start()
Cleaver.start()
Bots.init({
	state = Units.state,
	tier = Config.botTier,
	isFoe = Units.isFoe,
	isEasy = Newcomers.isEasy,
	-- where to be: on the hill, or at the core in Live Wire; and how far from there is still fine
	goal = function(u): (Vector3?, number)
		local hill = Hill.spot()
		if hill then
			return hill, T.Hill.radius * 0.6
		end
		return Wire.goal(u)
	end,
	atGoal = function(u): boolean
		return Hill.contains(u) or Wire.escorting(u)
	end,
	-- somewhere worth stepping on to in the middle of a fight
	claim = function(u): Vector3?
		return if Hill.spot() and not Hill.contains(u) then Hill.spot() else Wire.loose()
	end,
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
Wire.start()
Playlist.start()
Configs.start()

local planetsAt = 0
RunService.Heartbeat:Connect(function(dt)
	local now = os.clock()
	if now >= planetsAt then
		planetsAt = now + 1 / 15 -- 5 cm of their way. Every move is sent to all clients, though they don't need it
		Orrery.step(World.root)
	end
	Rewind.step(now)
	Guard.step(now, dt)
	Combat.step(now, dt)
	Pickups.step(now)
	Projectiles.step(dt)
	Weapons.step(now)
	Cleaver.step(now)
	Hill.step(now, dt)
	Wire.step(now, dt)
	Match.step(now)
	local played = if Match.over then nil else now - Match.began
	Shutters.step(World.map, played)
	Smoke.step(World.map, played)
	Goo.step(World.map, played)
end)

Roster.start()
task.spawn(Combat.watchFalls)
