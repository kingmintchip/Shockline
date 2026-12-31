-- The HUD: shield and health bars, ammo, score, crosshair, hit marker, kill feed and messages.
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local T = require(ReplicatedStorage:WaitForChild("Shockline").Tuning)

local player = Players.LocalPlayer

local Hud = {}

local gui = Instance.new("ScreenGui")
gui.Name = "ShocklineHud"
gui.ResetOnSpawn = false
gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets -- nothing under Roblox's top bar or the notch
gui.Parent = player:WaitForChild("PlayerGui")

-- The crosshair and the red flash ignore the notch: the crosshair must sit exactly where shots go, the middle of the view.
local full = Instance.new("ScreenGui")
full.Name = "ShocklineView"
full.ResetOnSpawn = false
full.ScreenInsets = Enum.ScreenInsets.None
full.DisplayOrder = -1 -- the dark round a scope goes under the rest of the HUD
full.Parent = gui.Parent

local function label(parent: Instance, props): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.GothamBold
	l.TextColor3 = Color3.new(1, 1, 1)
	l.TextStrokeTransparency = 0.5
	for k, v in props do
		(l :: any)[k] = v
	end
	l.Parent = parent
	return l
end

local function bar(y: number, color: Color3): (Frame, Frame)
	local back = Instance.new("Frame")
	back.AnchorPoint = Vector2.new(0.5, 0)
	back.Position = UDim2.new(0.5, 0, 0, y)
	back.Size = UDim2.fromOffset(320, 12)
	back.BackgroundColor3 = Color3.fromRGB(20, 24, 40)
	back.BackgroundTransparency = 0.3
	back.BorderSizePixel = 0
	back.Parent = gui
	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = color
	fill.BorderSizePixel = 0
	fill.Parent = back
	return back, fill
end
local shieldBar, shieldFill = bar(6, Color3.fromRGB(80, 230, 255))
local healthBar, healthFill = bar(22, Color3.fromRGB(255, 120, 90))

local ammoText = label(gui, { AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -24, 1, -20), Size = UDim2.fromOffset(300, 40), TextSize = 34, TextXAlignment = Enum.TextXAlignment.Right })
local weaponText = label(gui, { AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -24, 1, -60), Size = UDim2.fromOffset(300, 20), TextSize = 16, TextXAlignment = Enum.TextXAlignment.Right })
local scoreText = label(gui, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -24, 0, 4), Size = UDim2.fromOffset(300, 44), TextSize = 18, TextXAlignment = Enum.TextXAlignment.Right, TextYAlignment = Enum.TextYAlignment.Top, RichText = true })
local centerText = label(gui, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.35), Size = UDim2.fromOffset(600, 80), TextSize = 30, Text = "" })
-- Between matches, in place of the bars: who won, or when the next match starts.
local banner = label(gui, { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 2), Size = UDim2.fromOffset(600, 40), TextSize = 32, Text = "", Visible = false })
local grenadeText = label(gui, { AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -24, 1, -84), Size = UDim2.fromOffset(300, 20), TextSize = 16, TextXAlignment = Enum.TextXAlignment.Right, RichText = true })
-- On touch the corner belongs to the jump and fire buttons, so the ammo moves to the bottom middle, smaller. The grenades are
-- on their button (Touch.luau). Tapping the ammo reloads.
local ammoButton = Instance.new("TextButton")
ammoButton.Name = "AmmoTap"
ammoButton.AnchorPoint = Vector2.new(0.5, 1)
ammoButton.Position = UDim2.new(0.5, 0, 1, 0)
ammoButton.Size = UDim2.fromOffset(120, 48)
ammoButton.BackgroundTransparency = 1
ammoButton.Text = ""
ammoButton.Selectable = false
ammoButton.Parent = gui
Hud.ammoButton = ammoButton
local function placeAmmo()
	local touch = UserInputService.PreferredInput == Enum.PreferredInput.Touch
	local at = if touch then UDim2.new(0.5, 0, 1, -4) else UDim2.new(1, -24, 1, -20)
	for l, up in { [ammoText] = 0, [weaponText] = if touch then 26 else 40, [grenadeText] = 64 } do
		l.AnchorPoint = Vector2.new(if touch then 0.5 else 1, 1)
		l.Position = at - UDim2.fromOffset(0, up)
		l.TextXAlignment = if touch then Enum.TextXAlignment.Center else Enum.TextXAlignment.Right
	end
	ammoText.Size = UDim2.fromOffset(300, if touch then 26 else 40)
	ammoText.TextSize = if touch then 22 else 34
	weaponText.Size = UDim2.fromOffset(300, if touch then 16 else 20)
	weaponText.TextSize = if touch then 12 else 16
	for b, y in { [shieldBar] = 6, [healthBar] = if touch then 17 else 22 } do
		b.Size = UDim2.fromOffset(if touch then 200 else 320, if touch then 8 else 12)
		b.Position = UDim2.new(0.5, 0, 0, y)
	end
end
UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(placeAmmo)
placeAmmo()
-- On touch the THROW, SWAP and MELEE buttons reach up the right side, so the big text is smaller and starts under the bars.
local function placeCenter()
	local touch = UserInputService.PreferredInput == Enum.PreferredInput.Touch
	centerText.AnchorPoint = Vector2.new(0.5, if touch then 0 else 0.5)
	centerText.Position = if touch then UDim2.new(0.5, 0, 0, 64) else UDim2.fromScale(0.5, 0.35)
	centerText.Size = if touch then UDim2.fromOffset(250, 66) else UDim2.fromOffset(600, 80)
	centerText.TextSize = if touch then 17 else 30
	centerText.TextWrapped = touch
	centerText.TextYAlignment = if touch then Enum.TextYAlignment.Top else Enum.TextYAlignment.Center
end
UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(placeCenter)
placeCenter()
-- The swap prompt under the crosshair. It is a button, so it can be held down with a finger too.
local prompt = Instance.new("TextButton")
prompt.AnchorPoint = Vector2.new(0.5, 0.5)
prompt.Position = UDim2.fromScale(0.5, 0.64)
prompt.Size = UDim2.fromOffset(330, 36)
prompt.BackgroundColor3 = Color3.fromRGB(20, 24, 40)
prompt.BackgroundTransparency = 0.3
prompt.BorderSizePixel = 0
prompt.AutoButtonColor = false
prompt.Font = Enum.Font.GothamBold
prompt.TextSize = 16
prompt.TextColor3 = Color3.new(1, 1, 1)
prompt.Visible = false
prompt.Parent = gui
local promptFill = Instance.new("Frame")
promptFill.AnchorPoint = Vector2.new(0, 1)
promptFill.Position = UDim2.fromScale(0, 1)
promptFill.Size = UDim2.fromScale(0, 0.12)
promptFill.BackgroundColor3 = Color3.fromRGB(120, 240, 255)
promptFill.BorderSizePixel = 0
promptFill.Parent = prompt
Hud.promptButton = prompt
-- On touch it is narrower and ends left of the RELOAD button.
local function placePrompt()
	local touch = UserInputService.PreferredInput == Enum.PreferredInput.Touch
	prompt.AnchorPoint = Vector2.new(if touch then 1 else 0.5, 0.5)
	prompt.Position = UDim2.new(0.5, if touch then 75 else 0, 0.64, 0)
	prompt.Size = UDim2.fromOffset(if touch then 250 else 330, 36)
	prompt.TextSize = if touch then 14 else 16
end
UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(placePrompt)
placePrompt()
-- Hill Hop: how your hold on the hill is going, while you stand in it.
local hillText = label(gui, { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 40), Size = UDim2.fromOffset(400, 24), TextSize = 20, Text = "" })
local feed = Instance.new("Frame")
feed.BackgroundTransparency = 1
-- Under the score: Roblox's chat has the top left corner.
feed.AnchorPoint = Vector2.new(1, 0)
feed.Position = UDim2.new(1, -24, 0, 54)
feed.Size = UDim2.fromOffset(420, 200)
feed.Parent = gui
local list = Instance.new("UIListLayout")
list.SortOrder = Enum.SortOrder.LayoutOrder
list.HorizontalAlignment = Enum.HorizontalAlignment.Right
list.Parent = feed
-- On touch, only the last two lines, small, above the buttons.
local function placeFeed()
	local touch = UserInputService.PreferredInput == Enum.PreferredInput.Touch
	feed.Size = UDim2.fromOffset(420, if touch then 34 else 200)
	feed.ClipsDescendants = touch
	list.VerticalAlignment = if touch then Enum.VerticalAlignment.Bottom else Enum.VerticalAlignment.Top
end
UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(placeFeed)
placeFeed()

-- Crosshair: a small ring with a dot, Shockline cyan.
local cross = Instance.new("Frame")
cross.AnchorPoint = Vector2.new(0.5, 0.5)
cross.Position = UDim2.fromScale(0.5, 0.5)
cross.Size = UDim2.fromOffset(26, 26)
cross.BackgroundTransparency = 1
cross.Parent = full
local ring = Instance.new("UIStroke")
ring.Color = Color3.fromRGB(120, 240, 255)
ring.Thickness = 2
ring.Parent = cross
local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(1, 0)
corner.Parent = cross
local dot = Instance.new("Frame")
dot.AnchorPoint = Vector2.new(0.5, 0.5)
dot.Position = UDim2.fromScale(0.5, 0.5)
dot.Size = UDim2.fromOffset(4, 4)
dot.BackgroundColor3 = Color3.fromRGB(120, 240, 255)
dot.BorderSizePixel = 0
dot.Parent = cross
-- The Rail's scope: a round window with crosslines. The dark is one thick ring, wide enough for any screen.
local scope = Instance.new("Frame")
scope.AnchorPoint = Vector2.new(0.5, 0.5)
scope.Position = UDim2.fromScale(0.5, 0.5)
scope.Size = UDim2.fromScale(0.66, 0.66)
scope.SizeConstraint = Enum.SizeConstraint.RelativeYY
scope.BackgroundTransparency = 1
scope.Visible = false
scope.ZIndex = 0
scope.Parent = full
local scopeRound = Instance.new("UICorner")
scopeRound.CornerRadius = UDim.new(1, 0)
scopeRound.Parent = scope
local scopeDark = Instance.new("UIStroke")
scopeDark.Color = Color3.fromRGB(10, 4, 20)
scopeDark.Transparency = 0.04
scopeDark.Thickness = 3000
scopeDark.Parent = scope
for _, size in { UDim2.new(1, 0, 0, 1), UDim2.new(0, 1, 1, 0) } do
	local line = Instance.new("Frame")
	line.AnchorPoint = Vector2.new(0.5, 0.5)
	line.Position = UDim2.fromScale(0.5, 0.5)
	line.Size = size
	line.BackgroundColor3 = Color3.fromRGB(255, 63, 180)
	line.BorderSizePixel = 0
	line.Parent = scope
end
-- The hit marker: four ticks round the crosshair's ring, with a dark edge so they show on any wall.
local hitMark = Instance.new("Frame")
hitMark.Name = "HitMark"
hitMark.AnchorPoint = Vector2.new(0.5, 0.5)
hitMark.Position = UDim2.fromScale(0.5, 0.5)
hitMark.Size = UDim2.fromOffset(72, 72)
hitMark.BackgroundTransparency = 1
hitMark.Visible = false
hitMark.ZIndex = 5
hitMark.Parent = full
local hitScale = Instance.new("UIScale")
hitScale.Parent = hitMark
local ticks: { Frame } = {}
local tickEdges: { UIStroke } = {}
for i = 1, 4 do
	local angle = math.rad(i * 90 - 45)
	local tick = Instance.new("Frame")
	tick.AnchorPoint = Vector2.new(0.5, 0.5)
	tick.Position = UDim2.new(0.5, math.cos(angle) * 25, 0.5, math.sin(angle) * 25)
	tick.Size = UDim2.fromOffset(15, 4)
	tick.Rotation = i * 90 - 45
	tick.BorderSizePixel = 0
	tick.ZIndex = 5
	tick.Parent = hitMark
	local edge = Instance.new("UIStroke")
	edge.Color = Color3.fromRGB(10, 12, 24)
	edge.Thickness = 1.5
	edge.Parent = tick
	table.insert(ticks, tick)
	table.insert(tickEdges, edge)
end
local hurt = Instance.new("Frame")
hurt.Size = UDim2.fromScale(1, 1)
hurt.BackgroundColor3 = Color3.fromRGB(255, 40, 40)
hurt.BackgroundTransparency = 1
hurt.BorderSizePixel = 0
hurt.ZIndex = 0
hurt.Parent = full
-- XP for a kill, small and beside the crosshair. Quick kills add up in one number.
local gainText = label(full, { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0.5, 40, 0.5, 26), Size = UDim2.fromOffset(100, 20), TextSize = 16, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Color3.fromRGB(120, 240, 255), TextTransparency = 1, TextStrokeTransparency = 1 })
local GAIN_LASTS = 1.3 -- seconds, the last third of it fading
local gained, gainLeft = 0, 0
local hitAge, hurtFade, centerUntil = math.huge, 0, 0
-- The hit marker says what your shot did, and jumps out bigger the more it matters.
local HIT = {
	shield = { color = Color3.new(1, 1, 1), size = 0.9, stay = 0.12 },
	pop = { color = Color3.fromRGB(90, 235, 255), size = 1.25, stay = 0.22 },
	body = { color = Color3.fromRGB(255, 214, 60), size = 1, stay = 0.14 },
	kill = { color = Color3.fromRGB(255, 60, 60), size = 1.45, stay = 0.35 },
}
local HIT_FADE = 0.22 -- seconds, after it has stayed
local hitNow = HIT.shield
local hurtMost = 0.35
local fighting, scoped = true, false
local CYAN, RED = Color3.fromRGB(120, 240, 255), Color3.fromRGB(255, 70, 60)

-- Big text in the middle of the screen, for a few seconds.
function Hud.center(text: string, seconds: number, color: Color3?)
	centerText.Text = text
	centerText.TextColor3 = color or Color3.new(1, 1, 1)
	centerUntil = os.clock() + seconds
end

-- The grenades in words, or on touch the ammo as a button.
local function showExtras()
	local touch = UserInputService.PreferredInput == Enum.PreferredInput.Touch
	grenadeText.Visible = fighting and not touch
	ammoButton.Visible = fighting and touch
end
UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(showExtras)
showExtras()

-- Shows or hides what you only need in a fight. On the practice range nothing hurts you, so the banner stays in place of the
-- bars.
function Hud.setFighting(on: boolean, practising: boolean?)
	fighting = on
	for _, g in { shieldBar, healthBar, ammoText, weaponText, hillText } do
		g.Visible = on
	end
	showExtras()
	cross.Visible = on and not scoped
	scope.Visible = on and scoped
	prompt.Visible = prompt.Visible and on
	shieldBar.Visible = on and not practising
	healthBar.Visible = on and not practising
	banner.Visible = not on or practising == true
end

local function bannerText(left: number): string
	if workspace:GetAttribute("Phase") == "Lobby" then
		return `Next match in {left}`
	elseif player:GetAttribute("Practice") then
		return "Next match soon"
	elseif workspace:GetAttribute("WinnerId") == player.UserId then
		return "You win!"
	end
	return workspace:GetAttribute("Result") or ""
end

-- On touch a message (Progress.luau) takes the hill line's place for a moment.
function Hud.talking(on: boolean)
	local hide = on and UserInputService.PreferredInput == Enum.PreferredInput.Touch
	hillText.TextTransparency = if hide then 1 else 0
	hillText.TextStrokeTransparency = if hide then 1 else 0.5
end

function Hud.hill(text: string, color: Color3)
	hillText.Text = text
	hillText.TextColor3 = color
end

-- `text` in a team's colour, for RichText labels. Names can hold any characters, so the ones RichText reads are escaped.
local function inTeam(text: string, team: number?): string
	local safe = string.gsub(text, "[&<>]", { ["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;" })
	return if team then `<font color="#{T.Teams[team].color:ToHex()}">{safe}</font>` else safe
end

function Hud.feed(killer: string, victim: string, how: string, killerTeam: number?, victimTeam: number?)
	local touch = UserInputService.PreferredInput == Enum.PreferredInput.Touch
	local l = label(feed, { Size = UDim2.fromOffset(420, if touch then 17 else 22), TextSize = if touch then 13 else 16, TextXAlignment = Enum.TextXAlignment.Right, RichText = true,
		Text = if killer ~= "" and killer ~= victim then `{inTeam(killer, killerTeam)}  [{how}]  {inTeam(victim, victimTeam)}` else `{inTeam(victim, victimTeam)} died` })
	l.LayoutOrder = math.floor(os.clock() * 100)
	Debris:AddItem(l, 6)
end

-- reserve is nil for a gun that has none, like the Ion Cleaver and its battery. mag is "" for the core in Live Wire.
function Hud.ammo(weaponName: string, mag: number | string, reserve: number?, reloading: boolean)
	ammoText.Text = if reloading then "RELOADING" elseif reserve then `{mag}  /  {reserve}` else tostring(mag)
	weaponText.Text = weaponName
end

-- What you have of each kind, with the one you would throw next lit up.
function Hud.grenades(counts: { [string]: number }, up: string)
	local list = {}
	for _, kind in T.Grenades.order do
		local text = `{string.upper(T.Projectiles[kind].name)} {counts[kind]}`
		table.insert(list, if kind == up then `<font color="#78F0FF">{text}</font>` else `<font transparency="0.5">{text}</font>`)
	end
	grenadeText.Text = table.concat(list, "    ")
end

-- Looking down the Rail's scope.
function Hud.setScope(on: boolean)
	scoped = on
	cross.Visible = fighting and not on
	scope.Visible = fighting and on
end

-- "Hold E to swap for ...", with a bar that fills as you hold (0 to 1). No name hides it.
function Hud.swapPrompt(weaponName: string?, key: string, held: number)
	prompt.Visible = fighting and weaponName ~= nil
	if weaponName then
		prompt.Text = if key == "" then `Hold to swap for {weaponName}` else `Hold {key} to swap for {weaponName}`
		promptFill.Size = UDim2.fromScale(held, 0.12)
	end
end

-- You hit someone: white on a shield, big and cyan when it breaks, yellow on a body, big and red if it killed them.
function Hud.hit(kind: string)
	local new = HIT[kind]
	if hitAge < hitNow.stay and new.size < hitNow.size then
		return -- the rest of a burst doesn't hide the shot that broke the shield or killed
	end
	hitNow, hitAge = new, 0
	for _, tick in ticks do
		tick.BackgroundColor3 = new.color
	end
end

function Hud.gain(xp: number)
	gained = if gainLeft > 0 then gained + xp else xp
	gainLeft = GAIN_LASTS
	gainText.Text = `+{gained} XP`
end

-- You were hit: cyan while your shield takes it, red when it doesn't.
function Hud.hurt(kind: string)
	hurtFade = 1
	hurt.BackgroundColor3 = if kind == "shield" then Color3.fromRGB(80, 230, 255) else Color3.fromRGB(255, 40, 40)
	hurtMost = if kind == "shield" then 0.2 else 0.35
end

-- Your own score, in free-for-all.
local function ownScore(kills: number): string
	local limit = workspace:GetAttribute("ScoreLimit") or 15
	local held = player:GetAttribute("HillTime") -- only in Hill Hop and Live Wire
	return if held then `Held {held} / {limit} s` else `Kills {kills} / {limit}`
end

-- "Ember 12 - 9 Tide", each side in its colour.
local function teamScores(scores: string): string
	local points = string.split(scores, " - ")
	return `{inTeam(`Ember {points[1]}`, 1)} - {inTeam(`{points[2]} Tide`, 2)}`
end

-- The crosshair turns red while a shot, or an Ion Cleaver slash, would reach an enemy.
function Hud.onTarget(on: boolean)
	ring.Color = if on then RED else CYAN
	dot.BackgroundColor3 = if on then RED else CYAN
end

-- Every frame. Shields, health, score and clock come from attributes the server sets.
function Hud.step(dt: number, now: number, char: Model?)
	-- shields and health from the server
	if char then
		local sh = (char:GetAttribute("Shield") or T.maxShield) / T.maxShield
		local hp = (char:GetAttribute("Health") or T.maxHealth) / T.maxHealth
		shieldFill.Size = UDim2.fromScale(math.clamp(sh, 0, 1), 1)
		healthFill.Size = UDim2.fromScale(math.clamp(hp, 0, 1), 1)
		shieldFill.BackgroundColor3 = if sh <= 0 then Color3.fromRGB(255, 60, 60) else Color3.fromRGB(80, 230, 255)
	end

	local ls = player:FindFirstChild("leaderstats")
	local left = workspace:GetAttribute("TimeLeft") or 0
	local mode = workspace:GetAttribute("Mode") or ""
	local ts = workspace:GetAttribute("TeamScore")
	banner.Text = bannerText(left)
	scoreText.Text = `{mode}  {string.format("%d:%02d", left // 60, left % 60)}\n`
		.. (if ts then teamScores(ts) elseif ls then ownScore(ls.Kills.Value) else "")

	hitMark.Visible = hitAge < hitNow.stay + HIT_FADE
	if hitMark.Visible then
		local gone = math.clamp((hitAge - hitNow.stay) / HIT_FADE, 0, 1)
		hitScale.Scale = hitNow.size * (1 + 0.35 * math.max(0, 1 - hitAge / 0.08)) -- jumps in
		for i, tick in ticks do
			tick.BackgroundTransparency = gone
			tickEdges[i].Transparency = gone
		end
		hitAge += dt
	end
	if gainLeft > 0 then
		gainLeft = math.max(0, gainLeft - dt)
		local age = GAIN_LASTS - gainLeft
		local seen = math.min(1, gainLeft / (GAIN_LASTS / 3))
		gainText.TextTransparency = 1 - seen
		gainText.TextStrokeTransparency = 1 - seen * 0.5
		gainText.TextSize = 16 + 6 * math.max(0, 1 - age / 0.15)
		gainText.Position = UDim2.new(0.5, 40, 0.5, 26 - 8 * age / GAIN_LASTS)
	end
	hurtFade = math.max(0, hurtFade - dt * 2)
	hurt.BackgroundTransparency = 1 - hurtFade * hurtMost
	if now > centerUntil then
		centerText.Text = ""
	end
end

return Hud
