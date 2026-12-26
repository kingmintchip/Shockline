-- The gun you see in your hands: the real one with gloves (ReplicatedStorage.ShocklineModels.<id>, built by
-- shared/Weapons/Guns.luau), or a plain block gun if the guns weren't imported.
-- Recoil only moves this model, never your aim (a standing Shockline rule).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Guns = require(Shared.Weapons.Guns)
local S = T.S

-- The block gun is placed by its middle and the real guns by their grip (their View attribute).
local BLOCK_VIEW = Vector3.new(0.26, -0.27, -0.8) * S
local BLOCK_MUZZLE = Vector3.new(0, 0.05, -0.3) * S

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local ViewModel = {}

local gun: Model? = nil
local place = CFrame.new(BLOCK_VIEW) -- the gun from the camera, this frame
local kick = 0 -- decays every frame
local raise = 0 -- 1 just after a swap, 0 once the gun is up
local reloadStart, reloadTime = 0, 0
local shownColor: Color3? = nil -- what the sleeve bands are painted
local shownHidden: boolean? = nil

local function makeGun(id: string): Model
	local models = ReplicatedStorage:FindFirstChild("ShocklineModels")
	local src = models and models:FindFirstChild(id)
	local m: Model
	if src and src:IsA("Model") then
		m = src:Clone()
	else
		m = Instance.new("Model")
		local body = Instance.new("Part")
		body.Size = if id == "carbine" then Vector3.new(0.07, 0.11, 0.6) * S else Vector3.new(0.05, 0.11, 0.24) * S
		body.Color = Color3.fromRGB(235, 232, 225)
		body.Material = Enum.Material.SmoothPlastic
		body.Parent = m
		local stripe = Instance.new("Part")
		stripe.Size = body.Size * Vector3.new(1.05, 0.25, 0.6)
		stripe.Color = Color3.fromRGB(255, 106, 31)
		stripe.Material = Enum.Material.Neon
		stripe.CFrame = body.CFrame * CFrame.new(0, body.Size.Y * 0.2, 0)
		stripe.Parent = m
		local w = Instance.new("WeldConstraint")
		w.Part0, w.Part1 = body, stripe
		w.Parent = body
		m.PrimaryPart = body
	end
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.CastShadow = false
		end
	end
	m.Parent = camera
	return m
end

function ViewModel.equip(id: string)
	if gun then
		gun:Destroy()
	end
	gun = makeGun(id)
	raise = 1
	reloadTime = 0
	shownColor, shownHidden = nil, nil
end

-- Where shots leave the barrel, in the world.
function ViewModel.muzzle(): Vector3
	local root = gun and gun.PrimaryPart
	local at = root and root:FindFirstChild("Muzzle")
	return camera.CFrame * place * (if at and at:IsA("Attachment") then at.Position else BLOCK_MUZZLE)
end

-- Kick from a shot. Shots in a row add up, to a limit.
function ViewModel.recoil(amount: number)
	kick = math.min(kick + amount * 0.04, 0.25)
end

function ViewModel.punch()
	kick = 0.3
end

-- Dips and tilts the gun for as long as the reload takes. A swap cancels it.
function ViewModel.reload(seconds: number)
	reloadStart, reloadTime = os.clock(), seconds
end

-- Every frame: sits low right, kicks back on each shot, dips to reload, comes up after a swap, sways a little when
-- walking. Hidden while zoomed, as in the browser game, so it never covers the target.
function ViewModel.step(dt: number, now: number, hum: Humanoid?, alive: boolean, zoomed: boolean)
	if not gun or not gun.PrimaryPart then
		return
	end
	kick = math.max(0, kick - dt * 1.2)
	raise = math.max(0, raise - dt * 4)
	local bob = if hum and hum.MoveDirection.Magnitude > 0.1 then math.sin(now * 9) * 0.012 else 0
	local dip = if reloadTime > 0 then math.sin(math.pi * math.clamp((now - reloadStart) / reloadTime, 0, 1)) else 0
	local view = gun:GetAttribute("View") or BLOCK_VIEW
	place = CFrame.new(view + Vector3.new(0, bob - raise * 0.3 - dip * 0.12, kick) * S)
		* CFrame.Angles(kick * 0.6 + dip * 0.6, 0, dip * 0.3)
	gun:PivotTo(camera.CFrame * place)

	local hidden = zoomed or not alive
	if hidden ~= shownHidden then
		shownHidden = hidden
		for _, p in gun:GetDescendants() do
			if p:IsA("BasePart") then
				p.LocalTransparencyModifier = if hidden then 1 else 0
			end
		end
	end
	local char = player.Character
	local color = char and char:GetAttribute("Color")
	if color and color ~= shownColor then
		shownColor = color
		Guns.paintTeam(gun, color)
	end
end

return ViewModel
