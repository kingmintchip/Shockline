-- The locker: choose your Carbine and Pistol skins, helmet and trim, and see them on the gun or on yourself. A choice is worn
-- at once, by you and for everyone (server Cosmetics.luau). Slots you own nothing for aren't shown. Menus.luau does the
-- panel itself, Preview.luau the picture, and shared/Cosmetics.luau lists the items.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local Cosmetics = require(Shared.Cosmetics)
local GunRig = require(Shared.Weapons.GunRig)
local ArmorRig = require(Shared.Characters.ArmorRig)
local Remotes = Shared:WaitForChild("Remotes")
local Menus = require(script.Parent.Menus)
local Preview = require(script.Parent.Preview)

local player = Players.LocalPlayer

local Locker = {}

local WIDTH, HEIGHT = 440, 214 -- of the panel, and of the preview, which leaves room for five choices beside it

local slot = "carbine" -- the one on screen

local preview = Preview.new((WIDTH - 6) / 2, HEIGHT)
local function drawPreview()
	preview:show(if slot == "helmet" or slot == "trim" then Preview.figure(slot == "helmet") else Preview.gun(slot, Cosmetics.worn(player, slot)))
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
	Menus.mount(preview.view)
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
		if not open then
			preview:show(nil)
		end
	end,
})

function Locker.start()
	local function redraw()
		Menus.draw("locker")
	end
	player:GetAttributeChangedSignal("Owned"):Connect(redraw)
	for _, attribute in Cosmetics.attribute do
		player:GetAttributeChangedSignal(attribute):Connect(function()
			redraw()
			task.delay(0.3, redraw) -- the new helmet or trim may reach your character a moment later
		end)
	end
end

return Locker
