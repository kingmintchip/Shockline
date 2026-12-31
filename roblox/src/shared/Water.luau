-- Water you wade through (Coralline's flooded pit, Cistern's coolant channel): it slows you, and on some maps dulls what you hear, as in the browser
-- game (inWater in src/world.js). A map with `water` in its data gets an unseen part, ShocklineMap.Water, that fills it, with
-- two attributes: Pace (a share of walking speed) and Muffles. Players slow themselves by it, and the server slows the bots.
local T = require(script.Parent.Tuning)
local S = T.S

local Water = {}

local LABEL = "Wading"
Water.COSTS = { [LABEL] = 2 } -- for pathfinding: bots go round if the dry way is less than twice as long
local SLACK = 0.2 * S -- feet a little below its floor still count

function Water.build(map, root: Instance)
	local data = map.water
	if not data then
		return
	end
	local lo = Vector3.new(data.min[1], data.min[2], data.min[3]) * S - Vector3.new(0, SLACK, 0)
	local hi = Vector3.new(data.max[1], data.max[2], data.max[3]) * S
	local p = Instance.new("Part")
	p.Name = "Water"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Transparency = 1
	p.Size = hi - lo
	p.Position = (lo + hi) / 2
	p:SetAttribute("Pace", data.speed)
	p:SetAttribute("Muffles", data.muffles)
	-- a channel that runs from wall to wall can only be left by its sides (Cistern)
	p:SetAttribute("Walled", hi.Z >= map.size[2] / 2 * S - SLACK)
	local modifier = Instance.new("PathfindingModifier")
	modifier.Label = LABEL
	modifier.Parent = p
	p.Parent = root
end

-- The water someone's feet are in, if any.
local function under(hum: Humanoid): BasePart?
	local root = workspace:FindFirstChild("ShocklineMap")
	local p = root and root:FindFirstChild("Water") :: BasePart?
	local hrp = p and hum.Parent and hum.Parent:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not p or not hrp then
		return nil
	end
	local off = hrp.Position - Vector3.new(0, hum.HipHeight + hrp.Size.Y / 2, 0) - p.Position
	local half = p.Size / 2
	return if math.abs(off.X) < half.X and math.abs(off.Y) < half.Y and math.abs(off.Z) < half.Z then p else nil
end

-- How fast someone walks where they are, 0 to 1.
function Water.pace(hum: Humanoid): number
	local p = under(hum)
	return if p then p:GetAttribute("Pace") or 1 else 1
end

-- The way to the nearest edge of the water they are in (flat, one long), or nil on dry ground.
function Water.wayOut(hum: Humanoid): Vector3?
	local p = under(hum)
	if not p then
		return nil
	end
	local off = ((hum.Parent :: Instance):FindFirstChild("HumanoidRootPart") :: BasePart).Position - p.Position
	if p:GetAttribute("Walled") or p.Size.X / 2 - math.abs(off.X) < p.Size.Z / 2 - math.abs(off.Z) then
		return Vector3.new(if off.X < 0 then -1 else 1, 0, 0)
	end
	return Vector3.new(0, 0, if off.Z < 0 then -1 else 1)
end

-- Whether they are in water that dulls what they hear.
function Water.muffles(hum: Humanoid): boolean
	local p = under(hum)
	return p ~= nil and p:GetAttribute("Muffles") == true
end

return Water
