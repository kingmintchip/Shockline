-- Shockline Roblox test: the server runs the match.
-- Slayer, free-for-all by default (set the TeamMode attribute on this script to true for Team Slayer, Ember vs Tide).
-- Clients shoot and report hits; the server checks each hit (rate, ammo, range, line of sight) before it counts.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterPlayer = game:GetService("StarterPlayer")
local Teams = game:GetService("Teams")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local MapBuilder = require(Shared.MapBuilder)
local Spaceman = require(Shared.Spaceman)
local MAP = require(Shared.Maps.Confetti)
local S = T.S

local TEAM_MODE = script:GetAttribute("TeamMode") == true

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
local ShotFx = remote("ShotFx", true) -- server -> others: tracer from a muzzle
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

-- ---------------------------------------------------------------- per-player state
type WeaponState = { mag: number, reserve: number, nextShot: number, reloadDone: number, burstLeft: number }
type PState = {
	slot: number,
	weapons: { [string]: WeaponState },
	shield: number,
	health: number,
	lastHit: number,
	lastAttacker: Player?,
	alive: boolean,
	nextMelee: number,
	kills: number,
	deaths: number,
}
local state: { [Player]: PState } = {}
local teamScore = { 0, 0 }
local matchOver = false
local matchEnds = os.clock() + T.timeLimit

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

local function sendAmmo(p: Player)
	local st = state[p]
	if not st then
		return
	end
	local id = T.Loadout[st.slot]
	local w = st.weapons[id]
	Hud:FireClient(p, "ammo", id, w.mag, w.reserve)
end

local function setVitals(p: Player)
	local st = state[p]
	local char = p.Character
	if st and char then
		char:SetAttribute("Shield", st.shield)
		char:SetAttribute("Health", st.health)
	end
end

local function teamIndex(p: Player): number?
	if not TEAM_MODE or not p.Team then
		return nil
	end
	for i, t in teamObjs do
		if t == p.Team then
			return i
		end
	end
	return nil
end

local function isFoe(a: Player, b: Player): boolean
	if a == b then
		return false
	end
	local ta, tb = teamIndex(a), teamIndex(b)
	return ta == nil or ta ~= tb
end

-- ---------------------------------------------------------------- spawning
-- Pick the spawn whose nearest living enemy is farthest away (own team's spawns first in team mode).
local function pickSpawn(p: Player): Vector3
	local list = {}
	local ti = teamIndex(p)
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
		local nearest = math.huge
		for other, st in state do
			local c = other.Character
			local hrp = c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
			if st.alive and hrp and isFoe(p, other) then
				nearest = math.min(nearest, (hrp.Position - pos).Magnitude)
			end
		end
		local score = nearest + math.random() * 2 * S
		if score > bestScore then
			best, bestScore = pos, score
		end
	end
	return best
end

local function spawnPlayer(p: Player)
	if matchOver or not p.Parent then
		return
	end
	local st = state[p]
	st.weapons = freshWeapons()
	st.slot = 1
	st.shield, st.health = T.maxShield, T.maxHealth
	st.lastAttacker = nil
	p:LoadCharacter()
	local char = p.Character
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
	hum:SetStateEnabled(Enum.HumanoidStateType.Climbing, false) -- ladders and walls are not climbable in Shockline
	local pos = pickSpawn(p)
	local look = Vector3.new(-pos.X, pos.Y, -pos.Z) -- face the middle of the map
	char:PivotTo(CFrame.lookAt(pos + Vector3.new(0, 3.2, 0), look + Vector3.new(0, 3.2, 0)))
	st.alive = true
	local ti = teamIndex(p)
	Spaceman.paint(char, if ti then T.Teams[ti].color else T.FfaColors[(p.UserId % #T.FfaColors) + 1])
	setVitals(p)
	sendAmmo(p)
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
		for p, st in state do
			st.kills, st.deaths = 0, 0
			local ls = p:FindFirstChild("leaderstats")
			if ls then
				ls.Kills.Value = 0
				ls.Deaths.Value = 0
			end
		end
		matchOver = false
		matchEnds = os.clock() + T.timeLimit
		workspace:SetAttribute("TeamScore", "0 - 0")
		for p in state do
			task.spawn(spawnPlayer, p)
		end
	end)
end

local function kill(victim: Player, killer: Player?, how: string)
	local st = state[victim]
	if not st or not st.alive then
		return
	end
	st.alive = false
	st.deaths += 1
	local ls = victim:FindFirstChild("leaderstats")
	if ls then
		ls.Deaths.Value = st.deaths
	end
	local char = victim.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.Health = 0
	end
	if killer and killer ~= victim and state[killer] then
		local ks = state[killer]
		ks.kills += 1
		local kls = killer:FindFirstChild("leaderstats")
		if kls then
			kls.Kills.Value = ks.kills
		end
		local ti = teamIndex(killer)
		if ti then
			teamScore[ti] += 1
			workspace:SetAttribute("TeamScore", `{teamScore[1]} - {teamScore[2]}`)
		end
	end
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
		if victim.Parent and not state[victim].alive then
			spawnPlayer(victim)
		end
	end)
end

-- Shields soak damage first; an unshielded head hit from a precision weapon multiplies it (the "finisher").
local function damage(victim: Player, attacker: Player, amount: number, head: boolean, headMult: number?, how: string, bleed: boolean?)
	local st = state[victim]
	if not st or not st.alive then
		return
	end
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
	Hud:FireClient(attacker, "hit", st.health <= 0, head)
	Hud:FireClient(victim, "hurt", attacker.Character and attacker.Character:GetPivot().Position or nil)
	if st.health <= 0 then
		kill(victim, attacker, if head and st.shield <= 0 and headMult then how .. " (headshot)" else how)
	end
end

-- ---------------------------------------------------------------- shot checks
local solidParams = RaycastParams.new()
solidParams.FilterType = Enum.RaycastFilterType.Include
solidParams.FilterDescendantsInstances = { mapRoot.Collision }

local function headOf(p: Player): Vector3?
	local c = p.Character
	local h = c and c:FindFirstChild("Head") :: BasePart?
	return h and h.Position
end

local function playerFromPart(part: Instance?): Player?
	local m = part and part:FindFirstAncestorOfClass("Model")
	while m and not m:FindFirstChildOfClass("Humanoid") do
		m = m:FindFirstAncestorOfClass("Model")
	end
	return m and Players:GetPlayerFromCharacter(m)
end

Fire.OnServerEvent:Connect(function(p: Player, origin: Vector3, dir: Vector3, hitPart: BasePart?, hitPos: Vector3?)
	local st = state[p]
	if matchOver or not st or not st.alive or typeof(origin) ~= "Vector3" or typeof(dir) ~= "Vector3" then
		return
	end
	local id = T.Loadout[st.slot]
	local def = T.Weapons[id]
	local w = st.weapons[id]
	local now = os.clock()
	if now < w.reloadDone or w.mag <= 0 then
		return
	end
	-- Rate check, with 30% slack for network jitter. A burst gets burstGap between shots, then the cooldown.
	if w.burstLeft > 0 then
		if now < w.nextShot - def.burstGap * 0.3 then
			return
		end
		w.burstLeft -= 1
		w.nextShot = now + (if w.burstLeft > 0 then def.burstGap else def.cooldown)
	else
		if now < w.nextShot - def.cooldown * 0.3 then
			return
		end
		w.burstLeft = def.burst - 1
		w.nextShot = now + (if w.burstLeft > 0 then def.burstGap else def.cooldown)
	end
	w.mag -= 1
	local head = headOf(p)
	if not head or (origin - head).Magnitude > 6 then
		return -- shot from somewhere the server doesn't think you are
	end
	ShotFx:FireAllClients(p, origin, if typeof(hitPos) == "Vector3" then hitPos else origin + dir.Unit * def.range, id)
	if typeof(hitPart) ~= "Instance" or typeof(hitPos) ~= "Vector3" then
		return
	end
	local victim = playerFromPart(hitPart)
	if not victim or not isFoe(p, victim) or not state[victim] or not state[victim].alive then
		return
	end
	-- The hit must be near where the victim really is (lag slack), within range, and not through a wall.
	local vc = victim.Character
	if not vc or (vc:GetPivot().Position - hitPos).Magnitude > 10 + 0.25 * T.walkSpeed then
		return
	end
	local dist = (hitPos - origin).Magnitude
	if dist > def.range then
		return
	end
	local toHit = hitPos - origin
	local wall = workspace:Raycast(origin, toHit * 0.98, solidParams)
	if wall then
		return
	end
	damage(victim, p, def.damage, hitPart.Name == "Head", def.headMult, def.name)
end)

Reload.OnServerEvent:Connect(function(p: Player)
	local st = state[p]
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
		sendAmmo(p)
	end)
end)

Swap.OnServerEvent:Connect(function(p: Player, slot: number)
	local st = state[p]
	if st and typeof(slot) == "number" and T.Loadout[slot] then
		st.slot = slot
		st.weapons[T.Loadout[slot]].burstLeft = 0
		sendAmmo(p)
	end
end)

-- Melee: a hit within reach and roughly in front. From behind it kills outright.
Melee.OnServerEvent:Connect(function(p: Player)
	local st = state[p]
	local c = p.Character
	if not st or not st.alive or not c or os.clock() < st.nextMelee then
		return
	end
	st.nextMelee = os.clock() + T.meleeCooldown
	local me = c:GetPivot()
	local best, bestD = nil, T.meleeRange + 1.5
	for other, os2 in state do
		local oc = other.Character
		if os2.alive and oc and isFoe(p, other) then
			local off = oc:GetPivot().Position - me.Position
			local d = off.Magnitude
			if d < bestD and me.LookVector:Dot(off.Unit) > 0.5 then
				best, bestD = other, d
			end
		end
	end
	if best then
		local behind = best.Character:GetPivot().LookVector:Dot(me.LookVector) > 0.5
		damage(best, p, if behind then 999 else T.meleeDamage, false, nil, if behind then "Melee (from behind)" else "Melee", true)
	end
end)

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

-- ---------------------------------------------------------------- tick: shields, packs, clock
local lastClock = -1
RunService.Heartbeat:Connect(function(dt)
	local now = os.clock()
	for p, st in state do
		if st.alive and st.shield < T.maxShield and now - st.lastHit > T.shieldDelay then
			st.shield = math.min(T.maxShield, st.shield + T.shieldRate * dt)
			setVitals(p)
		end
		if st.alive and st.health < T.maxHealth then
			local c = p.Character
			for _, pk in packs do
				if now >= pk.ready and c and (c:GetPivot().Position - pk.part.Position).Magnitude < T.pickupReach + 2 then
					st.health = T.maxHealth
					pk.ready = now + T.healthPackRespawn
					pk.part.Transparency = 0.85
					task.delay(T.healthPackRespawn, function()
						pk.part.Transparency = 0
					end)
					setVitals(p)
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
				for pl, st in state do
					if st.kills > topK then
						top, topK = pl, st.kills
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
	task.spawn(spawnPlayer, p)
end
Players.PlayerAdded:Connect(onPlayer)
for _, p in Players:GetPlayers() do
	onPlayer(p)
end
Players.PlayerRemoving:Connect(function(p)
	state[p] = nil
end)

-- Anyone who drops below the map dies.
task.spawn(function()
	while true do
		task.wait(0.5)
		for p, st in state do
			local c = p.Character
			if st.alive and c and c:GetPivot().Position.Y < -20 * S then
				kill(p, st.lastAttacker, "Fell")
			end
		end
	end
end)
