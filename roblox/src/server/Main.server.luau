-- Shockline Roblox test: the server runs the match.
-- Slayer, free-for-all by default (set the TeamMode attribute on this script to true for Team Slayer, Ember vs Tide).
-- Bots: the Bots attribute sets how many (default 5), BotDifficulty picks easy, normal or hard.
-- Clients shoot and report hits; the server checks each hit (rate, ammo, range, line of sight) before it counts.
--
-- A "unit" is anyone who fights: a Player, or a bot (a table that looks enough like a Player: DisplayName,
-- Character, IsBot). Match state is kept per unit.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterPlayer = game:GetService("StarterPlayer")
local Teams = game:GetService("Teams")
local Debris = game:GetService("Debris")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local MapBuilder = require(Shared.MapBuilder)
local Spaceman = require(Shared.Spaceman)
local MAP = require(Shared.Maps.Confetti)
local Bots = require(script.Parent.Bots)
local S = T.S

local TEAM_MODE = script:GetAttribute("TeamMode") == true
local BOT_COUNT = script:GetAttribute("Bots") or 5
local BOT_TIER = script:GetAttribute("BotDifficulty") or "normal"

-- ---------------------------------------------------------------- remotes
local remotes = Instance.new("Folder")
remotes.Name = "Remotes"
local function remote(name: string, unreliable: boolean?): RemoteEvent
	local r = if unreliable then Instance.new("UnreliableRemoteEvent") else Instance.new("RemoteEvent")
	r.Name = name
	r.Parent = remotes
	return r :: any
end
local Fire = remote("Fire") -- client -> server: a shot (and its hit, if any)
local Reload = remote("Reload") -- client -> server
local Swap = remote("Swap") -- client -> server: weapon slot
local Melee = remote("Melee") -- client -> server
local ShotFx = remote("ShotFx", true) -- server -> everyone: tracer from a muzzle
local Hud = remote("Hud") -- server -> one client: hit marker, kill feed, messages, ammo
remotes.Parent = Shared

-- ---------------------------------------------------------------- world and settings
local mapRoot = MapBuilder.build(MAP)
Spaceman.install() -- everyone plays as the Mk2 robot (if spaceman_robot was imported)
StarterPlayer.CharacterWalkSpeed = T.walkSpeed
StarterPlayer.CharacterUseJumpPower = true
StarterPlayer.CharacterJumpPower = T.jumpVel
StarterPlayer.CameraMode = Enum.CameraMode.LockFirstPerson
StarterPlayer.AutoJumpEnabled = false
Players.CharacterAutoLoads = false
Players.RespawnTime = T.respawnTime

local teamObjs = {}
if TEAM_MODE then
	for i, t in T.Teams do
		local team = Instance.new("Team")
		team.Name = t.name
		team.TeamColor = BrickColor.new(t.color)
		team.AutoAssignable = true
		team.Parent = Teams
		teamObjs[i] = team
	end
end
workspace:SetAttribute("Mode", if TEAM_MODE then "Team Slayer" else "Free-for-all")
workspace:SetAttribute("ScoreLimit", if TEAM_MODE then T.teamScoreLimit else T.scoreLimit)

-- ---------------------------------------------------------------- per-unit state
type WeaponState = { mag: number, reserve: number, nextShot: number, reloadDone: number, burstLeft: number }
type UState = {
	slot: number,
	weapons: { [string]: WeaponState },
	shield: number,
	health: number,
	lastHit: number,
	lastAttacker: any,
	alive: boolean,
	nextMelee: number,
	kills: number,
	deaths: number,
}
local state: { [any]: UState } = {}
local byChar: { [Model]: any } = {} -- character model -> unit
local teamScore = { 0, 0 }
local matchOver = false
local matchEnds = os.clock() + T.timeLimit

local function isPlayer(u): boolean
	return typeof(u) == "Instance"
end

local function hud(u, ...)
	if isPlayer(u) and u.Parent then
		Hud:FireClient(u, ...)
	end
end

local function freshWeapons()
	local w = {}
	for _, id in T.Loadout do
		local d = T.Weapons[id]
		w[id] = { mag = d.mag, reserve = d.reserve, nextShot = 0, reloadDone = 0, burstLeft = 0 }
	end
	return w
end

local function leaderstats(p: Player)
	local ls = Instance.new("Folder")
	ls.Name = "leaderstats"
	local k = Instance.new("IntValue")
	k.Name = "Kills"
	k.Parent = ls
	local d = Instance.new("IntValue")
	d.Name = "Deaths"
	d.Parent = ls
	ls.Parent = p
end

local function syncStats(u)
	local st = state[u]
	if not st then
		return
	end
	if isPlayer(u) then
		local ls = u:FindFirstChild("leaderstats")
		if ls then
			ls.Kills.Value = st.kills
			ls.Deaths.Value = st.deaths
		end
	end
	-- everyone's score, bots included, for the HUD scoreboard
	local board = {}
	for o, s in state do
		table.insert(board, `{o.DisplayName}:{s.kills}:{s.deaths}`)
	end
	workspace:SetAttribute("Board", table.concat(board, ";"))
end

local function sendAmmo(u)
	local st = state[u]
	if not st or not isPlayer(u) then
		return
	end
	local id = T.Loadout[st.slot]
	local w = st.weapons[id]
	Hud:FireClient(u, "ammo", id, w.mag, w.reserve)
end

local function setVitals(u)
	local st = state[u]
	local char = u.Character
	if st and char then
		char:SetAttribute("Shield", st.shield)
		char:SetAttribute("Health", st.health)
	end
end

local function teamIndex(u): number?
	if not TEAM_MODE then
		return nil
	end
	if not isPlayer(u) then
		return u.TeamIndex
	end
	for i, t in teamObjs do
		if t == u.Team then
			return i
		end
	end
	return nil
end

local function isFoe(a, b): boolean
	if a == b then
		return false
	end
	local ta, tb = teamIndex(a), teamIndex(b)
	return ta == nil or ta ~= tb
end

local function unitFromPart(part: Instance?)
	local m = part and part:FindFirstAncestorOfClass("Model")
	while m do
		if byChar[m] then
			return byChar[m]
		end
		m = m:FindFirstAncestorOfClass("Model")
	end
	return nil
end

-- ---------------------------------------------------------------- spawning
-- Pick the spawn whose nearest living enemy is farthest away (own team's spawns first in team mode).
local function pickSpawn(u): Vector3
	local list = {}
	local ti = teamIndex(u)
	for _, m in mapRoot.Markers:GetChildren() do
		if m:GetAttribute("Kind") == "Spawn" then
			local sub = m:GetAttribute("Sub")
			if ti == nil or sub == T.Teams[ti].name then
				table.insert(list, m.Position)
			end
		end
	end
	local best, bestScore = list[1] or Vector3.new(0, 5, 0), -math.huge
	for _, pos in list do
		local nearest = 60 * S
		for other, st in state do
			local c = other.Character
			if st.alive and c and c.Parent and isFoe(u, other) then
				nearest = math.min(nearest, (c:GetPivot().Position - pos).Magnitude)
			end
		end
		local score = nearest + math.random() * 4 * S
		if score > bestScore then
			best, bestScore = pos, score
		end
	end
	return best
end

local function makeBotCharacter(u): Model?
	local sc = StarterPlayer:FindFirstChild("StarterCharacter")
	local char: Model
	if sc then
		char = sc:Clone()
	else
		char = Players:CreateHumanoidModelFromDescription(Instance.new("HumanoidDescription"), Enum.HumanoidRigType.R15)
	end
	char.Name = u.DisplayName
	return char
end

local function spawnUnit(u)
	if matchOver or (isPlayer(u) and not u.Parent) or not state[u] then
		return
	end
	local st = state[u]
	st.weapons = freshWeapons()
	st.slot = 1
	st.shield, st.health = T.maxShield, T.maxHealth
	st.lastAttacker = nil
	local old = u.Character
	if old then
		byChar[old] = nil
	end
	local char: Model?
	if isPlayer(u) then
		u:LoadCharacter()
		char = u.Character
	else
		if old then
			old:Destroy()
		end
		char = makeBotCharacter(u)
		u.Character = char
	end
	if not char then
		return
	end
	local hum = char:WaitForChild("Humanoid") :: Humanoid
	hum.WalkSpeed = T.walkSpeed
	hum.UseJumpPower = true
	hum.JumpPower = T.jumpVel
	hum.MaxHealth = 100
	hum.Health = 100
	hum.BreakJointsOnDeath = true -- the robot falls apart when it dies
	hum:SetStateEnabled(Enum.HumanoidStateType.Climbing, false) -- walls are not climbable in Shockline
	local pos = pickSpawn(u)
	local look = Vector3.new(0, pos.Y, 0) -- face the middle of the map
	local up = Vector3.new(0, hum.HipHeight + 1.5, 0)
	char:PivotTo(CFrame.lookAt(pos + up, look + up))
	if not isPlayer(u) then
		char.Parent = workspace
		local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart
		hrp:SetNetworkOwner(nil)
		Bots.spawned(u)
	end
	byChar[char] = u
	st.alive = true
	local ti = teamIndex(u)
	Spaceman.paint(char, if ti then T.Teams[ti].color else T.FfaColors[(u.UserId % #T.FfaColors) + 1])
	setVitals(u)
	sendAmmo(u)
end

-- ---------------------------------------------------------------- damage and kills
local function endMatch(text: string)
	if matchOver then
		return
	end
	matchOver = true
	Hud:FireAllClients("center", text .. "\nNew match in 10 s", 10)
	task.delay(10, function()
		teamScore = { 0, 0 }
		for u, st in state do
			st.kills, st.deaths = 0, 0
			syncStats(u)
		end
		matchOver = false
		matchEnds = os.clock() + T.timeLimit
		if TEAM_MODE then
			workspace:SetAttribute("TeamScore", "0 - 0")
		end
		for u in state do
			task.spawn(spawnUnit, u)
		end
	end)
end

local function kill(victim, killer, how: string)
	local st = state[victim]
	if not st or not st.alive then
		return
	end
	st.alive = false
	st.deaths += 1
	local char = victim.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.Health = 0
	end
	if not isPlayer(victim) then
		Bots.died(victim)
		if char then
			byChar[char] = nil
			Debris:AddItem(char, T.respawnTime - 0.1)
		end
	end
	if killer and killer ~= victim and state[killer] then
		local ks = state[killer]
		ks.kills += 1
		syncStats(killer)
		local ti = teamIndex(killer)
		if ti then
			teamScore[ti] += 1
			workspace:SetAttribute("TeamScore", `{teamScore[1]} - {teamScore[2]}`)
		end
	end
	syncStats(victim)
	Hud:FireAllClients("feed", killer and killer.DisplayName or "", victim.DisplayName, how)
	local limit = workspace:GetAttribute("ScoreLimit")
	if killer and state[killer] then
		local ti = teamIndex(killer)
		if ti and teamScore[ti] >= limit then
			endMatch(T.Teams[ti].name .. " wins")
		elseif not ti and state[killer].kills >= limit then
			endMatch(killer.DisplayName .. " wins")
		end
	end
	task.delay(T.respawnTime, function()
		if state[victim] and not state[victim].alive then
			spawnUnit(victim)
		end
	end)
end

-- Shields soak damage first; an unshielded head hit from a precision weapon multiplies it (the "finisher").
local function damage(victim, attacker, amount: number, head: boolean, headMult: number?, how: string, bleed: boolean?)
	local st = state[victim]
	if not st or not st.alive then
		return
	end
	local wasShielded = st.shield > 0
	local dealt = amount
	if bleed then
		-- melee: bleeds through shields
		st.health -= amount
		st.shield = math.max(0, st.shield - amount)
	elseif st.shield > 0 then
		if head and headMult then
			dealt = amount * T.headShieldMult
		end
		local left = st.shield - dealt
		st.shield = math.max(0, left)
		if left < 0 then
			st.health += left -- spill over, without the head multiplier
		end
	else
		if head and headMult then
			dealt = amount * headMult
		end
		st.health -= dealt
	end
	st.lastHit = os.clock()
	st.lastAttacker = attacker
	setVitals(victim)
	hud(attacker, "hit", st.health <= 0, head)
	hud(victim, "hurt")
	if not isPlayer(victim) then
		Bots.hurt(victim, attacker)
	end
	if st.health <= 0 then
		kill(victim, attacker, if head and not wasShielded and headMult then how .. " (headshot)" else how)
	end
end

-- ---------------------------------------------------------------- melee (players and bots)
local function melee(u)
	local st = state[u]
	local c = u.Character
	if not st or not st.alive or not c or os.clock() < st.nextMelee then
		return
	end
	st.nextMelee = os.clock() + T.meleeCooldown
	local me = c:GetPivot()
	local best, bestD = nil, T.meleeRange + 1.5
	for other, os2 in state do
		local oc = other.Character
		if os2.alive and oc and isFoe(u, other) then
			local off = oc:GetPivot().Position - me.Position
			local d = off.Magnitude
			if d < bestD and d > 0 and me.LookVector:Dot(off.Unit) > 0.5 then
				best, bestD = other, d
			end
		end
	end
	if best then
		local behind = best.Character:GetPivot().LookVector:Dot(me.LookVector) > 0.5
		damage(best, u, if behind then 999 else T.meleeDamage, false, nil, if behind then "Melee (from behind)" else "Melee", true)
	end
end

-- ---------------------------------------------------------------- shot checks
local solidParams = RaycastParams.new()
solidParams.FilterType = Enum.RaycastFilterType.Include
solidParams.FilterDescendantsInstances = { mapRoot.Collision }

local function headOf(u): Vector3?
	local c = u.Character
	local h = c and c:FindFirstChild("Head") :: BasePart?
	return h and h.Position
end

-- Every shot uses the same rate and ammo rules. Returns the weapon def if the shot is allowed.
local function takeShot(u)
	local st = state[u]
	if matchOver or not st or not st.alive then
		return nil
	end
	local id = T.Loadout[st.slot]
	local def = T.Weapons[id]
	local w = st.weapons[id]
	local now = os.clock()
	if now < w.reloadDone or w.mag <= 0 then
		return nil
	end
	-- Rate check, with 30% slack for network jitter. A burst gets burstGap between shots, then the cooldown.
	if w.burstLeft > 0 then
		if now < w.nextShot - def.burstGap * 0.3 then
			return nil
		end
		w.burstLeft -= 1
	else
		if now < w.nextShot - def.cooldown * 0.3 then
			return nil
		end
		w.burstLeft = def.burst - 1
	end
	w.nextShot = now + (if w.burstLeft > 0 then def.burstGap else def.cooldown)
	w.mag -= 1
	return def
end

local function reload(u)
	local st = state[u]
	if not st or not st.alive then
		return
	end
	local id = T.Loadout[st.slot]
	local def, w = T.Weapons[id], st.weapons[id]
	if w.mag >= def.mag or w.reserve <= 0 or os.clock() < w.reloadDone then
		return
	end
	w.reloadDone = os.clock() + def.reload
	w.burstLeft = 0
	task.delay(def.reload, function()
		local take = math.min(def.mag - w.mag, w.reserve)
		w.mag += take
		w.reserve -= take
		sendAmmo(u)
	end)
end

Fire.OnServerEvent:Connect(function(p: Player, origin: Vector3, dir: Vector3, hitPart: BasePart?, hitPos: Vector3?)
	if typeof(origin) ~= "Vector3" or typeof(dir) ~= "Vector3" then
		return
	end
	local head = headOf(p)
	if not head or (origin - head).Magnitude > 6 then
		return -- shot from somewhere the server doesn't think you are
	end
	local def = takeShot(p)
	if not def then
		return
	end
	ShotFx:FireAllClients(p, origin, if typeof(hitPos) == "Vector3" then hitPos else origin + dir.Unit * def.range, def.id)
	if typeof(hitPart) ~= "Instance" or typeof(hitPos) ~= "Vector3" then
		return
	end
	local victim = unitFromPart(hitPart)
	if not victim or not isFoe(p, victim) or not state[victim] or not state[victim].alive then
		return
	end
	-- The hit must be near where the victim really is (lag slack), within range, and not through a wall.
	local vc = victim.Character
	if not vc or (vc:GetPivot().Position - hitPos).Magnitude > 10 + 0.25 * T.walkSpeed then
		return
	end
	if (hitPos - origin).Magnitude > def.range then
		return
	end
	if workspace:Raycast(origin, (hitPos - origin) * 0.98, solidParams) then
		return
	end
	damage(victim, p, def.damage, hitPart.Name == "Head", def.headMult, def.name)
end)

Reload.OnServerEvent:Connect(reload)

Swap.OnServerEvent:Connect(function(p: Player, slot: number)
	local st = state[p]
	if st and typeof(slot) == "number" and T.Loadout[slot] then
		st.slot = slot
		st.weapons[T.Loadout[slot]].burstLeft = 0
		sendAmmo(p)
	end
end)

Melee.OnServerEvent:Connect(melee)

-- ---------------------------------------------------------------- bots
Bots.init({
	state = state,
	map = MAP,
	mapRoot = mapRoot,
	tier = BOT_TIER,
	isFoe = isFoe,
	unitFromPart = unitFromPart,
	takeShot = takeShot,
	reload = reload,
	melee = melee,
	damage = damage,
	shotFx = function(from: Vector3, to: Vector3, id: string)
		ShotFx:FireAllClients(nil, from, to, id)
	end,
})

local function addBot(i: number)
	local name = Bots.NAMES[((i - 1) % #Bots.NAMES) + 1]
	local u = { IsBot = true, DisplayName = name, Name = name, UserId = -i, Character = nil, TeamIndex = if TEAM_MODE then ((i % 2) + 1) else nil }
	state[u] = {
		slot = 1, weapons = freshWeapons(), shield = T.maxShield, health = T.maxHealth, lastHit = 0,
		lastAttacker = nil, alive = false, nextMelee = 0, kills = 0, deaths = 0,
	}
	Bots.add(u)
	task.spawn(spawnUnit, u)
end

-- ---------------------------------------------------------------- health packs
local packs = {}
for _, m in mapRoot.Markers:GetChildren() do
	if m:GetAttribute("Kind") == "Pickup" and m:GetAttribute("Sub") == "Health" then
		local pack = Instance.new("Part")
		pack.Name = "HealthPack"
		pack.Shape = Enum.PartType.Cylinder
		pack.Size = Vector3.new(0.3, 1.2, 1.2) * S
		pack.CFrame = CFrame.new(m.Position + Vector3.new(0, 0.35 * S, 0)) * CFrame.Angles(0, 0, math.rad(90))
		pack.Anchored = true
		pack.CanCollide = false
		pack.CanQuery = false
		pack.Material = Enum.Material.Neon
		pack.Color = Color3.fromRGB(120, 255, 160)
		pack.Parent = mapRoot
		table.insert(packs, { part = pack, ready = 0 })
	end
end
workspace:SetAttribute("HealthPacks", #packs)

-- ---------------------------------------------------------------- tick: shields, packs, clock
local lastClock = -1
RunService.Heartbeat:Connect(function(dt)
	local now = os.clock()
	for u, st in state do
		if st.alive and st.shield < T.maxShield and now - st.lastHit > T.shieldDelay then
			st.shield = math.min(T.maxShield, st.shield + T.shieldRate * dt)
			setVitals(u)
		end
		if st.alive and st.health < T.maxHealth then
			local c = u.Character
			for _, pk in packs do
				if now >= pk.ready and c and (c:GetPivot().Position - pk.part.Position).Magnitude < T.pickupReach + 2 then
					st.health = T.maxHealth
					pk.ready = now + T.healthPackRespawn
					pk.part.Transparency = 0.85
					task.delay(T.healthPackRespawn, function()
						pk.part.Transparency = 0
					end)
					setVitals(u)
					break
				end
			end
		end
	end
	local left = math.max(0, math.ceil(matchEnds - now))
	if left ~= lastClock then
		lastClock = left
		workspace:SetAttribute("TimeLeft", left)
		if left == 0 and not matchOver then
			if TEAM_MODE then
				endMatch(if teamScore[1] == teamScore[2] then "Draw" elseif teamScore[1] > teamScore[2] then "Ember wins" else "Tide wins")
			else
				local top, topK = nil, -1
				for u, st in state do
					if st.kills > topK then
						top, topK = u, st.kills
					end
				end
				endMatch(if top then top.DisplayName .. " wins" else "Time")
			end
		end
	end
end)

-- ---------------------------------------------------------------- players
local function onPlayer(p: Player)
	state[p] = {
		slot = 1, weapons = freshWeapons(), shield = T.maxShield, health = T.maxHealth, lastHit = 0,
		lastAttacker = nil, alive = false, nextMelee = 0, kills = 0, deaths = 0,
	}
	leaderstats(p)
	p.CharacterAdded:Connect(function(char)
		local hum = char:WaitForChild("Humanoid") :: Humanoid
		hum.Died:Connect(function()
			local st = state[p]
			if st and st.alive then
				kill(p, nil, "Fell") -- fell out of the world or reset
			end
		end)
	end)
	task.spawn(spawnUnit, p)
	syncStats(p)
end
Players.PlayerAdded:Connect(onPlayer)
for _, p in Players:GetPlayers() do
	onPlayer(p)
end
Players.PlayerRemoving:Connect(function(p)
	if p.Character then
		byChar[p.Character] = nil
	end
	state[p] = nil
end)

for i = 1, BOT_COUNT do
	addBot(i)
end

-- Anyone who drops below the map dies.
task.spawn(function()
	while true do
		task.wait(0.5)
		for u, st in state do
			local c = u.Character
			if st.alive and c and c.Parent and c:GetPivot().Position.Y < -20 * S then
				kill(u, st.lastAttacker, "Fell")
			end
		end
	end
end)
