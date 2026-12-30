-- Blasts and cuts, drawn on this client: a ball of light that swells and fades, a flash, and a jolt to your gun if you
-- are close (never to your aim: a standing Shockline rule).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local T = require(ReplicatedStorage:WaitForChild("Shockline").Tuning)
local Quality = require(script.Parent.Quality)
local S = T.S

local camera = workspace.CurrentCamera

local Effects = {}

type Ball = { part: BasePart, light: PointLight, start: number, time: number, size: number }
local balls: { Ball } = {}
local shake = 0

local function ball(at: Vector3, color: Color3, size: number, seconds: number)
	local p = Instance.new("Part")
	p.Shape = Enum.PartType.Ball
	p.Size = Vector3.one * size * 0.4
	p.Position = at
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Color = color
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = math.min(size * 2, 60)
	light.Brightness = 6
	light.Enabled = Quality.level() > 0.5
	light.Parent = p
	p.Parent = workspace
	table.insert(balls, { part = p, light = light, start = os.clock(), time = seconds, size = size })
end

-- kind: one of T.Projectiles, or "cut" for an Ion Cleaver hit.
function Effects.boom(kind: string, at: Vector3)
	if kind == "cut" then
		ball(at, T.Weapons.blade.tracer, 1.6 * S, 0.22)
		return
	end
	local d = T.Projectiles[kind]
	if d.direct then -- a disc breaks up without a blast
		ball(at, d.color, 0.8 * S, 0.15)
		return
	end
	ball(at, d.color, d.radius * 1.1, 0.35)
	ball(at, Color3.new(1, 1, 1), d.radius * 0.5, 0.18)
	if d.push > 0 then
		shake = math.max(shake, math.clamp(0.5 - (at - camera.CFrame.Position).Magnitude / (25 * S), 0, 0.5))
	end
end

-- Every frame.
function Effects.step(dt: number, now: number)
	for i = #balls, 1, -1 do
		local b = balls[i]
		local t = (now - b.start) / b.time
		if t >= 1 then
			b.part:Destroy()
			table.remove(balls, i)
		else
			local out = 1 - (1 - t) ^ 3
			b.part.Size = Vector3.one * b.size * (0.4 + 0.6 * out)
			b.part.Transparency = 0.1 + 0.9 * t
			b.light.Brightness = 6 * (1 - t)
		end
	end
	shake *= math.exp(-7 * dt)
end

-- Jolts your gun: a melee strike given or taken.
function Effects.knock(amount: number)
	shake = math.max(shake, amount)
end

-- How far the gun in your hands is thrown about right now.
function Effects.jolt(): CFrame
	if shake < 0.01 then
		return CFrame.identity
	end
	local function r(): number
		return (math.random() - 0.5) * shake * 0.25
	end
	return CFrame.new(r() * 0.3 * S, r() * 0.3 * S, 0) * CFrame.Angles(r(), r(), r())
end

return Effects
