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

-- ---------------------------------------------------------------- drawn blasts
-- Comets, Bounce Orbs and grenades burst like a comic book explosion: layers of solid balls, the brightest in front and the
-- first to go, with streaks and embers. Nothing fades, because glowing parts that do are drawn one by one (phones).
type Layer = { count: number, spread: number, small: number, big: number, near: number, life: number }
local LAYERS: { Layer } = { -- from the back to the front; spread, sizes and near are shares of the blast's width
	{ count = 9, spread = 0.36, small = 0.3, big = 0.46, near = -0.12, life = 1 },
	{ count = 8, spread = 0.27, small = 0.3, big = 0.42, near = 0.04, life = 0.88 },
	{ count = 6, spread = 0.16, small = 0.28, big = 0.38, near = 0.2, life = 0.72 },
	{ count = 3, spread = 0.06, small = 0.26, big = 0.34, near = 0.36, life = 0.5 },
}
local STREAKS, EMBERS = 10, 8
local LASTS = 0.45 -- seconds
local GROWN = 0.3 -- how much of its life a ball grows for, before it shrinks away
local ROOM, LEAST = 1.1, 0.3 -- a blast nearer than this many of its widths is drawn smaller, down to LEAST, so that it never blinds you
local WIDEST = 0.35 -- a ball is never wider than this share of how far away it is, twice over, so none fills your screen
local MOST = 220 -- parts at once; the oldest make way

type Look = { layers: { Color3 }, streak: Color3, ember: Color3, light: Color3 }
local FIRE: Look = {
	layers = { Color3.fromRGB(225, 45, 5), Color3.fromRGB(185, 108, 4), Color3.fromRGB(255, 205, 50), Color3.fromRGB(255, 245, 205) },
	streak = Color3.fromRGB(255, 215, 90), ember = Color3.fromRGB(255, 106, 31), light = Color3.fromRGB(255, 176, 96),
}
-- The same blast in cyan, so that an Orb or a Pulse still can't be taken for a Comet or a Frag.
local ION: Look = {
	layers = { Color3.fromRGB(10, 50, 190), Color3.fromRGB(4, 110, 185), Color3.fromRGB(50, 215, 255), Color3.fromRGB(215, 250, 255) },
	streak = Color3.fromRGB(110, 235, 255), ember = Color3.fromRGB(40, 150, 255), light = Color3.fromRGB(63, 246, 255),
}
local LOOKS: { [string]: Look } = { comet = FIRE, frag = FIRE, orb = ION, pulse = ION }

type Bit = { part: BasePart, born: number, life: number, kind: "ball" | "streak" | "ember", at: Vector3, out: Vector3, size: number, turn: CFrame }
local bits: { Bit } = {}
local spare: { [string]: { BasePart } } = { ball = {}, block = {} }
local folder = Instance.new("Folder")
folder.Name = "Blasts"
local AWAY = CFrame.new(0, -500, 0)

local function between(a: number, b: number): number
	return a + math.random() * (b - a)
end

local function take(shape: string, color: Color3): BasePart
	local p = table.remove(spare[shape])
	if not p then
		local new = Instance.new("Part")
		new.Name = shape
		new.Shape = if shape == "ball" then Enum.PartType.Ball else Enum.PartType.Block
		new.Material = Enum.Material.Neon
		new.Anchored = true
		new.CanCollide = false
		new.CanQuery = false
		new.CanTouch = false
		new.CastShadow = false
		new.CFrame = AWAY
		new.Parent = folder
		p = new
	end
	(p :: BasePart).Color = color
	return p :: BasePart
end

local function put(i: number)
	local p = (table.remove(bits, i) :: Bit).part
	p.CFrame = AWAY
	table.insert(spare[p.Name], p)
end

local function burst(look: Look, at: Vector3, wide: number)
	folder.Parent = workspace
	local now, level = os.clock(), Quality.level()
	local to = camera.CFrame.Position - at
	wide *= math.clamp(to.Magnitude / (wide * ROOM), LEAST, 1)
	to = if to.Magnitude > 0.1 then to.Unit else Vector3.yAxis
	local side = to:Cross(if math.abs(to.Y) > 0.9 then Vector3.xAxis else Vector3.yAxis).Unit
	local up = side:Cross(to)
	-- any way that is square to the eye, so the layers stay in order as you see them
	local function around(): Vector3
		local a = between(0, 2 * math.pi)
		return side * math.cos(a) + up * math.sin(a)
	end
	for i, l in LAYERS do
		local n = math.max(2, math.ceil(l.count * level))
		local fill = (l.count / n) ^ 0.25 -- fewer balls are bigger ones
		local first = between(0, 2 * math.pi)
		for k = 1, n do -- spread evenly, or few balls leave gaps
			local a = first + (k + between(-0.25, 0.25)) * 2 * math.pi / n
			local out = (side * math.cos(a) + up * math.sin(a)) * l.spread * between(0.8, 1.1) + to * l.near
			table.insert(bits, {
				part = take("ball", look.layers[i]), born = now, life = LASTS * l.life * between(0.85, 1), kind = "ball",
				at = at, out = out * wide, size = wide * fill * between(l.small, l.big), turn = CFrame.identity,
			})
		end
	end
	if level > 0.25 then
		for _ = 1, math.ceil(STREAKS * level) do
			local d = around()
			table.insert(bits, {
				part = take("block", look.streak), born = now, life = between(0.2, 0.32), kind = "streak",
				at = at, out = d * wide * between(0.75, 1.05), size = wide * between(0.2, 0.45), turn = CFrame.lookAt(Vector3.zero, d),
			})
		end
		for _ = 1, math.ceil(EMBERS * level) do
			local d = (around() + Vector3.new(0, 0.5, 0)).Unit
			table.insert(bits, {
				part = take("block", look.ember), born = now, life = between(0.5, 0.8), kind = "ember",
				at = at, out = d * wide * between(0.7, 1.2), size = wide * between(0.025, 0.05), turn = CFrame.Angles(between(0, 6), between(0, 6), 0),
			})
		end
	end
	while #bits > MOST do
		put(1)
	end
end

local function show(b: Bit, t: number)
	local out = 1 - (1 - t) ^ 3
	if b.kind == "ball" then
		local grown = math.min(1, t / GROWN)
		local pos = b.at + b.out * (0.35 + 0.65 * out)
		local size = b.size * (if t < GROWN then 0.35 + 0.65 * (1 - (1 - grown) ^ 2) else 1 - ((t - GROWN) / (1 - GROWN)) ^ 2)
		local room = (pos - camera.CFrame.Position).Magnitude
		b.part.Size = Vector3.one * math.max(0.05, math.min(size, 2 * WIDEST * room))
		b.part.CFrame = CFrame.new(pos)
	elseif b.kind == "streak" then
		local thin = math.max(0.05, b.size * 0.06 * (1 - t))
		b.part.Size = Vector3.new(thin, thin, math.max(0.05, b.size * (1 - t * t)))
		b.part.CFrame = CFrame.new(b.at + b.out * (0.4 + 0.6 * out)) * b.turn
	else
		b.part.Size = Vector3.one * math.max(0.05, b.size * math.min(1, (1 - t) * 3))
		b.part.CFrame = CFrame.new(b.at + b.out * out - Vector3.new(0, 1.2 * S * t * t, 0)) * b.turn
	end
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
	local look = LOOKS[kind] or FIRE
	burst(look, at, d.radius * 1.1)
	ball(at, look.light, d.radius * 0.3, 0.3) -- lights up what is around it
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
	for i = #bits, 1, -1 do
		local b = bits[i]
		local t = (now - b.born) / b.life
		if t >= 1 then
			put(i)
		else
			show(b, math.max(0, t))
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
