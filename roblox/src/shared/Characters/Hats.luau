-- The hats: what they are built from, and putting one on. They need no import. A hat stands on top of whatever helmet its owner
-- wears, is only for show, and never changes the hitbox.
-- Its pieces go in the character's Armor folder with the attribute Slot = "hat", so they grow with big heads, come along when
-- a helmet pops off, and stay on a body that falls.
-- `at` is in metres from the top of the helmet: x to the wearer's right, y up, -z to the front. `turn` is in degrees.
local Shared = script.Parent.Parent
local T = require(Shared.Tuning)
local S = T.S

type Shape = { kind: string, size: { number }, at: { number }, turn: { number }?, color: { number } }

local Hats = {}

local YELLOW, GREEN, VIOLET, CREAM = { 255, 214, 74 }, { 104, 190, 98 }, { 150, 104, 220 }, { 250, 244, 230 }
local PINK, GOLD, DARK = { 245, 150, 205 }, { 214, 172, 62 }, { 222, 172, 40 }

local function flowers(): { Shape }
	local list: { Shape } = { { kind = "can", size = { 0.05, 0.36, 0.36 }, at = { 0, -0.045, 0 }, turn = { 0, 0, 90 }, color = GREEN } }
	local petals = { CREAM, PINK, YELLOW, PINK, VIOLET, CREAM, PINK }
	for i, color in petals do
		-- one at the front, the rest round the sides, each facing out and a little up
		local angle = (i - 1) * 360 / #petals
		local a = math.rad(angle)
		local x, z = -math.sin(a), -math.cos(a)
		for k = 0, 1 do
			table.insert(list, { kind = "ball", size = { 0.15, 0.062, 0.035 }, at = { x * 0.185, -0.03, z * 0.185 }, turn = { 25, angle, 45 + k * 90 }, color = color })
		end
		table.insert(list, { kind = "ball", size = { 0.05, 0.05, 0.05 }, at = { x * 0.2, -0.023, z * 0.2 }, color = if color == YELLOW then CREAM else GOLD })
	end
	return list
end

Hats.shapes = {
	hat_propeller = {
		{ kind = "ball", size = { 0.37, 0.27, 0.39 }, at = { 0, -0.03, 0 }, color = GREEN },
		{ kind = "ball", size = { 0.13, 0.28, 0.4 }, at = { 0, -0.03, 0 }, color = YELLOW },
		{ kind = "ball", size = { 0.38, 0.28, 0.13 }, at = { 0, -0.03, 0 }, color = VIOLET },
		{ kind = "ball", size = { 0.3, 0.035, 0.3 }, at = { 0, -0.02, -0.18 }, turn = { -8, 0, 0 }, color = YELLOW },
		{ kind = "can", size = { 0.09, 0.022, 0.022 }, at = { 0, 0.14, 0 }, turn = { 0, 0, 90 }, color = GOLD },
		{ kind = "ball", size = { 0.19, 0.016, 0.065 }, at = { 0.09, 0.18, 0 }, turn = { 22, 0, 0 }, color = PINK },
		{ kind = "ball", size = { 0.19, 0.016, 0.065 }, at = { -0.09, 0.18, 0 }, turn = { -22, 0, 0 }, color = PINK },
		{ kind = "ball", size = { 0.045, 0.045, 0.045 }, at = { 0, 0.183, 0 }, color = CREAM },
	},
	hat_flowers = flowers(),
	hat_rain = {
		{ kind = "ball", size = { 0.41, 0.3, 0.41 }, at = { 0, -0.02, 0 }, color = YELLOW },
		{ kind = "ball", size = { 0.58, 0.12, 0.66 }, at = { 0, -0.085, 0.04 }, turn = { 5, 0, 0 }, color = YELLOW }, -- the brim, long and low at the back
		{ kind = "can", size = { 0.035, 0.418, 0.418 }, at = { 0, -0.025, 0 }, turn = { 0, 0, 90 }, color = DARK },
		{ kind = "ball", size = { 0.05, 0.035, 0.05 }, at = { 0, 0.133, 0 }, color = DARK },
	},
} :: { [string]: { Shape } }

-- How high the top of each helmet is above the neck, in metres. Aerials and ears stick out past a hat.
local TOP = { slot = 0.375, dome = 0.415, porthole = 0.405, mast = 0.375, bulwark = 0.45, hare = 0.385 }
Hats.TOP = TOP

-- The Slot, the helmet everyone starts with, has a flat plate on top whose corners would stick out of these. It is hidden under them.
local COVERS = { hat_propeller = true, hat_rain = true }

-- Is this piece of someone's armor hidden under this hat?
function Hats.covers(id: string?, piece: Instance, helmet: string?): boolean
	return id ~= nil and COVERS[id] == true and helmet == nil and piece:GetAttribute("Slot") == "helmet" and piece:GetAttribute("Mat") == "Shell"
end

-- `by`: how many times its size.
local function make(id: string, by: number): { { part: BasePart, at: CFrame } }
	local list = {}
	for i, s in Hats.shapes[id] or {} do
		local p = Instance.new("Part")
		p.Name = `{id}_{i}`
		p.Size = Vector3.new(s.size[1], s.size[2], s.size[3]) * S * by
		p.Color = Color3.fromRGB(s.color[1], s.color[2], s.color[3])
		p.Material = Enum.Material.SmoothPlastic
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Massless = true
		if s.kind == "can" then
			p.Shape = Enum.PartType.Cylinder
		else -- a mesh, because a plain ball can't be longer than it is wide
			local mesh = Instance.new("SpecialMesh")
			mesh.MeshType = Enum.MeshType.Sphere
			mesh.Parent = p
		end
		p:SetAttribute("Slot", "hat")
		local t = s.turn or { 0, 0, 0 }
		local at = CFrame.new(Vector3.new(s.at[1], s.at[2], s.at[3]) * S * by)
			* CFrame.Angles(0, math.rad(t[2]), 0) * CFrame.Angles(math.rad(t[1]), 0, 0) * CFrame.Angles(0, 0, math.rad(t[3]))
		table.insert(list, { part = p, at = at })
	end
	return list
end

-- The top of the helmet that this character wears, from its head, and how big its head is (BigParts.luau).
local function seat(head: BasePart, armor: Instance?): (CFrame, number)
	local helmet = armor and armor:GetAttribute("Helmet") :: string?
	local by = armor and armor:GetAttribute("HeadScale") :: number? or 1
	local neck = head:FindFirstChild("NeckRigAttachment") :: Attachment?
	local pivot = if neck then neck.CFrame.Position else Vector3.new(0, -head.Size.Y / 2, 0)
	return CFrame.new(pivot + Vector3.new(0, (TOP[helmet or "slot"] or TOP.slot) * S * by, 0)), by
end

-- Puts a hat on someone who has their armor on, instead of any other. nil takes it off.
function Hats.wear(char: Model, id: string?)
	local folder, head = char:FindFirstChild("Armor"), char:FindFirstChild("Head") :: BasePart?
	if not folder or not head then
		return
	end
	for _, d in folder:GetChildren() do
		if d:GetAttribute("Slot") == "hat" then
			d:Destroy()
		elseif d:GetAttribute("Slot") == "helmet" and d:GetAttribute("Mat") == "Shell" then
			(d :: BasePart).Transparency = if Hats.covers(id, d, folder:GetAttribute("Helmet") :: string?) then 1 else 0
		end
	end
	if not id then
		return
	end
	local top, by = seat(head, folder)
	for _, pc in make(id, by) do
		local w = Instance.new("Weld")
		w.Part0, w.Part1 = head, pc.part
		w.C0 = top * pc.at
		w.Parent = pc.part
		pc.part.CFrame = head.CFrame * w.C0
		pc.part.Parent = folder
	end
end

-- A hat by itself, for pictures. `on`: over the head of this character, where it would be worn.
function Hats.model(id: string, on: Model?): Model
	local model = Instance.new("Model")
	model.Name = id
	local head = on and on:FindFirstChild("Head") :: BasePart?
	local top, by = CFrame.new(), 1
	if on and head then
		top, by = seat(head, on:FindFirstChild("Armor"))
		top = head.CFrame * top
	end
	for _, pc in make(id, by) do
		pc.part.Anchored = true
		pc.part.CFrame = top * pc.at
		pc.part.Parent = model
	end
	return model
end

return Hats
