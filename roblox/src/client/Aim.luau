-- Help for aiming with a stick or a thumb. Mouse players get none.
--   * Slowdown: the view turns slower while the crosshair is on an enemy, and while zoomed.
--   * Bend: a shot that would miss an enemy by about 2 degrees or less goes to them instead.
-- Both come from the browser game's controller aiming (aimOverEnemy and magnetize in src/game.js). Neither moves your aim
-- by itself or sees through walls or smoke.
-- Roblox's own camera does the turning, so each player's sensitivity and invert settings there keep working. This only scales
-- how far it turned since the last frame. The look speeds in our own settings go in here too.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Hitbox = require(Shared.Characters.Hitbox)
local Smoke = require(Shared.Smoke)
local Settings = require(script.Parent.Settings)
local Weapons = require(script.Parent.Weapons)
local S = T.S

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local Aim = {}

local MOST_TILT = math.rad(80) -- as Roblox's camera
local JUMP_CUT = 0.6 -- radians in one frame: more than this is a camera reset (a new life), not a turn

local solid = RaycastParams.new()
solid.FilterType = Enum.RaycastFilterType.Include

local function assisted(): boolean
	local using = UserInputService.PreferredInput
	return using == Enum.PreferredInput.Gamepad or using == Enum.PreferredInput.Touch
end

local function clearTo(from: Vector3, to: Vector3): boolean
	local map = workspace:FindFirstChild("ShocklineMap")
	local collision = map and map:FindFirstChild("Collision")
	if not collision then
		return true
	end
	solid.FilterDescendantsInstances = { collision }
	return workspace:Raycast(from, to - from, solid) == nil and not Smoke.hides(from, to)
end

local function isFoe(char: Model): boolean
	local mine = player.Character
	if char == mine then
		return false
	end
	local team = char:GetAttribute("Team")
	return team == nil or mine == nil or team ~= mine:GetAttribute("Team")
end

-- Calls fn(angle from the aim, direction, distance) for the head and chest of every enemy.
local function eachTarget(from: Vector3, look: Vector3, fn: (number, Vector3, number, Vector3) -> ())
	for _, folder in Hitbox.all() do
		local char = folder.Parent
		if char and char:IsA("Model") and isFoe(char) then
			for _, name in { "Head", "Arms" } do -- the arm box is centred on the chest
				local part = folder:FindFirstChild(name)
				if part and part:IsA("BasePart") then
					local off = part.Position - from
					local dist = off.Magnitude
					if dist > 0.1 then
						fn(math.acos(math.clamp(off.Unit:Dot(look), -1, 1)), off.Unit, dist, part.Position)
					end
				end
			end
		end
	end
end

local function overEnemy(): boolean
	local cf = camera.CFrame
	local over = false
	eachTarget(cf.Position, cf.LookVector, function(angle, _, dist, at)
		if not over and dist < T.Assist.range and angle < T.Assist.slowCone + 0.5 * S / dist and clearTo(cf.Position, at) then
			over = true
		end
	end)
	return over
end

-- Where a shot aimed along `cf` should go, before spread.
function Aim.bend(cf: CFrame): CFrame
	if not assisted() then
		return cf
	end
	local best, bestDir = T.Assist.bend, nil
	eachTarget(cf.Position, cf.LookVector, function(angle, dir, _, at)
		if angle < best and clearTo(cf.Position, at) then
			best, bestDir = angle, dir
		end
	end)
	return if bestDir then CFrame.lookAlong(cf.Position, bestDir) else cf
end

-- Whether a shot fired now would hit an enemy, leaving out spread. For the red crosshair, so it counts for a mouse too.
function Aim.onTarget(): boolean
	if Weapons.isBlade() then
		return Weapons.isLocked()
	end
	local cf = Aim.bend(camera.CFrame)
	local hit = workspace:Raycast(cf.Position, cf.LookVector * Weapons.range(), Hitbox.shotParams(player.Character))
	local folder = hit and hit.Instance.Parent
	local char = folder and folder.Name == "Hitbox" and folder.Parent
	return if hit and char and char:IsA("Model") then isFoe(char) and not Smoke.hides(cf.Position, hit.Position) else false
end

local lastLook: Vector3? = nil

-- Just after Roblox's camera has turned: give back part of the turn, or add to it.
local function step()
	local cf = camera.CFrame
	local look = cf.LookVector
	local last = lastLook
	lastLook = look
	if not last or not assisted() or camera.CameraType ~= Enum.CameraType.Custom or player.CameraMode ~= Enum.CameraMode.LockFirstPerson then
		return
	end
	local speed = Settings.get(if UserInputService.PreferredInput == Enum.PreferredInput.Touch then "touch" else "stick")
	local keep = speed * Weapons.zoomFactor() * (if overEnemy() then T.Assist.slow else 1)
	if keep == 1 or look:Angle(last) < 1e-5 or look:Angle(last) > JUMP_CUT then
		return
	end
	-- Turn and tilt are scaled apart, so the view never rolls.
	local yaw0, yaw1 = math.atan2(-last.X, -last.Z), math.atan2(-look.X, -look.Z)
	local pitch0, pitch1 = math.asin(math.clamp(last.Y, -1, 1)), math.asin(math.clamp(look.Y, -1, 1))
	local turn = (yaw1 - yaw0 + math.pi) % (2 * math.pi) - math.pi
	local to = CFrame.new(cf.Position) * CFrame.fromEulerAnglesYXZ(math.clamp(pitch0 + (pitch1 - pitch0) * keep, -MOST_TILT, MOST_TILT), yaw0 + turn * keep, 0)
	camera.CFrame = to
	lastLook = to.LookVector
end

function Aim.start()
	Weapons.bend = Aim.bend
	RunService:BindToRenderStep("ShocklineAim", Enum.RenderPriority.Camera.Value + 1, step)
end

return Aim
