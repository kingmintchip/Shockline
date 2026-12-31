-- The orrery (Lumen Academy): brass planets that circle the rotunda, which you can stand on and ride, as in the browser game
-- (orreryAt, setMovers and carry in src/world.js). One pair rises to the balcony in the east and west, the other to the
-- observatory in the north and south.
-- Where a planet is depends only on the server's clock, which every machine knows. So each machine moves its own copy, and
-- your own body, which your machine moves too, rides one that never lags. The server moves its copy for bots, shots and Guard.
-- A map with `orrery` in its data gets a folder, ShocklineMap.Collision.Orrery, with an unseen platform for each planet. Its
-- attributes say how it moves; client Planets.luau draws it.
local T = require(script.Parent.Tuning)
local S = T.S

local Orrery = {}

local SHOVE = 3 * S -- how fast one pushes whoever it comes down on out from under it
local BODY = 1.6 * S -- about how tall a body is
local REACH = 0.2 * S -- half as wide as one, less a little: just touching a planet's side is not being under it
local CLIMB = 0.55 * S -- feet no further than this below its top are on their way onto it

-- Where the middle of a platform is at time `t`, and how fast it moves.
function Orrery.at(planet: BasePart, t: number): (Vector3, Vector3)
	local period, radius = planet:GetAttribute("Period") :: number, planet:GetAttribute("Radius") :: number
	local mid, amp = planet:GetAttribute("Mid") :: number, planet:GetAttribute("Amp") :: number
	local spin = 2 * math.pi / period
	local a = (planet:GetAttribute("Phase") :: number) + t % period * spin
	return Vector3.new(math.cos(a) * radius, mid + amp * math.cos(2 * a) - planet.Size.Y / 2, math.sin(a) * radius),
		Vector3.new(-math.sin(a) * radius, -2 * amp * math.sin(2 * a), math.cos(a) * radius) * spin
end

local function folderOf(root: Instance?): Instance?
	local collision = root and root:FindFirstChild("Collision")
	return collision and collision:FindFirstChild("Orrery")
end

-- Moves the platforms to where they are now. Clients do so before anything is drawn and before physics, the server now and then.
function Orrery.step(root: Instance?)
	local folder = folderOf(root)
	if not folder then
		return
	end
	local t = workspace:GetServerTimeNow()
	for _, p in folder:GetChildren() do
		local at, velocity = Orrery.at(p :: BasePart, t)
		p.Position = at
		p.AssemblyLinearVelocity = velocity -- this is what carries a rider: an anchored part with a speed is a conveyor
	end
end

function Orrery.build(map, root: Instance)
	local data = map.orrery
	if not data then
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = "Orrery"
	for _, d in data.planets do
		local p = Instance.new("Part")
		p.Name = "Planet"
		p.Anchored = true
		p.CanTouch = false
		p.CastShadow = false
		p.Transparency = 1
		p.Color = Color3.fromRGB(d.color[1], d.color[2], d.color[3])
		p.Size = Vector3.new(2 * data.half, data.thick, 2 * data.half) * S
		p:SetAttribute("Period", data.period)
		p:SetAttribute("Radius", data.radius * S)
		p:SetAttribute("Phase", d.phase)
		p:SetAttribute("Mid", d.mid * S)
		p:SetAttribute("Amp", d.amp * S)
		local modifier = Instance.new("PathfindingModifier") -- bots plan as if it weren't there: it soon won't be
		modifier.PassThrough = true
		modifier.Parent = p
		p.Parent = folder
	end
	folder.Parent = root:FindFirstChild("Collision")
	Orrery.step(root)
end

-- Pushes someone a planet has come down on out from under it, the short way, before it can press them into the floor.
-- Call every frame for a body this machine moves.
function Orrery.shove(root: Instance?, hum: Humanoid, hrp: BasePart)
	local folder = folderOf(root)
	if not folder then
		return
	end
	local feet = hrp.Position.Y - hum.HipHeight - hrp.Size.Y / 2
	for _, p in folder:GetChildren() do
		local planet = p :: BasePart
		local off, half = hrp.Position - planet.Position, planet.Size / 2
		local top = planet.Position.Y + half.Y
		if math.abs(off.X) < half.X + REACH and math.abs(off.Z) < half.Z + REACH and feet < top - CLIMB and feet + BODY > top - planet.Size.Y then
			local way = if math.abs(off.X) > math.abs(off.Z) then Vector3.new(if off.X < 0 then -1 else 1, 0, 0) else Vector3.new(0, 0, if off.Z < 0 then -1 else 1)
			local v = hrp.AssemblyLinearVelocity
			local short = SHOVE + planet.AssemblyLinearVelocity:Dot(way) - v:Dot(way)
			if short > 0 then
				hrp.AssemblyLinearVelocity = v + way * short
			end
			return
		end
	end
end

-- The floor under a point, for things that will lie there: a raycast that passes through planets, which would move on.
function Orrery.floor(from: Vector3, reach: number, params: RaycastParams): Vector3?
	local low = from.Y - reach
	while from.Y > low do
		local hit = workspace:Raycast(from, Vector3.new(0, low - from.Y, 0), params)
		if not hit or hit.Instance.Name ~= "Planet" then
			return hit and hit.Position
		end
		from = Vector3.new(from.X, hit.Position.Y - 0.01, from.Z) -- a ray doesn't hit what it starts in
	end
	return nil
end

return Orrery
