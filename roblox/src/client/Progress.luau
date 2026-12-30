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
local Menus = require(script.Parent.Menus)
local Rewards = require(script.Parent.Rewards)

local player = Players.LocalPlayer

local Progress = {}

local WIDTH = 540
local COLUMN_GAP = 14 -- between today and the week, on top of the menu's own gap
local GREEN = Color3.fromRGB(120, 255, 160)
local MESSAGE_TIME = 3 -- seconds each message stays
local RECAP_AFTER = 1.5 -- seconds into the final scores; by then the last XP has arrived

type State = { xp: number, bolts: number, day: number, week: number, daily: { [string]: number }, weekly: { [string]: number } }
local state: State? = nil -- nil until your data has loaded
local onRewards = false -- the page on screen
local opening = true -- the next draw is the first since it was opened
local start: State? = nil -- what you had as this match began

-- ---------------------------------------------------------------- messages
local gui = Instance.new("ScreenGui")
gui.Name = "ShocklineProgress"
gui.ResetOnSpawn = false
gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
gui.DisplayOrder = 7
gui.Parent = player:WaitForChild("PlayerGui")

local message = Instance.new("TextLabel")
message.AutomaticSize = Enum.AutomaticSize.X
message.BackgroundColor3 = Menus.NAVY
message.BackgroundTransparency = 0.15
message.Font = Enum.Font.GothamBold
message.TextColor3 = Menus.WHITE
message.Visible = false
message.Parent = gui
Menus.round(message)
local pad = Instance.new("UIPadding")
pad.PaddingLeft, pad.PaddingRight = UDim.new(0, 14), UDim.new(0, 14)
pad.Parent = message
-- Under the shield bars and the hill's line. On touch the big text (Hud.luau) is there too, so between that and the crosshair.
-- With the final scores up on touch, at the bottom, in the room Scoreboard.luau leaves for it.
local function place()
	local touch = UserInputService.PreferredInput == Enum.PreferredInput.Touch
	local low = touch and workspace:GetAttribute("Phase") == "Results" and not player:GetAttribute("Practice")
	message.AnchorPoint = Vector2.new(0.5, if low then 1 else 0)
	message.Position = if low then UDim2.new(0.5, 0, 1, -4) else UDim2.new(0.5, 0, 0, if touch then 104 else 72)
	message.Size = UDim2.fromOffset(0, if touch then 26 else 32)
	message.TextSize = if touch then 12 else 16
end
UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(place)
workspace:GetAttributeChangedSignal("Phase"):Connect(place)
player:GetAttributeChangedSignal("Practice"):Connect(place)
place()

local queue: { string } = {}
local talking = false

-- Shows a line for a few seconds, after those that are already waiting.
function Progress.say(text: string)
	table.insert(queue, text)
	if talking then
		return
	end
	talking = true
	task.spawn(function()
		while #queue > 0 do
			message.Text = table.remove(queue, 1) :: string
			-- hidden while a menu is open, since on a phone it would cover it; its time runs only while you can see it
			local left = MESSAGE_TIME
			while left > 0 do
				message.Visible = not Menus.isOpen()
				task.wait(0.1)
				if message.Visible then
					left -= 0.1
				end
			end
		end
		message.Visible = false
		talking = false
	end)
end

-- "Dome helmet", "Gold trim"
local function rewardName(id: string): string
	local item = Cosmetics.items[id]
	return if item then `{item.name} {item.slot}` else "a reward"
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
	Menus.heading(if at and item then `Level {at} unlocks: {rewardName(item)}` else "You have every level reward")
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
				Progress.say(`Challenge done: {c.text}   +{term.xp} XP, +{term.bolts} Bolts`)
			end
		end
	end
	local was, is = Levels.of(old.xp), Levels.of(new.xp)
	for level = was + 1, is do
		local item = Levels.REWARDS[level]
		Progress.say(if item then `Level {level}!  New in your locker: {rewardName(item)}` else `Level {level}!`)
	end
end

local function onProgress()
	local json = player:GetAttribute("Progress")
	if not json then
		return
	end
	local old, new = state, HttpService:JSONDecode(json :: string) :: State
	state = new
	if old and new.xp >= old.xp then
		announce(old, new)
	else -- just loaded, or loaded again from another server's copy
		start = new
	end
	Menus.draw() -- the button shows your level too
end

local function onPhase()
	local phase = workspace:GetAttribute("Phase")
	if phase == "Playing" then
		start = state
	elseif phase == "Results" then
		task.delay(RECAP_AFTER, function()
			local xp = if state and start then state.xp - start.xp else 0
			local bolts = if state and start then state.bolts - start.bolts else 0
			if xp > 0 then
				Progress.say(if bolts > 0 then `+{xp} XP and +{bolts} Bolts this match` else `+{xp} XP this match`)
			end
		end)
	end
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
	workspace:GetAttributeChangedSignal("Phase"):Connect(onPhase)
	onProgress()
	Rewards.start(Progress.say)
end

return Progress
