-- What the core in Live Wire looks like: a glowing ball in a shimmering shell. Lying on the map (Wire.luau), in your hand
-- (ViewModel.luau) and in anyone else's (HeldGuns.luau).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local T = require(ReplicatedStorage:WaitForChild("Shockline").Tuning)
local Tracers = require(script.Parent.Tracers)
local S = T.S

local CoreLook = {}

local BALL, SHELL = 0.32 * S, 0.5 * S -- radius of each at scale 1, as in the browser game (coreModel in src/modes.js)
local WHITE = Color3.new(1, 1, 1)

local function sphere(name: string, radius: number, at: CFrame, material: Enum.Material, transparency: number): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = Enum.PartType.Ball
	p.Size = Vector3.one * radius * 2
	p.CFrame = at
	p.Material = material
	p.Color = T.Wire.color
	p.Transparency = transparency
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Massless = true
	return p
end

-- A small invisible part "Grip", with the core `at` this far from it and welded to it.
function CoreLook.make(scale: number, at: Vector3, light: boolean): Model
	local m = Instance.new("Model")
	m.Name = "Core"
	local grip = sphere("Grip", 0.05, CFrame.identity, Enum.Material.SmoothPlastic, 1)
	grip.Parent = m
	m.PrimaryPart = grip
	local ball = sphere("Ball", BALL * scale, CFrame.new(at), Enum.Material.Neon, 0)
	local shell = sphere("Shell", SHELL * scale, CFrame.new(at), Enum.Material.ForceField, 0)
	if light then
		local glow = Instance.new("PointLight")
		glow.Color = T.Wire.color
		glow.Range = 5 * S
		glow.Brightness = 0.6 -- brighter washes out Confetti's white floor
		glow.Parent = ball
	end
	for _, p in { ball, shell } do
		p.Parent = m
		local w = Instance.new("Weld")
		w.Part0, w.Part1 = grip, p
		w.C0 = p.CFrame
		w.Parent = p
	end
	local muzzle = Instance.new("Attachment")
	muzzle.Name = "Muzzle"
	muzzle.CFrame = CFrame.new(at)
	muzzle.Parent = grip
	return m
end

-- One spark crawling out of a core at `at`.
function CoreLook.spark(at: Vector3, scale: number)
	local out = Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5)
	if out.Magnitude > 0.01 then
		Tracers.show(at, at + out.Unit * SHELL * scale * (1 + math.random() * 0.4), WHITE, 0.05, 0.08)
	end
end

return CoreLook
