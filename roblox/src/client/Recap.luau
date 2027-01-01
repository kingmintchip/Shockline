-- What the match was worth, on one small card (server Recap.luau): the XP bar fills, Bolts fly into your total, and under them
-- one thing at a time slides past: what happened, what you unlocked, and last the reward you are closest to.
-- On a computer it stands under the final scores and moves to the top in the lobby, over the vote. A phone has no room beside the
-- scores, so there it waits for the lobby. It never takes a click, and goes by itself, or at once when the next match starts.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local Cosmetics = require(Shared.Cosmetics)
local Levels = require(Shared.Levels)
local Audio = require(script.Parent.Audio)
local Icons = require(script.Parent.Icons)
local Menus = require(script.Parent.Menus)
local Preview = require(script.Parent.Preview)

local player = Players.LocalPlayer

local Recap = {}

local WIDTH, HEIGHT, STRIP = 420, 106, 52
local SCORES = 190 -- from the middle of the screen to under the scoreboard, with everyone on it
local WAIT = 1.2 -- seconds into the final scores
local GIVE_UP = 30 -- seconds after which a card that could never show is dropped
-- When things happen, in seconds from when the card appears
local FILL_AT, FILL_FOR = 0.35, 1.5
local FLY_AT, FLY_FOR, FLYERS = 0.9, 0.7, 6
local SLIDES_AT = 1.1
local LASTS = { note = 1.6, new = 2.3, goal = 4 }
local LEAVE = 0.3
local TICKS = 14 -- notes as the bar fills, up this scale, which the rest of the sounds are in
local SCALE = { 0, 3, 5, 7, 10 }

type Slide = { kind: string, icon: string, text: string, item: string?, bolts: number?, goal: any }
type Card = { xp: { number }, bolts: { number }, slides: { Slide }, ends: number }

local card: Card? = nil
local arrived = 0 -- when the card came
local t = 0 -- how long it has been on screen
local slide = 0 -- the one on show
local level = 0 -- the one on the badge
local leveled = -10 -- when it last went up
local ticks, rang, coins = 0, false, 0 -- the bar's ticks so far, whether it has landed, and the Bolts that have
local landed = false

-- ---------------------------------------------------------------- building it
local gui = Instance.new("ScreenGui")
gui.Name = "ShocklineRecap"
gui.ResetOnSpawn = false
gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
gui.DisplayOrder = 5 -- under the menus
gui.Enabled = false
gui.Parent = player:WaitForChild("PlayerGui")

local function frame(parent: Instance, color: Color3, x: number, y: number, w: number, h: number): Frame
	local f = Instance.new("Frame")
	f.BackgroundColor3 = color
	f.BorderSizePixel = 0
	f.Position = UDim2.fromOffset(x, y)
	f.Size = UDim2.fromOffset(w, h)
	f.Parent = parent
	return f
end

local function label(parent: Instance, size: number, color: Color3, x: number, y: number, w: number, h: number, side: Enum.TextXAlignment?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Position = UDim2.fromOffset(x, y)
	l.Size = UDim2.fromOffset(w, h)
	l.Font = Enum.Font.GothamBold
	l.TextSize = size
	l.TextColor3 = color
	l.TextXAlignment = side or Enum.TextXAlignment.Left
	l.Text = ""
	l.Parent = parent
	return l
end

local function scaled(parent: Instance): UIScale
	local s = Instance.new("UIScale")
	s.Parent = parent
	return s
end

local RIGHT, MIDDLE = Enum.TextXAlignment.Right, Enum.TextXAlignment.Center
local GOLD = Icons.GOLD

local panel = frame(gui, Menus.NAVY, 0, 0, WIDTH, HEIGHT)
panel.Name = "Card"
panel.BackgroundTransparency = 0.1
Menus.round(panel)
local size = scaled(panel)

local badge = frame(panel, Menus.CYAN, 27, 27, 36, 36)
badge.AnchorPoint = Vector2.new(0.5, 0.5)
local circle = Instance.new("UICorner")
circle.CornerRadius = UDim.new(1, 0)
circle.Parent = badge
local badgeScale = scaled(badge)
local levelText = label(badge, 18, Menus.NAVY, 0, 0, 36, 36, MIDDLE)

local BAR = 212
local title = label(panel, 14, Menus.WHITE, 54, 9, 120, 18)
local xpText = label(panel, 16, Menus.CYAN, 54 + BAR - 120, 8, 120, 20, RIGHT)
local xpBack = frame(panel, Menus.BUTTON, 54, 31, BAR, 12)
local xpFill = frame(xpBack, Menus.CYAN, 0, 0, 0, 12)

local wallet = frame(panel, Menus.BUTTON, WIDTH - 75, 27, 138, 34)
wallet.AnchorPoint = Vector2.new(0.5, 0.5)
Menus.round(wallet)
local walletScale = scaled(wallet)
label(wallet, 18, Menus.WHITE, 6, 0, 24, 34, MIDDLE).Text = Icons.get("bolts").text
local walletText = label(wallet, 17, GOLD, 32, 0, 60, 34)
local gainText = label(wallet, 14, Menus.WHITE, 78, 0, 52, 34, RIGHT)

local strip = frame(panel, Menus.BUTTON, 6, HEIGHT - STRIP + 2, WIDTH - 12, STRIP - 8)
strip.BackgroundTransparency = 0.35
strip.ClipsDescendants = true
Menus.round(strip)
local inner = frame(strip, Menus.BUTTON, 0, 0, WIDTH - 12, STRIP - 8)
inner.BackgroundTransparency = 1
local edge = frame(inner, GOLD, 0, 0, 4, STRIP - 8)
local iconText = label(inner, 24, Menus.WHITE, 8, 0, 44, STRIP - 8, MIDDLE)
local preview = Preview.new(44, STRIP - 8)
preview.view.Position = UDim2.fromOffset(8, 0)
preview.view.Visible = false
preview.view.Parent = inner
local words = label(inner, 16, Menus.WHITE, 60, 0, 270, 30)
words.TextScaled = true
words.TextWrapped = true
local limit = Instance.new("UITextSizeConstraint")
limit.MaxTextSize = 16
limit.Parent = words
local extra = label(inner, 16, GOLD, WIDTH - 12 - 80, 0, 72, STRIP - 8, RIGHT)
local goalBack = frame(inner, Menus.NAVY, 60, 32, 270, 7)
local goalNew = frame(goalBack, GOLD, 0, 0, 0, 7) -- what this match added
local goalOld = frame(goalBack, Menus.CYAN, 0, 0, 0, 7)

local flyers = {}
for i = 1, FLYERS do
	local l = label(panel, 16, Menus.WHITE, 0, 0, 20, 20, MIDDLE)
	l.Text = Icons.get("bolts").text
	l.Visible = false
	flyers[i] = l
end

-- ---------------------------------------------------------------- moving it
local function part(from: number, long: number): number
	return math.clamp((t - from) / long, 0, 1)
end
local function ease(x: number): number
	return 1 - (1 - x) ^ 3
end
-- Jumps out to 1 + `by` and settles, `since` seconds after it starts.
local function pop(since: number, by: number): number
	return if since < 0 or since > 0.4 then 1 else 1 + by * math.sin(math.pi * since / 0.4)
end

local function isTouch(): boolean
	return UserInputService.PreferredInput == Enum.PreferredInput.Touch
end

-- Is there room for it now?
local function canShow(now: number): boolean
	local phase = workspace:GetAttribute("Phase")
	if player:GetAttribute("Practice") then
		return false
	elseif isTouch() then
		return phase == "Lobby" and not Menus.isOpen()
	end
	return phase == "Lobby" or (phase == "Results" and now - arrived >= WAIT)
end

local function place()
	local room = gui.AbsoluteSize
	local lobby = workspace:GetAttribute("Phase") == "Lobby"
	local fit
	if isTouch() then
		fit = math.clamp((room.Y - 48 - 187) / HEIGHT, 0.7, 1) -- between the countdown and the vote
	elseif lobby then
		fit = math.clamp(room.Y / 860, 0.75, 1.35)
	else
		fit = math.clamp((room.Y / 2 - SCORES - 16) / HEIGHT, 0.65, 1.35)
	end
	panel.AnchorPoint = Vector2.new(0.5, if lobby then 0 else 1)
	panel.Position = if lobby then UDim2.new(0.5, 0, 0, 46) else UDim2.new(0.5, 0, 1, -12)
	local leave = part((card :: Card).ends, LEAVE)
	size.Scale = fit * ease(part(0, 0.2)) * pop(t - 0.12, 0.06) * (1 - leave) + 0.001
end

local function showSlide(s: Slide)
	local icon = Icons.get(s.icon)
	local picture = if s.item then Preview.items({ s.item }) else nil
	preview:show(picture)
	preview.view.Visible = picture ~= nil
	iconText.Visible = picture == nil
	iconText.Text = icon.text
	edge.BackgroundColor3 = if s.kind == "new" then GOLD else icon.color
	words.Text = s.text
	words.TextWrapped = #s.text > 38 -- shorter ones shrink a little to stay on one line
	words.TextColor3 = if s.kind == "new" then GOLD else Menus.WHITE
	words.Size = UDim2.fromOffset(if s.bolts or s.goal then 270 else 340, if s.goal then 30 else STRIP - 8)
	extra.Text = if s.bolts then `+{s.bolts} {Icons.get("bolts").text}` elseif s.goal then `{math.floor(s.goal.now / s.goal.of * 100)}%` else ""
	goalBack.Visible = s.goal ~= nil
	if s.kind == "new" then
		Audio.own("unlock")
	end
end

local function drawSlides()
	local c = card :: Card
	local from = SLIDES_AT
	for i, s in c.slides do
		local long = LASTS[s.kind]
		if t < from + long or i == #c.slides then
			if slide ~= i then
				slide = i
				showSlide(s)
			end
			local at = part(from, 0.25)
			inner.Position = UDim2.fromOffset((1 - ease(at)) * WIDTH, 0)
			if s.goal then
				local old, new = s.goal.from / s.goal.of, s.goal.now / s.goal.of
				goalOld.Size = UDim2.fromScale(old, 1)
				goalNew.Size = UDim2.fromScale(old + (new - old) * ease(part(from + 0.35, 0.8)), 1)
			end
			return
		end
		from += long
	end
end

-- The bar climbs a scale as it fills, over a tank filling up, and lands on a chord.
local function ringXp(gained: number)
	if gained <= 0 or rang then
		return
	end
	local filled = ease(part(FILL_AT, FILL_FOR))
	local count = math.floor(filled * TICKS)
	if count > ticks then
		if ticks == 0 then
			Audio.own("xpFill")
		end
		ticks = count
		local n = count - 1
		Audio.own("xpTick", 0.6 + 0.4 * filled, 2 ^ ((SCALE[n % #SCALE + 1] + 12 * (n // #SCALE)) / 12 - 1))
	end
	if t >= FILL_AT + FILL_FOR then
		rang = true
		Audio.own("xpFull")
	end
end

local function drawXp()
	local from, to = (card :: Card).xp[1], (card :: Card).xp[2]
	local shown = math.floor(from + (to - from) * ease(part(FILL_AT, FILL_FOR)) + 0.5)
	local now, into, needed = Levels.of(shown)
	if now > level then
		if level > 0 then
			leveled = t
			Audio.own("levelUp")
		end
		level = now
	end
	ringXp(to - from)
	xpFill.Size = UDim2.fromScale(into / needed, 1)
	xpText.Text = if to > from then `+{shown - from} XP` else ""
	levelText.Text = tostring(level)
	local fresh = t - leveled
	badgeScale.Scale = pop(fresh, 0.5)
	badge.BackgroundColor3 = if fresh < 2.5 then GOLD else Menus.CYAN
	title.Text = if fresh < 2.5 then "LEVEL UP!" else `Level {level}`
	title.TextColor3 = if fresh < 2.5 then GOLD else Menus.WHITE
end

local function drawBolts()
	local from, to = (card :: Card).bolts[1], (card :: Card).bolts[2]
	local gain = to - from
	local count = ease(part(FLY_AT + 0.35, FLY_FOR))
	walletText.Text = tostring(math.floor(from + gain * count + 0.5))
	gainText.Text = if gain > 0 then `+{gain}` else ""
	gainText.Visible = t > FLY_AT
	for i, l in flyers do
		local x = part(FLY_AT + (i - 1) * 0.07, 0.4)
		l.Visible = gain > 0 and x > 0 and x < 1
		if gain > 0 and x >= 1 and coins < i then -- each lands with a clink, a little higher than the last
			coins = i
			Audio.own("coin", 1, 2 ^ ((i - 1) / 12))
		end
		if l.Visible then -- up from the middle of the card, in an arc
			l.Position = UDim2.fromOffset(150 + i * 14 + (WIDTH - 138 - 150 - i * 14) * x * x, 66 - 46 * x - 26 * math.sin(math.pi * x))
		end
	end
	if gain > 0 and not landed and t > FLY_AT + 0.35 + FLY_FOR then
		landed = true
		Audio.own("coins")
	end
	walletScale.Scale = if gain > 0 then pop(t - FLY_AT - 0.4, 0.15) else 1
end

local function close()
	card = nil
	gui.Enabled = false
	preview:show(nil)
end

-- ---------------------------------------------------------------- the rest of the game
-- `what` is server Recap.luau's message.
function Recap.show(what: any)
	local slides: { Slide } = {}
	for _, n in what.notes do
		table.insert(slides, { kind = "note", icon = n.icon, text = n.text, bolts = n.bolts })
	end
	for _, id in what.new do
		if Cosmetics.items[id] then
			table.insert(slides, { kind = "new", icon = "new", text = `New in your locker: {Cosmetics.title(id)}`, item = id })
		end
	end
	if what.goal then
		table.insert(slides, { kind = "goal", icon = what.goal.icon, text = what.goal.text, item = what.goal.item, goal = what.goal })
	end
	local ends = SLIDES_AT + (if #slides == 0 then 2 else 0)
	for _, s in slides do
		ends += LASTS[s.kind]
	end
	card = { xp = what.xp, bolts = what.bolts, slides = slides, ends = ends }
	arrived, t, slide, level, leveled, landed = os.clock(), 0, 0, 0, -10, false
	ticks, rang, coins = 0, false, 0
	strip.Visible = #slides > 0
end

-- On screen, or about to be: other messages wait.
function Recap.isBusy(): boolean
	return card ~= nil
end

-- Every frame. Its time stands still while something covers it.
function Recap.step(dt: number, now: number)
	local c = card
	if not c then
		return
	end
	if workspace:GetAttribute("Phase") == "Playing" and now - arrived > WAIT or now - arrived > GIVE_UP or t > c.ends + LEAVE then
		close()
		return
	end
	gui.Enabled = canShow(now)
	if gui.Enabled then
		if t == 0 then
			Audio.own("cardIn")
		end
		t += dt
		place()
		drawXp()
		drawBolts()
		drawSlides()
	end
end

return Recap
