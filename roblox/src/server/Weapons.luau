-- Weapons on the server: ammo, fire rate, reloads, swaps, melee, and checking the hits that clients report.
-- Clients shoot and report hits; each hit is checked (rate, ammo, range, line of sight) before it counts.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Combat = require(script.Parent.Combat)
local Match = require(script.Parent.Match)
local Remotes = require(script.Parent.Remotes)
local Units = require(script.Parent.Units)
local World = require(script.Parent.World)
local state = Units.state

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
-- Every shot uses the same rate and ammo rules. Returns the weapon def if the shot is allowed.
function Weapons.takeShot(u)
	local st = state[u]
	if Match.over or not st or not st.alive then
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

function Weapons.reload(u)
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
	Remotes.Act:FireAllClients(u.Character, "reload", def.reload)
	task.delay(def.reload, function()
		local take = math.min(def.mag - w.mag, w.reserve)
		w.mag += take
		w.reserve -= take
		Units.sendAmmo(u)
	end)
end

function Weapons.melee(u)
	local st = state[u]
	local c = u.Character
	if not st or not st.alive or not c or os.clock() < st.nextMelee then
		return
	end
	st.nextMelee = os.clock() + T.meleeCooldown
	Remotes.Act:FireAllClients(c, "melee")
	local me = c:GetPivot()
	local best, bestD = nil, T.meleeRange + 1.5
	for other, os2 in state do
		local oc = other.Character
		if os2.alive and oc and Units.isFoe(u, other) then
			local off = oc:GetPivot().Position - me.Position
			local d = off.Magnitude
			if d < bestD and d > 0 and me.LookVector:Dot(off.Unit) > 0.5 then
				best, bestD = other, d
			end
		end
	end
	if best then
		local behind = best.Character:GetPivot().LookVector:Dot(me.LookVector) > 0.5
		Combat.damage(best, u, if behind then 999 else T.meleeDamage, false, nil, if behind then "Melee (from behind)" else "Melee", true)
	end
end

-- ---------------------------------------------------------------- requests from clients
local function onFire(p: Player, origin: Vector3, dir: Vector3, hitPart: BasePart?, hitPos: Vector3?)
	if typeof(origin) ~= "Vector3" or typeof(dir) ~= "Vector3" then
		return
	end
	local head = headOf(p)
	if not head or (origin - head).Magnitude > 6 then
		return -- shot from somewhere the server doesn't think you are
	end
	local def = Weapons.takeShot(p)
	if not def then
		return
	end
	Remotes.ShotFx:FireAllClients(p.Character, origin, if typeof(hitPos) == "Vector3" then hitPos else origin + dir.Unit * def.range, def.id)
	if typeof(hitPart) ~= "Instance" or typeof(hitPos) ~= "Vector3" then
		return
	end
	local victim = Units.fromPart(hitPart)
	if not victim or not Units.isFoe(p, victim) or not state[victim] or not state[victim].alive then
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
	Combat.damage(victim, p, def.damage, hitPart.Name == "Head", def.headMult, def.name)
end

local function onSwap(p: Player, slot: number)
	local st = state[p]
	if st and typeof(slot) == "number" and T.Loadout[slot] then
		st.slot = slot
		st.weapons[T.Loadout[slot]].burstLeft = 0
		Units.sendAmmo(p)
		Units.showGun(p)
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
	Remotes.Reload.OnServerEvent:Connect(Weapons.reload)
	Remotes.Swap.OnServerEvent:Connect(onSwap)
	Remotes.Melee.OnServerEvent:Connect(Weapons.melee)
	Remotes.Look.OnServerEvent:Connect(onLook)
end

return Weapons
