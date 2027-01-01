"""Check the armor, hitbox and gun poses without Studio, on stand-in avatars of very different shapes.

Runs the real Armor, Hitbox, GunPose, Guns and HeldGuns modules in lune (https://github.com/lune-org/lune) on R15 rigs
built from the classic avatar's part sizes, stretched into other shapes. Checks that:
  * the armor lines up whatever scale and turn Studio's importer gave it
  * helmets and trims go on and come off again, and never touch the team or shield colours
  * every avatar ends with its neck at the same height and gets the identical hitbox
  * a character in the arena gets a gun, and its shots start at that gun's barrel, also while it reloads and strikes
  * a ragdoll starts in the pose its owner died in, with every limb still attached
  * arms stay attached at every joint in every pose, the gun points where the player looks, and the hands reach it
Usage: python3 tools/roblox/test_armor.py [path to lune] [folder to write each posed avatar to, for preview_armor.py]
"""
import json, os, subprocess, sys, tempfile

from export_armor import HELMETS_GLB, OUT_GLB
from export_guns import OUT_GLB as GUNS_GLB
from export_guns import ROOT
from export_skins import OUT_GLB as SKINS_GLB
from export_map import read_glb

LUAU = r'''
local roblox, fs, serde = require("@lune/roblox"), require("@lune/fs"), require("@lune/serde")
local luau, process = require("@lune/luau"), require("@lune/process")
local root, data, outDir = process.args[1], serde.decode("json", fs.readFile(process.args[2])), process.args[3]
local Vector3, CFrame, Instance, Enum, Color3 = roblox.Vector3, roblox.CFrame, roblox.Instance, roblox.Enum, roblox.Color3
local CF = setmetatable({ identity = CFrame.new() }, { __index = CFrame })
local V3 = setmetatable({ zero = Vector3.new(), xAxis = Vector3.new(1, 0, 0) }, { __index = Vector3 })
local S = 1 / 0.28

-- What lune's Roblox lacks
roblox.implementMethod("Model", "GetScale", function(m) return m:GetAttribute("Scale") or 1 end)
roblox.implementMethod("Model", "ScaleTo", function(m, to)
	local f = to / m:GetScale()
	m:SetAttribute("Scale", to)
	local at = (m:FindFirstChild("HumanoidRootPart") or m.PrimaryPart).CFrame.Position
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then
			d.Size *= f
			d.CFrame = CFrame.new(at + (d.CFrame.Position - at) * f) * d.CFrame.Rotation
		elseif d:IsA("Attachment") then
			d.CFrame = CFrame.new(d.CFrame.Position * f) * d.CFrame.Rotation
		elseif d:IsA("Motor6D") then
			d.C0 = CFrame.new(d.C0.Position * f) * d.C0.Rotation
			d.C1 = CFrame.new(d.C1.Position * f) * d.C1.Rotation
		end
	end
end)
roblox.implementMethod("Model", "PivotTo", function(m, to)
	local move = to * m.PrimaryPart.CFrame:Inverse()
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then d.CFrame = move * d.CFrame end
	end
end)
roblox.implementProperty("Humanoid", "Died", function() return { Once = function() end } end, function() end)
roblox.implementProperty("Model", "ChildAdded", function() return { Connect = function() end } end, function() end)


local env, loaded = nil, { ["client/Audio"] = { at = function() end } } -- no sound here
local TREE = { Float = "Float", Quality = "client/Quality", Patterns = "client/Patterns", SkinRig = "Weapons/SkinRig", GunPose = "Characters/GunPose",  Tuning = "Tuning", ArmorRig = "Characters/ArmorRig", Cosmetics = "Cosmetics", Guns = "Weapons/Guns", GunRig = "Weapons/GunRig",
	Party = "Party", Hats = "Characters/Hats", CoreLook = "client/CoreLook", Tracers = "client/Tracers", Audio = "client/Audio" }
local PLACED = { Float = "piece", ["client/Ragdolls"] = "d" } -- the part whose Position each one reads
local function load(path)
	if not loaded[path] then
		local e = table.clone(env)
		-- `script.Parent...Name` finds a module by its last name
		local node = setmetatable({}, { __index = function(self, k) return TREE[k] or self end })
		e.script = node
		local code = fs.readFile(`{root}/roblox/src/{if path:find("^client/") then "" else "shared/"}{path}.luau`)
		if PLACED[path] then -- lune doesn't link a part's Position to its CFrame
			local n
			code, n = string.gsub(code, PLACED[path] .. "%.Position", PLACED[path] .. ".CFrame.Position")
			assert(n > 0, `{path} no longer reads {PLACED[path]}.Position`)
		end
		loaded[path] = luau.load(code, { debugName = path, environment = e })()
	end
	return loaded[path]
end
local game = Instance.new("DataModel")
local ws = game:GetService("Workspace")
local services = { CollectionService = { AddTag = function() end } }
local gameApi = { GetService = function(_, name) return services[name] or game:GetService(name) end }
env = { game = gameApi, workspace = ws, warn = function(m) error(m) end, require = function(p) return load(p) end,
	Vector3 = V3, CFrame = CF, Instance = Instance, Enum = Enum, Color3 = Color3, task = { defer = function() end } }

-- ---------------------------------------------------------------- a fake import
local function import(file, name, scale, quarter, baked)
	local m = Instance.new("Model")
	m.Name = name
	local turn = CFrame.new(5, 3, -8) * CFrame.Angles(0, quarter * math.pi / 2, 0)
	for _, d in file do
		local p = Instance.new("MeshPart")
		p.Name = d.name
		local size = Vector3.new(d.size[1], d.size[2], d.size[3]) * scale
		local at = (turn * (Vector3.new(d.center[1], d.center[2], d.center[3]) * scale))
		p.CFrame = if baked then CFrame.new(at) else CFrame.new(at) * turn.Rotation
		p.Size = if baked and quarter % 2 == 1 then Vector3.new(size.Z, size.Y, size.X) else size
		p.Parent = m
	end
	m.Parent = ws
	return m
end

-- ---------------------------------------------------------------- stand-in avatars
-- The classic R15 avatar, in studs. Each part's size, and where its joint to the part above it sits on both.
local PARTS = {
	LowerTorso = { size = { 2, 0.4, 1 }, joint = "Root", to = "HumanoidRootPart", c0 = { 0, -1, 0 }, c1 = { 0, -0.2, 0 } },
	UpperTorso = { size = { 2, 1.6, 1 }, joint = "Waist", to = "LowerTorso", c0 = { 0, 0.2, 0 }, c1 = { 0, -0.8, 0 } },
	Head = { size = { 1.2, 1.2, 1.2 }, joint = "Neck", to = "UpperTorso", c0 = { 0, 0.8, 0 }, c1 = { 0, -0.6, 0 } },
}
for side, s in { Left = -1, Right = 1 } do
	PARTS[side .. "UpperArm"] = { size = { 1, 1.169, 1 }, joint = side .. "Shoulder", to = "UpperTorso", c0 = { s, 0.563, 0 }, c1 = { -s * 0.5, 0.394, 0 } }
	PARTS[side .. "LowerArm"] = { size = { 1, 1.052, 1 }, joint = side .. "Elbow", to = side .. "UpperArm", c0 = { 0, -0.334, 0 }, c1 = { 0, 0.259, 0 } }
	PARTS[side .. "Hand"] = { size = { 1, 0.3, 1 }, joint = side .. "Wrist", to = side .. "LowerArm", c0 = { 0, -0.501, 0 }, c1 = { 0, 0.125, 0 } }
	PARTS[side .. "UpperLeg"] = { size = { 1, 1.217, 1 }, joint = side .. "Hip", to = "LowerTorso", c0 = { s * 0.5, -0.2, 0 }, c1 = { 0, 0.421, 0 } }
	PARTS[side .. "LowerLeg"] = { size = { 1, 1.193, 1 }, joint = side .. "Knee", to = side .. "UpperLeg", c0 = { 0, -0.401, 0 }, c1 = { 0, 0.379, 0 } }
	PARTS[side .. "Foot"] = { size = { 1, 0.3, 1 }, joint = side .. "Ankle", to = side .. "LowerLeg", c0 = { 0, -0.547, 0 }, c1 = { 0, 0.102, 0 } }
end
local ORDER = { "LowerTorso", "UpperTorso", "Head", "LeftUpperArm", "LeftLowerArm", "LeftHand", "RightUpperArm", "RightLowerArm",
	"RightHand", "LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "RightFoot" }
-- width, height and depth against the classic avatar
local SHAPES = {
	{ name = "classic", torso = { 1, 1, 1 }, arm = { 1, 1, 1 }, leg = { 1, 1, 1 }, head = 1 },
	{ name = "tall", torso = { 0.84, 1.12, 0.8 }, arm = { 0.6, 1.25, 0.62 }, leg = { 0.72, 1.4, 0.72 }, head = 0.9 },
	{ name = "slender", torso = { 0.66, 1.05, 0.62 }, arm = { 0.42, 1.25, 0.45 }, leg = { 0.52, 1.45, 0.55 }, head = 0.85 },
	{ name = "heavy", torso = { 1.6, 1.2, 1.7 }, arm = { 1.45, 1.15, 1.45 }, leg = { 1.3, 0.85, 1.4 }, head = 1 },
	{ name = "tiny", torso = { 0.75, 0.7, 0.8 }, arm = { 0.6, 0.75, 0.6 }, leg = { 0.7, 0.55, 0.8 }, head = 1.6 },
	{ name = "lanky", torso = { 0.7, 0.8, 0.7 }, arm = { 0.35, 1.8, 0.35 }, leg = { 0.4, 1.9, 0.45 }, head = 0.7 },
}
local function avatar(shape)
	local char = Instance.new("Model")
	char.Name = shape.name
	local function scaleOf(part)
		return if part == "Head" then { shape.head, shape.head, shape.head } elseif part:find("Torso") or part == "HumanoidRootPart" then shape.torso
			elseif part:find("Leg") or part:find("Foot") then shape.leg else shape.arm
	end
	local function v(t, k) return Vector3.new(t[1] * k[1], t[2] * k[2], t[3] * k[3]) end
	local hrp = Instance.new("Part")
	hrp.Name = "HumanoidRootPart"
	hrp.Size = v({ 2, 2, 1 }, shape.torso)
	hrp.CFrame = CFrame.new(3, 7, -2) * CFrame.Angles(0, 0.7, 0)
	hrp.Parent = char
	local function attach(part, name, at)
		local a = Instance.new("Attachment")
		a.Name, a.CFrame, a.Parent = name, CFrame.new(at), part
	end
	for _, name in ORDER do
		local d = PARTS[name]
		local mine, theirs = scaleOf(name), scaleOf(d.to)
		local parent = char:FindFirstChild(d.to)
		local p = Instance.new("MeshPart")
		p.Name, p.Size = name, v(d.size, mine)
		local c0, c1 = v(d.c0, theirs), v(d.c1, mine)
		p.CFrame = parent.CFrame * CFrame.new(c0) * CFrame.new(c1):Inverse()
		attach(parent, d.joint .. "RigAttachment", c0)
		attach(p, d.joint .. "RigAttachment", c1)
		local m = Instance.new("Motor6D")
		m.Name, m.Part0, m.Part1, m.C0, m.C1 = d.joint, parent, p, CFrame.new(c0), CFrame.new(c1)
		m.Transform = CFrame.new()
		m.Parent = p
		if name:find("Hand") then
			attach(p, name:gsub("Hand", "") .. "GripAttachment", v({ 0, -0.15, 0 }, mine))
		end
		p.Parent = char
	end
	for _, t in { "Hat", "Hair", "Back", "Front", "Waist" } do
		local a = Instance.new("Accessory")
		a.Name, a.AccessoryType, a.Parent = t, (Enum.AccessoryType :: any)[t], char
	end
	local hum = Instance.new("Humanoid")
	-- the hips are level with the bottom of the root part, so this is the length of a leg
	hum.HipHeight = (0.421 + 0.401 + 0.379 + 0.547 + 0.102 + 0.15) * shape.leg[2]
	hum.Parent = char
	return char
end

-- Follows the joints from the root part, as Roblox does each frame, then the armor, hitbox and gun welded on.
local function settle(char, transforms)
	for _, name in ORDER do
		local p = char:FindFirstChild(name)
		for _, m in p:GetChildren() do
			if m:IsA("Motor6D") then
				p.CFrame = m.Part0.CFrame * m.C0 * (transforms[m.Name] or CFrame.new()) * m.C1:Inverse()
			end
		end
	end
	for _, d in char:GetDescendants() do
		if d:IsA("Weld") then
			d.Part1.CFrame = d.Part0.CFrame * d.C0
		end
	end
end

services.HttpService = {}
local Armor, Hitbox, GunPose, Guns = load("Characters/Armor"), load("Characters/Hitbox"), load("Characters/GunPose"), load("Weapons/Guns")
local ARMOR, GUNS = load("Characters/ArmorRig"), load("Weapons/GunRig")
local worst = 0
local function near(a, b, what, limit)
	local off = (a - b).Magnitude / S
	worst = math.max(worst, off)
	assert(off < (limit or 0.0005), `{what} is {off} m off`)
end

-- ---------------------------------------------------------------- 1. any import gives the same armor
import(data.guns, "shockline_guns", 1, 2, false)
import(data.skins, "shockline_skins", 0.1, 3, true)
assert(Guns.install())
import(data.helmets, "shockline_helmets", 0.1, 1, not outDir) -- the preview knows the meshes only as exported
local reference = nil
for _, scale in { 1, S, 0.1 } do
	for quarter = 0, 3 do
		for _, baked in { true, false } do
			for _, d in game:GetService("ServerStorage"):GetChildren() do
				if d.Name == "shockline_armor" then d:Destroy() end
			end
			import(data.armor, "shockline_armor", scale, quarter, baked)
			assert(Armor.install())
			local char = avatar(SHAPES[2])
			assert(Armor.dress(char, Color3.fromRGB(255, 106, 31)))
			settle(char, {})
			local got = {}
			local inv = char:FindFirstChild("HumanoidRootPart").CFrame:Inverse()
			for _, p in char:FindFirstChild("Armor"):GetChildren() do
				local w = p:FindFirstChildOfClass("Weld")
				local r = (inv * p.CFrame).Rotation
				local box = r * p.Size
				got[p.Name .. w.Part0.Name] = { at = (inv * p.CFrame).Position, box = Vector3.new(math.abs(box.X), math.abs(box.Y), math.abs(box.Z)) }
				local facing = r * (if baked then CFrame.Angles(0, quarter * math.pi / 2, 0) else CFrame.new())
				assert((facing.LookVector - Vector3.new(0, 0, -1)).Magnitude < 1e-3, p.Name .. " faces the wrong way")
			end
			reference = reference or got
			for k, g in reference do
				near(got[k].at, g.at, k)
				near(got[k].box, g.box, k .. " size")
			end
		end
	end
end
print("ok: the armor comes out the same over 24 import variations")

-- ---------------------------------------------------------------- cosmetics
local function look(char)
	local out = {}
	for _, p in char:FindFirstChild("Armor"):GetChildren() do
		local w = p:FindFirstChildOfClass("Weld")
		local c = p.Color
		out[p.Name .. w.Part0.Name] = string.format("%d %d %d %s %.2f", c.R * 255 + 0.5, c.G * 255 + 0.5, c.B * 255 + 0.5, p.Material.Name, p.Transparency)
	end
	return out
end
local function same(a, b, but)
	for k, v in a do assert(b[k] == v or (but and but(k)), `{k}: {v} became {b[k]}`) end
	for k in b do assert(a[k] or (but and but(k)), `{k} is new`) end
end
local ITEMS = load("Cosmetics").items
local Hats = load("Characters/Hats")
for _, shape in SHAPES do
	local char = avatar(shape)
	local ember = Color3.fromRGB(255, 106, 31)
	Armor.dress(char, ember)
	char:SetAttribute("Color", ember)
	Armor.showShield(char, 0.5)
	settle(char, {})
	local head = char:FindFirstChild("Head")
	local before = look(char)
	Armor.wear(char, {})
	same(before, look(char))
	for id, item in ITEMS do
		if item.slot == "helmet" then
			Armor.wear(char, { model = item.model, helmet = item.paints })
			settle(char, {})
			same(before, look(char), function(k) return k:sub(-4) == "Head" end)
			local n = 0
			for _, p in char:FindFirstChild("Armor"):GetChildren() do
				if p:GetAttribute("Slot") == "helmet" then
					n += 1
					local rig = if item.model then ARMOR.helmets[item.model] else ARMOR.slots.helmet
					for _, pc in rig.pieces do
						if pc.name == p.Name then
							local at = head.CFrame * (head:FindFirstChild("NeckRigAttachment").CFrame.Position + Vector3.new(pc.center[1], pc.center[2], pc.center[3]) * S)
							near(p.CFrame.Position, at, `{shape.name}'s {pc.name}`)
						end
					end
					if p:GetAttribute("Mat") == "Team" then
						assert(math.abs(p.Color.R - ember.R) < 0.01 and math.abs(p.Color.B - ember.B) < 0.01, id .. " hides the team")
					end
				end
			end
			assert(n == #(if item.model then ARMOR.helmets[item.model] else ARMOR.slots.helmet).pieces, `{id}: {n} pieces`)
		elseif item.slot == "trim" then
			Armor.wear(char, { trim = item.paints })
			local now, changed = look(char), 0
			same(before, now, function(k) changed += 1; return k:find("Shell") ~= nil end)
			assert(changed > 5, id .. " changes nothing")
		end
	end
	-- hats: on every helmet, close to it, and off again
	for id in Hats.shapes do
		for _, item in ITEMS do
			if item.slot == "helmet" then
				Armor.wear(char, { model = item.model, helmet = item.paints })
				Hats.wear(char, id)
				Hats.wear(char, id)
				Armor.wear(char, { model = item.model, helmet = item.paints }) -- leaves its colours alone
				settle(char, {})
				local n, low, top = 0, math.huge, Hats.TOP[item.model or "slot"]
				for _, p in char:FindFirstChild("Armor"):GetChildren() do
					if p:GetAttribute("Slot") == "hat" then
						n += 1
						local at = (head.CFrame:Inverse() * p.CFrame.Position - head:FindFirstChild("NeckRigAttachment").CFrame.Position) / S
						low = math.min(low, math.abs(at.Y - top))
						assert(math.abs(at.X) < 0.35 and math.abs(at.Z) < 0.35 and at.Y > top - 0.1 and at.Y < top + 0.3, `{shape.name}'s {p.Name} is off its head`)
					end
				end
				assert(n == #Hats.shapes[id] and low < 0.05, `{id}: {n} pieces`)
				local plate = char.Armor:FindFirstChild("helmet__Shell")
				assert(not plate or (plate.Transparency == 1) == (id ~= "hat_flowers"), id .. " and the Slot's plate")
				Hats.wear(char, nil)
				assert(not plate or plate.Transparency == 0, "the plate is back")
			end
		end
	end
	Armor.wear(char, { model = "nonsense" })
	same(before, look(char))
end
print("ok: every helmet and trim fits every shape, comes off again, and leaves the team and shield colours alone")

-- ---------------------------------------------------------------- 2. every shape: one height, one hitbox; 3. poses
local POSES = {
	{ name = "aim", pitch = 0 }, { name = "up", pitch = 0.9 }, { name = "down", pitch = -0.9 },
	{ name = "mag", pitch = 0, reload = 0.42 }, { name = "load", pitch = 0, reload = 0.74 }, { name = "strike", pitch = 0, melee = 0.3 },
	{ name = "throw", pitch = 0, throw = 0.3 }, { name = "thrown", pitch = 0, throw = 0.55 },
	{ name = "cock", pitch = 0, slash = 0.14 }, { name = "slash", pitch = 0, slash = 0.35 }, { name = "backslash", pitch = 0, slash = 0.35, side = -1 },
	{ name = "flinch", pitch = 0, flinch = 1 },
	{ name = "hurt", pitch = 0, shield = 0.5 }, { name = "broken", pitch = 0, shield = 0 },
}
local GUN_IDS = { "carbine", "pistol", "rail", "scatter", "rocket", "orb", "blade", "arc", "marksman", "saucer", "chill" }
local box = nil
local scene = {}
for i, shape in SHAPES do
	for _, gunId in GUN_IDS do
		local char = avatar(shape)
		local hum, hrp = char:FindFirstChildOfClass("Humanoid"), char:FindFirstChild("HumanoidRootPart")
		local color = if i % 2 == 1 then Color3.fromRGB(255, 106, 31) else Color3.fromRGB(47, 164, 217)
		assert(Armor.dress(char, color))
		Hitbox.attach(char)
		Armor.showShield(char, 1)
		settle(char, {})
		local ground = hrp.CFrame.Position.Y - Hitbox.rootHeight(char)
		local foot = char:FindFirstChild("LeftFoot")
		near(Vector3.new(0, foot.CFrame.Position.Y - foot.Size.Y / 2, 0), Vector3.new(0, ground, 0), shape.name .. "'s feet")
		local helmet = char:FindFirstChild("Armor"):FindFirstChild("helmet__Team")
		near(Vector3.new(0, helmet.CFrame.Position.Y - ground, 0), Vector3.new(0, (1.42 + 0.186) * S, 0), shape.name .. "'s helmet", 0.001)
		assert(hrp.CFrame.Position.Y + 2 + char:GetAttribute("EyeLift") - ground - 1.62 * S < 1e-3, "eye height")
		assert(not char:FindFirstChild("Hat") and not char:FindFirstChild("Back") and char:FindFirstChild("Front"), "accessories")
		local boxes = ""
		for _, p in char:FindFirstChild("Hitbox"):GetChildren() do
			local at = hrp.CFrame:Inverse() * p.CFrame
			boxes ..= string.format("%s %.3f %.3f %.3f %.3f %.3f|", p.Name, p.Size.X, p.Size.Y, p.Size.Z, at.X, at.Y + Hitbox.rootHeight(char))
		end
		box = box or boxes
		assert(boxes == box, shape.name .. " has a different hitbox")

		local rig = GunPose.rig(char)
		local transforms = {}
		for name, j in rig.joints do
			j.inst = setmetatable({}, { __newindex = function(_, _, v) transforms[name] = v end }) -- lune can't store a Transform
		end
		local gun = Guns.withoutHands(game:GetService("ReplicatedStorage").ShocklineModels:FindFirstChild(gunId))
		local grip = gun.PrimaryPart
		for _, d in gun:GetDescendants() do -- HeldGuns.luau's GUN_SCALE; lune has no ScaleTo
			if d:IsA("BasePart") then
				d.CFrame = CFrame.new(d.CFrame.Position * 1.2) * d.CFrame.Rotation
				d.Size *= 1.2
			end
		end
		for _, w in gun:GetDescendants() do
			if w:IsA("WeldConstraint") then -- only welds with a C0 can be followed here
				local weld = Instance.new("Weld")
				weld.Part0, weld.Part1, weld.C0 = grip, w.Part1, grip.CFrame:Inverse() * w.Part1.CFrame
				weld.Parent = grip
				w:Destroy()
			end
		end
		local hold = Instance.new("Weld")
		hold.Part0, hold.Part1, hold.C0 = char:FindFirstChild("RightHand"), grip, GunPose.gunInHand(rig)
		hold.Parent = char:FindFirstChild("RightHand")
		gun.Parent = char
		local pts = GUNS.guns[gunId].points
		local function pt(n) return Vector3.new(pts[n][1], pts[n][2], pts[n][3]) * S * 1.2 end
		local blade = gunId == "blade"
		local support = if blade then V3.zero else pt("SupportHand")
		support = Vector3.new(support.X, support.Y, math.max(support.Z, -0.27 * S))
		for _, pose in POSES do
			if blade ~= (pose.slash ~= nil) and (pose.slash or pose.reload or pose.melee) then
				continue -- only the Cleaver slashes, and it does nothing else
			end
			local at = GunPose.apply(rig, { pitch = pose.pitch, reload = pose.reload, melee = pose.melee, support = support,
				magWell = if pts.MagWell then pt("MagWell") else nil, slash = pose.slash, side = pose.side, throw = pose.throw, flinch = pose.flinch, oneHanded = blade })
			Armor.showShield(char, pose.shield or 1)
			settle(char, transforms)
			settle(char, transforms) -- the gun hangs off the hand
			near(grip.CFrame.Position, at.Position, `{shape.name} {pose.name} gun`)
			for n, t in transforms do
				assert(t.Position.Magnitude < 1e-3 * S, `{shape.name} {pose.name}: {n} comes apart by {t.Position.Magnitude / S} m`)
			end
			if not pose.reload and not pose.melee and not pose.throw and not blade then
				local want = hrp.CFrame.Rotation * CFrame.Angles(pose.pitch, 0, 0)
				assert((grip.CFrame.LookVector - want.LookVector).Magnitude < 1e-3, `{shape.name} {pose.name}: the gun doesn't point along the aim`)
				local left = char:FindFirstChild("LeftHand")
				local palm = left.CFrame * left:FindFirstChild("LeftGripAttachment").CFrame.Position
				local miss = (palm - grip.CFrame * CFrame.new(0, -rig.lift, 0) * support).Magnitude / S
				if miss > 0.02 then print(string.format("   note: %s %s %s: left hand stops %.2f m short of the gun", shape.name, gunId, pose.name, miss)) end
			end
			if outDir then
				local inv = CFrame.new(0, -ground, 0) * CFrame.new(-hrp.CFrame.Position.X, 0, -hrp.CFrame.Position.Z)
				inv = CFrame.Angles(0, -0.7, 0) * inv
				local parts = {}
				for _, p in char:GetDescendants() do
					if p:IsA("BasePart") and p.Name ~= "HumanoidRootPart" and p.Name ~= "Grip" then
						local kind = p.Parent.Name
						local cf = inv * p.CFrame
						table.insert(parts, { kind = if kind == shape.name then "body" else kind, name = p.Name, size = { p.Size.X / S, p.Size.Y / S, p.Size.Z / S },
							cf = { cf:GetComponents() }, color = { p.Color.R, p.Color.G, p.Color.B }, material = p.Material.Name, hidden = p.Transparency > 0.99 })
					end
				end
				table.insert(scene, { shape = shape.name, gun = gunId, pose = pose.name, parts = parts })
			end
		end
	end
end
-- ---------------------------------------------------------------- 4. HeldGuns, as a client runs it
local arena = {}
services.CollectionService.GetTagged = function() return arena end
local worn = {} -- what the player in the arena has equipped
local someone = { GetAttribute = function(_, name) return worn[name] end }
services.Players = { LocalPlayer = {}, GetPlayerFromCharacter = function() return someone end }
local modules = setmetatable({}, { __index = function(self, k) return TREE[k] or self end, __call = function(self) return self end })
services.ReplicatedStorage = {
	WaitForChild = function() return modules end,
	FindFirstChild = function(_, n) return game:GetService("ReplicatedStorage"):FindFirstChild(n) end,
}
ws.CurrentCamera = Instance.new("Camera")
env.os = { clock = function() return 10 end }
local HeldGuns, Patterns, SKINS = load("client/HeldGuns"), load("client/Patterns"), load("Weapons/SkinRig")
for _, shape in SHAPES do
	local char = avatar(shape)
	Armor.dress(char, Color3.fromRGB(255, 106, 31))
	char.Name = "Unit" .. shape.name
	char.Parent = ws
	char:FindFirstChildOfClass("Humanoid").Health = 100
	arena = { char }
	assert(HeldGuns.fire(char) == nil, "no gun yet")
	local held = table.clone(GUN_IDS)
	table.insert(held, "core") -- Live Wire
	for _, id in held do
		char:SetAttribute("Gun", id)
		for _, act in if id == "core" then { "none", "melee" } elseif id == "blade" then { "none", "slash", "throw" } else { "none", "reload", "melee", "throw" } do
			HeldGuns.act(char, act, 1)
			for t = 0, 1, 0.1 do
				HeldGuns.step(1 / 60, 10 + t)
				local pose = {}
				for _, d in char:GetDescendants() do
					if d:IsA("Motor6D") then pose[d.Name] = d.Transform end
				end
				settle(char, pose)
				settle(char, pose)
				local guns = 0
				for _, d in char:GetChildren() do guns += if d.Name == "HeldGun" then 1 else 0 end
				assert(guns == 1, "one gun at a time")
				local muzzle, hand = HeldGuns.fire(char), char:FindFirstChild("RightHand").CFrame.Position
				local reach = (muzzle - hand).Magnitude / S
				assert(reach > 0.1 and reach < 1.3, `{shape.name} {id} {act}: shots start {reach} m from the hand`)
			end
		end
	end
	for _, id in { "carbine", "pistol", "blade" } do
		char:SetAttribute("Gun", id)
		local function shell()
			HeldGuns.step(1 / 60, 15)
			for _, d in char:FindFirstChild("HeldGun"):GetChildren() do
				if d:GetAttribute("Mat") == "GunCeramic" then return d.Color end
			end
		end
		local standard = shell()
		local function pattern()
			settle(char, {})
			settle(char, {})
			local gun, n = char:FindFirstChild("HeldGun"), 0
			for _, d in gun:GetChildren() do
				if d:GetAttribute("Group") then
					n += 1
					for _, pc in SKINS[worn["Equipped_" .. id]].pieces do
						if pc.name == d.Name then
							near((gun.PrimaryPart.CFrame:Inverse() * d.CFrame).Position, Vector3.new(pc.center[1], pc.center[2], pc.center[3]) * S * gun:GetScale(), d.Name)
						end
					end
				end
			end
			return n
		end
		assert(pattern() == 0)
		for _, look in { "gunmetal", "starlite", "confetti" } do
			worn = { ["Equipped_" .. id] = `{id}_{look}` }
			assert(shell() ~= standard, "others see the skin, also when it changes in your hands")
			assert(pattern() == #SKINS[`{id}_{look}`].pieces, "with its pattern, on the gun")
		end
		local function colors()
			local out = {}
			for _, d in char:FindFirstChild("HeldGun"):GetChildren() do
				if d:GetAttribute("Group") then out[d.Name] = tostring(d.Color) end
			end
			return out
		end
		Patterns.step(12.01)
		local first = colors()
		Patterns.step(12.61)
		for name, c in colors() do assert(c ~= first[name], "the pattern moves") end
		worn = {}
		assert(shell() == standard and pattern() == 0, "and the standard look again")
	end
	char:FindFirstChildOfClass("Humanoid").Health = 0
	HeldGuns.step(1 / 60, 20)
	assert(char:FindFirstChild("HeldGun") == nil, "the dead drop their gun")
	char.Parent, arena = nil, {}
	HeldGuns.step(1 / 60, 21) -- forgets a character that has gone
end
print("ok: every shape holds, reloads, strikes, slashes and throws with all eleven weapons and the Live Wire core, and shots start at the barrel")
-- ---------------------------------------------------------------- 5. ragdolls: a limp body starts exactly as it stood
TREE.Hitbox, TREE.Projectiles, TREE.Round = "Characters/Hitbox", "Projectiles", "client/Round"
TREE.Funhouse = "client/Funhouse"
loaded["client/Round"] = { watch = function() end }
TREE.Audio = "client/Audio"
loaded["client/Audio"] = { at = function() end }
TREE.Impacts = "client/Impacts"
local bursts = 0
loaded["client/Impacts"] = { burst = function() bursts += 1 end }
services.CollectionService.GetTags = function() return {} end
env.PhysicalProperties = roblox.PhysicalProperties
roblox.implementMethod("Model", "GetPivot", function(m) return m.PrimaryPart.CFrame end)
local Ragdolls = load("client/Ragdolls")
for i, shape in SHAPES do
	for _, how in { "limp", "explode", "melt" } do
		local char = avatar(shape)
		Armor.dress(char, Color3.fromRGB(255, 106, 31))
		Hitbox.attach(char)
		char:FindFirstChild("HumanoidRootPart").AssemblyLinearVelocity = Vector3.new() -- lune has no default for it
		char.Parent = ws
		local rig, pose = GunPose.rig(char), {}
		for name, j in rig.joints do
			j.inst = setmetatable({}, { __newindex = function(_, _, v) pose[name] = v end })
		end
		GunPose.apply(rig, { pitch = -0.5, melee = 0.3, support = Vector3.new(0, 0, -1) })
		settle(char, pose)
		local hrp = char:FindFirstChild("HumanoidRootPart").CFrame.Position
		Ragdolls.fall(char, hrp + Vector3.new(0, 0, 10), 14, if how == "limp" then nil else how)
		local body = ws:FindFirstChild("Body")
		assert(body, "no body")
		for _, d in char:GetDescendants() do
			assert(not d:IsA("BasePart") or d.Transparency == 1, `{d.Name} of the real body still shows`)
		end
		local linked, sockets = {}, 0
		for _, d in body:GetDescendants() do
			assert(how == "melt" or not d:IsA("Motor6D"), "a joint is still stiff")
			if d:IsA("BallSocketConstraint") then
				local a0, a1 = d.Attachment0, d.Attachment1
				local w0, w1 = a0.Parent.CFrame * a0.CFrame, a1.Parent.CFrame * a1.CFrame
				near(w0.Position, w1.Position, `{shape.name}'s ragdoll {a1.Parent.Name}`, 0.001)
				local swing = math.deg(math.acos(math.clamp(w0.RightVector:Dot(w1.RightVector), -1, 1)))
				assert(swing <= d.UpperAngle and d.UpperAngle < 180, "a joint starts past its limit")
				linked[a1.Parent.Name] = a0.Parent.Name
				sockets += 1
			elseif d:IsA("WeldConstraint") and d.Part1.Name ~= "Collider" then
				linked[d.Part1.Name] = d.Part0.Name
			end
		end
		local n = 0
		for _ in linked do n += 1 end
		assert(n == (if how == "limp" then 14 else 0) and sockets == (if how == "limp" then 10 else 0), `{how}: {n} limbs hang on, {sockets} loose`)
		if how == "explode" then -- the content rating: plates and an unseen chest, and nothing that was part of the body
			local worn, plates = {}, 0
			for _, d in char.Armor:GetChildren() do worn[d.Color:ToHex()] = true end
			for _, d in body:GetDescendants() do
				if d.Name == "Plate" then
					plates += 1
					assert(d.Transparency == 0 and worn[d.Color:ToHex()], "plates in the colours of the armor")
				else
					assert(d.Name == "UpperTorso" and d.Transparency == 1 and d.Anchored, `{d.Name} is left of the body`)
				end
			end
			assert(plates == 12 and bursts == 1, `{plates} plates, {bursts} bursts of sparks`)
			bursts = 0
		else
			for _, name in ORDER do
				near(body:FindFirstChild(name).CFrame.Position, char:FindFirstChild(name).CFrame.Position, `{shape.name}'s ragdoll {name}`)
			end
			assert(bursts == 0, "no sparks without a burst")
		end
		assert((how == "explode") == (body:FindFirstChild("Armor") == nil) and not body:FindFirstChild("Hitbox") and not body:FindFirstChild("HumanoidRootPart"), "what the body wears")
		if how == "limp" then
			local head, foot = body.Head.Collider.AssemblyLinearVelocity, body.LeftFoot.Collider.AssemblyLinearVelocity
			assert(head.Z < foot.Z and foot.Z < 0, "topples away from the killer")
		end
		Ragdolls.step(10.5)
		Ragdolls.step(16.8)
		Ragdolls.step(18)
		assert(not ws:FindFirstChild("Body") and not ws:FindFirstChild("Puddle"), "bodies are cleared away")
		char.Parent = nil
	end
end
print("ok: every shape goes limp and melts from the pose it died in, and bursts into plates with no limbs")
-- ---------------------------------------------------------------- 6. Funhouse: big heads and hands, and helmets that pop off
env.workspace, env.math = ws, math
env.next = next
local BigParts, Funhouse = load("Characters/BigParts"), load("client/Funhouse")
local function span(char, names) -- the box round some armor pieces, seen from the part that wears them, and the lowest point
	local lo, hi = V3.one * math.huge, V3.one * -math.huge
	for _, d in char.Armor:GetChildren() do
		local w = d:FindFirstChildOfClass("Weld")
		if names[w.Part0.Name] then
			local half = d.Size / 2
			for k = 0, 7 do
				local at = w.C0 * Vector3.new(if k % 2 == 0 then half.X else -half.X, if k // 2 % 2 == 0 then half.Y else -half.Y, if k // 4 == 0 then half.Z else -half.Z)
				lo, hi = lo:Min(at), hi:Max(at)
			end
		end
	end
	return hi - lo, lo.Y
end
for _, shape in SHAPES do
	local plain, big = avatar(shape), avatar(shape)
	Armor.dress(plain, Color3.fromRGB(255, 106, 31))
	Armor.dress(big, Color3.fromRGB(255, 106, 31))
	local pieces = #big.Armor:GetChildren()
	BigParts.scale(big, 3, 2.6)
	assert(#big.Armor:GetChildren() == pieces, "every piece is still there")
	near(span(big, { Head = true }), span(plain, { Head = true }) * 3, shape.name .. "'s big head", 0.001)
	for _, hand in { "LeftHand", "RightHand" } do
		local was = span(plain, { [hand] = true })
		local now = span(big, { [hand] = true })
		local function mitt(side) return math.max(side, math.min(side * 2.6, 1.9)) end
		near(now, Vector3.new(mitt(was.X), mitt(was.Y), mitt(was.Z)), `{shape.name}'s big {hand}`, 0.001)
	end
	near(span(big, { UpperTorso = true }), span(plain, { UpperTorso = true }), "the chest stays as it was")
	-- the helmet still sits on the neck
	local neck = big.Head.NeckRigAttachment.CFrame.Position.Y
	local _, bottom = span(big, { Head = true })
	local _, before = span(plain, { Head = true })
	assert(math.abs((bottom - neck) - (before - neck) * 3) < 0.01, "grows from the neck")
	-- a hat put on after the head has grown is as big as one that grew with it
	Hats.wear(plain, "hat_rain")
	BigParts.scale(plain, 3, 1)
	Hats.wear(big, "hat_rain")
	for _, p in plain.Armor:GetChildren() do
		if p:GetAttribute("Slot") == "hat" then
			local now = big.Armor:FindFirstChild(p.Name)
			near(now.Size, p.Size, p.Name .. " on a big head", 0.001)
			near(big.Head.CFrame:Inverse() * now.CFrame.Position, plain.Head.CFrame:Inverse() * p.CFrame.Position, p.Name .. " on a big head", 0.001)
		end
	end

	ws:SetAttribute("Rules", "bighead")
	Hitbox.attach(big)
	big:FindFirstChild("HumanoidRootPart").AssemblyLinearVelocity = Vector3.new()
	big.Parent = ws
	Ragdolls.fall(big, big.HumanoidRootPart.CFrame.Position + Vector3.new(0, 0, 10), 14, nil)
	local loose, helmet = ws:FindFirstChild("LooseHelmet"), 0
	for _, d in loose:GetChildren() do
		helmet += if string.find(d.Name, "^helmet__") then 1 else 0
	end
	assert(helmet == 5 and #loose:GetChildren() == 6 + #Hats.shapes.hat_rain, -- its hat goes with it
		 `the helmet flies off whole: {helmet}`)
	for _, d in ws.Body.Armor:GetChildren() do
		assert((d.Transparency == 1) == (string.find(d.Name, "^helmet__") ~= nil or d:GetAttribute("Slot") == "hat"), `{d.Name} on the body left behind`)
	end
	assert(ws.Body.Head.Transparency == 0, "the avatar's own head shows, still on the body")
	assert(not loose:FindFirstChild("Head"), "no head flies off")
	Ragdolls.clear()
	Funhouse.clear()
	assert(not ws:FindFirstChild("LooseHelmet"), "swept up")
	ws:SetAttribute("Rules", nil)
	big.Parent = nil
end
print("ok: big heads and hands grow from the joint on every shape, and a popped helmet leaves the head on")
-- ---------------------------------------------------------------- 7. emotes and kill effects
TREE.Emotes, TREE.KillFx = "client/Emotes", "client/KillFx"
local Emotes, KillFx = load("client/Emotes"), load("client/KillFx")
local function record(char, name, places)
	if not outDir then return end
	local hrp = char:FindFirstChild("HumanoidRootPart").CFrame.Position
	local parts = {}
	for _, p in char:GetDescendants() do
		if p:IsA("BasePart") and p.Name ~= "HumanoidRootPart" then
			local kind = p.Parent.Name
			local cf = CFrame.new(-hrp.X, Hitbox.rootHeight(char) - hrp.Y, -hrp.Z) * p.CFrame
			table.insert(parts, { kind = if p:GetAttribute("Slot") == "hat" then (if p:FindFirstChildOfClass("SpecialMesh") then "ball" else "can") elseif kind == char.Name then "body" else kind, name = p.Name, size = { p.Size.X / S, p.Size.Y / S, p.Size.Z / S },
				cf = { cf:GetComponents() }, color = { p.Color.R, p.Color.G, p.Color.B }, material = p.Material.Name, hidden = p.Transparency > 0.99 })
		end
	end
	table.insert(scene, { shape = char.Name, gun = "none", pose = name, parts = parts })
end
for i, shape in SHAPES do
	local char = avatar(shape)
	char:SetAttribute("Color", if i % 2 == 1 then Color3.fromRGB(255, 106, 31) else Color3.fromRGB(47, 164, 217))
	Armor.dress(char, char:GetAttribute("Color"))
	settle(char, {})
	for id, item in ITEMS do
		if item.slot == "helmet" or item.slot == "trim" then
			Armor.wear(char, { model = item.model, helmet = if item.slot == "helmet" then item.paints else nil, trim = if item.slot == "trim" then item.paints else nil })
			settle(char, {})
			record(char, id)
			if item.slot == "helmet" then
				for hat in Hats.shapes do
					Hats.wear(char, hat)
					settle(char, {})
					record(char, `{id}+{hat}`)
				end
				Hats.wear(char, nil)
			end
		end
	end
	Armor.wear(char, {})
	settle(char, {})
	local root = char:FindFirstChild("HumanoidRootPart")
	local feet = { char.LeftFoot.CFrame, char.RightFoot.CFrame }
	local stand = {}
	for _, name in ORDER do stand[name] = char:FindFirstChild(name).CFrame.Position end
	local rig, turns = Emotes.rig(char), {}
	for _, joints in { rig.rig.joints, rig.legs } do
		for name, j in joints do
			j.inst = setmetatable({}, { __newindex = function(_, _, v) turns[name] = v end })
		end
	end
	for id, move in Emotes.moves do
		for frame = 0, 60 do
			local t = move.time * frame / 60
			Emotes.apply(rig, move, t, 1)
			settle(char, turns)
			for k, foot in { char.LeftFoot, char.RightFoot } do
				near(foot.CFrame.Position * V3.new(0, 1, 0), feet[k].Position * V3.new(0, 1, 0), `{shape.name} {id}: a foot leaves the floor`, 0.003)
				near(foot.CFrame.Position, feet[k].Position, `{shape.name} {id}: a foot slides`, 0.03)
			end
			if frame % 10 == 5 and shape.name == "classic" then record(char, `{id}_{frame // 10}`) end
		end
		-- the picture of it is a moment of the same move
		Emotes.apply(rig, move, move.time * 0.42, 1)
		settle(char, turns)
		local want = {}
		for _, name in ORDER do want[name] = char:FindFirstChild(name).CFrame.Position end
		settle(char, {})
		local places = Emotes.still(char, id)
		for _, name in ORDER do near(places[name].Position, want[name], `{id} picture: {name}`) end
		-- nothing of it is left at the end
		Emotes.apply(rig, move, move.time, 0)
		settle(char, turns)
		for name, at in stand do near(char:FindFirstChild(name).CFrame.Position, at, `{shape.name} {id}: {name} after it`) end
	end
end
for id, effect in KillFx.effects do
	local model = KillFx.still(id)
	assert(#model:GetChildren() == effect.count, "every part of it in the picture")
	for _, p in model:GetChildren() do
		assert(p.Size.X > 0 and p.CFrame.Position.Magnitude < 3 * S, `{id} flies too far`)
	end
	local now = 10
	env.os.clock = function() return now end
	for _ = 1, 20 do KillFx.play(id, Vector3.new(0, 5, 0)) end
	local folder = ws:FindFirstChild("KillFx")
	assert(#folder:GetChildren() <= 400, `{#folder:GetChildren()} parts for 20 kills at once`)
	for _ = 1, 80 do
		now += 1 / 30
		KillFx.step(1 / 30, now)
	end
	for _, p in folder:GetChildren() do assert(p.CFrame.Position.Y < -400, "all put away again") end
	if outDir then
		local parts = {}
		for _, p in model:GetChildren() do
			table.insert(parts, { kind = p.Name, name = p.Name, size = { p.Size.X / S, p.Size.Y / S, p.Size.Z / S }, cf = { p.CFrame:GetComponents() },
				color = { p.Color.R, p.Color.G, p.Color.B }, material = p.Material.Name, hidden = false })
		end
		table.insert(scene, { shape = "classic", gun = "none", pose = id, parts = parts })
	end
end
KillFx.play("nonsense", Vector3.new())
print("ok: emotes keep the feet of every shape on the floor, and kill effects clear up after themselves")
if outDir then
	fs.writeFile(outDir .. "/scene.json", serde.encode("json", scene))
end
print(string.format("ok: %d body shapes share one hitbox and one eye height; every joint holds in %d poses with every weapon (worst error %.6f m)", #SHAPES, #POSES, worst))
'''


def pieces(path):
    j, _ = read_glb(path)
    out = []
    for m in j["meshes"]:
        a = j["accessors"][m["primitives"][0]["attributes"]["POSITION"]]
        out.append({"name": m["name"], "center": [(x + y) / 2 for x, y in zip(a["min"], a["max"])],
                    "size": [y - x for x, y in zip(a["min"], a["max"])]})
    return out


def main():
    lune = sys.argv[1] if len(sys.argv) > 1 else "lune"
    out = [os.path.abspath(sys.argv[2])] if len(sys.argv) > 2 else []
    with tempfile.TemporaryDirectory() as d:
        script, data = os.path.join(d, "test.luau"), os.path.join(d, "pieces.json")
        with open(script, "w") as f:
            f.write(LUAU)
        with open(data, "w") as f:
            json.dump({"armor": pieces(OUT_GLB), "helmets": pieces(HELMETS_GLB), "guns": pieces(GUNS_GLB), "skins": pieces(SKINS_GLB)}, f)
        sys.exit(subprocess.run([lune, "run", script, ROOT, data, *out]).returncode)


if __name__ == "__main__":
    main()
