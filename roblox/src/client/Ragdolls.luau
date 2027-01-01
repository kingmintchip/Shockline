-- Deaths, drawn on this client. The body goes limp where it died, keeps its speed and is knocked away from the killer, as
-- in src/ragdoll.js. Power weapons sometimes burst it instead, and the Ion Cleaver melts it (T.Deaths).
-- Content rating: Roblox counts dismemberment as gore. So no limb or head ever comes off a body here, unlike in the browser
-- game: a burst body vanishes into armor plates, sparks and confetti, and only helmets pop off. Keep it that way.
-- It is only for show: every client drops its own copy of the body and hides the real one, so bodies cost the server
-- nothing and never get in anyone's way (the "Ragdolls" collision group touches the map and nothing else).
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Flight = require(Shared.Projectiles)
local Float = require(Shared.Float)
local GunPose = require(Shared.Characters.GunPose)
local Hitbox = require(Shared.Characters.Hitbox)
local Party = require(Shared.Party)
local Funhouse = require(script.Parent.Funhouse)
local Impacts = require(script.Parent.Impacts)
local Quality = require(script.Parent.Quality)
local Round = require(script.Parent.Round)
local S = T.S

local Ragdolls = {}

local LIFE = 7 -- seconds a body stays
local FADE = 0.6
local MOST = 6 -- bodies at once, on a device that can take it
local MELT_TIME = 1.4
local PLATES = 12 -- thrown by a body that bursts
local PLATE_COLOR = Color3.fromRGB(236, 228, 210) -- for a body without armor

-- How each joint hangs once the body is limp: how far it swings and twists, in degrees. The torso, knees and ankles stay
-- nearly stiff, as in the browser game, so bodies topple instead of folding up. No entry in `swing`: welded.
type Limb = { part: string, joint: string, swing: number?, twist: number? }
local LIMBS: { Limb } = {
	{ part = "UpperTorso", joint = "Waist", swing = 12, twist = 10 },
	{ part = "Head", joint = "Neck", swing = 40, twist = 40 },
	{ part = "LeftUpperArm", joint = "LeftShoulder", swing = 115, twist = 60 },
	{ part = "LeftLowerArm", joint = "LeftElbow", swing = 80, twist = 30 },
	{ part = "LeftHand", joint = "LeftWrist" },
	{ part = "RightUpperArm", joint = "RightShoulder", swing = 115, twist = 60 },
	{ part = "RightLowerArm", joint = "RightElbow", swing = 80, twist = 30 },
	{ part = "RightHand", joint = "RightWrist" },
	{ part = "LeftUpperLeg", joint = "LeftHip", swing = 70, twist = 25 },
	{ part = "LeftLowerLeg", joint = "LeftKnee", swing = 22, twist = 8 },
	{ part = "LeftFoot", joint = "LeftAnkle" },
	{ part = "RightUpperLeg", joint = "RightHip", swing = 70, twist = 25 },
	{ part = "RightLowerLeg", joint = "RightKnee", swing = 22, twist = 8 },
	{ part = "RightFoot", joint = "RightAnkle" },
}
-- Anything a living character has that a body on the floor doesn't need.
local LIVING = {
	Hitbox = true, HeldGun = true, TeamOutline = true, TeamName = true, CrownLook = true, HitFlash = true, HumanoidRootPart = true,
}

type Body = { model: Model, born: number, melt: { floor: number, puddle: BasePart, from: CFrame }? }
local bodies: { Body } = {}

-- ---------------------------------------------------------------- building a body
local function copyOf(char: Model): Model?
	local was = char.Archivable
	char.Archivable = true -- players' characters can't be copied otherwise
	local body = char:Clone()
	char.Archivable = was
	if not body then
		return nil
	end
	for _, tag in CollectionService:GetTags(body) do
		CollectionService:RemoveTag(body, tag) -- or guns, outlines and lock-ons would take it for a fighter
	end
	for _, d in body:GetChildren() do
		if LIVING[d.Name] or d:IsA("LuaSourceContainer") then
			d:Destroy()
		end
	end
	local hum = body:FindFirstChildOfClass("Humanoid")
	if hum then -- it stays, because shirts and trousers only show on a model with a Humanoid
		hum.BreakJointsOnDeath = false
		hum.RequiresNeck = false
		hum.EvaluateStateMachine = false
		hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		hum.Health = hum.MaxHealth
		local animator = hum:FindFirstChildOfClass("Animator")
		if animator then
			animator:Destroy()
		end
	end
	for _, d in body:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = false
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.Massless = true
			d.CollisionGroup = "Ragdolls"
		end
	end
	return body
end

-- The boxes that hit the floor and carry the weight: the limbs themselves have every shape an avatar can have.
local function addCollider(limb: BasePart): BasePart
	local p = Instance.new("Part")
	p.Name = "Collider"
	p.Size = (limb.Size * 0.85):Max(Vector3.one * 0.3)
	p.CFrame = limb.CFrame
	p.Transparency = 1
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.CollisionGroup = "Ragdolls"
	p.CustomPhysicalProperties = PhysicalProperties.new(1, 0.7, 0, 1, 1)
	local w = Instance.new("WeldConstraint")
	w.Part0, w.Part1 = limb, p
	w.Parent = p
	p.Parent = limb
	return p
end

-- A ball socket measures its swing between the X axes of its two attachments, so X has to point down the limb.
local function down(limb: Limb): CFrame
	local y = if limb.part == "UpperTorso" or limb.part == "Head" then 1 else -1
	return CFrame.fromMatrix(Vector3.zero, Vector3.new(0, y, 0), Vector3.xAxis)
end

-- How far a joint is swung and twisted right now, in degrees. `rel` is one attachment seen from the other.
local function bend(rel: CFrame): (number, number)
	local x = rel.XVector
	local swing = math.acos(math.clamp(x.X, -1, 1))
	local axis = Vector3.xAxis:Cross(x)
	local turned = if axis.Magnitude > 1e-4 then CFrame.fromAxisAngle(axis.Unit, swing):Inverse() * rel else rel
	return math.deg(swing), math.deg(math.atan2(turned.YVector.Z, turned.YVector.Y))
end

local function socket(part0: BasePart, part1: BasePart, at0: CFrame, at1: CFrame, limb: Limb)
	local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
	a0.CFrame, a1.CFrame = at0 * down(limb), at1 * down(limb)
	a0.Parent, a1.Parent = part0, part1
	-- a pose past the limits (a folded elbow, a running knee) keeps its bend, or the joint would snap back and fling the body
	local swing, twist = bend((part0.CFrame * a0.CFrame):Inverse() * (part1.CFrame * a1.CFrame))
	local b = Instance.new("BallSocketConstraint")
	b.Attachment0, b.Attachment1 = a0, a1
	b.LimitsEnabled = true
	b.UpperAngle = math.min(179, math.max(limb.swing :: number, swing + 5))
	b.TwistLimitsEnabled = true
	b.TwistLowerAngle = math.max(-179, math.min(-(limb.twist :: number), twist - 5))
	b.TwistUpperAngle = math.min(179, math.max(limb.twist :: number, twist + 5))
	b.MaxFrictionTorque = 2
	b.Parent = part1
end

-- Swaps the joints for loose ones. Returns the colliders.
local function loosen(body: Model): { BasePart }
	local colliders = {}
	local lower = body:FindFirstChild("LowerTorso") :: BasePart?
	if lower then
		table.insert(colliders, addCollider(lower))
	end
	local old: { Instance } = {}
	for _, d in body:GetDescendants() do
		if d:IsA("Motor6D") or d:IsA("AnimationConstraint") or d:IsA("BallSocketConstraint") then
			table.insert(old, d)
		end
	end
	for _, limb in LIMBS do
		local part = body:FindFirstChild(limb.part) :: BasePart?
		local j = part and GunPose.joint(body, limb.joint, limb.part)
		if not part then
			continue
		end
		table.insert(colliders, addCollider(part))
		if not j or not j.parent then
			continue
		end
		if limb.swing then
			socket(j.parent, part, j.c0, j.c1, limb)
		else
			local w = Instance.new("WeldConstraint")
			w.Part0, w.Part1 = j.parent, part
			w.Parent = part
		end
	end
	for _, d in old do
		d:Destroy()
	end
	return colliders
end

-- ---------------------------------------------------------------- deaths
local function hide(char: Model)
	for _, d in char:GetDescendants() do
		if d:IsA("BasePart") or d:IsA("Decal") then
			(d :: any).Transparency = 1
		end
	end
end

-- The velocity of each piece as the body starts to fall. A shot or a strike moves the upper body more than the feet, so it
-- topples away from the killer. `push`: which way it is thrown, times how hard.
local function throw(colliders: { BasePart }, vel: Vector3, push: Vector3, feet: number)
	for _, p in colliders do
		p.AssemblyLinearVelocity = vel + push * (0.3 + math.clamp((p.CFrame.Position.Y - feet) / (1.6 * S), 0, 1))
	end
end

-- Leaves nothing of the body but its chest, unseen, for the camera to watch.
local function vanish(body: Model)
	for _, d in body:GetChildren() do
		if d.Name == "UpperTorso" then
			(d :: BasePart).Anchored = true
			(d :: BasePart).Transparency = 1
			d:ClearAllChildren()
		else
			d:Destroy()
		end
	end
end

-- The colours of what the body wears, so its plates match the trim and any skin. Not the parts that glow.
local function wornColors(body: Model): { Color3 }
	local list = {}
	for _, name in { "Armor", "Skin" } do
		local folder = body:FindFirstChild(name)
		for _, d in if folder then folder:GetChildren() else {} do
			if d:IsA("BasePart") and d.Material ~= Enum.Material.Neon then
				table.insert(list, d.Color)
			end
		end
	end
	return if #list > 0 then list else { PLATE_COLOR }
end

-- Plain flat plates, all alike, so that none looks like part of a body. They live and fade with `body`.
local function throwPlates(body: Model, colors: { Color3 }, middle: Vector3, vel: Vector3, push: Vector3)
	for _ = 1, math.max(4, math.floor(PLATES * Quality.level())) do
		local out = Vector3.new(math.random() - 0.5, 0.1 + math.random() * 0.4, math.random() - 0.5).Unit
		local p = Instance.new("Part")
		p.Name = "Plate"
		p.Size = Vector3.new(0.2 + 0.14 * math.random(), 0.05, 0.14 + 0.1 * math.random()) * S
		p.CFrame = CFrame.new(middle + out * 0.3 * S) * CFrame.Angles(math.random() * 6, math.random() * 6, 0)
		p.Color = colors[math.random(#colors)]
		p.Material = Enum.Material.SmoothPlastic
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.CollisionGroup = "Ragdolls"
		p.Parent = body
		Float.hold(p)
		p.AssemblyLinearVelocity = vel + push * 0.6 + out * (3 + 3 * math.random()) * S + Vector3.new(0, (1.5 + 1.7 * math.random()) * S, 0)
		p.AssemblyAngularVelocity = Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * 24
	end
end

local function startMelt(body: Model, feet: number, middle: Vector3): any
	local floor = feet
	local map = workspace:FindFirstChild("ShocklineMap")
	local res = map and workspace:Raycast(middle, Vector3.new(0, -8 * S, 0), Flight.mapParams(map))
	if res then
		floor = res.Position.Y
	end
	for _, d in body:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.Material = Enum.Material.Neon
			d.Color = Color3.fromRGB(255, 190, 110)
		elseif d:IsA("SurfaceAppearance") then
			d:Destroy()
		end
	end
	local puddle = Instance.new("Part")
	puddle.Name = "Puddle"
	puddle.Shape = Enum.PartType.Cylinder
	puddle.Material = Enum.Material.Neon
	puddle.Color = Color3.fromRGB(255, 122, 42)
	puddle.Anchored = true
	puddle.CanCollide = false
	puddle.CanQuery = false
	puddle.CanTouch = false
	puddle.CastShadow = false
	puddle.Size = Vector3.new(0.1, 0.1, 0.1)
	puddle.CFrame = CFrame.new(middle.X, floor + 0.05, middle.Z) * CFrame.Angles(0, 0, math.pi / 2)
	return { floor = floor, puddle = puddle, from = body:GetPivot() }
end

local function remove(i: number)
	local b = table.remove(bodies, i) :: Body
	b.model:Destroy()
	if b.melt then
		b.melt.puddle:Destroy()
	end
end

-- Someone has died. `from`: where the killing blow came from. `kick`: how hard it throws them. `special`: "explode",
-- "melt" or "confetti" (server Combat.luau).
function Ragdolls.fall(char: Model?, from: Vector3?, kick: number, special: string?)
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not char or not root or not char:IsDescendantOf(workspace) then
		return
	end
	local vel, middle = root.AssemblyLinearVelocity, root.CFrame.Position
	local feet = middle.Y - (if char:FindFirstChildOfClass("Humanoid") then Hitbox.rootHeight(char) else 3)
	if vel.Magnitude > 30 * S then
		vel = vel.Unit * 30 * S
	end
	local body = copyOf(char)
	hide(char)
	if not body then
		return
	end
	body.Name = "Body"
	body.PrimaryPart = body:FindFirstChild("LowerTorso") :: BasePart?
	local away = if from then Vector3.new(middle.X - from.X, 0, middle.Z - from.Z) else Vector3.zero
	away = if away.Magnitude > 0.01 then away.Unit else Vector3.zero
	local push = if away ~= Vector3.zero then (away + Vector3.new(0, 0.25, 0)) * kick else Vector3.zero
	local b: Body = { model = body, born = os.clock() }
	if special == "confetti" then
		Funhouse.burst(Vector3.new(middle.X, feet + 0.95 * S, middle.Z), vel, away)
		vanish(body)
		body.Parent = workspace
	elseif special == "explode" then
		local colors = wornColors(body)
		local chest = Vector3.new(middle.X, feet + 0.95 * S, middle.Z)
		vanish(body)
		body.Parent = workspace
		throwPlates(body, colors, chest, vel, push)
		Funhouse.burst(chest, vel, away, T.Party.confetti.puff)
		Impacts.burst(chest)
	elseif special == "melt" then
		b.melt = startMelt(body, feet, middle)
		;(b.melt :: any).puddle.Parent = workspace
		body.Parent = workspace
	else
		if Party.has("bighead") or Party.has("bobble") then -- only here, where a body is left to wear the head
			Funhouse.popHelmet(body, vel, away)
		end
		local colliders = loosen(body)
		body.Parent = workspace
		for _, p in colliders do
			Float.hold(p)
		end
		throw(colliders, vel, push, feet)
	end
	table.insert(bodies, b)
	while #bodies > math.max(1, MOST * Quality.level()) do
		remove(1)
	end
	if char == Players.LocalPlayer.Character then
		Round.watch(body:FindFirstChild("UpperTorso") :: BasePart?)
	end
end

local function drawMelt(b: Body, age: number)
	local m = b.melt :: any
	local t = math.min(1, age / MELT_TIME)
	-- Sinks into its own puddle, slowly at first. What is under goes, so nothing hangs out below a catwalk. It doesn't fade:
	-- see-through pieces are drawn one by one, and a body has some sixty.
	if not m.gone then
		b.model:PivotTo(m.from - Vector3.new(0, 1.9 * S * t * t, 0))
		for _, d in b.model:GetDescendants() do
			if d:IsA("BasePart") then
				d.Color = Color3.fromRGB(255, 190, 110):Lerp(Color3.fromRGB(255, 90, 30), t)
				if t >= 1 or d.Position.Y < m.floor then
					d.LocalTransparencyModifier = 1
				end
			end
		end
		m.gone = t >= 1 -- only the puddle is left to change
	end
	local wide = 1.5 * S * (1 - (1 - t) ^ 2)
	m.puddle.Size = Vector3.new(0.1, math.max(0.1, wide), math.max(0.1, wide))
	-- then cools to slag
	m.puddle.Color = Color3.fromRGB(255, 122, 42):Lerp(Color3.fromRGB(45, 38, 38), math.clamp((age - MELT_TIME) / 3, 0, 1))
end

-- Every frame.
function Ragdolls.step(now: number)
	for i = #bodies, 1, -1 do
		local b = bodies[i]
		local age = now - b.born
		if age > LIFE then
			remove(i)
			continue
		end
		if b.melt and age < MELT_TIME + 3.1 then
			drawMelt(b, age)
		end
		local fade = (age - (LIFE - FADE)) / FADE
		if fade > 0 then
			if b.melt then
				b.melt.puddle.Transparency = fade
			elseif Quality.level() < 1 then
				remove(i) -- without the fade: see-through pieces are drawn one by one
			else
				for _, d in b.model:GetDescendants() do
					if d:IsA("BasePart") or d:IsA("Decal") then
						(d :: any).LocalTransparencyModifier = fade
					end
				end
			end
		end
	end
end

-- No bodies left over, for a new match or a new map.
function Ragdolls.clear()
	for i = #bodies, 1, -1 do
		remove(i)
	end
end

return Ragdolls
