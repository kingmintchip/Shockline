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
local Seasons = require(Shared.Seasons)
local Remotes = Shared:WaitForChild("Remotes")
local Emotes = require(script.Parent.Emotes)
local KillFx = require(script.Parent.KillFx)
local Menus = require(script.Parent.Menus)
local Preview = require(script.Parent.Preview)

local player = Players.LocalPlayer

local Locker = {}

local WIDTH, HEIGHT = 440, 214 -- of the panel, and of the preview, which leaves room for five choices beside it

local ON_BODY = { helmet = true, hat = true, trim = true, emote = true, kill = true } -- the rest are guns
local TABS = 4 -- to a line
local ROW, GAP = 38, 6
-- On a phone there is width to spare but no height, so the tabs share one line, which scrolls if they don't fit, and everything
-- is tall enough for a thumb.
local THUMB = 44
local TAB, WIDEST = 86, 640

local slot = "carbine" -- the one on screen

local preview = Preview.new((WIDTH - 6) / 2, HEIGHT)
local function drawPreview()
	local worn = Cosmetics.worn(player, slot)
	preview:show(if ON_BODY[slot] then (if slot == "emote" or slot == "kill" then worn and Preview.items({ worn }) else nil) or Preview.figure(slot == "helmet", nil, nil, if slot == "hat" then worn else nil) else Preview.gun(slot, worn))
end

-- ---------------------------------------------------------------- the choices
-- The colour that says most about an item, if one does.
local function swatch(id: string?): Color3?
	local effect = id and KillFx.effects[id]
	if effect then
		return effect.make(0).color
	elseif slot == "emote" or slot == "kill" then
		return nil
	end
	local item: any = id and Cosmetics.items[id]
	if slot == "hat" then
		return if item then Color3.fromRGB(item.color[1], item.color[2], item.color[3]) else nil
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
		Emotes.ask(id)
	elseif slot == "kill" then
		KillFx.play(id, char:GetPivot() * Vector3.new(0, 0, -6))
	end
end

local function choice(id: string?, name: string, list: Instance, n: number, row: number)
	local b = Menus.makeButton("item_" .. (id or "standard"), name, Cosmetics.worn(player, slot) == id, function()
		Remotes.Equip:FireServer(slot, id)
		perform(id)
	end)
	b.Size = UDim2.new(1, -8, 0, row) -- clear of the scroll bar
	b.Position = UDim2.fromOffset(0, n * (row + GAP))
	b.Parent = list
	local color = swatch(id)
	if not color then
		return
	end
	local dot = Instance.new("Frame")
	dot.AnchorPoint = Vector2.new(0, 0.5)
	dot.Position = UDim2.new(0, 10, 0.5, 0)
	dot.Size = UDim2.fromOffset(18, 18)
	dot.BackgroundColor3 = color
	Menus.round(dot)
	if #name > 18 then -- "Flower crown, back Mar 20": beside the dot, and small enough to fit
		local pad = Instance.new("UIPadding")
		pad.PaddingLeft = UDim.new(0, 34)
		pad.PaddingRight = UDim.new(0, 6)
		pad.Parent = b
		dot.Position = UDim2.new(0, 10 - 34, 0.5, 0) -- the padding moves it too
		if not b.TextScaled then
			b.TextScaled, b.TextWrapped = true, true
			local limit = Instance.new("UITextSizeConstraint")
			limit.MaxTextSize = 15
			limit.Parent = b
		end
	end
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
end

-- "Rain hat", or "Rain hat, back Mar 20" while it doesn't show.
local function nameOf(id: string): string
	local item = Cosmetics.items[id]
	local season = Seasons.get(item.season)
	if not season or Seasons.shows(id, item.season, workspace:GetAttribute("Season"), function(other)
		return Cosmetics.owns(player, other)
	end) then
		return item.name
	end
	return `{item.name}, back {Seasons.day(season)}`
end

local scrolledSlot, scrolled = "", 0
local along = 0 -- how far the line of tabs has been scrolled

local function tabButton(s: any, bar: Instance): TextButton
	local b = Menus.makeButton("slot_" .. s.id, s.name, s.id == slot, function()
		slot = s.id
		Menus.draw("locker")
	end)
	b.Parent = bar
	return b
end

local function drawTabs(tabs: { any })
	local bar
	for i, s in tabs do
		local line = (i - 1) // TABS
		local across = math.min(TABS, #tabs - line * TABS)
		local x = (i - 1) % TABS
		if x == 0 then
			bar = Menus.row(ROW)
		end
		local b = tabButton(s, bar)
		b.Size = UDim2.new(1 / across, if x < across - 1 then -GAP else 0, 1, 0)
		b.Position = UDim2.fromScale(x / across, 0)
	end
end

local function drawPhoneTabs(tabs: { any }, width: number)
	local each = math.max(TAB, (width + GAP) / #tabs - GAP)
	local bar = Instance.new("ScrollingFrame")
	bar.Name = "Tabs"
	bar.Size = UDim2.fromScale(1, 1)
	bar.BackgroundTransparency = 1
	bar.BorderSizePixel = 0
	bar.ScrollBarThickness = 0 -- the last tab in view is cut off, which shows that there are more
	bar.ScrollingDirection = Enum.ScrollingDirection.X
	bar.Selectable = false
	bar.CanvasSize = UDim2.fromOffset(#tabs * (each + GAP) - GAP, 0)
	for i, s in tabs do
		local b = tabButton(s, bar)
		b.TextSize = 13
		b.Size = UDim2.new(0, each, 1, 0)
		b.Position = UDim2.fromOffset((i - 1) * (each + GAP), 0)
	end
	bar.CanvasPosition = Vector2.new(along, 0)
	bar:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
		along = bar.CanvasPosition.X
	end)
	bar.Parent = Menus.row(THUMB)
end

local function draw(page: Menus.Page)
	local room = Menus.room()
	local phone = room.Y < HEIGHT + 2 * (ROW + GAP) + GAP
	local row = if phone then THUMB else ROW
	local height = if phone then math.max(2 * (THUMB + GAP), room.Y - THUMB - 2 * GAP) else HEIGHT
	page.width = if phone then math.clamp(room.X, 300, WIDEST) else WIDTH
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
	if phone then
		drawPhoneTabs(tabs, page.width)
	else
		drawTabs(tabs)
	end
	local top = page.y
	drawPreview()
	preview.view.Size = UDim2.fromOffset((page.width - GAP) / 2, height)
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
	choice(nil, standard, list, 0, row)
	for i, id in choices do
		choice(id, nameOf(id), list, i, row)
	end
	list.CanvasSize = UDim2.fromOffset(0, (#choices + 1) * (row + GAP) - GAP)
	list.CanvasPosition = Vector2.new(0, if slot == scrolledSlot then scrolled else 0)
	scrolledSlot = slot
	list:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
		scrolled = list.CanvasPosition.Y -- it stays where it is when you pick something
	end)
	list.Parent = Menus.row(height, 2)
end

Menus.add("locker", {
	title = "Locker",
	key = Enum.KeyCode.L,
	order = 3,
	quick = true,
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
	workspace:GetAttributeChangedSignal("Season"):Connect(redraw)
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
