-- The gun you see in your hands. A placeholder block gun, or an imported one (ReplicatedStorage.ShocklineModels.<id>).
-- Recoil only moves this model, never your aim (a standing Shockline rule).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local T = require(ReplicatedStorage:WaitForChild("Shockline").Tuning)
local S = T.S

local camera = workspace.CurrentCamera

local ViewModel = {}

local gun: Model? = nil
local kick = 0 -- decays every frame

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
end

function ViewModel.muzzle(): Vector3
	return (camera.CFrame * CFrame.new(0.26 * S, -0.22 * S, -1.1 * S)).Position
end

-- Kick from a shot. Shots in a row add up, to a limit.
function ViewModel.recoil(amount: number)
	kick = math.min(kick + amount * 0.04, 0.25)
end

function ViewModel.punch()
	kick = 0.3
end

-- Every frame: sits low right (centred when zoomed), kicks back on each shot, sways a little when walking.
function ViewModel.step(dt: number, now: number, hum: Humanoid?, alive: boolean, zoomed: boolean)
	if not gun or not gun.PrimaryPart then
		return
	end
	kick = math.max(0, kick - dt * 1.2)
	local bob = if hum and hum.MoveDirection.Magnitude > 0.1 then math.sin(now * 9) * 0.012 * S else 0
	local place = CFrame.new(0.26 * S, -0.27 * S + bob, -0.8 * S + kick * S) * CFrame.Angles(kick * 0.6, 0, 0)
	if zoomed then
		place = CFrame.new(0, -0.16 * S, -0.75 * S + kick * S)
	end
	gun:PivotTo(camera.CFrame * place)
	for _, p in gun:GetDescendants() do
		if p:IsA("BasePart") then
			p.LocalTransparencyModifier = if alive then 0 else 1
		end
	end
end

return ViewModel
