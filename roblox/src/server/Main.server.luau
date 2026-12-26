-- Shockline Roblox test: starts the server side of the match. The work is in the modules beside this script:
--   Config    match settings, from this script's attributes (TeamMode, Bots, BotDifficulty)
--   Remotes   messages between server and clients
--   World     the map
--   Units     everyone who fights (players and bots), and their teams
--   Match     score, clock, winning, next match
--   Spawns    where and how a unit comes in
--   Combat    shields, health, damage, deaths
--   Weapons   ammo, fire rate, melee, checking hits
--   Pickups   health packs
--   Bots      how bots think
local Players = game:GetService("Players")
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

Match.onNewMatch = Spawns.all
Weapons.start()
Bots.init({
	state = Units.state,
	map = World.map,
	mapRoot = World.root,
	tier = Config.botTier,
	isFoe = Units.isFoe,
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

-- ---------------------------------------------------------------- who is playing
local function addPlayer(p: Player)
	Units.add(p)
	Units.addLeaderstats(p)
	p.CharacterAdded:Connect(function(char)
		local hum = char:WaitForChild("Humanoid") :: Humanoid
		hum.Died:Connect(function()
			local st = Units.state[p]
			if st and st.alive then
				Combat.kill(p, nil, "Fell") -- fell out of the world or reset
			end
		end)
	end)
	task.spawn(Spawns.spawn, p)
	Units.syncStats(p)
end

local function addBot(i: number)
	local name = Bots.NAMES[((i - 1) % #Bots.NAMES) + 1]
	local team = if Config.teamMode then (i % 2) + 1 else nil
	local u = { IsBot = true, DisplayName = name, Name = name, UserId = -i, Character = nil, TeamIndex = team }
	Units.add(u)
	Bots.add(u)
	task.spawn(Spawns.spawn, u)
end

Players.PlayerAdded:Connect(addPlayer)
for _, p in Players:GetPlayers() do
	addPlayer(p)
end
Players.PlayerRemoving:Connect(Units.remove)

for i = 1, Config.botCount do
	addBot(i)
end

task.spawn(Combat.watchFalls)
