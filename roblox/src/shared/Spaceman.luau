-- Builds the Spaceman Mk2 (the robot), which is what bots look like. Players wear armor over their own avatar instead
-- (Characters/Armor.luau).
-- Needs roblox/assets/spaceman_robot.glb brought in with File > Import 3D (a model named "spaceman_robot").
--
-- The character is a standard R15 rig, so Roblox's own walk, jump and fall animations play on it:
--   * 15 invisible body parts sized to the Mk2's limbs. Shots hit the boxes from Characters/Hitbox.luau instead.
--   * Motor6D joints placed at the Mk2's real shoulders, elbows, hips and so on.
--   * The imported Mk2 pieces are welded onto the parts they belong to (each is named "<R15 part>__<material>").
local ServerStorage = game:GetService("ServerStorage")

local T = require(script.Parent.Tuning)
local RIG = require(script.Parent.Characters.SpacemanRig)
local MapBuilder = require(script.Parent.MapBuilder)
local S = T.S

local Spaceman = {}

-- Which piece of each limb throws its shadow: one is enough, and a shadow costs a phone as much as drawing the piece again.
-- The suit, unless this says otherwise. The body parts under it are invisible and throw none.
local SHADOWS = { Head = "Shell", LeftLowerArm = "Shell", RightLowerArm = "Shell" }

local robot: Model? = nil

local function v3(t): Vector3
	return Vector3.new(t[1], t[2], t[3]) * S
end

function Spaceman.findImport(): Model?
	for _, d in workspace:GetDescendants() do
		if d:IsA("Model") and string.lower(d.Name) == "spaceman_robot" then
			return d
		end
	end
	for _, d in game:GetService("ServerStorage"):GetDescendants() do
		if d:IsA("Model") and string.lower(d.Name) == "spaceman_robot" then
			return d
		end
	end
	return nil
end

-- Overall bounding box of the Mk2 in metres, from the rig data.
local function rigBounds(): (Vector3, Vector3)
	local lo, hi = Vector3.new(math.huge, math.huge, math.huge), Vector3.new(-math.huge, -math.huge, -math.huge)
	for _, b in RIG.boxes do
		lo = lo:Min(v3(b.min))
		hi = hi:Max(v3(b.max))
	end
	return lo, hi
end

-- Builds the character model, feet at y = 0, facing -Z. Returns it (not yet parented).
function Spaceman.build(import: Model): Model
	local char = Instance.new("Model")
	char.Name = "Spaceman"

	-- HumanoidRootPart: the Humanoid holds it HipHeight above the ground.
	local rootPivot: Vector3 = v3(RIG.joints[1].pivot)
	local hrp = Instance.new("Part")
	hrp.Name = "HumanoidRootPart"
	hrp.Size = Vector3.new(0.8, 0.8, 0.45) * S
	hrp.CFrame = CFrame.new(rootPivot)
	hrp.Transparency = 1
	hrp.CanCollide = true
	hrp.CanQuery = false
	hrp.CanTouch = true
	hrp.Parent = char
	char.PrimaryPart = hrp

	local parts: { [string]: BasePart } = { HumanoidRootPart = hrp }
	for name, b in RIG.boxes do
		local lo, hi = v3(b.min), v3(b.max)
		local p = Instance.new("Part")
		p.Name = name
		p.Size = (hi - lo):Max(Vector3.new(0.05, 0.05, 0.05))
		p.CFrame = CFrame.new((lo + hi) / 2)
		p.Transparency = 1
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Massless = true
		p.Parent = char
		parts[name] = p
	end

	for _, j in RIG.joints do
		local p0, p1 = parts[j.part0], parts[j.part1]
		local pivot = CFrame.new(v3(j.pivot))
		local m = Instance.new("Motor6D")
		m.Name = j.name
		m.Part0 = p0
		m.Part1 = p1
		m.C0 = p0.CFrame:Inverse() * pivot
		m.C1 = p1.CFrame:Inverse() * pivot
		m.Parent = p1
	end

	-- Fit the imported Mk2 onto the rig: same size and place as the rig data says.
	local copy = import:Clone()
	local wantLo, wantHi = rigBounds()
	local _, size = copy:GetBoundingBox()
	local factor = (wantHi.Y - wantLo.Y) / math.max(size.Y, 0.001)
	if math.abs(factor - 1) > 0.002 then
		copy:ScaleTo(copy:GetScale() * factor)
	end
	local cf = copy:GetBoundingBox()
	copy:PivotTo(copy:GetPivot() + ((wantLo + wantHi) / 2 - cf.Position))
	local mid = (wantLo + wantHi) / 2
	MapBuilder.orient(copy, RIG.probes, Vector3.zero, Vector3.new(mid.X, 0, mid.Z))
	local cf2 = copy:GetBoundingBox()
	copy:PivotTo(copy:GetPivot() + (mid - cf2.Position))

	local glow = {}
	for _, g in RIG.glow do
		glow[g] = true
	end
	local skin = Instance.new("Folder")
	skin.Name = "Skin"
	skin.Parent = char
	for _, d in copy:GetDescendants() do
		if d:IsA("BasePart") then
			local partName, mat = string.match(d.Name, "^(%w+)__(%w+)")
			local owner = partName and parts[partName]
			if owner then
				d.Anchored = false
				d.CanCollide = false
				d.CanQuery = false
				d.CanTouch = false
				d.Massless = true
				d.CastShadow = mat == (SHADOWS[partName] or "Suit") or partName == "UpperTorso" and mat == "Shell"
				local c = RIG.paints[mat]
				if c then
					d.Color = Color3.fromRGB(c[1], c[2], c[3])
				end
				d.Material = if glow[mat] then Enum.Material.Neon elseif mat == "Metal" then Enum.Material.Metal else Enum.Material.SmoothPlastic
				d:SetAttribute("Mat", mat)
				d.Parent = skin
				local w = Instance.new("WeldConstraint")
				w.Part0 = owner
				w.Part1 = d
				w.Parent = d
			end
		end
	end
	copy:Destroy()

	local hum = Instance.new("Humanoid")
	hum.RigType = Enum.HumanoidRigType.R15
	hum.HipHeight = rootPivot.Y - hrp.Size.Y / 2
	hum.AutomaticScalingEnabled = false
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	local animator = Instance.new("Animator")
	animator.Parent = hum
	hum.Parent = char
	return char
end

-- Builds the robot once, for Spaceman.new to copy. Returns true if it worked.
function Spaceman.install(): boolean
	local import = Spaceman.findImport()
	if not import then
		warn("[Shockline] No \"spaceman_robot\" model found. Import roblox/assets/spaceman_robot.glb with File > Import 3D. Bots use plain avatars.")
		return false
	end
	robot = Spaceman.build(import)
	if import:IsDescendantOf(workspace) then
		import.Parent = ServerStorage -- keep the source, out of the arena
	end
	return true
end

-- A new robot, or nil if spaceman_robot wasn't imported.
function Spaceman.new(): Model?
	return if robot then robot:Clone() else nil
end

-- Paints a spawned character: the team-coloured trim.
function Spaceman.paint(char: Model, color: Color3)
	local skin = char:FindFirstChild("Skin")
	if not skin then
		return
	end
	for _, d in skin:GetChildren() do
		if d:IsA("BasePart") and d:GetAttribute("Mat") == RIG.team then
			d.Color = color
			d.Material = Enum.Material.Neon
		end
	end
end

return Spaceman
