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
gui.IgnoreGuiInset = true
gui.Parent = player:WaitForChild("PlayerGui")

-- The crosshair and the red flash ignore the notch: the crosshair must sit exactly where shots go, the middle of the view.
local full = Instance.new("ScreenGui")
full.Name = "ShocklineView"
full.ResetOnSpawn = false
full.ScreenInsets = Enum.ScreenInsets.None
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
local shieldBar, shieldFill = bar(18, Color3.fromRGB(80, 230, 255))
local healthBar, healthFill = bar(34, Color3.fromRGB(255, 120, 90))

local ammoText = label(gui, { AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -24, 1, -20), Size = UDim2.fromOffset(300, 40), TextSize = 34, TextXAlignment = Enum.TextXAlignment.Right })
local weaponText = label(gui, { AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -24, 1, -60), Size = UDim2.fromOffset(300, 20), TextSize = 16, TextXAlignment = Enum.TextXAlignment.Right })
local scoreText = label(gui, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -24, 0, 16), Size = UDim2.fromOffset(300, 44), TextSize = 18, TextXAlignment = Enum.TextXAlignment.Right, TextYAlignment = Enum.TextYAlignment.Top, RichText = true })
local centerText = label(gui, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.35), Size = UDim2.fromOffset(600, 80), TextSize = 30, Text = "" })
-- On touch the corner belongs to the jump and fire buttons, so the ammo moves to the bottom middle.
local function placeAmmo()
	local touch = UserInputService.PreferredInput == Enum.PreferredInput.Touch
	local at = if touch then UDim2.new(0.5, 0, 1, -8) else UDim2.new(1, -24, 1, -20)
	for i, l in { ammoText, weaponText } do
		l.AnchorPoint = Vector2.new(if touch then 0.5 else 1, 1)
		l.Position = at - UDim2.fromOffset(0, (i - 1) * 40)
		l.TextXAlignment = if touch then Enum.TextXAlignment.Center else Enum.TextXAlignment.Right
	end
end
UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(placeAmmo)
placeAmmo()
-- Between matches, in place of the bars: who won, or when the next match starts.
local banner = label(gui, { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 14), Size = UDim2.fromOffset(600, 40), TextSize = 32, Text = "", Visible = false })
-- Hill Hop: how your hold on the hill is going, while you stand in it.
local hillText = label(gui, { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 52), Size = UDim2.fromOffset(400, 24), TextSize = 20, Text = "" })
local feed = Instance.new("Frame")
feed.BackgroundTransparency = 1
-- Under the score: Roblox's chat has the top left corner.
feed.AnchorPoint = Vector2.new(1, 0)
feed.Position = UDim2.new(1, -24, 0, 66)
feed.Size = UDim2.fromOffset(420, 200)
feed.Parent = gui
local list = Instance.new("UIListLayout")
list.SortOrder = Enum.SortOrder.LayoutOrder
list.HorizontalAlignment = Enum.HorizontalAlignment.Right
list.Parent = feed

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
local hitMark = label(full, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(40, 40), TextSize = 36, Text = "×", TextTransparency = 1, TextStrokeTransparency = 1 })
local hurt = Instance.new("Frame")
hurt.Size = UDim2.fromScale(1, 1)
hurt.BackgroundColor3 = Color3.fromRGB(255, 40, 40)
hurt.BackgroundTransparency = 1
hurt.BorderSizePixel = 0
hurt.ZIndex = 0
hurt.Parent = full
local hitFade, hurtFade, centerUntil = 0, 0, 0

-- Big text in the middle of the screen, for a few seconds.
function Hud.center(text: string, seconds: number, color: Color3?)
	centerText.Text = text
	centerText.TextColor3 = color or Color3.new(1, 1, 1)
	centerUntil = os.clock() + seconds
end

-- Shows or hides what you only need in a fight.
function Hud.setFighting(on: boolean)
	for _, g in { shieldBar, healthBar, ammoText, weaponText, cross, hillText } do
		g.Visible = on
	end
	banner.Visible = not on
end

local function bannerText(left: number): string
	if workspace:GetAttribute("Phase") == "Lobby" then
		return `Next match in {left}`
	elseif workspace:GetAttribute("WinnerId") == player.UserId then
		return "You win!"
	end
	return workspace:GetAttribute("Result") or ""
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
	local l = label(feed, { Size = UDim2.fromOffset(420, 22), TextSize = 16, TextXAlignment = Enum.TextXAlignment.Right, RichText = true,
		Text = if killer ~= "" and killer ~= victim then `{inTeam(killer, killerTeam)}  [{how}]  {inTeam(victim, victimTeam)}` else `{inTeam(victim, victimTeam)} died` })
	l.LayoutOrder = math.floor(os.clock() * 100)
	Debris:AddItem(l, 6)
end

function Hud.ammo(weaponName: string, mag: number, reserve: number, reloading: boolean)
	ammoText.Text = if reloading then "RELOADING" else `{mag}  /  {reserve}`
	weaponText.Text = weaponName
end

-- You hit someone (red if it killed them).
function Hud.hit(killed: boolean)
	hitFade = 1
	hitMark.TextColor3 = if killed then Color3.fromRGB(255, 80, 80) else Color3.new(1, 1, 1)
end

-- You were hit.
function Hud.hurt()
	hurtFade = 1
end

-- "Ember 12 - 9 Tide", each side in its colour.
local function teamScores(scores: string): string
	local points = string.split(scores, " - ")
	return `{inTeam(`Ember {points[1]}`, 1)} - {inTeam(`{points[2]} Tide`, 2)}`
end

-- The crosshair turns red while a shot would hit an enemy.
function Hud.onTarget(on: boolean)
	local color = if on then Color3.fromRGB(255, 60, 60) else Color3.fromRGB(120, 240, 255)
	ring.Color = color
	dot.BackgroundColor3 = color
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
		.. (if ts then teamScores(ts) elseif ls then `Kills {ls.Kills.Value} / {workspace:GetAttribute("ScoreLimit") or 15}` else "")

	hitFade = math.max(0, hitFade - dt * 4)
	hitMark.TextTransparency = 1 - hitFade
	hurtFade = math.max(0, hurtFade - dt * 2)
	hurt.BackgroundTransparency = 1 - hurtFade * 0.35
	if now > centerUntil then
		centerText.Text = ""
	end
end

return Hud
