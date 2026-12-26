-- Shockline armor over a player's own Roblox avatar: helmet, shield collar, backpack shield meter and team trim.
-- Needs roblox/assets/shockline_armor.glb brought in with File > Import 3D (a model named "shockline_armor").
--
-- Armor.dress does four things to an R15 character:
--   1. Takes off hats, hair, face, neck, shoulder and back accessories, which would poke through the armor or hide it.
--      Skin, clothes, front and waist accessories stay.
--   2. Scales the whole avatar so its neck is as high as the Mk2's, so every helmet sits at the same height, and slims
--      very wide ones, whose arms would stick out far past the hitbox.
--   3. Stretches each piece of armor to fit the avatar's own limbs (ArmorRig.luau says what each one fits).
--   4. Paints the trim in the player's colour.
-- Hitbox.luau is separate, and the same for everyone.
local ServerStorage = game:GetService("ServerStorage")

local T = require(script.Parent.Parent.Tuning)
local Guns = require(script.Parent.Parent.Weapons.Guns)
local RIG = require(script.Parent.ArmorRig)
local S = T.S

local Armor = {}

local NECK = 1.42 * S -- height of the neck above the feet
local EYE = 1.62 * S -- height of the camera above the feet, as in the browser game
local MAX_WIDTH = 1.15 * S -- outside of one arm to the outside of the other
local CAMERA_ABOVE_ROOT = 2 -- where Roblox puts the camera above the root when AutomaticScalingEnabled is off

local STRIP = {
	[Enum.AccessoryType.Hat] = true,
	[Enum.AccessoryType.Hair] = true,
	[Enum.AccessoryType.Face] = true,
	[Enum.AccessoryType.Eyebrow] = true,
	[Enum.AccessoryType.Eyelash] = true,
	[Enum.AccessoryType.Neck] = true,
	[Enum.AccessoryType.Shoulder] = true,
	[Enum.AccessoryType.Back] = true,
	[Enum.AccessoryType.Unknown] = true,
}

local SHIELD = RIG.paints.ShieldGlow.color
local COLOR_SHIELD = Color3.fromRGB(SHIELD[1], SHIELD[2], SHIELD[3])
local COLOR_BROKEN = Color3.fromRGB(255, 63, 90)
local COLOR_OFF = Color3.fromRGB(28, 26, 34)

local function v3(t): Vector3
	return Vector3.new(t[1], t[2], t[3])
end

local function abs(v: Vector3): Vector3
	return Vector3.new(math.abs(v.X), math.abs(v.Y), math.abs(v.Z))
end

-- ---------------------------------------------------------------- the import
type Piece = { part: BasePart, turn: CFrame, mat: string, center: Vector3 }
local templates: { [string]: { Piece } }? = nil -- slot -> pieces, once installed

local function findImport(): Instance?
	for _, place in { workspace :: Instance, ServerStorage } do
		for _, d in place:GetDescendants() do
			if d:IsA("Model") and string.lower(d.Name) == "shockline_armor" then
				return d
			end
		end
	end
	return nil
end

-- Reads the import, undoes the scale and turn the importer gave it, and paints it. Call once on the server.
function Armor.install(): boolean
	local import = findImport()
	if not import then
		warn("[Shockline] No \"shockline_armor\" model found. Import roblox/assets/shockline_armor.glb with File > Import 3D. Players go without armor.")
		return false
	end
	local byName: { [string]: BasePart } = {}
	for _, d in import:GetDescendants() do
		if d:IsA("BasePart") then
			byName[d.Name] = d
		end
	end
	local matches = {}
	for _, slot in RIG.slots do
		for _, pc in slot.pieces do
			local part = byName[pc.name]
			if not part then
				warn(`[Shockline] shockline_armor has no piece "{pc.name}". Import roblox/assets/shockline_armor.glb again.`)
				return false
			end
			table.insert(matches, { part = part, want = (v3(pc.center) + v3(slot.layout)) * S })
		end
	end
	local scale, turn, err = Guns.solveImport(matches)
	if err > 0.01 * S then
		warn(`[Shockline] shockline_armor doesn't match ArmorRig.luau (off by {err / S} m). Run export_armor.py and import again.`)
		return false
	end
	local out = {}
	for id, slot in RIG.slots do
		out[id] = {}
		for _, pc in slot.pieces do
			local src = byName[pc.name]
			local paint = RIG.paints[pc.mat]
			local p = src:Clone()
			p:ClearAllChildren() -- drops any SurfaceAppearance or weld the importer added
			p.Name = pc.name
			p.Size = src.Size * scale
			p.Anchored = false
			p.CanCollide = false
			p.CanQuery = false
			p.CanTouch = false
			p.Massless = true
			p.CastShadow = true
			p.Color = Color3.fromRGB(paint.color[1], paint.color[2], paint.color[3])
			p.Material = if paint.neon then Enum.Material.Neon elseif paint.metal then Enum.Material.Metal else Enum.Material.SmoothPlastic
			p:SetAttribute("Mat", pc.mat)
			table.insert(out[id], { part = p, turn = turn * src.CFrame.Rotation, mat = pc.mat, center = v3(pc.center) * S })
		end
	end
	templates = out
	if import:IsDescendantOf(workspace) then
		import.Parent = ServerStorage
	end
	return true
end

-- ---------------------------------------------------------------- the avatar
local function attachmentAt(part: Instance?, name: string): Vector3?
	local a = part and part:FindFirstChild(name)
	return if a then (a :: Attachment).CFrame.Position else nil
end

local BODY = {
	"UpperTorso", "LowerTorso", "LeftUpperArm", "LeftLowerArm", "LeftHand", "RightUpperArm", "RightLowerArm", "RightHand",
	"LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "RightFoot",
}

-- Neck height above the feet, standing straight. Added up through the rig, so the pose doesn't matter.
local function neckHeight(char: Model): number?
	local hum = char:FindFirstChildOfClass("Humanoid")
	local root = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local lower, upper = char:FindFirstChild("LowerTorso"), char:FindFirstChild("UpperTorso")
	local a, b = attachmentAt(root, "RootRigAttachment"), attachmentAt(lower, "RootRigAttachment")
	local c, d = attachmentAt(lower, "WaistRigAttachment"), attachmentAt(upper, "WaistRigAttachment")
	local e = attachmentAt(upper, "NeckRigAttachment")
	if not hum or not root or not a or not b or not c or not d or not e then
		return nil
	end
	return hum.HipHeight + root.Size.Y / 2 + a.Y - b.Y + c.Y - d.Y + e.Y
end

-- Makes the body narrower and thinner, but no shorter: the parts, and everything that joins them.
local function slim(char: Model, by: number)
	local k = Vector3.new(by, 1, by)
	local function move(cf: CFrame): CFrame
		return CFrame.new(cf.Position * k) * cf.Rotation
	end
	for _, name in BODY do
		local p = char:FindFirstChild(name) :: BasePart?
		if p then
			p.Size *= k
			for _, d in p:GetChildren() do
				if d:IsA("Attachment") then
					d.CFrame = move(d.CFrame)
				elseif d:IsA("Motor6D") then
					d.C0, d.C1 = move(d.C0), move(d.C1)
				end
			end
		end
	end
	for _, d in char:GetDescendants() do
		if d:IsA("Weld") and d.Name == "AccessoryWeld" and d.Part1 and d.Part1.Parent == char then
			d.C1 = move(d.C1) -- belts and the like, held on to the body
		end
	end
end

local function strip(char: Model)
	for _, d in char:GetChildren() do
		if d:IsA("Accessory") and STRIP[(d :: Accessory).AccessoryType] then
			d:Destroy()
		end
	end
end

-- How much a slot stretches on each axis to fit a limb of this size.
local function stretch(slot, limb: Vector3): Vector3
	if not slot.ref then
		return Vector3.new(1, 1, 1)
	end
	local ref, lo, hi = slot.ref, slot.limits[1], slot.limits[2]
	local have = { limb.X / S, limb.Y / S, limb.Z / S }
	local out, sum, n = {}, 0, 0
	for i = 1, 3 do
		if ref[i] > 0 then
			out[i] = math.clamp(have[i] / ref[i], lo, hi)
			sum += out[i]
			n += 1
		end
	end
	for i = 1, 3 do
		out[i] = out[i] or sum / n
	end
	return Vector3.new(out[1], out[2], out[3])
end

local function wear(folder: Folder, body: BasePart, slot, pieces: { Piece })
	local by = stretch(slot, body.Size)
	local origin: Vector3
	if type(slot.anchor) == "string" then
		origin = attachmentAt(body, slot.anchor) or Vector3.new(0, -body.Size.Y / 2, 0)
	else
		origin = v3(slot.anchor) * body.Size / 2
	end
	for _, pc in pieces do
		local p = pc.part:Clone()
		-- the importer may have left a quarter turn on the part, so stretch along the part's own axes
		p.Size = pc.part.Size * abs(pc.turn:Inverse() * by)
		local at = CFrame.new(origin + pc.center * by) * pc.turn
		p.CFrame = body.CFrame * at
		p.Parent = folder
		local w = Instance.new("Weld")
		w.Part0, w.Part1 = body, p
		w.C0 = at
		w.Parent = p
	end
end

local function hideHead(char: Model)
	local head = char:FindFirstChild("Head") :: BasePart?
	if head then
		head.Transparency = 1 -- the helmet covers it, and big heads would stick out
		for _, d in head:GetChildren() do
			if d:IsA("Decal") then
				(d :: Decal).Transparency = 1
			end
		end
	end
end

-- Puts the armor on an R15 character. Safe to call again on the same character. Returns false if it can't be dressed.
function Armor.dress(char: Model, color: Color3): boolean
	local hum = char:FindFirstChildOfClass("Humanoid")
	local neck = neckHeight(char)
	if not hum or not neck or not char:FindFirstChild("Head") then
		return false
	end
	local worn = char:FindFirstChild("Armor")
	if worn then
		worn:Destroy()
	end

	hum.AutomaticScalingEnabled = false
	local factor = NECK / neck
	if math.abs(factor - 1) > 0.002 then
		local hip = hum.HipHeight * factor
		char:ScaleTo(char:GetScale() * factor)
		hum.HipHeight = hip
	end
	local shoulder = attachmentAt(char:FindFirstChild("UpperTorso"), "RightShoulderRigAttachment")
	local arm = char:FindFirstChild("RightUpperArm") :: BasePart?
	if shoulder and arm then
		local width = 2 * (math.abs(shoulder.X) + arm.Size.X)
		if width > MAX_WIDTH then
			slim(char, MAX_WIDTH / width)
		end
	end
	local root = char:FindFirstChild("HumanoidRootPart") :: BasePart
	char:SetAttribute("EyeLift", EYE - (hum.HipHeight + root.Size.Y / 2) - CAMERA_ABOVE_ROOT)

	if not templates then
		return false
	end
	strip(char)
	hideHead(char)
	if not char:GetAttribute("Armored") then
		char:SetAttribute("Armored", true)
		char.ChildAdded:Connect(function(d) -- accessories that finish loading late
			if d:IsA("Accessory") then
				task.defer(strip, char)
			end
		end)
	end
	for _, name in BODY do
		local p = char:FindFirstChild(name)
		if p then
			(p :: BasePart).Transparency = 0 -- no invisible limbs
		end
	end
	local folder = Instance.new("Folder")
	folder.Name = "Armor"
	for id, slot in RIG.slots do
		for _, name in slot.parts do
			local body = char:FindFirstChild(name)
			if body then
				wear(folder, body :: BasePart, slot, templates[id])
			end
		end
	end
	folder.Parent = char
	Armor.paint(char, color)
	return true
end

-- The trim takes the player's colour.
function Armor.paint(char: Model, color: Color3)
	local folder = char:FindFirstChild("Armor")
	for _, d in if folder then folder:GetChildren() else {} do
		if d:GetAttribute("Mat") == RIG.team then
			(d :: BasePart).Color = color
		end
	end
end

-- Shows a shield level (0 to 1) on the body: the collar and nodes turn red when it breaks, and the three backpack lights
-- go out one by one. Works on the Mk2 too, whose pieces use the same material names.
function Armor.showShield(char: Model, level: number)
	local lights = math.ceil(math.clamp(level, 0, 1) * 3)
	if char:GetAttribute("ShieldLights") == lights then
		return
	end
	char:SetAttribute("ShieldLights", lights)
	for _, name in { "Armor", "Skin" } do
		local folder = char:FindFirstChild(name)
		for _, d in if folder then folder:GetChildren() else {} do
			local mat = d:GetAttribute("Mat")
			if mat == "ShieldGlow" then
				(d :: BasePart).Color = if lights > 0 then COLOR_SHIELD else COLOR_BROKEN
			elseif type(mat) == "string" and string.sub(mat, 1, 9) == "PackLight" then
				local lit = tonumber(string.sub(mat, 10)) :: number <= lights
				;(d :: BasePart).Color = if lit then COLOR_SHIELD elseif lights == 0 then COLOR_BROKEN else COLOR_OFF
			end
		end
	end
end

return Armor
