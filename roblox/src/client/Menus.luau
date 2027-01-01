-- The menus: a button for each at the left edge, and one panel that shows whichever is open. Each menu adds itself here
-- (Social.luau, SettingsMenu.luau) and draws its own rows; everything else about being a menu is done once, in this file:
--   * nothing is under Roblox's top bar or the notch, and panels shrink to fit a phone
--   * the mouse comes free, and Round.luau stops you shooting, while one is open
--   * controller: down on the D-pad opens the last one used, LB and RB go through them, B closes
-- To add one: Menus.add("locker", { title = "Locker", key = Enum.KeyCode.L, order = 3, draw = function(page) ... end }) when
-- the module is required, and Menus.draw("locker") whenever what it shows has changed. `draw` builds the rows from the top,
-- with Menus.heading, Menus.button and Menus.row, or Menus.mount for something it keeps between draws.
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local Menus = {}

Menus.onToggle = function() end -- Round.luau sets this
Menus.NARROW, Menus.WIDE = 260, 400
Menus.NAVY, Menus.CYAN, Menus.WHITE, Menus.GREY = Color3.fromRGB(20, 24, 40), Color3.fromRGB(120, 240, 255), Color3.new(1, 1, 1), Color3.fromRGB(170, 176, 200)
Menus.BUTTON = Color3.fromRGB(48, 56, 92)
-- The top left corner on touch, where Touch.luau lets no fire button go.
Menus.TOUCH_AREA = Vector2.new(202, 102)

local NAVY, CYAN, WHITE = Menus.NAVY, Menus.CYAN, Menus.WHITE
local ROW, GAP = 38, 6
local EDGE = 12

export type Page = { y: number, width: number } -- where the next row goes; set `width` first if NARROW is too little
export type Menu = {
	title: string,
	key: Enum.KeyCode,
	order: number, -- from the top
	draw: (Page) -> (),
	shown: (() -> string)?, -- what its button says, if not the title
	right: boolean?, -- at the right edge in the lobby, so you can see your own character
	toggled: ((open: boolean) -> ())?, -- it has come on or gone off screen
	quick: boolean?, -- on touch, its button is always there in the lobby, not only once the menus are open
	alert: (() -> boolean)?, -- something is waiting in it: a dot on the menu button on touch
}

local menus: { [string]: Menu } = {}
local openers: { [string]: TextButton } = {}
local current: string? = nil
local last = "friends"
local hidden = false

local gui = Instance.new("ScreenGui")
gui.Name = "ShocklineMenus"
gui.ResetOnSpawn = false
gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
gui.DisplayOrder = 6
gui.Parent = player:WaitForChild("PlayerGui")

function Menus.round(parent: Instance)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, 8)
	c.Parent = parent
end

local panel = Instance.new("Frame")
panel.Name = "Panel"
panel.BackgroundColor3 = NAVY
panel.BackgroundTransparency = 0.1
panel.Active = true -- a drag that misses a slider shouldn't turn the view
panel.Visible = false
panel.Parent = gui
Menus.round(panel)
local scale = Instance.new("UIScale")
scale.Parent = panel
-- An open menu frees the mouse, which first person otherwise holds in the middle.
local free = Instance.new("TextButton")
free.Name = "FreeMouse"
free.Modal = true
free.Text = ""
free.BackgroundTransparency = 1
free.Size = UDim2.fromOffset(0, 0)
free.Selectable = false
free.Parent = panel
local rows = Instance.new("Frame")
rows.Name = "Rows"
rows.BackgroundTransparency = 1
rows.Position = UDim2.fromOffset(EDGE, 10)
rows.Parent = panel

-- On touch, one button for all the menus. It opens the last one used, with the buttons for the others beside it, and closes.
local folded = Instance.new("TextButton")
folded.Name = "Menu"
folded.BackgroundTransparency = 0.5
folded.Font = Enum.Font.GothamBold
folded.TextSize = 18
folded.Text = ""
folded.TextColor3 = WHITE
folded.BackgroundColor3 = NAVY
folded.Selectable = false
folded.Visible = false
folded.Parent = gui
Menus.round(folded)
local lines = {}
for i = 1, 3 do
	local l = Instance.new("Frame")
	l.AnchorPoint = Vector2.new(0.5, 0.5)
	l.Position = UDim2.new(0.5, 0, 0.5, (i - 2) * 7)
	l.Size = UDim2.fromOffset(20, 3)
	l.BackgroundColor3 = WHITE
	l.BorderSizePixel = 0
	l.Parent = folded
	lines[i] = l
end
local alertDot = Instance.new("Frame")
alertDot.Name = "Alert"
alertDot.AnchorPoint = Vector2.new(0.5, 0.5)
alertDot.Position = UDim2.new(1, -5, 0, 5)
alertDot.Size = UDim2.fromOffset(12, 12)
alertDot.BackgroundColor3 = Color3.fromRGB(255, 176, 96)
alertDot.BorderSizePixel = 0
alertDot.Visible = false
alertDot.Parent = folded
Menus.round(alertDot)

-- ---------------------------------------------------------------- rows
local page: Page = { y = 0, width = Menus.NARROW }

-- An empty line across the panel. `column`: 1 or 2 for half the width, or nil for all of it.
function Menus.row(height: number, column: number?): Frame
	local half = (page.width - GAP) / 2
	local f = Instance.new("Frame")
	f.BackgroundTransparency = 1
	f.Position = UDim2.fromOffset(if column == 2 then half + GAP else 0, page.y)
	f.Size = UDim2.fromOffset(if column then half else page.width, height)
	f.Parent = rows
	page.y += height + GAP
	return f
end

-- Puts in something that outlives a redraw, such as a preview that is slow to build. Its Size.Y.Offset is its height.
function Menus.mount(thing: GuiObject)
	thing:SetAttribute("Mounted", true)
	thing.Position = UDim2.fromOffset(0, page.y)
	thing.Parent = rows
	page.y += thing.Size.Y.Offset + GAP
end

function Menus.heading(text: string, column: number?)
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = UDim2.fromScale(1, 1)
	l.Font = Enum.Font.GothamBold
	l.TextSize = 15
	l.TextColor3 = Menus.GREY
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextTruncate = Enum.TextTruncate.AtEnd
	l.Text = text
	l.Parent = Menus.row(24, column)
end

-- The look of every button in a menu. Buttons with their own name keep the controller's selection when the panel is drawn
-- again.
function Menus.makeButton(id: string, text: string, on: boolean, press: () -> ()): TextButton
	local b = Instance.new("TextButton")
	b.Name = id
	b.Size = UDim2.fromScale(1, 1)
	b.BackgroundColor3 = if on then CYAN else Menus.BUTTON
	b.Font = Enum.Font.GothamBold
	b.TextSize = 15
	b.TextColor3 = if on then NAVY else WHITE
	b.TextTruncate = Enum.TextTruncate.AtEnd
	b.Text = text
	if #text > 24 then -- party modes have long names: shrink them to fit
		b.TextScaled = true
		b.TextWrapped = true
		local limit = Instance.new("UITextSizeConstraint")
		limit.MaxTextSize = 15
		limit.Parent = b
	end
	Menus.round(b)
	b.Activated:Connect(press)
	return b
end

function Menus.button(id: string, text: string, on: boolean, press: () -> (), column: number?)
	Menus.makeButton(id, text, on, press).Parent = Menus.row(ROW, column)
end

-- ---------------------------------------------------------------- drawing
local function sorted(): { string }
	local ids = {}
	for id in menus do
		table.insert(ids, id)
	end
	table.sort(ids, function(a, b)
		return menus[a].order < menus[b].order
	end)
	return ids
end

-- The buttons, and where the panel goes: to the right of them, halfway down the left edge, clear of Roblox's chat. On touch
-- there is one button in the top corner, clear of the thumbstick, and in the lobby the quick ones after it. The rest follow
-- once a menu is open. The quick ones come first, so nothing moves.
local function placeAll(height: number, lobby: boolean)
	local using = UserInputService.PreferredInput
	local touch = using == Enum.PreferredInput.Touch
	local ids = sorted()
	if touch then
		local order = table.clone(ids)
		table.sort(ids, function(a, b)
			local qa, qb = menus[a].quick == true, menus[b].quick == true
			return if qa ~= qb then qa else (table.find(order, a) :: number) < (table.find(order, b) :: number)
		end)
	end
	local w = if touch then 58 else 132
	local h = if touch then 44 else 32 -- big enough for a thumb
	local columns = if touch then 3 else 1
	local down = math.ceil(#ids / columns)
	local alert = false
	for i, id in ids do
		local m, b = menus[id], openers[id]
		local n = if touch then i else i - 1 -- the menu button has the first place
		local x, y = n % columns, n // columns
		local at = UDim2.fromOffset(EDGE + x * (w + GAP), 8 + y * (h + GAP))
		b.Position = if touch then at else at + UDim2.new(0, 0, 0.45, -(down * (h + GAP)) / 2 - 8)
		b.Size = UDim2.fromOffset(w, h)
		b.TextSize = if touch then 12 else 14
		b.Text = (if m.shown then m.shown() else m.title) .. (if using == Enum.PreferredInput.KeyboardAndMouse then `  [{m.key.Name}]` else "")
		b.BackgroundColor3 = if id == current then CYAN else NAVY
		b.TextColor3 = if id == current then NAVY else WHITE
		b.Visible = current ~= nil or (lobby and (not touch or m.quick == true))
		alert = alert or (m.alert ~= nil and m.alert())
	end
	folded.Visible = touch
	folded.Position, folded.Size = UDim2.fromOffset(EDGE, 8), UDim2.fromOffset(44, h)
	folded.Text = if current then "X" else ""
	for _, l in lines do
		l.Visible = current == nil
	end
	alertDot.Visible = alert and current == nil
	local x = EDGE + columns * (w + GAP) + 2
	local middle = (camera.ViewportSize.Y - 58) * 0.45
	local y = if touch then 8 else math.max(8, middle - height / 2)
	local right = lobby and current ~= nil and menus[current].right == true
	panel.AnchorPoint = Vector2.new(if right then 1 else 0, 0)
	panel.Position = if right then UDim2.new(1, -EDGE, 0, y) else UDim2.fromOffset(x, y)
end

local function inLobby(): boolean
	return player:GetAttribute("InLobby") == true and player:GetAttribute("Practice") ~= true
end

-- The width and height a page can have before the panel is shrunk to fit: clear of the buttons, and in the lobby of the vote
-- cards. page.y ends one GAP below the last row.
function Menus.room(): Vector2
	local view = camera.ViewportSize
	return Vector2.new(view.X - 240 - 2 * EDGE, (view.Y - 100) * (if inLobby() then 0.72 else 1) - 14)
end

-- Someone is typing in the open menu. Drawing it again would take their text box away, so that waits until they are done.
local drawn: string? = nil -- the menu now on the panel
local waiting = false
local function isTyping(): boolean
	local box = UserInputService:GetFocusedTextBox()
	return box ~= nil and current == drawn and box:IsDescendantOf(rows)
end

-- Draws the open menu again, and the buttons. With an id, only bothers if that is the menu on screen.
function Menus.draw(id: string?)
	local lobby = inLobby()
	local m = current and menus[current]
	panel.Visible = m ~= nil
	if not m then
		drawn = nil
		placeAll(0, lobby)
		return
	elseif id and id ~= current then
		return
	elseif isTyping() then
		waiting = true
		return
	end
	drawn = current
	local selected = GuiService.SelectedObject
	local keep = if selected and selected:IsDescendantOf(rows) then selected.Name else nil
	for _, d in rows:GetChildren() do
		if d:GetAttribute("Mounted") then
			d.Parent = nil
		else
			d:Destroy()
		end
	end
	page.y, page.width = 0, Menus.NARROW
	m.draw(page)
	rows.Size = UDim2.fromOffset(page.width, page.y)
	local width, height = page.width + 2 * EDGE, page.y + 14
	panel.Size = UDim2.fromOffset(width, height)
	local room = Menus.room() -- fit phones
	scale.Scale = math.min(1, (room.Y + 14) / height, (room.X + 2 * EDGE) / width)
	placeAll(height * scale.Scale, lobby)
	if keep then
		GuiService.SelectedObject = rows:FindFirstChild(keep, true) :: GuiObject?
	end
end

-- ---------------------------------------------------------------- opening and closing
local function selectFirst()
	if UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then
		for _, b in rows:GetDescendants() do -- in the order they were made, so the first one
			if b:IsA("TextButton") and b.Selectable ~= false then
				GuiService.SelectedObject = b
				break
			end
		end
	end
end

local function show(id: string?)
	if id == current then
		return
	end
	local was = current
	current = id
	local selected = GuiService.SelectedObject
	if selected and selected:IsDescendantOf(gui) then
		GuiService.SelectedObject = nil
	end
	Menus.draw()
	if id then
		last = id
		selectFirst()
	end
	for _, changed in { was or false, id or false } do
		local toggled = changed and menus[changed].toggled
		if toggled then
			toggled(changed == id)
		end
	end
	Menus.onToggle()
end

function Menus.open(id: string)
	show(id)
end

function Menus.close()
	show(nil)
end

-- Opens a menu, or closes it if it is the one that is open. Without an id, the last one used.
function Menus.toggle(id: string?)
	if hidden then
		return
	end
	show(if current and (id == nil or id == current) then nil else id or last)
end

-- Is this menu open, or any at all?
function Menus.isOpen(id: string?): boolean
	return if id then current == id else current ~= nil
end

-- Out of sight, but still counted as open: for the button editor, which needs the whole screen.
function Menus.setHidden(on: boolean)
	hidden = on
	gui.Enabled = not on
end

function Menus.add(id: string, menu: Menu)
	menus[id] = menu
	local b = Instance.new("TextButton")
	b.Name = "Open_" .. id
	b.BackgroundTransparency = 0.3
	b.Font = Enum.Font.GothamBold
	b.TextTruncate = Enum.TextTruncate.AtEnd
	b.Selectable = false
	b.Visible = false
	b.Parent = gui
	Menus.round(b)
	b.Activated:Connect(function()
		Menus.toggle(id)
	end)
	openers[id] = b
end

function Menus.all(): { [string]: Menu }
	return menus
end

-- LB and RB
local function turn(by: number)
	local ids = sorted()
	local at = table.find(ids, current :: string) :: number
	show(ids[(at - 1 + by) % #ids + 1])
end

function Menus.start()
	folded.Activated:Connect(function()
		Menus.toggle()
	end)
	local function redraw()
		Menus.draw()
	end
	player:GetAttributeChangedSignal("InLobby"):Connect(redraw)
	player:GetAttributeChangedSignal("Practice"):Connect(redraw)
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(redraw)
	camera:GetPropertyChangedSignal("ViewportSize"):Connect(redraw)
	UserInputService.TextBoxFocusReleased:Connect(function()
		if waiting then
			waiting = false
			task.defer(redraw) -- after the box's own FocusLost
		end
	end)
	UserInputService.InputBegan:Connect(function(input: InputObject)
		if not current or hidden then
			return
		elseif input.KeyCode == Enum.KeyCode.ButtonB then
			task.defer(Menus.close) -- after this press has been ignored as a melee
		elseif input.KeyCode == Enum.KeyCode.ButtonL1 then
			turn(-1)
		elseif input.KeyCode == Enum.KeyCode.ButtonR1 then
			turn(1)
		end
	end)
	redraw()
end

return Menus
