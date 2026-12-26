-- Weapons on the server: ammo, fire rate, reloads, swaps, melee, grenades, and checking the hits that clients report.
-- Projectiles.luau flies what is thrown or launched, and Cleaver.luau has the Ion Cleaver.
-- Clients shoot and report hits; each hit is checked (rate, ammo, range, line of sight) before it counts.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local lock = require(Shared.BladeLock)
local Hitbox = require(Shared.Characters.Hitbox)
local Spin = require(Shared.Weapons.Spin)
local Spread = require(Shared.Weapons.Spread)
local Combat = require(script.Parent.Combat)
local Match = require(script.Parent.Match)
local Projectiles = require(script.Parent.Projectiles)
local Remotes = require(script.Parent.Remotes)
local Units = require(script.Parent.Units)
local World = require(script.Parent.World)
local state = Units.state
local S = T.S

local Weapons = {}

local solidParams = RaycastParams.new()
solidParams.FilterType = Enum.RaycastFilterType.Include
World.onLoad(function()
	solidParams.FilterDescendantsInstances = { World.root.Collision }
end)

local function headOf(u): Vector3?
	local c = u.Character
	local h = c and c:FindFirstChild("Head") :: BasePart?
	return h and h.Position
end

-- ---------------------------------------------------------------- rules shared by players and bots
-- Shots sent evenly arrive bunched up, so one may come this many seconds early. What it gains, the next one has to wait:
-- over a few shots nobody fires faster than the gun does.
local EARLY = 0.1

-- Every shot uses the same rate and ammo rules. Returns the weapon def if the shot is allowed.
function Weapons.takeShot(u)
	local st = state[u]
	if Match.over or not st or not st.alive then
		return nil
	end
	local def, w = Units.held(u)
	local now = os.clock()
	local early = if Units.isPlayer(u) then EARLY else 0
	if now < w.reloadDone or w.mag <= 0 or now < w.nextShot - early then
		return nil
	end
	-- A burst gets burstGap between shots, then the cooldown.
	w.burstLeft = if w.burstLeft > 0 then w.burstLeft - 1 else def.burst - 1
	-- the trigger counts as held for as long as the shots keep coming
	local since = now - w.lastShot
	w.spin = Spin.after(def, w.spin, since, since < def.cooldown + 2 * EARLY)
	w.lastShot = now
	w.nextShot = math.max(now, w.nextShot) + (if w.burstLeft > 0 then def.burstGap else Spin.cooldown(def, w.spin))
	w.mag -= 1
	return def
end

function Weapons.reload(u)
	local st = state[u]
	if not st or not st.alive then
		return
	end
	local def, w = Units.held(u)
	if w.mag >= def.mag or w.reserve <= 0 or os.clock() < w.reloadDone then
		return
	end
	local done = os.clock() + def.reload
	w.reloadDone = done
	w.burstLeft = 0
	Remotes.Act:FireAllClients(u.Character, "reload", def.reload)
	task.delay(def.reload, function()
		if w.reloadDone ~= done then
			return -- swapped away before it was in
		end
		local take = math.min(def.mag - w.mag, w.reserve)
		w.mag += take
		w.reserve -= take
		Units.sendAmmo(u)
	end)
end

-- ---------------------------------------------------------------- melee
-- A strike winds up, then lands if someone is in reach. If they are a little further off, you lunge at them and it lands
-- when you arrive. Players lunge on their own machine and say who they went for; the server moves the bots.
type Strike = { target: any, at: number, ends: number }
local strikes: { [any]: Strike } = {} -- by who strikes
local LUNGE = T.meleeLunge

local function rootOf(u): BasePart?
	local c = u.Character
	return c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
end

-- From one unit to another, along the ground.
local function gap(u, target): Vector3?
	local a, b = rootOf(u), rootOf(target)
	if not a or not b then
		return nil
	end
	local off = b.CFrame.Position - a.CFrame.Position
	return Vector3.new(off.X, 0, off.Z)
end

-- Could this player have gone for this character?
local function checkTarget(p: Player, char: any)
	local target = if typeof(char) == "Instance" then Units.byChar[char] else nil
	local root, their = rootOf(p), target and rootOf(target)
	if not root or not their or not state[target] or not state[target].alive or not Units.isFoe(p, target) then
		return nil
	end
	local off = their.CFrame.Position - root.CFrame.Position
	local flat = Vector3.new(off.X, 0, off.Z)
	if off.Magnitude > LUNGE.lungeRange + 2 * S -- lag slack
		or (flat.Magnitude > 1 * S and flat.Unit:Dot(root.CFrame.LookVector) < 0.4)
		or workspace:Raycast(root.CFrame.Position, off, solidParams) then
		return nil
	end
	return target
end

local function botTarget(u)
	local root, eye = rootOf(u), headOf(u)
	if not root or not eye then
		return nil
	end
	local foes = {}
	for o, st in state do
		if st.alive and o.Character and Units.isFoe(u, o) then
			table.insert(foes, o.Character)
		end
	end
	local aim = (root.CFrame * CFrame.Angles(u.Character:GetAttribute("Pitch") or 0, 0, 0)).LookVector
	local char = lock(eye, aim, foes, solidParams, LUNGE)
	return if char then Units.byChar[char] else nil
end

-- `char` is who a player says they went for. A strike at nobody still shows.
function Weapons.melee(u, char: any)
	local st = state[u]
	local now = os.clock()
	if Match.over or not st or not st.alive or not u.Character or now < st.nextMelee then
		return
	end
	st.nextMelee = now + T.meleeCooldown * (if Units.isPlayer(u) then 0.9 else 1) -- some slack for network jitter
	Remotes.Act:FireAllClients(u.Character, "melee")
	local target = if Units.isPlayer(u) then checkTarget(u, char) else botTarget(u)
	if target then
		-- a player's lunge is seen here a little late, so give it a moment longer to arrive
		local late = if Units.isPlayer(u) then 0.25 else 0
		strikes[u] = { target = target, at = now + T.meleeWindup, ends = now + T.meleeWindup + LUNGE.lungeTime + late }
	end
end

local function land(u, target, off: Vector3)
	local a, b = rootOf(u) :: BasePart, rootOf(target) :: BasePart
	local behind = b.CFrame.LookVector:Dot(a.CFrame.LookVector) > 0.5
	local dir = if off.Magnitude > 0.01 then off.Unit else a.CFrame.LookVector
	Projectiles.push(target, dir * 5 * S + Vector3.new(0, 2 * S, 0))
	Combat.damage(target, u, T.meleeDamage, false, nil, if behind then "Melee (from behind)" else "Melee", {
		bleed = true, kill = behind, heavy = if behind then "behind" else "melee", at = b.CFrame.Position - dir * 0.4 * S + Vector3.new(0, 0.3 * S, 0),
	})
end

-- Every frame: strikes that are due, and bots in mid lunge.
function Weapons.step(now: number)
	for u, s in strikes do
		local st, their = state[u], state[s.target]
		local off = if st and st.alive and their and their.alive and not Match.over then gap(u, s.target) else nil
		if not off then
			strikes[u] = nil
		elseif now >= s.at then
			local d = off.Magnitude
			local last = now > s.ends
			-- at the last moment, a player who is nearly there gets it: they may have arrived on their own screen
			if d < LUNGE.hitRange * (if last and Units.isPlayer(u) then 1.2 else 1) then
				strikes[u] = nil
				land(u, s.target, off)
			elseif last then
				strikes[u] = nil
			elseif not Units.isPlayer(u) then
				local root = rootOf(u) :: BasePart
				root.AssemblyLinearVelocity = off.Unit * LUNGE.lungeSpeed + Vector3.new(0, math.max(root.AssemblyLinearVelocity.Y, LUNGE.rise), 0)
			end
		end
	end
end

-- How much of a pellet's damage is left after `d` studs.
local function falloff(def, d: number): number
	local curve = def.falloff
	if not curve or d <= curve[1][1] then
		return if curve then curve[1][2] else 1
	end
	for i = 2, #curve do
		local a, b = curve[i - 1], curve[i]
		if d < b[1] then
			return a[2] + (b[2] - a[2]) * (d - a[1]) / (b[1] - a[1])
		end
	end
	return curve[#curve][2]
end

-- Hurts everyone a shot hit. `hits` is one entry for each ray that found someone; pellets in the same body count as one hit.
local function applyHits(u, def, origin: Vector3, hits: { { victim: any, pos: Vector3, head: boolean } })
	local total, kill, at = {}, {}, {}
	for _, h in hits do
		total[h.victim] = (total[h.victim] or 0) + def.damage * falloff(def, (h.pos - origin).Magnitude)
		kill[h.victim] = kill[h.victim] or h.head
		at[h.victim] = h.pos
	end
	for victim, amount in total do
		local head = kill[victim]
		if def.chill then
			Combat.chill(victim, u, def.chill)
		end
		Combat.damage(victim, u, amount, head and not def.pellets, def.headMult, def.name, {
			bleed = def.bleed, kill = def.headInstakill and head, at = at[victim], shieldMult = def.shieldMult, healthMult = def.healthMult,
		})
	end
end

-- ---------------------------------------------------------------- bots
-- A bot pulls the trigger. Returns false if the gun can't fire yet.
function Weapons.botFire(u, eye: Vector3, aim: Vector3, spread: number): boolean
	local def = Weapons.takeShot(u)
	if not def then
		return false
	end
	if def.kind == "projectile" then
		Projectiles.launch(u, def.projectile, eye, aim)
		Remotes.ShotFx:FireAllClients(u.Character, eye, nil, def.id)
		return true
	end
	local params = Hitbox.shotParams(u.Character)
	local hits, ends = {}, {}
	for i = 1, def.pellets or 1 do
		local dir = Spread.cone(aim, spread + def.spread)
		local res = workspace:Raycast(eye, dir * def.range, params)
		ends[i] = if res then res.Position else eye + dir * def.range
		local victim = res and Units.fromPart(res.Instance)
		if res and victim and Units.isFoe(u, victim) then
			table.insert(hits, { victim = victim, pos = res.Position, head = res.Instance.Name == "Head" })
		end
	end
	Remotes.ShotFx:FireAllClients(u.Character, eye, if def.pellets then ends else ends[1], def.id)
	applyHits(u, def, eye, hits)
	return true
end

-- ---------------------------------------------------------------- grenades
-- Throws one of this kind, for a player or a bot. Returns true if there was one to throw.
function Weapons.throw(u, kind: string, eye: Vector3, dir: Vector3, token: number?): boolean
	local st = state[u]
	local now = os.clock()
	if Match.over or not st or not st.alive or (st.grenades[kind] or 0) <= 0 or now < st.nextThrow then
		return false
	end
	st.nextThrow = now + T.Grenades.cooldown
	st.grenades[kind] -= 1
	Projectiles.launch(u, kind, eye, dir, token)
	Remotes.Act:FireAllClients(u.Character, "throw", 0.5)
	Units.sendGrenades(u)
	return true
end

-- ---------------------------------------------------------------- requests from clients
local function isDirection(v: any): boolean
	return typeof(v) == "Vector3" and math.abs(v.Magnitude - 1) < 0.01
end

-- Is this where the server thinks the player's eyes are?
local function goodOrigin(p: Player, origin: any): boolean
	local head = headOf(p)
	return typeof(origin) == "Vector3" and head ~= nil and (origin - head).Magnitude <= 6
end

-- A reported hit, if it stands up: near where the victim really is (lag slack), in range, and not through a wall.
local function checkHit(p: Player, def, origin: Vector3, hitPart: any, hitPos: any)
	if typeof(hitPart) ~= "Instance" or typeof(hitPos) ~= "Vector3" then
		return nil
	end
	local victim = Units.fromPart(hitPart)
	if not victim or not Units.isFoe(p, victim) or not state[victim] or not state[victim].alive then
		return nil
	end
	local vc = victim.Character
	if not vc or (vc:GetPivot().Position - hitPos).Magnitude > 10 + 0.25 * T.walkSpeed then
		return nil
	end
	if (hitPos - origin).Magnitude > def.range or workspace:Raycast(origin, (hitPos - origin) * 0.98, solidParams) then
		return nil
	end
	return { victim = victim, pos = hitPos, head = hitPart.Name == "Head" }
end

local function holds(p: Player, kind: string?): boolean
	return state[p] ~= nil and Units.held(p).kind == kind
end

local function onFire(p: Player, origin: Vector3, dir: Vector3, hitPart: BasePart?, hitPos: Vector3?)
	if not isDirection(dir) or not goodOrigin(p, origin) or not holds(p, nil) then
		return
	end
	local def = Weapons.takeShot(p)
	if not def then
		return
	end
	Remotes.ShotFx:FireAllClients(p.Character, origin, if typeof(hitPos) == "Vector3" then hitPos else origin + dir * def.range, def.id)
	local hit = checkHit(p, def, origin, hitPart, hitPos)
	if hit then
		applyHits(p, def, origin, { hit })
	end
end

-- pellets: a list of { where it ended, the part it hit or nil }.
local function onPellets(p: Player, origin: Vector3, aim: Vector3, pellets: any)
	if not isDirection(aim) or not goodOrigin(p, origin) or typeof(pellets) ~= "table" or not holds(p, "pellets") then
		return
	end
	local def = Weapons.takeShot(p)
	if not def then
		return
	end
	local hits, ends = {}, {}
	for i = 1, def.pellets do
		local pellet = pellets[i]
		local at = typeof(pellet) == "table" and pellet[1]
		-- every pellet has to be inside the cone
		if typeof(at) == "Vector3" and (at - origin).Magnitude > 0.01 and (at - origin).Unit:Dot(aim) > math.cos(def.spread * 1.3) then
			table.insert(ends, at)
			local hit = checkHit(p, def, origin, pellet[2], at)
			if hit then
				table.insert(hits, hit)
			end
		end
	end
	Remotes.ShotFx:FireAllClients(p.Character, origin, ends, def.id)
	applyHits(p, def, origin, hits)
end

local function onLaunch(p: Player, token: number, origin: Vector3, dir: Vector3)
	if typeof(token) ~= "number" or not isDirection(dir) or not goodOrigin(p, origin) or not holds(p, "projectile") then
		return
	end
	local def = Weapons.takeShot(p)
	if def then
		Projectiles.launch(p, def.projectile, origin, dir, token)
		Remotes.ShotFx:FireAllClients(p.Character, origin, nil, def.id)
	end
end

local function onThrow(p: Player, token: number, kind: string, origin: Vector3, dir: Vector3)
	if typeof(token) == "number" and typeof(kind) == "string" and T.Grenades.max[kind] and isDirection(dir) and goodOrigin(p, origin) then
		Weapons.throw(p, kind, origin, dir, token)
	end
end

local function onSwap(p: Player, slot: number)
	local st = state[p]
	if st and (slot == 1 or slot == 2) then
		Units.setSlot(p, slot)
		Units.sendAmmo(p)
	end
end

local function onLook(p: Player, pitch: number)
	local st = state[p]
	if st and st.alive and p.Character and typeof(pitch) == "number" and pitch == pitch then
		p.Character:SetAttribute("Pitch", math.clamp(pitch, -1.5, 1.5))
	end
end

-- Starts listening to clients.
function Weapons.start()
	Remotes.Fire.OnServerEvent:Connect(onFire)
	Remotes.Pellets.OnServerEvent:Connect(onPellets)
	Remotes.Launch.OnServerEvent:Connect(onLaunch)
	Remotes.Throw.OnServerEvent:Connect(onThrow)
	Remotes.Reload.OnServerEvent:Connect(Weapons.reload)
	Remotes.Swap.OnServerEvent:Connect(onSwap)
	Remotes.Melee.OnServerEvent:Connect(Weapons.melee)
	Remotes.Look.OnServerEvent:Connect(onLook)
end

return Weapons
