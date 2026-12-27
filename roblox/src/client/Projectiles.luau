-- Comets, Bounce Orbs, Saucer discs and grenades as this client sees them. Each flies here on the same path as on the server
-- (shared/Projectiles.luau) until the server says it has burst. Your own start the moment you fire, without waiting.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Flight = require(Shared.Projectiles)
local Audio = require(script.Parent.Audio)
local Effects = require(script.Parent.Effects)
local Impacts = require(script.Parent.Impacts)

local player = Players.LocalPlayer

local Projectiles = {}

local SCALE = { frag = 1.4, pulse = 1.4, comet = 1.6, disc = 2.4 } -- bigger than life, to be seen coming
local EASE = 0.15 -- seconds to glide onto the true path: from the gun's barrel, as the path starts at the eye
local WAIT = 1 -- how long a copy waits, hidden, for the server to say where it burst

type Shown = { flight: Flight.Flight, model: Model, offset: Vector3, since: number, spin: CFrame, done: number? }
local shown: { [string]: Shown } = {} -- by the server's id, or by our own token until it answers
local nextToken = 0
local params: RaycastParams? = nil
local paramsMap: Instance? = nil -- the map they are for: each match may bring a new one

local function mapParams(): RaycastParams
	if not params or not paramsMap or paramsMap.Parent ~= workspace then
		local map = workspace:WaitForChild("ShocklineMap")
		map:WaitForChild("Collision")
		params, paramsMap = Flight.mapParams(map), map
	end
	return params :: RaycastParams
end

local function makeModel(kind: string): Model
	local d = T.Projectiles[kind]
	local models = ReplicatedStorage:FindFirstChild("ShocklineModels")
	local src = models and models:FindFirstChild(kind)
	local m: Model
	if src then
		m = (src :: Model):Clone()
		m:ScaleTo(SCALE[kind] or 1)
	else
		m = Instance.new("Model")
		local p = Instance.new("Part")
		p.Shape = Enum.PartType.Ball
		p.Size = Vector3.one * d.size * 2
		p.Material = Enum.Material.Neon
		p.Color = if kind == "orb" then Color3.fromRGB(159, 248, 255) else d.color
		p.Parent = m
		m.PrimaryPart = p
		if kind == "orb" then
			local halo = p:Clone()
			halo.Size = Vector3.one * d.size * 3.6
			halo.Color = d.color
			halo.Transparency = 0.65
			halo.Parent = m
		end
	end
	for _, p in m:GetDescendants() do
		if p:IsA("BasePart") then
			p.Anchored = true
			p.CanCollide = false
			p.CanQuery = false
			p.CanTouch = false
			p.CastShadow = false
		end
	end
	local root = m.PrimaryPart :: BasePart
	local a, b = Instance.new("Attachment"), Instance.new("Attachment")
	a.Position, b.Position = Vector3.new(0, d.size, 0), Vector3.new(0, -d.size, 0)
	a.Parent, b.Parent = root, root
	local trail = Instance.new("Trail")
	trail.Attachment0, trail.Attachment1 = a, b
	trail.Color = ColorSequence.new(d.color)
	trail.Transparency = NumberSequence.new(0.3, 1)
	trail.WidthScale = if d.direct then NumberSequence.new(0.4, 0.1) else NumberSequence.new(1, 0.2)
	trail.Lifetime = if d.contact then 0.5 else 0.25
	trail.FaceCamera = true
	trail.LightEmission = 0.8
	trail.Parent = root
	local light = Instance.new("PointLight")
	light.Color = d.color
	light.Range = 12
	light.Brightness = if kind == "frag" then 0.5 else 2
	light.Parent = root
	return m
end

local function pose(s: Shown): CFrame
	local f = s.flight
	local at = f.pos + s.offset * math.max(0, 1 - s.since / EASE)
	if T.Projectiles[f.kind].contact then
		return CFrame.lookAt(at, at + f.vel)
	end
	return CFrame.new(at) * s.spin -- discs spin flat
end

local function show(key: string, flight: Flight.Flight, from: Vector3?)
	local model = makeModel(flight.kind)
	local s: Shown = { flight = flight, model = model, offset = if from then from - flight.pos else Vector3.zero, since = 0, spin = CFrame.identity }
	model:PivotTo(pose(s)) -- before it appears, or the trail starts at the middle of the map
	model.Parent = workspace
	shown[key] = s
end

local function drop(key: string)
	local s = shown[key]
	if s then
		s.model:Destroy()
		shown[key] = nil
	end
end

-- You fire or throw one: shows it at once, leaving from `from` (your barrel or hand). Returns the token to send along.
function Projectiles.mine(kind: string, eye: Vector3, dir: Vector3, from: Vector3): number
	nextToken += 1
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local moving = if root then root.AssemblyLinearVelocity else Vector3.zero
	show("mine" .. nextToken, Flight.start(kind, eye, dir, moving, mapParams()), from)
	return nextToken
end

-- The server says one has started. `muzzle`: where that character's barrel is, if we can see it.
function Projectiles.started(id: number, kind: string, shooter: Model?, token: number?, pos: Vector3, vel: Vector3, muzzle: Vector3?)
	local key = "id" .. id
	local own = if token and shooter == player.Character then "mine" .. token else nil
	local flight: Flight.Flight = {
		kind = kind, pos = pos, vel = vel, age = 0, bounces = T.Projectiles[kind].bounces or math.huge, spare = 0,
	}
	local s = if own then shown[own] else nil
	if s then
		-- carry on with the copy we already show, but on the server's path: yours began with a slightly different run-up
		local at = pose(s).Position
		if not s.done then
			Flight.advance(flight, s.flight.age, mapParams())
			s.flight, s.offset, s.since = flight, at - flight.pos, 0
		end
		shown[key], shown[own :: string] = s, nil
		return
	end
	show(key, flight, muzzle)
end

-- The server says one has burst (kind is nil if it was only cleared away).
function Projectiles.burst(id: number, kind: string?, at: Vector3)
	drop("id" .. id)
	if kind then
		Effects.boom(kind, at)
		Audio.boom(kind, at)
	end
end

-- Every frame.
function Projectiles.step(dt: number)
	for key, s in shown do
		if s.done then
			s.done += dt
			if s.done > WAIT then
				drop(key) -- the server never took the shot, or we missed the news
			end
			continue
		end
		local before = s.flight.vel
		if Flight.advance(s.flight, dt, mapParams()) then
			s.done = 0
			s.model:PivotTo(CFrame.new(0, -500, 0))
			continue
		end
		s.since += dt
		if s.flight.bounced then
			Audio.bounce(s.flight.kind, s.flight.pos, (s.flight.vel - before).Magnitude)
		end
		if T.Projectiles[s.flight.kind].direct then
			s.spin *= CFrame.Angles(0, 25 * dt, 0)
			if s.flight.bounced then
				Impacts.ricochet(s.flight.pos)
			end
		elseif not s.flight.bounced then
			s.spin *= CFrame.Angles(-9 * dt, 0, 4 * dt) -- tumbles in the air
		end
		s.model:PivotTo(pose(s))
	end
end

return Projectiles
