-- The locker: choose your Carbine and Pistol skins, helmet and trim, and see them on the gun or on yourself. A choice is worn
-- at once, by you and for everyone (server Cosmetics.luau). Slots you own nothing for aren't shown. Menus.luau does the
-- panel itself, and shared/Cosmetics.luau lists the items.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local Cosmetics = require(Shared.Cosmetics)
local Guns = require(Shared.Weapons.Guns)
local GunRig = require(Shared.Weapons.GunRig)
local ArmorRig = require(Shared.Characters.ArmorRig)
local Remotes = Shared:WaitForChild("Remotes")
local Menus = require(script.Parent.Menus)

local player = Players.LocalPlayer

local Locker = {}

local WIDTH, HEIGHT = 440, 214 -- of the panel, and of the preview, which leaves room for five choices beside it
local FOV = 30
local MANNEQUIN = Color3.fromRGB(74, 80, 104)

local slot = "carbine" -- the one on screen

-- ---------------------------------------------------------------- the preview
local preview = Instance.new("ViewportFrame")
preview.Name = "Preview"
preview.Size = UDim2.fromOffset((WIDTH - 6) / 2, HEIGHT)
preview.BackgroundColor3 = Menus.BUTTON
preview.BackgroundTransparency = 0.5
preview.Ambient = Color3.fromRGB(170, 170, 180)
preview.LightDirection = Vector3.new(-1, -1.5, 0.6)
Menus.round(preview)
local camera = Instance.new("Camera")
camera.FieldOfView = FOV
camera.Parent = preview
preview.CurrentCamera = camera

-- Looks at `middle` from a direction, just far enough away to fit something `size` wide or high.
local function frame(middle: Vector3, from: Vector3, size: number)
	local away = size / 2 / math.tan(math.rad(FOV / 2)) * 1.15
	camera.CFrame = CFrame.lookAt(middle + from.Unit * away, middle)
end

local function showGun(id: string): Instance?
	local models = ReplicatedStorage:FindFirstChild("ShocklineModels")
	local src = models and models:FindFirstChild(id)
	if not src then
		return nil
	end
	local gun = Guns.withoutHands(src :: Model)
	Guns.wear(gun, Cosmetics.paints(Cosmetics.worn(player, id)))
	local at, size = gun:GetBoundingBox()
	frame(at.Position, Vector3.new(1, 0.35, -0.35), size.Z) -- from its right side, with the barrel pointing right
	return gun
end

-- Your armor on a plain figure, from your own character: it already wears what you chose.
local function showArmor(close: boolean): Instance?
	local char = player.Character
	local armor, hum = char and char:FindFirstChild("Armor"), char and char:FindFirstChildOfClass("Humanoid")
	local head, chest = char and char:FindFirstChild("Head"), char and char:FindFirstChild("UpperTorso")
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not char or not armor or not hum or not head or not chest or not root or hum.Health <= 0 then
		return nil
	end
	local figure = Instance.new("Model")
	local function add(d: Instance, body: boolean)
		if d:IsA("BasePart") and d.Transparency < 1 then
			local p = d:Clone()
			p:ClearAllChildren()
			p.LocalTransparencyModifier = 0 -- your own body is hidden in first person
			if body then
				p.Color, p.Material = MANNEQUIN, Enum.Material.SmoothPlastic
				if p:IsA("MeshPart") then
					p.TextureID = ""
				end
			end
			p.Parent = figure
		end
	end
	for _, d in char:GetChildren() do
		add(d, true)
	end
	for _, d in armor:GetChildren() do
		add(d, false)
	end
	local facing = (root :: BasePart).CFrame
	local front = facing:VectorToWorldSpace(Vector3.new(0.5, 0.15, -1))
	if close then
		frame((head :: BasePart).Position + Vector3.new(0, 0.2, 0), front, 2.6)
	else
		frame(facing.Position, front, 6.6)
	end
	return figure
end

local shown: Instance? = nil
local function drawPreview()
	local new = if slot == "helmet" or slot == "trim" then showArmor(slot == "helmet") else showGun(slot)
	if shown then
		shown:Destroy()
	end
	shown = new
	if new then
		new.Parent = preview
	end
end

-- ---------------------------------------------------------------- the choices
-- The colour that says most about an item.
local function swatch(id: string?): Color3
	local paints: any = Cosmetics.paints(id) or {}
	local c = if slot == "helmet" or slot == "trim" then paints.Shell or ArmorRig.paints.Shell else paints.GunCeramic or GunRig.paints.GunCeramic
	return Color3.fromRGB(c.color[1], c.color[2], c.color[3])
end

local function choice(id: string?, name: string)
	local b = Menus.makeButton("item_" .. (id or "standard"), name, Cosmetics.worn(player, slot) == id, function()
		Remotes.Equip:FireServer(slot, id)
	end)
	local dot = Instance.new("Frame")
	dot.AnchorPoint = Vector2.new(0, 0.5)
	dot.Position = UDim2.new(0, 10, 0.5, 0)
	dot.Size = UDim2.fromOffset(18, 18)
	dot.BackgroundColor3 = swatch(id)
	Menus.round(dot)
	local char = player.Character
	local team = char and char:GetAttribute("Color")
	if slot == "helmet" and team then -- mostly your team's colour, with the item's own round the edge
		local edge = Instance.new("UIStroke")
		edge.Color = dot.BackgroundColor3
		edge.Thickness = 3
		edge.Parent = dot
		dot.BackgroundColor3 = team :: Color3
	end
	dot.Parent = b
	b.Parent = Menus.row(38, 2)
end

local function draw(page: Menus.Page)
	page.width = WIDTH
	local tabs, choices, standard = {}, nil, ""
	for _, s in Cosmetics.slots do
		local list = Cosmetics.choices(player, s.id)
		if not list then
			Menus.heading("Getting your items...")
			return
		elseif #list > 0 then
			table.insert(tabs, s)
			if s.id == slot then
				choices, standard = list, s.standard
			end
		end
	end
	if not choices then
		slot = "carbine" -- there are free skins for it
		choices, standard = Cosmetics.choices(player, slot) :: { string }, Cosmetics.slots[1].standard
	end
	local bar = Menus.row(38)
	for i, s in tabs do
		local b = Menus.makeButton("slot_" .. s.id, s.name, s.id == slot, function()
			slot = s.id
			Menus.draw("locker")
		end)
		b.Size = UDim2.new(1 / #tabs, if i < #tabs then -6 else 0, 1, 0)
		b.Position = UDim2.fromScale((i - 1) / #tabs, 0)
		b.Parent = bar
	end
	local top = page.y
	drawPreview()
	Menus.mount(preview)
	local bottom = page.y
	page.y = top
	choice(nil, standard)
	for _, id in choices do
		choice(id, Cosmetics.items[id].name)
	end
	page.y = math.max(page.y, bottom)
end

Menus.add("locker", {
	title = "Locker",
	key = Enum.KeyCode.L,
	order = 3,
	draw = draw,
	right = true,
	toggled = function(open: boolean)
		if not open and shown then
			shown:Destroy()
			shown = nil
		end
	end,
})

function Locker.start()
	local function redraw()
		Menus.draw("locker")
	end
	player:GetAttributeChangedSignal("Owned"):Connect(redraw)
	player.CharacterAdded:Connect(function(char)
		char:WaitForChild("Armor", 10)
		task.delay(0.3, redraw) -- there was no one to show while you were down
	end)
	for _, attribute in Cosmetics.attribute do
		player:GetAttributeChangedSignal(attribute):Connect(function()
			redraw()
			task.delay(0.3, redraw) -- the new helmet or trim may reach your character a moment later
		end)
	end
end

return Locker
