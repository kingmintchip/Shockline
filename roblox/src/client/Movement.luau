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
		hum.CameraOffset = if on then Vector3.new(0, -T.crouchDrop, 0) else Vector3.zero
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
			table.insert(pads, { pos = m.Position, push = m:GetAttribute("Push"), rise = m:GetAttribute("Rise"), lift = m:GetAttribute("Kind") == "Lift" })
		end
	end
end
local lastPad, padPush = nil, nil
local rising, drift = nil, nil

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
			-- a pad with a Rise throws 1.2 m higher than the platform it serves
			local up = if here.rise then math.sqrt(2 * T.gravity * (here.rise + 1.2 * T.S))
				elseif here.lift then T.padUp * 12.2 / 11.2
				else T.padUp
			hrp.AssemblyLinearVelocity = Vector3.new(0, up, 0)
			hum:ChangeState(Enum.HumanoidStateType.Freefall)
			rising, drift = if here.rise then here.pos else nil, nil
			padPush = if here.push then { push = here.push, y = here.pos.Y + (here.rise or T.padRise) } else nil
		end
		lastPad = here
		if not here then
			rising, drift = nil, nil
		end
	elseif padPush and feet.Y > padPush.y then
		local v = hrp.AssemblyLinearVelocity
		drift = padPush.push * T.padDrift
		hrp.AssemblyLinearVelocity = Vector3.new(drift.X, v.Y, drift.Z)
		padPush, rising = nil, nil
	elseif rising then
		-- a high pad goes up between a bridge and a platform: stay over its middle until clear, or you hit your head
		local v = hrp.AssemblyLinearVelocity
		hrp.AssemblyLinearVelocity = Vector3.new((rising.X - feet.X) * 8, v.Y, (rising.Z - feet.Z) * 8)
	elseif drift then
		-- the Humanoid brakes in the air when no key is held; keep drifting unless the player steers
		if hum.MoveDirection.Magnitude > 0.1 then
			drift = nil
		else
			hrp.AssemblyLinearVelocity = Vector3.new(drift.X, hrp.AssemblyLinearVelocity.Y, drift.Z)
		end
	end
end

-- A new life: forget the last pad.
function Movement.reset()
	lastPad, padPush = nil, nil
	rising, drift = nil, nil
end

function Movement.start()
	task.spawn(loadPads)
end

return Movement
