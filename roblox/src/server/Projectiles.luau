-- Comets, Bounce Orbs, Saucer discs and grenades on the server: flying them, what they hit, and their blasts. shared/Projectiles.luau
-- has the flight itself. Clients hear about each one twice: when it starts (Remotes.Projectile) and when it bursts (Boom).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Hitbox = require(Shared.Characters.Hitbox)
local Flight = require(Shared.Projectiles)
local Combat = require(script.Parent.Combat)
local Guard = require(script.Parent.Guard)
local Remotes = require(script.Parent.Remotes)
local Units = require(script.Parent.Units)
local World = require(script.Parent.World)
local S = T.S

local Projectiles = {}

local HEIGHT = 1.8 * S
local RADIUS = 0.4 * S

type Live = { id: number, owner: any, flight: Flight.Flight }
local live: { Live } = {}
local nextId = 0
local mapParams: RaycastParams

local function feetOf(u): Vector3?
	local char = u.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root or not char:FindFirstChildOfClass("Humanoid") then
		return nil
	end
	return root.CFrame.Position - Vector3.new(0, Hitbox.rootHeight(char), 0)
end

-- Throws or fires one from `eye`. `token` is the shooter's own name for the copy they are already showing.
function Projectiles.launch(u, kind: string, eye: Vector3, dir: Vector3, token: number?)
	local root = u.Character:FindFirstChild("HumanoidRootPart") :: BasePart
	local flight = Flight.start(kind, eye, dir, root.AssemblyLinearVelocity, mapParams)
	nextId += 1
	table.insert(live, { id = nextId, owner = u, flight = flight })
	Remotes.Projectile:FireAllClients(nextId, kind, u.Character, token, flight.pos, flight.vel)
end

-- Throws a character. Players move their own, so they are told; the server moves the bots.
function Projectiles.push(u, velocity: Vector3)
	if Units.isPlayer(u) then
		Guard.push(u, velocity)
		Remotes.Push:FireClient(u, velocity)
		return
	end
	local char = u.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if root and hum then
		hum:ChangeState(Enum.HumanoidStateType.Freefall)
		root.AssemblyLinearVelocity += velocity
	end
end

local function blast(owner, kind: string, at: Vector3)
	local d = T.Projectiles[kind]
	-- everyone is measured before anyone is hurt, so a death can't change who else is hit
	local hits = {}
	for u, st in Units.state do
		local feet = st.alive and feetOf(u)
		if feet and (u == owner or Units.isFoe(owner, u)) then
			local chest = feet + Vector3.new(0, HEIGHT / 2, 0)
			local dist
			if d.contact then
				-- to the nearest point of the body, so a Comet at the feet counts as close
				local near = Vector3.new(feet.X, math.clamp(at.Y, feet.Y, feet.Y + HEIGHT), feet.Z)
				dist = math.max(0, (near - at).Magnitude - RADIUS)
			else
				dist = (chest - at).Magnitude
			end
			-- a grenade lies on the floor: look from a little above it
			local from = at + Vector3.new(0, 0.15 * S, 0)
			if dist < d.radius and not workspace:Raycast(from, chest - from, mapParams) then
				table.insert(hits, { unit = u, near = 1 - dist / d.radius, away = chest - at })
			end
		end
	end
	for _, h in hits do
		if d.push > 0 then
			local away = if h.away.Magnitude > 0.01 then h.away.Unit else Vector3.yAxis
			Projectiles.push(h.unit, away * d.push * h.near + Vector3.new(0, d.up * h.near, 0))
		end
		local amount = d.damage * (d.floor + (1 - d.floor) * h.near) * (if h.unit == owner then d.selfMult else 1)
		Combat.damage(h.unit, owner, amount, false, nil, d.name, { bleed = true, shieldOnly = d.shieldOnly, from = at })
	end
end

-- Does it touch, or come close enough to, someone it should burst on?
local function meets(owner, f: Flight.Flight, from: Vector3): boolean
	local d = T.Projectiles[f.kind]
	if not d.contact and not d.near or (d.arm and f.age < d.arm) then
		return false
	end
	for u, st in Units.state do
		local feet = st.alive and u ~= owner and feetOf(u)
		if feet and d.contact then
			for i = 1, 4 do -- a Comet covers half a metre in a step
				local at = from:Lerp(f.pos, i / 4)
				local side = Vector2.new(at.X - feet.X, at.Z - feet.Z).Magnitude
				if side < RADIUS + 0.15 * S and at.Y > feet.Y - 0.15 * S and at.Y < feet.Y + HEIGHT + 0.15 * S then
					f.pos = at
					return true
				end
			end
		elseif feet and Units.isFoe(owner, u) and (feet + Vector3.new(0, HEIGHT / 2, 0) - f.pos).Magnitude < d.near then
			return true
		end
	end
	return false
end

-- Who a Saucer disc runs into on the way from `from`. Once it has bounced, that can be whoever fired it.
local function touched(owner, f: Flight.Flight, from: Vector3)
	local d = T.Projectiles[f.kind]
	for i = 1, 4 do
		local at = from:Lerp(f.pos, i / 4)
		for u, st in Units.state do
			local feet = st.alive and (if u == owner then f.bounces < d.bounces else Units.isFoe(owner, u)) and feetOf(u)
			if feet and Vector2.new(at.X - feet.X, at.Z - feet.Z).Magnitude < RADIUS + d.reach
				and at.Y > feet.Y - 0.2 * S and at.Y < feet.Y + HEIGHT + 0.2 * S then
				f.pos = at
				return u
			end
		end
	end
	return nil
end

local function strike(victim, owner, f: Flight.Flight)
	local d = T.Projectiles[f.kind]
	local way = Vector3.new(f.vel.X, 0, f.vel.Z)
	if way.Magnitude > 0.01 then
		Projectiles.push(victim, way.Unit * d.push)
	end
	Combat.damage(victim, owner, d.damage * (if victim == owner then d.selfMult else 1), false, nil, d.name, {
		bleed = true, at = f.pos, from = f.pos - f.vel.Unit * S,
	})
end

-- Every frame.
function Projectiles.step(dt: number)
	for i = #live, 1, -1 do
		local p = live[i]
		if not p then
			continue
		end
		local direct = T.Projectiles[p.flight.kind].direct
		local victim = nil
		local burst = Flight.advance(p.flight, dt, mapParams, function(f, from)
			if direct then
				victim = touched(p.owner, f, from)
				return victim ~= nil
			end
			return meets(p.owner, f, from)
		end)
		if burst then
			table.remove(live, i)
			Remotes.Boom:FireAllClients(p.id, p.flight.kind, p.flight.pos)
			if victim then
				strike(victim, p.owner, p.flight)
			elseif not direct then
				blast(p.owner, p.flight.kind, p.flight.pos)
			end
		end
	end
end

-- Nothing left in the air, for a new match.
function Projectiles.clear()
	for _, p in live do
		Remotes.Boom:FireAllClients(p.id, nil, p.flight.pos)
	end
	table.clear(live)
end

World.onLoad(function()
	mapParams = Flight.mapParams(World.root)
	Projectiles.clear()
end)

-- A grenade close to `at` that isn't theirs, for bots to run from.
function Projectiles.threat(u, at: Vector3): Vector3?
	for _, p in live do
		local d = T.Projectiles[p.flight.kind]
		if p.owner ~= u and not d.contact and not d.direct and (p.flight.pos - at).Magnitude < 5 * S then
			return p.flight.pos
		end
	end
	return nil
end

return Projectiles
