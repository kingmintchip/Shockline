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
-- Armor.wear then puts on the player's own helmet and trim (Cosmetics.luau). Helmets other than the Slot come from
-- roblox/assets/shockline_helmets.glb, a second import.
-- Hitbox.luau is separate, and the same for everyone.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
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

-- AccessoryType names. By name because older lune versions, which run the tests, can't look enum items up in a table.
local STRIP = {
	Hat = true,
	Hair = true,
	Face = true,
	Eyebrow = true,
	Eyelash = true,
	Neck = true,
	Shoulder = true,
	Back = true,
	Unknown = true,
}

local SHIELD = RIG.paints.ShieldGlow.color
local COLOR_SHIELD = Color3.fromRGB(SHIELD[1], SHIELD[2], SHIELD[3])
local COLOR_BROKEN = Color3.fromRGB(255, 63, 90)
local COLOR_OFF = Color3.fromRGB(28, 26, 34)

-- Materials that show the team or the shield, whose colours change during a fight
local KEEP = { [RIG.team] = true, ShieldGlow = true, PackLight1 = true, PackLight2 = true, PackLight3 = true }

-- Which slots throw a shadow, with their shell only. The rest hugs the body, which throws its own, and a shadow costs a
-- phone as much as drawing the piece again.
local SHADOWS = { helmet = true, pack = true }
for id in RIG.helmets do
	SHADOWS[id] = true
end

local function v3(t): Vector3
	return Vector3.new(t[1], t[2], t[3])
end

local function abs(v: Vector3): Vector3
	return Vector3.new(math.abs(v.X), math.abs(v.Y), math.abs(v.Z))
end

-- ---------------------------------------------------------------- the import
type Piece = { part: BasePart, turn: CFrame, mat: string, center: Vector3 }
local templates: { [string]: { Piece } }? = nil -- slot -> pieces, once installed
local helmets: { [string]: { Piece } } = {} -- the same for every helmet but the Slot

local function findImport(name: string): Instance?
	for _, place in { workspace :: Instance, ServerStorage } do
		for _, d in place:GetDescendants() do
			if d:IsA("Model") and string.lower(d.Name) == name then
				return d
			end
		end
	end
	return nil
end

-- Reads an import, undoes the scale and turn the importer gave it, and paints it. `without`: what happens if it isn't there.
local function read(name: string, slots, without: string): { [string]: { Piece } }?
	local import = findImport(name)
	if not import then
		warn(`[Shockline] No "{name}" model found. Import roblox/assets/{name}.glb with File > Import 3D. {without}`)
		return nil
	end
	local byName: { [string]: BasePart } = {}
	for _, d in import:GetDescendants() do
		if d:IsA("BasePart") then
			byName[d.Name] = d
		end
	end
	local matches = {}
	for _, slot in slots do
		for _, pc in slot.pieces do
			local part = byName[pc.name]
			if not part then
				warn(`[Shockline] {name} has no piece "{pc.name}". Import roblox/assets/{name}.glb again.`)
				return nil
			end
			table.insert(matches, { part = part, want = (v3(pc.center) + v3(slot.layout)) * S })
		end
	end
	local scale, turn, err = Guns.solveImport(matches)
	if err > 0.01 * S then
		warn(`[Shockline] {name} doesn't match ArmorRig.luau (off by {err / S} m). Run export_armor.py and import again.`)
		return nil
	end
	local out = {}
	for id, slot in slots do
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
			p.CastShadow = pc.mat == "Shell" and SHADOWS[id] == true
			Guns.coat(p, paint)
			p.Transparency = if paint.alpha then 1 - paint.alpha else 0
			p:SetAttribute("Mat", pc.mat)
			table.insert(out[id], { part = p, turn = turn * src.CFrame.Rotation, mat = pc.mat, center = v3(pc.center) * S })
		end
	end
	if import:IsDescendantOf(workspace) then
		import.Parent = ServerStorage
	end
	return out
end

-- Each helmet on its own, for clients to draw in menus (client Preview.luau): ReplicatedStorage.ShocklineHelmets.
local function display()
	local folder = Instance.new("Folder")
	folder.Name = "ShocklineHelmets"
	local all = table.clone(helmets)
	all.slot = (templates :: any).helmet
	for id, pieces in all do
		local model = Instance.new("Model")
		model.Name = id
		for _, pc in pieces do
			local p = pc.part:Clone()
			p.Anchored = true
			p.CFrame = CFrame.new(pc.center) * pc.turn
			p.Parent = model
		end
		model.Parent = folder
	end
	folder.Parent = ReplicatedStorage
end

-- Call once on the server.
function Armor.install(): boolean
	templates = read("shockline_armor", RIG.slots, "Players go without armor.")
	if not templates then
		return false
	end
	helmets = read("shockline_helmets", RIG.helmets, "Everyone wears the Slot helmet.") or {}
	display()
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
		if d:IsA("Accessory") and STRIP[(d :: Accessory).AccessoryType.Name] then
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

local function fit(folder: Instance, body: BasePart, id: string, slot, pieces: { Piece })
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
		p:SetAttribute("Slot", id)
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
				fit(folder, body :: BasePart, id, slot, templates[id])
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

-- Changes the helmet and colours of someone who has their armor on. Call it again after any change: what isn't given goes back
-- to the standard look. The team's colour always stays.
--   model    a helmet's shape, from ArmorRig.helmets; nil for the Slot
--   helmet   colours for the helmet, by material
--   trim     colours for everything, by material; the helmet's own win
function Armor.wear(char: Model, look: { model: string?, helmet: any, trim: any })
	local folder, head = char:FindFirstChild("Armor"), char:FindFirstChild("Head") :: BasePart?
	if not folder or not head or not templates then
		return
	end
	local id = if look.model and helmets[look.model] then look.model else nil
	if folder:GetAttribute("Helmet") ~= id then
		folder:SetAttribute("Helmet", id)
		for _, d in folder:GetChildren() do
			if d:GetAttribute("Slot") == "helmet" then
				d:Destroy()
			end
		end
		fit(folder, head, "helmet", if id then RIG.helmets[id] else RIG.slots.helmet, if id then helmets[id] else templates.helmet)
		Armor.paint(char, char:GetAttribute("Color") :: Color3)
	end
	for _, d in folder:GetChildren() do
		local mat = d:GetAttribute("Mat")
		local own = look.helmet and d:GetAttribute("Slot") == "helmet" and look.helmet[mat]
		local new = own or (look.trim and look.trim[mat])
		if mat and not KEEP[mat] then -- a hat has its own colours
			Guns.coat(d :: BasePart, new or RIG.paints[mat])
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
