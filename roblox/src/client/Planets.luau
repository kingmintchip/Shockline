-- Lumen Academy's planets: moves the platforms you ride (shared Orrery.luau says where they are) on your machine, and draws the
-- brass ring and the globe under each, and the sun in the middle.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Orrery = require(Shared.Orrery)
local S = T.S

local Planets = {}

local BRASS = Color3.fromRGB(184, 138, 46)

type Look = { platform: BasePart, ring: BasePart, globe: BasePart }
local shown: Instance? = nil -- the orrery they are drawn for
local drawn: Folder? = nil
local looks: { Look } = {}

local function piece(parent: Instance, name: string, shape: Enum.PartType, size: Vector3, color: Color3): BasePart
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = shape
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Material = Enum.Material.SmoothPlastic
	p.Color = color
	p.Size = size
	p.Parent = parent
	return p
end

local function build(orrery: Instance?)
	if drawn then
		drawn:Destroy()
		drawn = nil
	end
	shown, looks = orrery, {}
	if not orrery then
		return
	end
	local home = Instance.new("Folder")
	home.Name = "ShocklinePlanets"
	for _, p in orrery:GetChildren() do
		local platform = p :: BasePart
		local width = platform.Size.X
		table.insert(looks, {
			platform = platform,
			ring = piece(home, "Ring", Enum.PartType.Cylinder, Vector3.new(platform.Size.Y, width * 1.15, width * 1.15), BRASS), -- a cylinder lies along X
			globe = piece(home, "Globe", Enum.PartType.Ball, Vector3.one * width * 0.8, platform.Color),
		})
	end
	home.Parent = workspace
	drawn = home
end

-- Before every physics step.
function Planets.move()
	Orrery.step(workspace:FindFirstChild("ShocklineMap"))
end

-- Every frame.
function Planets.step()
	local map = workspace:FindFirstChild("ShocklineMap")
	local collision = map and map:FindFirstChild("Collision")
	local orrery = collision and collision:FindFirstChild("Orrery")
	if orrery ~= shown or (orrery and #looks ~= #orrery:GetChildren()) then -- another map, or some hadn't arrived yet
		build(orrery)
	end
	if not orrery then
		return
	end
	Orrery.step(map) -- again, in case the server's own copy arrived since
	for _, l in looks do
		local at, size = l.platform.Position, l.platform.Size
		l.ring.CFrame = CFrame.new(at) * CFrame.Angles(0, 0, math.pi / 2)
		l.globe.CFrame = CFrame.new(at - Vector3.new(0, size.Y / 2 + size.X * 0.375, 0))
	end
end

return Planets
