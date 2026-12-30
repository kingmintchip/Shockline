-- Pictures of what a player can wear, for the locker and the shop: a gun in its skin, a helmet, or yourself in your armor.
--   local preview = Preview.new(220, 150)      preview.view is the ViewportFrame to put on screen
--   preview:show(Preview.gun("carbine", "carbine_slate"))
--   preview:show(nil)                          empties it; do that when it goes off screen
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local Cosmetics = require(Shared.Cosmetics)
local Hats = require(Shared.Characters.Hats)
local Guns = require(Shared.Weapons.Guns)
local GunRig = require(Shared.Weapons.GunRig)
local Emotes = require(script.Parent.Emotes)
local KillFx = require(script.Parent.KillFx)
local Menus = require(script.Parent.Menus)
local Patterns = require(script.Parent.Patterns)

local player = Players.LocalPlayer

local Preview = {}
Preview.__index = Preview

local FOV = 30
local MANNEQUIN = Color3.fromRGB(74, 80, 104)

export type Picture = { model: Instance, middle: Vector3, from: Vector3, size: number } -- what to look at, from where, how big

function Preview.new(width: number, height: number)
	local view = Instance.new("ViewportFrame")
	view.Name = "Preview"
	view.Size = UDim2.fromOffset(width, height)
	view.BackgroundColor3 = Menus.BUTTON
	view.BackgroundTransparency = 0.5
	view.Ambient = Color3.fromRGB(170, 170, 180)
	view.LightDirection = Vector3.new(-1, -1.5, 0.6)
	Menus.round(view)
	local camera = Instance.new("Camera")
	camera.FieldOfView = FOV
	camera.Parent = view
	view.CurrentCamera = camera
	return setmetatable({ view = view, camera = camera, shown = nil :: Instance? }, Preview)
end

function Preview:show(picture: Picture?)
	if self.shown then
		self.shown:Destroy()
		self.shown = nil
	end
	if picture then
		-- just far enough away to fit it
		local away = picture.size / 2 / math.tan(math.rad(FOV / 2)) * 1.15
		self.camera.CFrame = CFrame.lookAt(picture.middle + picture.from.Unit * away, picture.middle)
		picture.model.Parent = self.view
		self.shown = picture.model
	end
end

-- A gun in a skin, or in its standard look. nil if the guns haven't been imported.
function Preview.gun(id: string, skin: string?): Picture?
	local models = ReplicatedStorage:FindFirstChild("ShocklineModels")
	local src = models and models:FindFirstChild(id)
	if not src then
		return nil
	end
	local gun = Guns.withoutHands(src :: Model)
	Patterns.wear(gun, skin)
	local at, size = gun:GetBoundingBox()
	return { model = gun, middle = at.Position, from = Vector3.new(1, 0.35, -0.35), size = size.Z } -- from its right side, with the barrel pointing right
end

-- A helmet on its own, with your team's colour. nil if the helmets haven't been imported.
function Preview.helmet(id: string): Picture?
	local item = Cosmetics.items[id]
	local models = ReplicatedStorage:FindFirstChild("ShocklineHelmets") -- made by Armor.install
	local src = models and models:FindFirstChild(item.model or "slot")
	if not src then
		return nil
	end
	local helmet = src:Clone() :: Model
	local char = player.Character
	local team = char and char:GetAttribute("Color")
	for _, d in helmet:GetChildren() do
		local mat = d:GetAttribute("Mat")
		if mat == "Team" then
			(d :: BasePart).Color = team or (d :: BasePart).Color
		elseif item.paints and item.paints[mat] then
			Guns.coat(d :: BasePart, item.paints[mat])
		end
	end
	local at, size = helmet:GetBoundingBox()
	return { model = helmet, middle = at.Position, from = Vector3.new(0.5, 0.15, -1), size = math.max(size.X, size.Y, size.Z) * 1.1 }
end

-- A hat on its own.
function Preview.hat(id: string): Picture
	local model = Hats.model(id)
	local at, size = model:GetBoundingBox()
	return { model = model, middle = at.Position, from = Vector3.new(0.5, 0.3, -1), size = math.max(size.X, size.Y, size.Z) * 1.1 }
end

-- Your armor on a plain figure, from your own character, in what it wears now. `trim`: in this trim instead. `emote`:
-- in the middle of it. `hat`: in this hat, even if it doesn't show now. nil while you are dead or have no armor.
function Preview.figure(close: boolean, trim: string?, emote: string?, hat: string?): Picture?
	local char = player.Character
	local armor, hum = char and char:FindFirstChild("Armor"), char and char:FindFirstChildOfClass("Humanoid")
	local head, chest = char and char:FindFirstChild("Head"), char and char:FindFirstChild("UpperTorso")
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not char or not armor or not hum or not head or not chest or not root or hum.Health <= 0 then
		return nil
	end
	local paints = Cosmetics.paints(trim) or {}
	local places = if emote then Emotes.still(char, emote) else nil
	local figure = Instance.new("Model")
	local function add(d: Instance, body: boolean)
		if d:IsA("BasePart") and d.Transparency < 1 then
			local p = d:Clone()
			for _, c in p:GetChildren() do
				if not c:IsA("SpecialMesh") then -- the shape of a hat's pieces
					c:Destroy()
				end
			end
			if places then
				local on = if body then d else (d:FindFirstChildOfClass("Weld") :: any).Part0 -- what a piece of armor sits on
				local place = places[on.Name]
				if place then
					p.CFrame = place * on.CFrame:ToObjectSpace(d.CFrame)
				end
			end
			p.LocalTransparencyModifier = 0 -- your own body is hidden in first person
			local paint = paints[d:GetAttribute("Mat")]
			if body then
				p.Color, p.Material = MANNEQUIN, Enum.Material.SmoothPlastic
				if p:IsA("MeshPart") then
					p.TextureID = ""
				end
			elseif paint then
				Guns.coat(p, paint)
			end
			p.Parent = figure
		end
	end
	for _, d in char:GetChildren() do
		add(d, true)
	end
	for _, d in armor:GetChildren() do
		if not (hat and (d:GetAttribute("Slot") == "hat" or Hats.covers(hat, d, armor:GetAttribute("Helmet") :: string?))) then
			add(d, false)
		end
	end
	if hat then
		Hats.model(hat, char).Parent = figure
	end
	local facing = (root :: BasePart).CFrame
	local front = facing:VectorToWorldSpace(Vector3.new(0.5, 0.15, -1))
	if hat then
		return { model = figure, middle = (head :: BasePart).Position + Vector3.new(0, 0.7, 0), from = front, size = 3.4 }
	elseif close then
		return { model = figure, middle = (head :: BasePart).Position + Vector3.new(0, 0.2, 0), from = front, size = 2.6 }
	end
	return { model = figure, middle = facing.Position, from = front, size = 6.6 }
end

-- Several guns under each other, each in its skin.
local function rack(items: { string }): Picture?
	local all, y, longest = Instance.new("Model"), 0, 0
	for _, id in items do
		local one = Preview.gun(Cosmetics.items[id].slot, id)
		if one then
			local gun = one.model :: Model
			local at, size = gun:GetBoundingBox()
			local move = Vector3.new(0, y - size.Y / 2, 0) - at.Position
			for _, d in gun:GetDescendants() do
				if d:IsA("BasePart") then
					d.CFrame += move
				end
			end
			gun.Parent = all
			y -= size.Y * 1.1
			longest = math.max(longest, size.Z)
		end
	end
	if longest == 0 then
		return nil
	end
	return { model = all, middle = Vector3.new(0, y / 2, 0), from = Vector3.new(1, 0.1, -0.2), size = math.max(longest, -y) }
end

-- The best picture of one or more items: the guns among them, or else the first one. nil if it can't be drawn.
function Preview.items(items: { string }): Picture?
	local guns = {}
	for _, id in items do
		if GunRig.guns[Cosmetics.items[id].slot] then
			table.insert(guns, id)
		end
	end
	local slot = Cosmetics.items[items[1]].slot
	if #guns > 1 then
		return rack(guns)
	elseif #guns == 1 then
		return Preview.gun(Cosmetics.items[guns[1]].slot, guns[1])
	elseif slot == "helmet" then
		return Preview.helmet(items[1])
	elseif slot == "hat" then
		return Preview.hat(items[1])
	elseif slot == "year" then
		return Preview.hat("hat" .. string.sub(items[1], 5))
	elseif slot == "trim" then
		return Preview.figure(false, items[1])
	elseif slot == "emote" then
		return Preview.figure(false, nil, items[1])
	elseif slot == "kill" then
		local burst = KillFx.still(items[1])
		return if burst then { model = burst, middle = Vector3.new(0, 1, 0), from = Vector3.new(0.2, 0.1, -1), size = 10 } else nil
	end
	return nil
end

return Preview
