-- Studio only, never in the game: poses for the second set of thumbnails. Require it on the client, from the command bar or
-- execute_luau, while CaptureServer waits at "ready T1". Distances are in studs.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")
local camera = workspace.CurrentCamera

local Kit = {}

-- Everything this makes, gone with the next call.
function Kit.scene(): Folder
	local old = workspace:FindFirstChild("ThumbScene")
	if old then
		old:Destroy()
	end
	local f = Instance.new("Folder")
	f.Name = "ThumbScene"
	f.Parent = workspace
	return f
end

local PIVOTS = { Waist = { "UpperTorso", "WaistRigAttachment" }, Neck = { "Head", "NeckRigAttachment" },
	LeftShoulder = { "LeftUpperArm", "LeftShoulderRigAttachment" }, RightShoulder = { "RightUpperArm", "RightShoulderRigAttachment" },
	LeftElbow = { "LeftLowerArm", "LeftElbowRigAttachment" }, RightElbow = { "RightLowerArm", "RightElbowRigAttachment" },
	LeftHip = { "LeftUpperLeg", "LeftHipRigAttachment" }, RightHip = { "RightUpperLeg", "RightHipRigAttachment" },
	LeftKnee = { "LeftLowerLeg", "LeftKneeRigAttachment" }, RightKnee = { "RightLowerLeg", "RightKneeRigAttachment" },
	LeftAnkle = { "LeftFoot", "LeftAnkleRigAttachment" }, RightAnkle = { "RightFoot", "RightAnkleRigAttachment" } }
local BELOW = { UpperTorso = { "Head", "LeftUpperArm", "RightUpperArm" }, LeftUpperArm = { "LeftLowerArm" }, LeftLowerArm = { "LeftHand" },
	RightUpperArm = { "RightLowerArm" }, RightLowerArm = { "RightHand" }, LeftUpperLeg = { "LeftLowerLeg" }, LeftLowerLeg = { "LeftFoot" },
	RightUpperLeg = { "RightLowerLeg" }, RightLowerLeg = { "RightFoot" } }

-- A statue of the i-th posed figure: every part anchored where it is.
-- pose: a list of { joint, x, y, z } in degrees, turned in the body's own axes, in that order.
function Kit.statue(scene: Instance, i: number, at: CFrame, pose: { any })
	local src = workspace.CaptureFigures:GetChildren()[i] :: Model
	local base = (src :: any).HumanoidRootPart.CFrame
	local owner: { [BasePart]: string } = {}
	local all: { BasePart } = {}
	for _, d in src:GetDescendants() do
		if d:IsA("BasePart") then
			table.insert(all, d)
			if d.Parent == src and (src:FindFirstChildOfClass("Humanoid") :: Humanoid):GetBodyPartR15(d) ~= Enum.BodyPartR15.Unknown then
				owner[d] = d.Name
			end
		end
	end
	for _ = 1, 4 do -- what is welded to what
		for _, w in src:GetDescendants() do
			if w:IsA("WeldConstraint") or w:IsA("Weld") then
				local a, b = (w :: any).Part0, (w :: any).Part1
				if a and b then
					if owner[a] and not owner[b] then
						owner[b] = owner[a]
					elseif owner[b] and not owner[a] then
						owner[a] = owner[b]
					end
				end
			end
		end
	end
	local m = Instance.new("Model")
	m.Name = "Statue" .. i
	local cf: { [BasePart]: CFrame } = {}
	local new: { [BasePart]: BasePart } = {}
	local body: { [string]: BasePart } = {}
	for _, d in all do
		local c = d:Clone()
		for _, x in c:GetDescendants() do
			if x:IsA("JointInstance") or x:IsA("Constraint") or x:IsA("WeldConstraint") then
				x:Destroy()
			end
		end
		c.Anchored, c.CanCollide, c.CanQuery, c.CanTouch = true, false, false, false
		cf[d], new[d] = base:ToObjectSpace(d.CFrame), c
		if owner[d] == d.Name then
			body[d.Name] = d
		end
	end
	local spots: { [string]: Vector3 } = {}
	local function under(name: string, out: { [string]: boolean })
		out[name] = true
		for _, n in BELOW[name] or {} do
			under(n, out)
		end
		return out
	end
	for _, p in pose do
		local limb = body[PIVOTS[p[1]][1]]
		local a = limb:FindFirstChild(PIVOTS[p[1]][2]) :: Attachment
		local pivot = (cf[limb] * a.CFrame).Position
		local turn = CFrame.new(pivot) * CFrame.Angles(math.rad(p[2]), math.rad(p[3]), math.rad(p[4])) * CFrame.new(-pivot)
		local set = under(PIVOTS[p[1]][1], {})
		for _, d in all do
			if set[owner[d] or ""] then
				cf[d] = turn * cf[d]
			end
		end
	end
	for _, d in all do
		new[d].CFrame = at * cf[d]
		new[d].LocalTransparencyModifier = 0
		new[d].Parent = m
	end
	local h = src:FindFirstChildOfClass("Highlight")
	if h then
		h:Clone().Parent = m
	end
	m.Parent = scene
	return m
end

-- A gun as you hold it, gloves and all, placed by its grip from the camera.
function Kit.gun(scene: Instance, id: string, eye: CFrame, place: CFrame, scale: number?)
	local m = (ReplicatedStorage :: any).ShocklineModels[id]:Clone() :: Model
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored, d.CanCollide, d.CanQuery = true, false, false
		end
	end
	if scale then
		m:ScaleTo(scale)
	end
	local grip = (m.PrimaryPart :: BasePart).CFrame
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then
			d.CFrame = eye * place * grip:ToObjectSpace(d.CFrame)
		end
	end
	m.Parent = scene
	return m
end

function Kit.part(scene: Instance, shape: Enum.PartType, size: Vector3, at: CFrame, color: Color3, alpha: number, neon: boolean?)
	local p = Instance.new("Part")
	p.Shape, p.Size, p.CFrame, p.Color, p.Transparency = shape, size, at, color, alpha
	p.Material = if neon then Enum.Material.Neon else Enum.Material.SmoothPlastic
	p.Anchored, p.CanCollide, p.CanQuery, p.CastShadow = true, false, false, false
	p.Parent = scene
	return p
end

-- A drawn blast, richer than the plain ball in the game. Layers of balls come towards the eye; colors are for the bits it throws.
function Kit.blast(scene: Instance, at: Vector3, size: number, seed: number, colors: { Color3 }, eye: Vector3)
	local r = Random.new(seed)
	local to = (eye - at).Unit
	local function sideways(): Vector3
		local d = r:NextUnitVector()
		return (d - to * d:Dot(to)).Unit
	end
	local function puff(n: number, spread: number, small: number, big: number, near: number, c: Color3)
		for _ = 1, n do
			local d = sideways()
			Kit.part(scene, Enum.PartType.Ball, Vector3.one * size * r:NextNumber(small, big), CFrame.new(at + d * size * spread * r:NextNumber(0.75, 1.1) + to * size * near), c, 0, true)
		end
	end
	puff(14, 0.52, 0.28, 0.5, -0.2, Color3.fromRGB(225, 45, 5))
	puff(12, 0.4, 0.3, 0.45, 0.05, Color3.fromRGB(185, 108, 4)) -- glows orange
	puff(9, 0.24, 0.3, 0.42, 0.35, Color3.fromRGB(255, 205, 50))
	puff(6, 0.1, 0.28, 0.36, 0.65, Color3.fromRGB(255, 245, 205))
	for _ = 1, 16 do
		local d = sideways()
		local long = size * r:NextNumber(0.25, 0.6)
		local p = at + d * size * r:NextNumber(0.85, 1.15)
		Kit.part(scene, Enum.PartType.Block, Vector3.new(size * 0.018, size * 0.018, long), CFrame.lookAt(p, p + d), Color3.fromRGB(255, 215, 90), 0, true)
	end
	for _ = 1, 55 do
		local d = r:NextUnitVector()
		local p = at + d * size * r:NextNumber(0.7, 1.7)
		local s = size * r:NextNumber(0.02, 0.055)
		Kit.part(scene, Enum.PartType.Block, Vector3.new(s, s * 0.5, s * r:NextNumber(1, 2.2)), CFrame.lookAt(p, p + d) * CFrame.Angles(r:NextNumber(0, 6), r:NextNumber(0, 6), 0), colors[r:NextInteger(1, #colors)], 0)
	end
end

-- Holds the camera, blurs what is far away, and turns on the lights asked for.
function Kit.look(eye: CFrame, fov: number, focus: number?, clear: number?, blur: number?)
	pcall(RunService.UnbindFromRenderStep, RunService, "ThumbCamera")
	RunService:BindToRenderStep("ThumbCamera", Enum.RenderPriority.Last.Value, function()
		camera.CameraType = Enum.CameraType.Scriptable
		camera.CFrame, camera.FieldOfView = eye, fov
		local f = workspace:FindFirstChild("CaptureFigures")
		for _, d in if f then f:GetDescendants() else {} do
			if d:IsA("BasePart") then
				d.LocalTransparencyModifier = 1
			elseif d:IsA("Highlight") then
				d.Enabled = false
			end
		end
	end)
	local old = Lighting:FindFirstChild("ThumbBlur")
	if old then
		old:Destroy()
	end
	if focus then
		local d = Instance.new("DepthOfFieldEffect")
		d.Name, d.FocusDistance, d.InFocusRadius, d.NearIntensity, d.FarIntensity = "ThumbBlur", focus, clear or 10, 0, blur or 0.3
		d.Parent = Lighting
	end
end

return Kit
