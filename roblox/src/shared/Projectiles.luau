-- How Comets, Bounce Orbs, Saucer discs and grenades fly and bounce (T.Projectiles has the numbers). The server flies the real one and
-- decides what it hits; every client flies its own copy of the same path to draw it, so nothing is sent while it is in
-- the air. Both take the same fixed steps, so both see the same bounces.
local Party = require(script.Parent.Party)
local T = require(script.Parent.Tuning)

local Projectiles = {}

local STEP = 1 / 60
local SKIN = 0.04 -- studs kept between a projectile and a wall: a sphere cast can't see a wall it already touches

export type Flight = {
	kind: string,
	pos: Vector3,
	vel: Vector3,
	age: number,
	bounces: number,
	spare: number, -- time not yet stepped
	bounced: boolean?, -- touched something in the last advance
}

-- What stops a projectile: the map. Railings let it through, as they do shots.
function Projectiles.mapParams(root: Instance): RaycastParams
	local p = RaycastParams.new()
	p.FilterType = Enum.RaycastFilterType.Include
	p.FilterDescendantsInstances = { root:FindFirstChild("Collision") :: Instance }
	return p
end

-- The first wall on the way from `from` by `move`: how far a ball of this size gets, and the wall's normal.
local function sweep(from: Vector3, move: Vector3, size: number, params: RaycastParams): (number?, Vector3?)
	local hit = workspace:Spherecast(from, size, move, params)
	if hit then
		return math.max(0, hit.Distance - SKIN), hit.Normal
	end
	-- already pressed against something: its middle must still not pass through
	local ray = workspace:Raycast(from, move.Unit * (move.Magnitude + size), params)
	if ray then
		return math.max(0, ray.Distance - size), ray.Normal
	end
	return nil, nil
end

-- Starts one from someone's eye. `moving` is the thrower's own velocity.
function Projectiles.start(kind: string, eye: Vector3, dir: Vector3, moving: Vector3, params: RaycastParams): Flight
	local d = T.Projectiles[kind]
	local at = d.start
	local wall = sweep(eye, dir * at, d.size, params) -- don't start it on the far side of a wall
	if wall then
		at = math.min(at, wall)
	end
	return {
		kind = kind, pos = eye + dir * at, vel = dir * d.speed + Vector3.new(0, d.lift or 0, 0) + moving * d.inherit,
		age = 0, bounces = d.bounces or math.huge, spare = 0,
	}
end

local function step(f: Flight, d, params: RaycastParams): boolean
	f.age += STEP
	if f.age >= d.life then
		return true
	end
	f.vel -= Vector3.new(0, d.gravity * Party.weight() * STEP, 0)
	local left = STEP
	for _ = 1, 3 do -- a corner can take more than one bounce in a step
		local move = f.vel * left
		local length = move.Magnitude
		if length < 1e-4 then
			break
		end
		local far, normal = sweep(f.pos, move, d.size, params)
		if not far or not normal or far >= length then
			f.pos += move
			break
		end
		f.pos += move.Unit * far
		f.bounced = true
		if d.contact then
			return true
		end
		f.bounces -= 1
		if f.bounces < 0 then
			return true
		end
		local into = f.vel:Dot(normal)
		if into >= 0 then
			break
		end
		local along = f.vel - normal * into
		f.vel = along * (if normal.Y > 0.7 then d.grip else 1) - normal * into * d.bounce
		left *= 1 - far / length
	end
	return false
end

-- Moves it on by dt. `each`, if given, looks at every step and can burst it early by returning true.
-- Returns true once it bursts, at f.pos.
function Projectiles.advance(f: Flight, dt: number, params: RaycastParams, each: ((Flight, Vector3) -> boolean)?): boolean
	local d = T.Projectiles[f.kind]
	f.bounced = false
	f.spare += dt
	while f.spare >= STEP do
		f.spare -= STEP
		local from = f.pos
		local burst = step(f, d, params)
		if (each and each(f, from)) or burst then
			return true
		end
	end
	return false
end

return Projectiles
