-- Your weapons: ammo, firing, reloading, swapping, melee, grenades and zoom. Input.luau decides when; this decides what
-- happens.
-- Shots are raycast here, so hits feel instant; the server re-checks every hit before it counts (server Weapons.luau).
local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local bladeLock = require(Shared.BladeLock)
local Flight = require(Shared.Projectiles)
local Party = require(Shared.Party)
local Hitbox = require(Shared.Characters.Hitbox)
local Spin = require(Shared.Weapons.Spin)
local Spread = require(Shared.Weapons.Spread)
local Remotes = Shared:WaitForChild("Remotes")
local Audio = require(script.Parent.Audio)
local Hud = require(script.Parent.Hud)
local Impacts = require(script.Parent.Impacts)
local Movement = require(script.Parent.Movement)
local Projectiles = require(script.Parent.Projectiles)
local Rumble = require(script.Parent.Rumble)
local Settings = require(script.Parent.Settings)
local Tracers = require(script.Parent.Tracers)
local ViewModel = require(script.Parent.ViewModel)

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local Weapons = {}

local carry = table.clone(T.Loadout) -- your two guns, or only "core" while you have it in Live Wire (Units.sendCarry)
local slot = 1
local ammo = {} -- [id] = { mag, reserve }, predicted here, corrected by the server
local firing = false
local triggerFresh = false
local nextShot = 0
local spin = 0 -- how far the Arc Repeater has spun up, 0 to 1
local lastStep = 0
local burstLeft = 0
local reloadingUntil = 0
local zoomed = false
local enabled = true -- off between matches
local grenades = table.clone(T.Grenades.start)
local grenade = T.Grenades.order[1] -- the kind you throw next
local nextThrow = 0
local nextMelee = 0
local target: Model? = nil -- who an Ion Cleaver slash would go for

local practising = false -- on the practice range, where only this client knows what you do
Weapons.used = { melee = 0, throw = 0 } -- how often you have, for Onboarding.luau

local function send(remote: string, ...)
	if not practising then
		(Remotes :: any)[remote]:FireServer(...)
	end
end

-- Aim help for sticks and thumbs. Aim.luau sets this (it needs Weapons, so Weapons can't require it).
Weapons.bend = function(cf: CFrame): CFrame
	return cf
end

local function fillAmmo()
	table.clear(ammo)
	for _, id in carry do
		local d = T.Weapons[id]
		ammo[id] = { mag = d.mag, reserve = d.reserve }
	end
end
fillAmmo()

local function weapon()
	return T.Weapons[carry[slot]]
end

local function refreshAmmo()
	local d = weapon()
	local a = ammo[d.id]
	if d.kind == "core" then
		Hud.ammo(d.name, "", nil, false)
	else
		Hud.ammo(d.name, a.mag, if d.kind == "blade" then nil else a.reserve, os.clock() < reloadingUntil)
	end
	ViewModel.setLoaded(a.mag > 0)
end

local function refreshGrenades()
	Hud.grenades(grenades, grenade)
end

local function equip()
	ViewModel.equip(carry[slot])
	refreshAmmo()
end

local function shoot()
	local d = weapon()
	local a = ammo[d.id]
	local char = player.Character
	if not char or a.mag <= 0 or os.clock() < reloadingUntil then
		return false
	end
	a.mag -= 1
	local eye, aim, muzzle = camera.CFrame.Position, Weapons.bend(camera.CFrame).LookVector, ViewModel.muzzle()
	if d.kind == "projectile" then
		send("Launch", Projectiles.mine(d.projectile, eye, aim, muzzle), eye, aim)
	else
		local spread = if zoomed then d.spread else d.hipSpread or d.spread
		local params = Hitbox.shotParams(char)
		local pellets = {}
		for i = 1, d.pellets or 1 do
			local dir = Spread.cone(aim, spread)
			local res = workspace:Raycast(eye, dir * d.range, params)
			local hitPos = if res then res.Position else eye + dir * d.range
			pellets[i] = { hitPos, res and res.Instance }
			Tracers.shot(d, muzzle, hitPos)
			Impacts.shot(res, not d.pellets and (d.headMult ~= nil or d.headInstakill == true))
			if not d.pellets then
				send("Fire", eye, dir, res and res.Instance, hitPos)
			end
		end
		if d.pellets then
			send("Pellets", eye, aim, pellets)
		end
	end
	ViewModel.recoil(d.kick)
	Rumble.shot(d)
	Audio.shot(d.id, char, nil, spin)
	refreshAmmo()
	return true
end

function Weapons.reload()
	if not enabled then
		return
	end
	local d = weapon()
	local a = ammo[d.id]
	if a.mag >= d.mag or a.reserve <= 0 or os.clock() < reloadingUntil then
		return
	end
	reloadingUntil = os.clock() + d.reload
	burstLeft = 0
	send("Reload")
	Weapons.setZoom(false) -- so you see the reload, as in the browser game
	ViewModel.reload(d.reload)
	Audio.own("reload")
	refreshAmmo()
	task.delay(d.reload, function()
		if practising then
			fillAmmo() -- the server isn't counting
		end
		refreshAmmo()
	end)
end

-- Swaps to a slot, or to the next weapon.
function Weapons.swap(to: number?)
	if not enabled then
		return
	end
	to = to or 3 - slot
	if to == slot or Weapons.isCore() then
		return
	end
	slot = to :: number
	burstLeft = 0
	reloadingUntil = 0
	nextShot = os.clock() + 0.25
	send("Swap", slot)
	Audio.own("swap")
	Weapons.setZoom(false)
	equip()
end

-- The Ion Cleaver: flies at whoever the crosshair has locked on to, or cuts the air.
local function slash()
	local d = weapon()
	local a = ammo[d.id]
	local now = os.clock()
	if a.mag <= 0 then
		Audio.own("empty")
		return
	elseif now < nextShot then
		return
	end
	a.mag -= 1
	nextShot = now + d.cooldown
	send("Slash", target)
	local far = false
	if target then
		far = Movement.lunge(target, d, function()
			ViewModel.cut()
			Audio.cut()
		end)
	end
	Audio.swing(true, far)
	ViewModel.slash(if far then d.lungeTime else 0)
	Rumble.shot(d)
	refreshAmmo()
end

-- Everyone you could hurt.
local function foes(): { Model }
	local list = {}
	for _, char in CollectionService:GetTagged("ShocklineUnit") do
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum and hum.Health > 0 and Hitbox.areFoes(player.Character, char :: Model) then
			table.insert(list, char :: Model)
		end
	end
	return list
end

local function findTarget()
	target = nil
	local map = workspace:FindFirstChild("ShocklineMap")
	if weapon().kind == "blade" and ammo.blade.mag > 0 and map then
		target = bladeLock(camera.CFrame.Position, camera.CFrame.LookVector, foes(), Flight.mapParams(map))
	end
end

-- Throws a grenade of the kind that is up, or the other kind if that has run out.
function Weapons.throw()
	local now = os.clock()
	local char = player.Character
	if grenades[grenade] <= 0 then
		Weapons.nextGrenade()
	end
	if not enabled or practising or not char or Weapons.isCore() or grenades[grenade] <= 0 or now < nextThrow then
		return
	end
	nextThrow = now + T.Grenades.cooldown
	Weapons.used.throw += 1
	grenades[grenade] -= 1
	local cf = camera.CFrame
	local hand = (cf * CFrame.new(Vector3.new(-0.2, 0, -0.5) * T.S)).Position
	send("Throw", Projectiles.mine(grenade, cf.Position, cf.LookVector, hand), grenade, cf.Position, cf.LookVector)
	Weapons.setZoom(false)
	ViewModel.throw()
	Audio.own("throw")
	Rumble.play("throw")
	refreshGrenades()
end

-- Brings up the next kind you have any of.
function Weapons.nextGrenade()
	if not enabled then
		return
	end
	local order = T.Grenades.order
	local at = table.find(order, grenade) :: number
	for i = 1, #order - 1 do
		local kind = order[(at + i - 1) % #order + 1]
		if grenades[kind] > 0 then
			grenade = kind
			break
		end
	end
	refreshGrenades()
end

function Weapons.melee()
	if not enabled then
		return
	end
	if weapon().kind == "blade" and ammo.blade.mag > 0 then
		slash()
		return
	end
	local now = os.clock()
	local map = workspace:FindFirstChild("ShocklineMap")
	if now < nextMelee or not map then
		return
	end
	local lunge, core = Party.melee(), Weapons.isCore()
	nextMelee = now + (if core then T.Weapons.core.cooldown else T.meleeCooldown)
	Weapons.used.melee += 1
	if burstLeft > 0 then
		burstLeft = 0
		nextShot += weapon().cooldown - weapon().burstGap -- as on the server (Units.endBurst)
	end
	local who = bladeLock(camera.CFrame.Position, camera.CFrame.LookVector, foes(), Flight.mapParams(map), lunge)
	send("Melee", who)
	Weapons.setZoom(false)
	local function hit()
		Impacts.strike(who :: Model)
		local body = (who :: Model):FindFirstChild("UpperTorso") :: BasePart?
		if core and body then
			Tracers.shot(T.Weapons.arc, ViewModel.muzzle(), body.Position) -- lightning from the core to them
			Audio.zap()
		end
	end
	local far = who ~= nil and Movement.lunge(who, lunge, function(reached)
		ViewModel.strike()
		if reached then
			hit()
		end
	end)
	Audio.swing(false, far, core)
	ViewModel.melee(if far then lunge.lungeTime else 0)
	if who and not far then
		task.delay(T.meleeWindup, function()
			local hum = who:FindFirstChildOfClass("Humanoid")
			if hum and hum.Health > 0 then
				hit()
			end
		end)
	end
end

-- Pulls or lets go of the trigger.
function Weapons.setTrigger(on: boolean)
	firing = on
	if on then
		triggerFresh = true
	end
end

function Weapons.setZoom(on: boolean)
	zoomed = on and enabled and weapon().zoom > 1
	Hud.setScope(zoomed and weapon().scope == true)
	camera.FieldOfView = Settings.get("fov") / (if zoomed then weapon().zoom else 1)
	UserInputService.MouseDeltaSensitivity = Settings.get("mouse") * Weapons.zoomFactor() -- Aim.luau does the same for sticks and touch
end

-- Turned off while there is no match to fight in.
function Weapons.setEnabled(on: boolean)
	enabled = on
	if not on then
		firing, burstLeft = false, 0
		Weapons.setZoom(false)
	end
end

function Weapons.setPractice(on: boolean)
	practising = on
end

function Weapons.isZoomed(): boolean
	return zoomed
end

-- How much slower the view should turn than normal: 1, or less while zoomed.
function Weapons.zoomFactor(): number
	return if zoomed then Settings.get("zoomed") / weapon().zoom else 1
end

-- What is worth a button on a phone just now (Input.luau).
function Weapons.canZoom(): boolean
	return weapon().zoom > 1
end

-- Half empty or worse. Before that, tapping the ammo reloads too.
function Weapons.wantsReload(): boolean
	local d = weapon()
	local a = ammo[d.id]
	return a.mag <= d.mag / 2 and a.reserve > 0 and os.clock() >= reloadingUntil
end

function Weapons.canSwap(): boolean
	return #carry > 1 and not Weapons.isCore()
end

-- The grenade you would throw next and how many you have, then the kind you could change to, if you have any.
function Weapons.nextThrown(): (string, number, string?)
	local up, other = grenade, nil
	for _, kind in T.Grenades.order do
		if kind ~= up and grenades[kind] > 0 then
			other = kind
		end
	end
	if grenades[up] <= 0 and other then
		return other, grenades[other], nil -- Weapons.throw changes to it by itself
	end
	return up, grenades[up], other
end

-- How far a shot goes. The Ion Cleaver has no shot: it reaches whoever it has locked on to.
function Weapons.range(): number
	return weapon().range
end

function Weapons.isBlade(): boolean
	return weapon().kind == "blade"
end

-- The core in Live Wire: fire and melee both swing it, and everything else waits.
function Weapons.isCore(): boolean
	return weapon().kind == "core"
end

function Weapons.isLocked(): boolean
	return target ~= nil
end

-- The server's count, which wins over ours.
function Weapons.setAmmo(id: string, mag: number, reserve: number)
	if ammo[id] then
		ammo[id] = { mag = mag, reserve = reserve }
		refreshAmmo()
	end
end

-- Your guns have changed: picked one up, or a new life.
function Weapons.setCarry(guns: { string }, up: number, counts)
	local was = carry[slot]
	carry, slot, ammo = guns, up, counts
	if carry[slot] ~= was then
		burstLeft, reloadingUntil = 0, 0
		nextShot = os.clock() + 0.3
		firing = false
		Weapons.setZoom(false)
		equip()
	else
		refreshAmmo()
	end
end

function Weapons.setGrenades(counts)
	grenades = counts
	refreshGrenades()
end

function Weapons.has(id: string): boolean
	return ammo[id] ~= nil
end

-- Every frame while alive: bursts for the Carbine, one shot per pull for most others.
function Weapons.step(now: number)
	if not enabled then
		return
	end
	findTarget()
	local d = weapon()
	spin = Spin.after(d, spin, now - lastStep, firing and ammo[d.id].mag > 0 and now >= reloadingUntil)
	lastStep = now
	ViewModel.setSpin(spin)
	if d.kind == "core" then
		if firing then
			Weapons.melee()
		end
		return
	elseif d.kind == "blade" then
		if firing and triggerFresh and now >= nextShot then
			triggerFresh = false
			slash()
		end
		return
	end
	if burstLeft > 0 and now >= nextShot then
		if shoot() then
			burstLeft -= 1
			nextShot = now + (if burstLeft > 0 then d.burstGap else d.cooldown)
		else
			burstLeft = 0
		end
	elseif firing and burstLeft == 0 and now >= nextShot and (d.mode ~= "semi" or triggerFresh) then
		local fresh = triggerFresh
		triggerFresh = false
		if ammo[d.id].mag <= 0 then
			if fresh and ammo[d.id].reserve <= 0 then
				Audio.own("empty")
			end
			Weapons.reload()
		elseif shoot() then
			burstLeft = d.burst - 1
			-- held down, count from when the shot was due: otherwise fast guns fire slower on slow screens
			local due = if d.mode == "auto" then math.max(nextShot, now - 0.04) else now
			nextShot = due + (if burstLeft > 0 then d.burstGap else Spin.cooldown(d, spin))
		end
	end
end

-- A new life: full ammo and the first weapon. Call `equip` once the character is ready.
function Weapons.reset()
	carry, slot = table.clone(T.Loadout), 1
	grenades, grenade = table.clone(T.Grenades.start), T.Grenades.order[1]
	nextThrow, nextMelee = 0, 0
	fillAmmo()
	refreshGrenades()
	burstLeft, reloadingUntil, nextShot = 0, 0, 0
	Weapons.setZoom(false)
end

Weapons.equip = equip

Settings.onChange(function()
	Weapons.setZoom(zoomed)
end)

return Weapons
