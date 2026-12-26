-- Your weapons: ammo, firing, reloading, swapping, melee and zoom. Input.luau decides when; this decides what happens.
-- Shots are raycast here, so hits feel instant; the server re-checks every hit before it counts (server Weapons.luau).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Hitbox = require(Shared.Characters.Hitbox)
local Remotes = Shared:WaitForChild("Remotes")
local Hud = require(script.Parent.Hud)
local Tracers = require(script.Parent.Tracers)
local ViewModel = require(script.Parent.ViewModel)

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local Weapons = {}

local slot = 1
local ammo = {} -- [id] = { mag, reserve }, predicted here, corrected by the server
local firing = false
local triggerFresh = false
local nextShot = 0
local burstLeft = 0
local reloadingUntil = 0
local zoomed = false
local enabled = true -- off between matches

-- Aim help for sticks and thumbs. Aim.luau sets this (it needs Weapons, so Weapons can't require it).
Weapons.bend = function(cf: CFrame): CFrame
	return cf
end

local function fillAmmo()
	for _, id in T.Loadout do
		local d = T.Weapons[id]
		ammo[id] = { mag = d.mag, reserve = d.reserve }
	end
end
fillAmmo()

local function weapon()
	return T.Weapons[T.Loadout[slot]]
end

local function refreshAmmo()
	local d = weapon()
	local a = ammo[d.id]
	Hud.ammo(d.name, a.mag, a.reserve, os.clock() < reloadingUntil)
end

local function equip()
	ViewModel.equip(T.Loadout[slot])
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
	local cf = camera.CFrame
	-- random spread inside a cone of d.spread radians
	local ang = math.random() * math.pi * 2
	local r = math.sqrt(math.random()) * d.spread
	local dir = (Weapons.bend(cf) * CFrame.Angles(math.sin(ang) * r, math.cos(ang) * r, 0)).LookVector
	local res = workspace:Raycast(cf.Position, dir * d.range, Hitbox.shotParams(char))
	local hitPos = if res then res.Position else cf.Position + dir * d.range
	Remotes.Fire:FireServer(cf.Position, dir, res and res.Instance, hitPos)
	Tracers.show(ViewModel.muzzle(), hitPos, d.tracer)
	ViewModel.recoil(d.kick)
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
	Remotes.Reload:FireServer()
	Weapons.setZoom(false) -- so you see the reload, as in the browser game
	ViewModel.reload(d.reload)
	refreshAmmo()
	task.delay(d.reload, refreshAmmo)
end

-- Swaps to a slot, or to the next weapon.
function Weapons.swap(to: number?)
	if not enabled then
		return
	end
	slot = to or (slot % #T.Loadout) + 1
	burstLeft = 0
	reloadingUntil = 0
	nextShot = os.clock() + 0.25
	Remotes.Swap:FireServer(slot)
	Weapons.setZoom(false)
	equip()
end

function Weapons.melee()
	if not enabled then
		return
	end
	Remotes.Melee:FireServer()
	Weapons.setZoom(false)
	ViewModel.melee()
end

-- Pulls or lets go of the trigger.
function Weapons.setTrigger(on: boolean)
	firing = on
	if on then
		triggerFresh = true
	end
end

function Weapons.setZoom(on: boolean)
	zoomed = on and enabled
	camera.FieldOfView = if zoomed then T.fov / weapon().zoom else T.fov
end

-- Turned off while there is no match to fight in.
function Weapons.setEnabled(on: boolean)
	enabled = on
	if not on then
		firing, burstLeft = false, 0
		Weapons.setZoom(false)
	end
end

function Weapons.isZoomed(): boolean
	return zoomed
end

-- How much slower the view should turn than normal: 1, or less while zoomed.
function Weapons.zoomFactor(): number
	return if zoomed then 1 / weapon().zoom else 1
end

function Weapons.range(): number
	return weapon().range
end

-- The server's count, which wins over ours.
function Weapons.setAmmo(id: string, mag: number, reserve: number)
	ammo[id] = { mag = mag, reserve = reserve }
	refreshAmmo()
end

-- Every frame while alive: bursts for the Carbine, one shot per pull for the Pistol.
function Weapons.step(now: number)
	if not enabled then
		return
	end
	local d = weapon()
	if burstLeft > 0 and now >= nextShot then
		if shoot() then
			burstLeft -= 1
			nextShot = now + (if burstLeft > 0 then d.burstGap else d.cooldown)
		else
			burstLeft = 0
		end
	elseif firing and burstLeft == 0 and now >= nextShot and (d.mode ~= "semi" or triggerFresh) then
		triggerFresh = false
		if ammo[d.id].mag <= 0 then
			Weapons.reload()
		elseif shoot() then
			burstLeft = d.burst - 1
			nextShot = now + (if burstLeft > 0 then d.burstGap else d.cooldown)
		end
	end
end

-- A new life: full ammo and the first weapon. Call `equip` once the character is ready.
function Weapons.reset()
	slot = 1
	fillAmmo()
	burstLeft, reloadingUntil, nextShot = 0, 0, 0
	Weapons.setZoom(false)
end

Weapons.equip = equip

return Weapons
