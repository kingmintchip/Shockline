-- Movement extras on top of Roblox's own walking and jumping: crouch and jump pads.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local T = require(ReplicatedStorage:WaitForChild("Shockline").Tuning)

local player = Players.LocalPlayer

local Movement = {}

function Movement.setCrouch(on: boolean)
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
		-- EyeLift puts everyone's eyes at the same height, whatever their avatar's shape (Characters/Armor.luau)
		local lift = (char :: Model):GetAttribute("EyeLift") or 0
		hum.CameraOffset = Vector3.new(0, if on then lift - T.crouchDrop else lift, 0)
		hum.WalkSpeed = if on then T.walkSpeed * T.crouchSpeedMult else T.walkSpeed
	end
end

-- ---------------------------------------------------------------- jump pads
-- Straight up, then a drift onto the catwalk once clear of its edge. Step off and on again to ride again.
local pads = {}
local function loadPads()
	local root = workspace:WaitForChild("ShocklineMap", 30)
	local markers = root and root:WaitForChild("Markers", 10)
	if not markers then
		return
	end
	for _, m in markers:GetChildren() do
		if m:GetAttribute("Kind") == "JumpPad" or m:GetAttribute("Kind") == "Lift" then
			table.insert(pads, { pos = m.Position, push = m:GetAttribute("Push"), lift = m:GetAttribute("Kind") == "Lift" })
		end
	end
end
local lastPad, padPush = nil, nil

-- Every frame while alive.
function Movement.step(hum: Humanoid, hrp: BasePart)
	local onGround = hum.FloorMaterial ~= Enum.Material.Air
	local feet = hrp.Position - Vector3.new(0, hum.HipHeight + hrp.Size.Y / 2, 0)
	if onGround then
		local here = nil
		for _, p in pads do
			local off = feet - p.pos
			if Vector2.new(off.X, off.Z).Magnitude < T.padRadius and math.abs(off.Y) < 1.5 then
				here = p
				break
			end
		end
		if here and here ~= lastPad then
			local up = if here.lift then T.padUp * 12.2 / 11.2 else T.padUp
			hrp.AssemblyLinearVelocity = Vector3.new(0, up, 0)
			hum:ChangeState(Enum.HumanoidStateType.Freefall)
			padPush = if here.push then { push = here.push, y = here.pos.Y + T.padRise } else nil
		end
		lastPad = here
	elseif padPush and feet.Y > padPush.y then
		local v = hrp.AssemblyLinearVelocity
		hrp.AssemblyLinearVelocity = Vector3.new(padPush.push.X * T.padDrift, v.Y, padPush.push.Z * T.padDrift)
		padPush = nil
	end
end

-- A new life: forget the last pad.
function Movement.reset()
	lastPad, padPush = nil, nil
end

function Movement.start()
	task.spawn(loadPads)
end

return Movement
