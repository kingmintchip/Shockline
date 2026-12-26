-- Movement extras on top of Roblox's own walking and jumping: crouch and jump pads (shared/Pads).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Pads = require(Shared.Pads)

local player = Players.LocalPlayer

local Movement = {}

local crouched = false

function Movement.setCrouch(on: boolean)
	crouched = on
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
		-- EyeLift puts everyone's eyes at the same height, whatever their avatar's shape (Characters/Armor.luau)
		local lift = (char :: Model):GetAttribute("EyeLift") or 0
		hum.CameraOffset = Vector3.new(0, if on then lift - T.crouchDrop else lift, 0)
		hum.WalkSpeed = if on then T.walkSpeed * T.crouchSpeedMult else T.walkSpeed
	end
end

function Movement.isCrouched(): boolean
	return crouched
end

-- ---------------------------------------------------------------- jump pads
local rider = nil

-- Every frame while alive.
function Movement.step(hum: Humanoid, hrp: BasePart)
	if rider then
		rider.step(hum, hrp)
	end
end

-- A new life: forget the last pad.
function Movement.reset()
	if rider then
		rider.reset()
	end
end

function Movement.start()
	task.spawn(function()
		local root = workspace:WaitForChild("ShocklineMap", 30)
		if root then
			rider = Pads.rider(Pads.list(root))
		end
	end)
end

return Movement
