-- Movement extras on top of Roblox's own walking and jumping: crouch, jump pads (shared/Pads), being thrown by blasts,
-- and lunging at someone with the Ion Cleaver or a melee strike.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Float = require(Shared.Float)
local Orrery = require(Shared.Orrery)
local Pads = require(Shared.Pads)
local Water = require(Shared.Water)
local Goo = require(Shared.Goo)

local Audio = require(script.Parent.Audio)

local player = Players.LocalPlayer

local Movement = {}

local crouched = false

-- Your walking speed: slower crouched, slower wading or in goo, and slower the more frost the Chill Ray has put on you.
local function pace(hum: Humanoid)
	local chill = (hum.Parent :: Instance):GetAttribute("Chill") or 0
	local speed = T.walkSpeed * (if crouched then T.crouchSpeedMult else 1) * (1 - T.Chill.slow * chill) * Water.pace(hum) * Goo.pace(hum)
	if math.abs(hum.WalkSpeed - speed) > 0.01 then
		hum.WalkSpeed = speed
	end
end

function Movement.setCrouch(on: boolean)
	crouched = on
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
		-- EyeLift puts everyone's eyes at the same height, whatever their avatar's shape (Characters/Armor.luau)
		local lift = (char :: Model):GetAttribute("EyeLift") or 0
		hum.CameraOffset = Vector3.new(0, if on then lift - T.crouchDrop else lift, 0)
		pace(hum)
	end
end

function Movement.isCrouched(): boolean
	return crouched
end

-- ---------------------------------------------------------------- jump pads
local rider = nil

-- ---------------------------------------------------------------- blasts and lunges
local thrown: Vector3? = nil -- sideways speed from a blast, kept up while you are in the air
local thrownAt = 0
local prey: { char: Model, rule: any, ends: number, done: (reached: boolean) -> () }? = nil

-- A blast throws you. Works for your own Comet at your feet, too.
function Movement.push(velocity: Vector3)
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not hrp or not hum or hum.Health <= 0 then
		return
	end
	hum:ChangeState(Enum.HumanoidStateType.Freefall)
	hrp.AssemblyLinearVelocity += velocity
	local v = hrp.AssemblyLinearVelocity
	thrown, thrownAt = Vector3.new(v.X, 0, v.Z), os.clock()
end

local function offTo(rule, hrp: BasePart, their: BasePart): Vector3
	local off = their.Position - hrp.Position
	return if rule.flat then Vector3.new(off.X, 0, off.Z) else off
end

-- Flies you at a character. `rule` is T.Weapons.blade or Party.melee(); `done` is called when you get there or give up.
-- Returns false if they are already in reach.
function Movement.lunge(at: Model, rule: any, done: (reached: boolean) -> ()): boolean
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local their = at:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hrp or not their or offTo(rule, hrp, their).Magnitude <= rule.hitRange then
		return false
	end
	prey = { char = at, rule = rule, ends = os.clock() + rule.lungeTime, done = done }
	return true
end

local function stepLunge(hum: Humanoid, hrp: BasePart)
	local p = prey :: any
	local their = p.char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local rule = p.rule
	local off = if their and p.char:IsDescendantOf(workspace) then offTo(rule, hrp, their) else nil
	local reached = off ~= nil and off.Magnitude < rule.stopAt
	if not off or reached or os.clock() > p.ends then
		prey = nil
		hrp.AssemblyLinearVelocity *= 0.2 -- stop where the cut lands instead of sailing past
		p.done(reached)
		return
	end
	hum:ChangeState(Enum.HumanoidStateType.Freefall)
	local up = if rule.flat then math.max(hrp.AssemblyLinearVelocity.Y, rule.rise) else rule.rise
	hrp.AssemblyLinearVelocity = off.Unit * rule.lungeSpeed + Vector3.new(0, up, 0)
end

-- Before every physics step while alive (RunService.PreSimulation).
function Movement.step(hum: Humanoid, hrp: BasePart, dt: number)
	pace(hum)
	Orrery.shove(workspace:FindFirstChild("ShocklineMap"), hum, hrp)
	Pads.steady(hum, hrp)
	if prey then
		stepLunge(hum, hrp)
		return
	end
	Float.lift(hum, hrp, dt)
	if thrown then
		-- as on the jump pads: the Humanoid brakes in the air when no key is held, so keep the speed until you steer or land
		-- FloorMaterial still names the floor on the way up, until well clear of it
		local falling = hrp.AssemblyLinearVelocity.Y <= 1
		local landed = falling and hum.FloorMaterial ~= Enum.Material.Air and os.clock() - thrownAt > 0.15
		if landed or hum.MoveDirection.Magnitude > 0.1 and os.clock() - thrownAt > 0.25 then
			thrown = nil
		else
			local side = thrown :: Vector3
			hrp.AssemblyLinearVelocity = Vector3.new(side.X, hrp.AssemblyLinearVelocity.Y, side.Z)
		end
	end
	if rider then
		local before = hrp.AssemblyLinearVelocity.Y
		rider.step(hum, hrp)
		if hrp.AssemblyLinearVelocity.Y - before > T.jumpVel then
			Audio.own("land", 0.83) -- thrown up by one
		end
	end
end

-- A new life: forget the last pad, and read the pads again, since the map may have changed.
function Movement.reset()
	thrown, prey = nil, nil
	rider = nil
	local root = workspace:WaitForChild("ShocklineMap", 30)
	if root then
		rider = Pads.rider(Pads.list(root))
	end
end

return Movement
