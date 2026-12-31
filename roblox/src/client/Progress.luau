-- Your level, and the daily and weekly challenges: a menu (J), whose second page is Rewards.luau, and short messages when you complete one or reach a level.
-- The server keeps the counts and sends them in the player's Progress attribute (server Progress.luau); the numbers and
-- texts are in shared/Levels.luau.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local Cosmetics = require(Shared.Cosmetics)
local Levels = require(Shared.Levels)
local Hud = require(script.Parent.Hud)
local Icons = require(script.Parent.Icons)
local Menus = require(script.Parent.Menus)
local Recap = require(script.Parent.Recap)
local Rewards = require(script.Parent.Rewards)

local player = Players.LocalPlayer

local Progress = {}

local WIDTH = 540
local COLUMN_GAP = 14 -- between today and the week, on top of the menu's own gap
local GREEN = Color3.fromRGB(120, 255, 160)
local MESSAGE_TIME = 3 -- seconds each message stays

type State = { xp: number, bolts: number, day: number, week: number, daily: { [string]: number }, weekly: { [string]: number } }
local state: State? = nil -- nil until your data has loaded
local onRewards = false -- the page on screen
local opening = true -- the next draw is the first since it was opened

-- ---------------------------------------------------------------- messages
local gui = Instance.new("ScreenGui")
gui.Name = "ShocklineProgress"
gui.ResetOnSpawn = false
gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
gui.DisplayOrder = 7
gui.Parent = player:WaitForChild("PlayerGui")

-- A pill: an icon, the words, and any Bolts it gave.
local pill = Instance.new("Frame")
pill.Name = "Message"
pill.AutomaticSize = Enum.AutomaticSize.X
pill.BackgroundColor3 = Menus.NAVY
pill.BackgroundTransparency = 0.15
pill.Visible = false
pill.Parent = gui
Menus.round(pill)
local edge = Instance.new("UIStroke")
edge.Thickness = 1.5
edge.Transparency = 0.3
edge.Parent = pill
local bounce = Instance.new("UIScale")
bounce.Parent = pill
local pad = Instance.new("UIPadding")
pad.PaddingLeft, pad.PaddingRight = UDim.new(0, 12), UDim.new(0, 14)
pad.Parent = pill
local along = Instance.new("UIListLayout")
along.FillDirection = Enum.FillDirection.Horizontal
along.VerticalAlignment = Enum.VerticalAlignment.Center
along.SortOrder = Enum.SortOrder.LayoutOrder
along.Padding = UDim.new(0, 8)
along.Parent = pill
local function piece(order: number, color: Color3): TextLabel
	local l = Instance.new("TextLabel")
	l.AutomaticSize = Enum.AutomaticSize.X
	l.BackgroundTransparency = 1
	l.Size = UDim2.fromScale(0, 1)
	l.Font = Enum.Font.GothamBold
	l.TextColor3 = color
	l.LayoutOrder = order
	l.Parent = pill
	return l
end
local iconText, message, boltsText = piece(1, Menus.WHITE), piece(2, Menus.WHITE), piece(3, Icons.GOLD)
-- Under the shield bars and the hill's line. On touch there is no room there: in a fight it takes the hill line's place (Hud.talking),
-- above the big text and well clear of the crosshair, and between matches it goes under the countdown and the big text.
-- With a menu open it is only there for Bolts you got from it: at the bottom, clear of the menu's rows.
local function place(low: boolean?)
	local touch = UserInputService.PreferredInput == Enum.PreferredInput.Touch
	local fighting = workspace:GetAttribute("Phase") == "Playing" and not player:GetAttribute("InLobby")
	pill.AnchorPoint = Vector2.new(0.5, if low then 1 else 0)
	pill.Position = if low then UDim2.new(0.5, 0, 1, -4) else UDim2.new(0.5, 0, 0, if not touch then 72 elseif fighting then 32 else 104)
	pill.Size = UDim2.fromOffset(0, if touch then 28 else 36)
	iconText.TextSize = if touch then 16 else 21
	message.TextSize = if touch then 12 else 16
	boltsText.TextSize = if touch then 13 else 17
end
UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
	place()
end)
place()

type Line = { text: string, icon: string?, bolts: number?, over: boolean?, on: number? }
local queue: { Line } = {}
local talking = false

local function show(line: Line)
	local icon = Icons.get(line.icon)
	iconText.Text, message.Text = icon.text, line.text
	edge.Color = icon.color
	boltsText.Visible = line.bolts ~= nil
	-- hidden while a menu is open, since on a phone it would cover it; its time runs only while you can see it
	local on = line.on or 0
	while on < MESSAGE_TIME do
		local menu = Menus.isOpen()
		if menu and not line.over and queue[1] and queue[1].over then -- let the one that can show now go first
			line.on = on
			local after = 1
			while queue[after] and queue[after].over do
				after += 1
			end
			table.insert(queue, after, line)
			return
		end
		pill.Visible = (line.over or not menu) and not Recap.isBusy()
		Hud.talking(pill.Visible)
		if pill.Visible then
			place(line.over and menu)
			bounce.Scale = if on < 0.12 then 0.7 + on * 3.5 elseif on < 0.24 then 1.12 - (on - 0.12) else 1
			if line.bolts then -- counts up
				boltsText.Text = `+{math.ceil(line.bolts * math.clamp((on - 0.2) / 0.5, 0, 1))} {Icons.get("bolts").text}`
			end
			local from = os.clock()
			task.wait() -- a frame
			on += os.clock() - from
		else
			task.wait(0.1)
		end
	end
end

-- Shows a line for a few seconds, after those that are already waiting. `icon` is one of Icons.luau's, `bolts` how many you
-- just got, `over` shows it even with a menu open, before any that can't.
function Progress.say(text: string, icon: string?, bolts: number?, over: boolean?)
	local at = #queue + 1
	if over then
		at = 1
		while queue[at] and queue[at].over do
			at += 1
		end
	end
	table.insert(queue, at, { text = text, icon = icon, bolts = bolts, over = over })
	if talking then
		return
	end
	talking = true
	task.spawn(function()
		while #queue > 0 do
			show(table.remove(queue, 1) :: Line)
		end
		pill.Visible = false
		Hud.talking(false)
		talking = false
	end)
end

-- ---------------------------------------------------------------- the menu
local function text(parent: Instance, words: string, size: number, color: Color3, right: boolean?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = UDim2.new(1, 0, 0, size + 6)
	l.Font = Enum.Font.GothamBold
	l.TextSize = size
	l.TextColor3 = color
	l.TextXAlignment = if right then Enum.TextXAlignment.Right else Enum.TextXAlignment.Left
	l.Text = words
	l.Parent = parent
	return l
end

local function bar(parent: Instance, height: number, full: number, color: Color3)
	local back = Instance.new("Frame")
	back.AnchorPoint = Vector2.new(0, 1)
	back.Position = UDim2.fromScale(0, 1)
	back.Size = UDim2.new(1, 0, 0, height)
	back.BackgroundColor3 = Menus.BUTTON
	back.BorderSizePixel = 0
	back.Parent = parent
	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(math.clamp(full, 0, 1), 1)
	fill.BackgroundColor3 = color
	fill.BorderSizePixel = 0
	fill.Parent = back
end

local function inTime(seconds: number): string
	local hours = seconds / 3600
	return if hours >= 48 then `{math.floor(hours / 24)} days` elseif hours >= 1 then `{math.floor(hours)} h` else `{math.max(1, math.floor(seconds / 60))} min`
end

local function drawList(title: string, list: { Levels.Challenge }, done: { [string]: number }, xp: number, bolts: number, left: number, column: number)
	Menus.heading(`{title}, {inTime(left)} left`, column)
	text(Menus.row(16, column), `+{xp} XP and +{bolts} Bolts each`, 13, Menus.GREY)
	for _, c in list do
		local n = math.min(done[c.id] or 0, c.goal)
		local finished = n >= c.goal
		local row = Menus.row(30, column)
		if column == 1 then
			row.Size -= UDim2.fromOffset(COLUMN_GAP, 0)
		end
		text(row, if finished then "✓  " .. c.text else c.text, 14, if finished then GREEN else Menus.WHITE)
		if not finished then
			text(row, `{n} / {c.goal}`, 14, Menus.GREY, true)
		end
		bar(row, 4, n / c.goal, if finished then GREEN else Menus.CYAN)
	end
end

local function draw(page: Menus.Page)
	page.width = WIDTH
	if opening then
		opening = false
		onRewards = Rewards.isReady()
	end
	local s = state
	if not s then
		Menus.heading("Loading your level...")
		return
	end
	local level, into, needed = Levels.of(s.xp)
	local at, item = Levels.nextReward(level)
	local top = Menus.row(36, 1)
	top.Size -= UDim2.fromOffset(COLUMN_GAP, 0)
	page.y = 0 -- the two pages beside it
	local tabs = Menus.row(36, 2)
	for i, name in { "Challenges", "Rewards" } do
		local rewards = i == 2
		local b = Menus.makeButton("page_" .. name, name, onRewards == rewards, function()
			onRewards = rewards
			Menus.draw("challenges")
		end)
		b.Size = UDim2.new(0.5, -3, 1, 0)
		b.Position = UDim2.new((i - 1) / 2, if rewards then 3 else 0, 0, 0)
		b.Parent = tabs
	end
	text(top, `Level {level}`, 22, Menus.WHITE)
	text(top, `{into} / {needed} XP`, 15, Menus.GREY, true)
	bar(top, 6, into / needed, Menus.CYAN)
	if onRewards then
		Rewards.draw(page)
		return
	end
	Menus.heading(if at and item then `Level {at} unlocks: {Cosmetics.title(item)}` else "You have every level reward")
	-- today on the left, the week on the right
	local day, week = Levels.resets(math.floor(workspace:GetServerTimeNow()))
	local from = page.y
	drawList("Today", Levels.daily(s.day), s.daily, Levels.XP.daily, Levels.BOLTS.daily, day, 1)
	page.y = from
	drawList("This week", Levels.weekly(s.week), s.weekly, Levels.XP.weekly, Levels.BOLTS.weekly, week, 2)
end

-- ---------------------------------------------------------------- news from the server
local function announce(old: State, new: State)
	for _, term in {
		{ list = Levels.daily(new.day), before = if old.day == new.day then old.daily else {}, now = new.daily, xp = Levels.XP.daily, bolts = Levels.BOLTS.daily },
		{ list = Levels.weekly(new.week), before = if old.week == new.week then old.weekly else {}, now = new.weekly, xp = Levels.XP.weekly, bolts = Levels.BOLTS.weekly },
	} do
		for _, c in term.list do
			if (term.now[c.id] or 0) >= c.goal and (term.before[c.id] or 0) < c.goal then
				Progress.say(`{c.text}: done!  +{term.xp} XP`, "challenge", term.bolts)
			end
		end
	end
	local was, is = Levels.of(old.xp), Levels.of(new.xp)
	for level = was + 1, is do
		local item = Levels.REWARDS[level]
		Progress.say(if item then `Level {level}!  New in your locker: {Cosmetics.title(item)}` else `Level {level}!`, "xp")
	end
end

local function onProgress()
	local json = player:GetAttribute("Progress")
	if not json then
		return
	end
	local old, new = state, HttpService:JSONDecode(json :: string) :: State
	state = new
	-- not when it has just loaded; and the end of a match has its own card (Recap.luau)
	if old and new.xp >= old.xp and workspace:GetAttribute("Phase") ~= "Results" then
		announce(old, new)
	end
	Menus.draw() -- the button shows your level too
end

Menus.add("challenges", {
	title = "Challenges",
	key = Enum.KeyCode.J,
	order = 4,
	draw = draw,
	shown = function(): string
		return if Rewards.isReady() then "Reward!" elseif state then `Level {(Levels.of(state.xp))}` else "Challenges"
	end,
	alert = Rewards.isReady,
	toggled = function(open: boolean)
		opening = not open
		if not open then
			Rewards.closed()
		end
	end,
})

function Progress.start()
	player:GetAttributeChangedSignal("Progress"):Connect(onProgress)
	onProgress()
	Rewards.start(Progress.say)
end

return Progress
