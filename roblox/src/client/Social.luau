-- The friends panel: invite friends, join one who is playing in another server, and, for the owner of a private server, pick
-- the map and mode. In the lobby it is open for mouse players. Anywhere, P, down on a controller's D-pad, or the button in
-- the corner opens and closes it. Friends who join land on your team (server Friends.luau and Roster.luau).
local GuiService = game:GetService("GuiService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SocialService = game:GetService("SocialService")
local UserInputService = game:GetService("UserInputService")

local Remotes = ReplicatedStorage:WaitForChild("Shockline"):WaitForChild("Remotes")

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local Social = {}

Social.onToggle = function(_open: boolean) end -- Round.luau sets this, to stop you shooting while you click

local NARROW, WIDE, ROW, GAP = 260, 400, 38, 6 -- the owner's settings take two columns, so they fit a phone
local MOST_FRIENDS = 4
local LOOK_EVERY = 30 -- seconds; Roblox remembers its answer that long too
local NAVY, CYAN, WHITE, GREY = Color3.fromRGB(20, 24, 40), Color3.fromRGB(120, 240, 255), Color3.new(1, 1, 1), Color3.fromRGB(170, 176, 200)
local BUTTON = Color3.fromRGB(48, 56, 92)

type Friend = { id: number, name: string }

local opened = false -- by hand, or by arriving in the lobby
local canInvite = false
local friends: { Friend } = {}
local joining: number? = nil
local private = nil -- the server's settings, or nil if this isn't a private server with its owner in

local gui = Instance.new("ScreenGui")
gui.Name = "ShocklineSocial"
gui.ResetOnSpawn = false
gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
gui.DisplayOrder = 6
gui.Parent = player:WaitForChild("PlayerGui")

local function round(parent: Instance)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, 8)
	c.Parent = parent
end

local opener = Instance.new("TextButton")
opener.Name = "Opener"
opener.Size = UDim2.fromOffset(116, 32)
opener.BackgroundColor3 = NAVY
opener.BackgroundTransparency = 0.3
opener.Font = Enum.Font.GothamBold
opener.TextSize = 14
opener.TextColor3 = WHITE
opener.Selectable = false
opener.Parent = gui
round(opener)

local panel = Instance.new("Frame")
panel.BackgroundColor3 = NAVY
panel.BackgroundTransparency = 0.1
panel.Visible = false
panel.Parent = gui
round(panel)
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
rows.Position = UDim2.fromOffset(12, 10)
rows.Parent = panel

-- ---------------------------------------------------------------- drawing
local y, width = 0, NARROW

-- `column`: 1 or 2 for half the width, or nil for all of it. The caller moves on to the next row with `y`.
local function across(column: number?): (number, number)
	local half = (width - GAP) / 2
	return if column == 2 then half + GAP else 0, if column then half else width
end

local function heading(text: string, column: number?)
	local x, w = across(column)
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Position = UDim2.fromOffset(x, y)
	l.Size = UDim2.fromOffset(w, 24)
	l.Font = Enum.Font.GothamBold
	l.TextSize = 15
	l.TextColor3 = GREY
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextTruncate = Enum.TextTruncate.AtEnd
	l.Text = text
	l.Parent = rows
	y += 24 + GAP
end

-- Buttons with an id keep the controller's selection when the panel is drawn again.
local function button(id: string, text: string, on: boolean, press: () -> (), column: number?)
	local x, w = across(column)
	local b = Instance.new("TextButton")
	b.Name = id
	b.Position = UDim2.fromOffset(x, y)
	b.Size = UDim2.fromOffset(w, ROW)
	b.BackgroundColor3 = if on then CYAN else BUTTON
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
	b.Parent = rows
	round(b)
	b.Activated:Connect(press)
	y += ROW + GAP
end

local function isOwner(): boolean
	return private ~= nil and private.owner == player.UserId
end

-- Halfway down the left edge, clear of Roblox's chat; on touch the top corner, clear of the thumbstick.
local function place(height: number)
	local touch = UserInputService.PreferredInput == Enum.PreferredInput.Touch
	local top = if touch then UDim2.fromOffset(12, 8) else UDim2.new(0, 12, 0.45, -height / 2 - 38)
	opener.Position = top
	panel.Position = top + UDim2.fromOffset(0, 38)
end

local function draw()
	local using = UserInputService.PreferredInput
	local pad = using == Enum.PreferredInput.Gamepad
	local practising = player:GetAttribute("Practice") == true
	local lobby = player:GetAttribute("InLobby") == true and not practising
	opener.Text = (if isOwner() then "Your server" else "Friends") .. (if using == Enum.PreferredInput.Touch then "" elseif pad then "  [▼]" else "  [P]")
	opener.Visible = lobby or opened or using == Enum.PreferredInput.Touch
	panel.Visible = opened
	if not opened then
		place(0)
		return
	end
	local selected = GuiService.SelectedObject
	local keep = if selected and selected:IsDescendantOf(rows) then selected.Name else nil
	rows:ClearAllChildren()
	y = 0
	width = if isOwner() then WIDE else NARROW
	if isOwner() then
		-- maps on the left, modes on the right
		local bottom = y
		for column, list in { private.maps, private.modes } do
			local what = if column == 1 then "map" else "mode"
			y = 0
			heading(if column == 1 then "Map" else "Mode", column)
			for _, choice in list do
				button(`{what}_{choice.id}`, choice.name, private[what] == choice.id, function()
					Remotes.Host:FireServer(what, choice.id)
				end, column)
			end
			bottom = math.max(bottom, y)
		end
		y = bottom
		local playing = workspace:GetAttribute("Phase") == "Playing"
		button("vote", "Let everyone vote", private.map == nil, function()
			Remotes.Host:FireServer("vote")
		end, if playing then 1 else nil)
		if playing then
			y -= ROW + GAP
			button("start", "Start next match", false, function()
				Remotes.Host:FireServer("start")
			end, 2)
		end
	elseif private then
		heading(`{private.name}'s server`)
	end
	if canInvite then
		heading("Friends join your team")
		button("invite", "Invite friends", true, Social.invite)
	end
	if #friends > 0 then
		heading("Playing now")
		for _, f in friends do
			button("friend_" .. f.id, if joining == f.id then "Joining..." else `Join {f.name}`, false, function()
				Social.join(f.id)
			end)
		end
	elseif not canInvite and not private then
		heading("No friends playing right now")
	end
	rows.Size = UDim2.fromOffset(width, y)
	panel.Size = UDim2.fromOffset(width + 24, y + 14)
	-- fit phones; in the lobby, stay above the vote cards
	scale.Scale = math.min(1, (camera.ViewportSize.Y - 100) * (if lobby then 0.72 else 1) / (y + 14))
	place((y + 14) * scale.Scale)
	if keep then
		GuiService.SelectedObject = rows:FindFirstChild(keep) :: GuiObject?
	end
end

-- ---------------------------------------------------------------- friends
function Social.invite()
	if canInvite then
		pcall(function()
			SocialService:PromptGameInvite(player)
		end)
	end
end

function Social.join(id: number)
	if joining then
		return
	end
	joining = id
	Remotes.JoinFriend:FireServer(id)
	draw()
	task.delay(8, function() -- we are still here, so it didn't work; the server has said why
		joining = nil
		draw()
	end)
end

-- Friends playing in other servers of this game.
local function look()
	local ok, online = pcall(function()
		return player:GetFriendsOnlineAsync(200)
	end)
	if not ok then
		return
	end
	local list: { Friend } = {}
	for _, f in online do
		if f.PlaceId == game.PlaceId and f.GameId and f.GameId ~= "" and f.GameId ~= game.JobId and #list < MOST_FRIENDS then
			table.insert(list, { id = f.VisitorId, name = f.DisplayName or f.UserName })
		end
	end
	friends = list
	draw()
end

-- ---------------------------------------------------------------- opening and closing
local function setOpen(on: boolean)
	opened = on
	draw()
	Social.onToggle(on)
	if not on then
		local selected = GuiService.SelectedObject
		if selected and selected:IsDescendantOf(gui) then
			GuiService.SelectedObject = nil
		end
	end
end

function Social.isOpen(): boolean
	return opened
end

function Social.toggle()
	setOpen(not opened)
	if opened and UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then
		for _, b in rows:GetChildren() do
			if b:IsA("TextButton") then
				GuiService.SelectedObject = b
				break
			end
		end
	end
end

-- Open on arriving in the lobby, for a mouse; closed when the match starts.
local function moved()
	local lobby = player:GetAttribute("InLobby") == true and player:GetAttribute("Practice") ~= true
	setOpen(lobby and UserInputService.PreferredInput == Enum.PreferredInput.KeyboardAndMouse)
end

local function onPrivate()
	local json = workspace:GetAttribute("Private")
	local ok, new = pcall(function()
		return HttpService:JSONDecode(json)
	end)
	private = if json and ok then new else nil
	draw()
end

function Social.start()
	opener.Activated:Connect(Social.toggle)
	player:GetAttributeChangedSignal("InLobby"):Connect(moved)
	player:GetAttributeChangedSignal("Practice"):Connect(draw)
	workspace:GetAttributeChangedSignal("Private"):Connect(onPrivate)
	workspace:GetAttributeChangedSignal("Phase"):Connect(draw)
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(draw)
	UserInputService.InputBegan:Connect(function(input: InputObject)
		if input.KeyCode == Enum.KeyCode.ButtonB and opened and GuiService.SelectedObject then
			setOpen(false)
		end
	end)
	onPrivate()
	moved()
	task.spawn(function()
		local ok, can = pcall(function()
			return SocialService:CanSendGameInviteAsync(player)
		end)
		canInvite = ok and can
		draw()
	end)
	task.spawn(function()
		while true do
			look()
			task.wait(LOOK_EVERY)
		end
	end)
end

return Social
