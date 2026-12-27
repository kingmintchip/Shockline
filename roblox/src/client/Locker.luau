-- The locker: choose your gun skins, helmet, trim, emote and kill effect, and see them on the gun or on yourself. In the lobby
-- an emote or an effect plays when you pick it. A choice is worn at once, by you and for everyone (server Cosmetics.luau).
-- Slots you own nothing for aren't shown. Menus.luau does the panel itself, Preview.luau the picture, and
-- shared/Cosmetics.luau lists the items.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local Cosmetics = require(Shared.Cosmetics)
local GunRig = require(Shared.Weapons.GunRig)
local ArmorRig = require(Shared.Characters.ArmorRig)
local Remotes = Shared:WaitForChild("Remotes")
local Emotes = require(script.Parent.Emotes)
local KillFx = require(script.Parent.KillFx)
local Menus = require(script.Parent.Menus)
local Preview = require(script.Parent.Preview)

local player = Players.LocalPlayer

local Locker = {}

local WIDTH, HEIGHT = 440, 214 -- of the panel, and of the preview, which leaves room for five choices beside it

local ON_BODY = { helmet = true, trim = true, emote = true, kill = true } -- the rest are guns
local TABS = 4 -- to a line
local ROW, GAP = 38, 6

local slot = "carbine" -- the one on screen

local preview = Preview.new((WIDTH - 6) / 2, HEIGHT)
local function drawPreview()
	local worn = Cosmetics.worn(player, slot)
	preview:show(if ON_BODY[slot] then (if slot == "emote" or slot == "kill" then worn and Preview.items({ worn }) else nil) or Preview.figure(slot == "helmet") else Preview.gun(slot, worn))
end

-- ---------------------------------------------------------------- the choices
-- The colour that says most about an item.
local function swatch(id: string?): Color3
	local effect = id and KillFx.effects[id]
	if effect then
		return effect.make(0).color
	end
	local paints: any = Cosmetics.paints(id) or {}
	local c = if ON_BODY[slot] then paints.Shell or ArmorRig.paints.Shell else paints.GunCeramic or GunRig.paints.GunCeramic
	return Color3.fromRGB(c.color[1], c.color[2], c.color[3])
end

-- Shows an emote or an effect for real. Only in the lobby: in a match your body is out of sight.
local function perform(id: string?)
	local char = player.Character
	if not id or not char or player:GetAttribute("InLobby") ~= true or player:GetAttribute("Practice") then
		return
	elseif slot == "emote" then
		task.delay(0.2, Emotes.ask) -- once the server has put it on
	elseif slot == "kill" then
		KillFx.play(id, char:GetPivot() * Vector3.new(0, 0, -6))
	end
end

local function choice(id: string?, name: string, list: Instance, n: number)
	local b = Menus.makeButton("item_" .. (id or "standard"), name, Cosmetics.worn(player, slot) == id, function()
		Remotes.Equip:FireServer(slot, id)
		perform(id)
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
	b.Size = UDim2.new(1, -8, 0, ROW) -- clear of the scroll bar
	b.Position = UDim2.fromOffset(0, n * (ROW + GAP))
	b.Parent = list
end

local scrolledSlot, scrolled = "", 0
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
		local first = tabs[1] -- there is always a free helmet
		slot, standard = first.id, first.standard
		choices = Cosmetics.choices(player, slot) :: { string }
	end
	local bar
	for i, s in tabs do
		local line = (i - 1) // TABS
		local across = math.min(TABS, #tabs - line * TABS)
		local x = (i - 1) % TABS
		if x == 0 then
			bar = Menus.row(ROW)
		end
		local b = Menus.makeButton("slot_" .. s.id, s.name, s.id == slot, function()
			slot = s.id
			Menus.draw("locker")
		end)
		b.Size = UDim2.new(1 / across, if x < across - 1 then -GAP else 0, 1, 0)
		b.Position = UDim2.fromScale(x / across, 0)
		b.Parent = bar
	end
	local top = page.y
	drawPreview()
	Menus.mount(preview.view)
	page.y = top
	local list = Instance.new("ScrollingFrame")
	list.Name = "Choices"
	list.Size = UDim2.fromScale(1, 1)
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.ScrollBarThickness = 5
	list.ScrollBarImageColor3 = Menus.GREY
	list.ScrollingDirection = Enum.ScrollingDirection.Y
	list.Selectable = false
	choice(nil, standard, list, 0)
	for i, id in choices do
		choice(id, Cosmetics.items[id].name, list, i)
	end
	list.CanvasSize = UDim2.fromOffset(0, (#choices + 1) * (ROW + GAP) - GAP)
	list.CanvasPosition = Vector2.new(0, if slot == scrolledSlot then scrolled else 0)
	scrolledSlot = slot
	list:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
		scrolled = list.CanvasPosition.Y -- it stays where it is when you pick something
	end)
	list.Parent = Menus.row(HEIGHT, 2)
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
