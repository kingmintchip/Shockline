-- Shop grates (Palmside): every shop has a roll-up grate at the front and the back, in one of two sets. Every so often the
-- sets swap: one rolls down while the other rolls up, so which shops are shortcuts keeps changing. A grate that is down
-- stops bodies, not shots, sight or grenades, as in the browser game (shutterOpen and addShutters in src/world.js).
-- A map with `shutters` in its data gets a folder, ShocklineMap.Shutters, with two attributes:
--   Up      which set is up (or on its way), 0 or 1
--   Warn    true just before the next swap
-- The server sets them; the clients draw the grates and make their sounds (client Grates.luau).
local CollectionService = game:GetService("CollectionService")

local T = require(script.Parent.Tuning)
local S = T.S

local Shutters = {}

Shutters.BAND = 0.2 * S -- a strip in the set's colour over the doorway, which the grate rolls up behind
local HEED = 4 -- seconds before a grate comes down that bots stop planning ways through it
local LABELS = { [0] = "Gate0", [1] = "Gate1" }

-- For bots: what the ways through the doors cost now (CreatePath's Costs), and a number that changes when that does.
Shutters.costs = {} :: { [string]: number }
Shutters.version = 0

local function part(parent: Instance, name: string, size: Vector3, at: Vector3): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false -- shots and sight go through
	p.CanTouch = false
	p.CastShadow = false
	p.Size = size
	p.CFrame = CFrame.new(at)
	p.Parent = parent
	return p
end

local function setCosts(costs: { [string]: number })
	for _, label in LABELS do
		if costs[label] ~= Shutters.costs[label] then
			Shutters.costs = costs
			Shutters.version += 1
			return
		end
	end
end

-- Whether set `k` stops bodies `t` seconds into a match: from halfway down until halfway up.
function Shutters.shut(data, k: number, t: number): boolean
	local up = math.floor(t / data.every) % 2 == k
	local settled = t < data.every or t % data.every >= data.roll / 2 -- a match starts with them where they belong
	return up ~= settled
end

function Shutters.build(map, root: Instance)
	setCosts({})
	local data = map.shutters
	if not data then
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = "Shutters"
	folder:SetAttribute("Up", 0)
	folder:SetAttribute("Warn", false)
	folder:SetAttribute("Roll", data.roll)
	for _, g in data.list do
		local x0, z0, x1, z1, high, k = g[1], g[2], g[3], g[4], g[5], g[6]
		local middle = Vector3.new((x0 + x1) / 2, high / 2, (z0 + z1) / 2) * S
		local size = Vector3.new(x1 - x0, high, z1 - z0) * S
		local gate = part(folder, "Shutter", size, middle)
		gate.Transparency = 1
		gate.CanCollide = Shutters.shut(data, k, 0)
		gate:SetAttribute("Set", k)
		local way = Instance.new("PathfindingModifier")
		way.Label = LABELS[k]
		way.Parent = gate
		local c = data.colors[k + 1]
		local band = part(folder, "Band", Vector3.new(size.X, Shutters.BAND, 0.3 * S), middle + Vector3.new(0, (size.Y - Shutters.BAND) / 2, 0))
		band.Color = Color3.fromRGB(c[1], c[2], c[3])
		band.Material = Enum.Material.Neon
	end
	folder.Parent = root
end

-- Server, every frame. `t`: seconds into the match, or nil between matches, when nothing moves.
function Shutters.step(map, t: number?)
	local data = map.shutters
	local root = data and workspace:FindFirstChild("ShocklineMap")
	local folder = root and root:FindFirstChild("Shutters")
	if not folder then
		return
	end
	local warn = t ~= nil and t % data.every >= data.every - data.warn
	if folder:GetAttribute("Warn") ~= warn then
		folder:SetAttribute("Warn", warn)
	end
	if not t then
		return
	end
	local up = math.floor(t / data.every) % 2
	if folder:GetAttribute("Up") ~= up then
		folder:SetAttribute("Up", up)
	end
	local costs, shut = {}, {}
	for k, label in LABELS do
		shut[k] = Shutters.shut(data, k, t)
		if shut[k] or Shutters.shut(data, k, t + HEED) then
			costs[label] = math.huge
		end
	end
	setCosts(costs)
	local bodies: OverlapParams? = nil
	for _, gate in folder:GetChildren() do
		local k = gate:GetAttribute("Set")
		if not k or gate.CanCollide == shut[k] then
			continue
		end
		if shut[k] then
			-- not on top of someone in the doorway: it stops nobody until they have stepped out
			if not bodies then
				bodies = OverlapParams.new()
				bodies.FilterType = Enum.RaycastFilterType.Include
				bodies.FilterDescendantsInstances = CollectionService:GetTagged("ShocklineUnit")
				bodies.MaxParts = 1
			end
			if #workspace:GetPartBoundsInBox(gate.CFrame, gate.Size, bodies) > 0 then
				continue
			end
		end
		gate.CanCollide = shut[k]
	end
end

return Shutters
