-- The light of the sea above (Coralline): bright ripples that wander over the floors, walls and ceilings, and the bubbles
-- that stream up the tubes over the jump pads, so the fast way up shows from across the room. Looks only.
-- The ripples are Beams laid flat on the surfaces (`seaFloors` and `seaWalls` in the map's data). Roblox moves a beam's picture
-- by itself, so they cost no code while they run. Slow devices get them on the floors only.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Pads = require(Shared.Pads)
local Quality = require(script.Parent.Quality)
local S = T.S

local SeaLight = {}

local RIPPLES = 117061684570569 -- art/textures/roblox/caustics.png, uploaded. 0 leaves only the bubbles
local TINT = Color3.fromRGB(178, 255, 242)
local DRIFT = 0.045 -- pictures a second
local BUBBLES = 34 -- a second, in each tube

type Ripple = { beam: Beam, least: number } -- drawn while Quality.level() is at least this
local ripples: { Ripple } = {}
local bubbles: { ParticleEmitter } = {}
local holder: Instance? = nil
local shown: Instance? = nil -- the map they are for
local level = -1

local function v3(t: { number }): Vector3
	return Vector3.new(t[1], t[2], t[3])
end

-- One strip of ripples. A beam runs along its attachments' X, is as wide as their Y, and is seen from both sides.
local function ripple(part: BasePart, sheet, sea, back: boolean, least: number)
	local from, to, face = v3(sheet[1]) * S, v3(sheet[2]) * S, v3(sheet[3])
	if back then
		from, to = to, from
	end
	local along = (to - from).Unit
	local ends = {}
	for i, at in { from, to } do
		local a = Instance.new("Attachment")
		a.CFrame = CFrame.fromMatrix(at + face * (if back then 0.05 else 0), along, along:Cross(face))
		a.Parent = part
		ends[i] = a
	end
	local b = Instance.new("Beam")
	b.Attachment0, b.Attachment1 = ends[1], ends[2]
	b.Texture = `rbxassetid://{RIPPLES}`
	b.TextureMode = Enum.TextureMode.Wrap
	b.TextureLength = sea.tile * S * (if back then 1.3 else 1)
	b.TextureSpeed = DRIFT * (if back then 0.8 else 1)
	b.Width0, b.Width1 = sheet[4] * S, sheet[4] * S
	b.CurveSize0, b.CurveSize1 = 0, 0
	b.Segments = 1
	b.FaceCamera = false
	b.LightEmission = 1 -- adds to what is under it, as light does
	b.LightInfluence = 0
	b.Color = ColorSequence.new(TINT)
	b.Transparency = NumberSequence.new(1 - sea.strength)
	b.Enabled = false
	b.Parent = part
	table.insert(ripples, { beam = b, least = least })
end

local function stream(parent: Instance, at: Vector3, height: number)
	local p = Instance.new("Part")
	p.Name = "Bubbles"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Transparency = 1
	p.Size = Vector3.new(1.2, 0.1, 1.2) * S
	p.Position = at + Vector3.new(0, 0.1 * S, 0)
	local e = Instance.new("ParticleEmitter")
	e.Texture = "rbxasset://textures/particles/smoke_main.dds" -- a soft dot at this size
	e.Shape = Enum.ParticleEmitterShape.Box
	e.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	e.EmissionDirection = Enum.NormalId.Top
	e.Color = ColorSequence.new(Color3.fromRGB(230, 255, 244))
	e.LightEmission = 0.6
	e.LightInfluence = 0.3
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1 * S), NumberSequenceKeypoint.new(1, 0.2 * S) })
	e.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(0.1, 0.1), NumberSequenceKeypoint.new(0.85, 0.2), NumberSequenceKeypoint.new(1, 1),
	})
	local life = 1.4
	e.Lifetime = NumberRange.new(life)
	e.Speed = NumberRange.new(0.7 * height * S / life, height * S / life)
	e.SpreadAngle = Vector2.new(3, 3)
	e.Rate = 0
	e.Parent = p
	p.Parent = parent
	table.insert(bubbles, e)
end

local function clear()
	if holder then
		holder:Destroy()
	end
	holder, level = nil, -1
	table.clear(ripples)
	table.clear(bubbles)
end

local function dress(root: Instance)
	local name = root:GetAttribute("MapName")
	local map = nil
	for _, m in Shared.Maps:GetChildren() do
		if string.lower(m.Name) == name then
			map = require(m) :: any
		end
	end
	if not map or not map.sea then
		return
	end
	local part = Instance.new("Part")
	part.Name = "ShocklineSea"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = Vector3.one
	part.CFrame = CFrame.identity
	if RIPPLES ~= 0 then
		for _, sheet in map.seaFloors do
			ripple(part, sheet, map.sea, false, 0.5)
			ripple(part, sheet, map.sea, true, 1) -- a second layer, the other way: the two shimmer where they cross
		end
		for _, sheet in map.seaWalls do
			ripple(part, sheet, map.sea, false, 1)
		end
	end
	for _, pad in Pads.list(root) do
		stream(part, pad.pos, map.sea.bubbles)
	end
	part.Parent = workspace
	holder = part
end

-- Every frame.
function SeaLight.step()
	local root = workspace:FindFirstChild("ShocklineMap")
	if root ~= shown then
		shown = root
		clear()
		if root then
			dress(root)
		end
	end
	if holder and Quality.level() ~= level then
		level = Quality.level()
		for _, r in ripples do
			r.beam.Enabled = level >= r.least
		end
		for _, e in bubbles do
			e.Rate = BUBBLES * level
		end
	end
end

return SeaLight
