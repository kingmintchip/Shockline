-- Kill effects: what the killer has chosen to see where someone falls, on top of the usual death (Ragdolls.luau). Everyone
-- sees it. Only paper, soap and light: nothing here may look like blood or part of a body (content rating), glow cyan or red
-- (shields), or use a team's colour.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Quality = require(script.Parent.Quality)
local S = T.S

local KillFx = {}

local PINK, YELLOW, MINT = Color3.fromRGB(255, 104, 196), Color3.fromRGB(255, 222, 74), Color3.fromRGB(120, 232, 150)
local LILAC, WHITE = Color3.fromRGB(186, 142, 255), Color3.fromRGB(250, 246, 238)

local function between(a: number, b: number): number
	return a + math.random() * (b - a)
end

local function around(up: number): Vector3
	local a = between(0, 2 * math.pi)
	return Vector3.new(math.cos(a), up, math.sin(a)).Unit
end

type Bit = {
	part: BasePart, born: number, life: number, size: Vector3,
	pos: Vector3, vel: Vector3, -- studs, studs a second
	drag: number, fall: number, -- how fast it slows down, and how fast it speeds up downwards (or up, if negative)
	turn: CFrame, spin: Vector3,
	look: "shrink" | "bubble" | "ray",
	sway: number,
}
type Effect = { count: number, make: (i: number) -> any }

-- Metres here; play() turns them into studs.
local EFFECTS: { [string]: Effect } = {
	-- a party popper: paper squares that shoot up and flutter down
	kill_confetti = {
		count = 40,
		make = function(i)
			return {
				color = ({ PINK, YELLOW, MINT, LILAC, WHITE })[i % 5 + 1], neon = i % 2 == 0, size = Vector3.new(0.10, 0.065, 0.012),
				vel = around(between(0.8, 2.6)) * between(2.5, 6), drag = 2.6, fall = 5, life = between(1.3, 2.1),
				spin = Vector3.new(between(-9, 9), between(-9, 9), between(-9, 9)), look = "shrink",
			}
		end,
	},
	-- soap bubbles that wobble upwards and pop
	kill_bubbles = {
		count = 18,
		make = function(i)
			return {
				color = ({ LILAC, PINK, WHITE })[i % 3 + 1], ball = true, size = Vector3.one * between(0.08, 0.26), glass = true,
				vel = around(between(0.2, 1.2)) * between(0.6, 1.8), drag = 1.2, fall = -1.6, life = between(1.1, 2.2),
				spin = Vector3.zero, look = "bubble",
			}
		end,
	},
	-- an atomic starburst, off a diner sign: long rays that shoot out and thin away
	kill_sparkle = {
		count = 22,
		make = function(i)
			return {
				color = ({ YELLOW, WHITE, PINK })[i % 3 + 1], neon = true, size = Vector3.new(0.035, 0.035, between(0.35, 0.75)),
				vel = around(between(-0.5, 1.2)) * between(5, 9), drag = 6, fall = 0, life = between(0.45, 0.8), spin = Vector3.zero, look = "ray",
			}
		end,
	},
}
KillFx.effects = EFFECTS

local STILL = 0.3 -- seconds in, when its picture is taken
local MOST = 160 -- parts at once; the oldest make way
local bits: { Bit } = {}
local spare: { [string]: { BasePart } } = { ball = {}, block = {} }
local folder = Instance.new("Folder")
folder.Name = "KillFx"
local AWAY = CFrame.new(0, -500, 0)

local function newPart(ball: boolean?): BasePart
	local new = Instance.new("Part")
	new.Name = if ball then "ball" else "block"
	new.Shape = if ball then Enum.PartType.Ball else Enum.PartType.Block
	new.Anchored = true
	new.CanCollide = false
	new.CanQuery = false
	new.CanTouch = false
	new.CastShadow = false
	return new
end

local function takePart(ball: boolean?): BasePart
	local p = table.remove(spare[if ball then "ball" else "block"])
	if p then
		return p
	end
	local new = newPart(ball)
	new.Parent = folder
	return new
end

local function put(i: number)
	local p = (table.remove(bits, i) :: Bit).part
	p.CFrame = AWAY
	table.insert(spare[p.Name], p)
end

-- Sets a part off from `at`, the way `m` (what an effect's make gives) says.
local function launch(p: BasePart, m: any, at: Vector3, now: number): Bit
	p.Color = m.color
	p.Material = if m.neon then Enum.Material.Neon elseif m.glass then Enum.Material.Glass else Enum.Material.SmoothPlastic
	p.Transparency = if m.glass then 0.45 else 0
	p.Size = m.size * S
	local pos = at + Vector3.new(between(-0.2, 0.2), between(-0.4, 0.4), between(-0.2, 0.2)) * S * (if m.look == "ray" then 0.3 else 1)
	local turn = if m.look == "ray" then CFrame.lookAt(Vector3.zero, m.vel) else CFrame.Angles(between(0, 6), between(0, 6), 0)
	p.CFrame = CFrame.new(pos) * turn
	return {
		part = p, born = now, life = m.life, size = m.size * S, pos = pos, vel = m.vel * S, drag = m.drag, fall = m.fall * S,
		turn = turn, spin = m.spin, look = m.look, sway = between(0, 6),
	}
end

-- Moves it on by `dt` seconds. False once it is over.
local function fly(b: Bit, dt: number, now: number): boolean
	local t = (now - b.born) / b.life
	if t >= 1 then
		return false
	end
	b.vel = b.vel * math.exp(-b.drag * dt) - Vector3.new(0, b.fall * dt, 0)
	b.pos += b.vel * dt
	if b.look == "ray" then
		b.part.Size = b.size * Vector3.new(1 - t, 1 - t, 1 - t * t)
		b.part.CFrame = CFrame.new(b.pos) * b.turn
	elseif b.look == "bubble" then
		local sway = Vector3.new(math.sin(now * 3 + b.sway), 0, math.cos(now * 2.6 + b.sway)) * 0.05 * S
		b.part.Size = b.size * math.min(1, 0.3 + t * 5) * (if t > 0.94 then 1.35 else 1) -- it swells just before it pops
		b.part.CFrame = CFrame.new(b.pos + sway)
	else
		b.turn *= CFrame.Angles(b.spin.X * dt, b.spin.Y * dt, b.spin.Z * dt)
		b.part.Size = b.size * math.min(1, (1 - t) * 4)
		b.part.CFrame = CFrame.new(b.pos) * b.turn
	end
	return true
end

-- Plays an effect at the middle of whoever fell. The locker uses it too, to show one.
function KillFx.play(id: string?, at: Vector3?)
	local effect = if id then EFFECTS[id] else nil
	if not effect or not at then
		return
	end
	folder.Parent = workspace
	local now = os.clock()
	for i = 1, math.max(6, math.floor(effect.count * Quality.level())) do
		local m = effect.make(i)
		table.insert(bits, launch(takePart(m.ball), m, at, now))
	end
	while #bits > MOST do
		put(1)
	end
end

-- Every frame.
function KillFx.step(dt: number, now: number)
	for i = #bits, 1, -1 do
		if not fly(bits[i], dt, now) then
			put(i)
		end
	end
end

-- An effect a moment after it starts, for a picture (Preview.luau).
function KillFx.still(id: string): Model?
	local effect = EFFECTS[id]
	if not effect then
		return nil
	end
	local model = Instance.new("Model")
	for i = 1, effect.count do
		local m = effect.make(i)
		local bit = launch(newPart(m.ball), m, Vector3.zero, 0)
		bit.part.Parent = model
		for k = 1, 12 do
			fly(bit, STILL / 12, k * STILL / 12)
		end
	end
	return model
end

return KillFx
