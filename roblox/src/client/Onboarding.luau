-- The first minutes: short tips that teach by doing. Each waits until it is useful (melee when an enemy is close, health
-- when you are hurt), shows one at a time, and is ticked off as soon as you do it. Anything you do before its tip comes up is
-- never explained, so people who know shooters hardly see any.
-- Only for players the server marks as new (the Newcomer attribute, server Newcomers.luau).
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Hitbox = require(Shared.Characters.Hitbox)
local Pickups = require(script.Parent.Pickups)
local Touch = require(script.Parent.Touch)
local Weapons = require(script.Parent.Weapons)
local S = T.S

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local Onboarding = {}

local NAVY, CYAN, GREEN = Color3.fromRGB(20, 24, 40), Color3.fromRGB(120, 240, 255), Color3.fromRGB(120, 255, 160)
local EVERY = 0.15 -- seconds between looks at what is going on
local GAP = 1.5 -- seconds of rest between two tips
local PRAISE = 0.9 -- seconds a ticked-off tip stays up

-- What each control is called on what you are holding. On touch the buttons have no words, so the one in the tip glows.
local KEYS = {
	fire = { "Left mouse", "RT", "The glowing button" },
	melee = { "F", "B", "the glowing button" },
	throw = { "G", "LB", "The glowing button" },
	take = { "E", "X", "the prompt" },
}
local function key(name: string): string
	local using = UserInputService.PreferredInput
	local i = if using == Enum.PreferredInput.Touch then 3 elseif using == Enum.PreferredInput.Gamepad then 2 else 1
	return `<font color="#78F0FF">{KEYS[name][i]}</font>`
end

-- ---------------------------------------------------------------- what is going on
type Now = {
	fighting: boolean, -- on the map, not on the practice range
	shield: number,
	health: number,
	foe: number, -- studs to the nearest enemy in front of you
	time: number, -- seconds you have been armed, over all lives
	pad: BasePart?, -- where the tip on screen points
}
local seen = { hit = 0, broke = 0, down = 0, healed = 0 } -- shots that landed, shields you broke, times yours was gone, health packs
local armedFor = 0

local function nearestFoe(me: Model): number
	local best = math.huge
	local eye = camera.CFrame
	for _, char in CollectionService:GetTagged("ShocklineUnit") do
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum and hum.Health > 0 and Hitbox.areFoes(me, char :: Model) then
			local off = (char :: Model):GetPivot().Position - eye.Position
			if math.abs(off.Y) < 2 * S and off.Unit:Dot(eye.LookVector) > 0.6 then
				best = math.min(best, off.Magnitude)
			end
		end
	end
	return best
end

local function hasPowerWeapon(): boolean
	for id, d in T.Weapons do
		if d.power and Weapons.has(id) then
			return true
		end
	end
	return false
end

-- ---------------------------------------------------------------- the tips, most urgent first
type Tip = {
	text: (Now) -> string,
	when: (Now) -> boolean, -- worth showing now?
	done: (Now) -> boolean,
	most: number, -- seconds on screen, in all, before it gives up
	urgent: boolean?, -- takes the place of another tip
	button: string?, -- the on-screen button that glows meanwhile
	pad: string?, -- points at the nearest pad of this kind
	shown: number?, -- seconds so far
	over: boolean?,
}
local TIPS: { Tip } = {
	{
		text = function() return "Your shield is down. <b>Get behind cover</b> and it recharges." end,
		when = function(n) return n.fighting and n.shield <= 0 end,
		done = function(n) return seen.down > 0 and n.shield > 0 end,
		most = 10, urgent = true,
	},
	{
		text = function() return `{key("fire")} to shoot. The crosshair turns red on an enemy.` end,
		when = function() return true end,
		done = function() return seen.hit > 0 end,
		most = 15, button = "Fire",
	},
	{
		text = function() return `Close enough: {key("melee")} to hit them. From behind it kills in one.` end,
		when = function(n) return n.fighting and n.foe < 6 * S end,
		done = function() return Weapons.used.melee > 0 end,
		most = 10, button = "Melee",
	},
	{
		text = function() return "Cyan sparks are their shield. <b>Break it, then aim for the head.</b>" end,
		when = function(n) return n.fighting and seen.hit > 0 end,
		done = function() return seen.broke > 0 end,
		most = 10,
	},
	{
		text = function() return "Shields come back, health doesn't. <b>Walk over a green pad</b> to heal." end,
		when = function(n) return n.fighting and n.health < T.maxHealth and n.shield > 0 and n.pad ~= nil end,
		done = function() return seen.healed > 0 end,
		most = 20, pad = "health",
	},
	{
		text = function() return `Power weapon on that pad. Walk up and hold {key("take")} to take it.` end,
		when = function(n) return n.fighting and n.time > 12 and n.foe > 12 * S and n.pad ~= nil end,
		done = hasPowerWeapon,
		most = 25, pad = "weapon",
	},
	{
		text = function() return `{key("throw")} to throw a grenade. It clears corners.` end,
		when = function(n) return n.fighting and n.time > 25 and n.foe < 25 * S end,
		done = function() return Weapons.used.throw > 0 end,
		most = 10, button = "Throw",
	},
}

-- ---------------------------------------------------------------- on screen
local gui = Instance.new("ScreenGui")
gui.Name = "ShocklineTips"
gui.ResetOnSpawn = false
gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
gui.DisplayOrder = 3
gui.Parent = player:WaitForChild("PlayerGui")

local card = Instance.new("TextLabel")
card.BackgroundColor3 = NAVY
card.BackgroundTransparency = 0.15
card.Font = Enum.Font.GothamMedium
card.TextColor3 = Color3.new(1, 1, 1)
card.TextWrapped = true
card.RichText = true
card.Visible = false
card.Parent = gui
local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 10)
corner.Parent = card
local edge = Instance.new("UIStroke")
edge.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
edge.Thickness = 2
edge.Color = CYAN
edge.Parent = card
local pad = Instance.new("UIPadding")
pad.PaddingLeft, pad.PaddingRight = UDim.new(0, 12), UDim.new(0, 12)
pad.Parent = card

-- Bottom middle; on touch the ammo is there, so the left edge, under the menu button.
local function place()
	local touch = UserInputService.PreferredInput == Enum.PreferredInput.Touch
	card.AnchorPoint = if touch then Vector2.new(0, 0.5) else Vector2.new(0.5, 1)
	card.Position = if touch then UDim2.fromOffset(12, 102) else UDim2.new(0.5, 0, 1, -64)
	card.Size = if touch then UDim2.fromOffset(210, 76) else UDim2.fromOffset(520, 48)
	card.TextSize = if touch then 14 else 18
end

-- An arrow over the pad a tip is about, seen through walls.
local marker = Instance.new("BillboardGui")
marker.Name = "TipMarker"
marker.AlwaysOnTop = true
marker.LightInfluence = 0
marker.Size = UDim2.fromOffset(120, 44)
marker.StudsOffsetWorldSpace = Vector3.new(0, 1.9 * S, 0)
marker.Enabled = false
marker.ResetOnSpawn = false
marker.Parent = gui.Parent
local markerText = Instance.new("TextLabel")
markerText.BackgroundTransparency = 1
markerText.Size = UDim2.fromScale(1, 1)
markerText.Font = Enum.Font.GothamBold
markerText.TextSize = 18
markerText.TextColor3 = GREEN
markerText.TextStrokeTransparency = 0.2
markerText.TextYAlignment = Enum.TextYAlignment.Bottom
markerText.Parent = marker

-- "to your left" when the pad is out of view.
local function whichWay(at: Vector3): string
	local rel = camera.CFrame:PointToObjectSpace(at)
	if rel.Z < 0 and math.abs(rel.X) < -rel.Z then
		return ""
	end
	return if rel.X < 0 then "  ◀ left" else "  right ▶"
end

-- ---------------------------------------------------------------- one at a time
local current: Tip? = nil
local praiseUntil, restUntil = 0, 0

local function hide()
	current = nil
	Touch.setGlow(nil)
	card.Visible = false
	marker.Enabled = false
end

local function finish(now: number)
	if current then
		current.over = true
		edge.Color = GREEN
		card.Text = `<font color="#78FFA0">✓</font>  {card.Text}`
		marker.Enabled = false
		Touch.setGlow(nil)
		current = nil
		praiseUntil, restUntil = now + PRAISE, now + PRAISE + GAP
	end
end

local lastLook = 0

-- Every frame. `char` is your character while you can shoot, on the map or on the practice range.
function Onboarding.step(now: number, char: Model?, practising: boolean)
	local since = now - lastLook
	if since < EVERY then
		return
	end
	lastLook = now
	if player:GetAttribute("Newcomer") ~= true or not char then
		if card.Visible then
			hide()
		end
		return
	end
	since = math.min(since, 1) -- after a death or a lobby, not the whole time away
	armedFor += if practising then 0 else since
	local eye = camera.CFrame.Position
	local n: Now = {
		fighting = not practising,
		shield = char:GetAttribute("Shield") or T.maxShield,
		health = char:GetAttribute("Health") or T.maxHealth,
		foe = nearestFoe(char),
		time = armedFor,
	}
	if n.shield <= 0 and n.fighting then
		seen.down += 1
	end

	local left = false
	for _, tip in TIPS do
		if not tip.over and tip ~= current and tip.done(n) then
			tip.over = true -- found out without being told
		end
		left = left or not tip.over
	end
	if current then
		current.shown = (current.shown or 0) + since
		if current.done(n) then
			finish(now)
		elseif current.shown :: number >= current.most then
			current.over = true
			hide()
			restUntil = now + GAP
		end
	elseif card.Visible and now >= praiseUntil then
		card.Visible = false
	end
	if not left then
		return
	end

	for _, tip in TIPS do
		if tip == current then
			break
		elseif not tip.over and (tip.urgent or (not current and now >= restUntil)) then
			n.pad = if tip.pad then Pickups.nearest(tip.pad, eye) else nil
			if tip.when(n) then
				current = tip
				edge.Color = CYAN
				break
			end
		end
	end
	if current then
		local at = if current.pad then Pickups.nearest(current.pad, eye) else nil
		card.Text = current.text(n) .. (if at then whichWay(at.Position) else "")
		card.Visible = true
		Touch.setGlow(current.button)
		marker.Enabled = at ~= nil
		if at then
			marker.Adornee = at
			markerText.Text = `{math.floor((at.Position - eye).Magnitude / S)} m\n▼`
		end
	end
end

-- One of your shots or strikes landed on someone, or on a practice target.
function Onboarding.landed()
	seen.hit += 1
end

-- From the server: you broke someone's shield.
function Onboarding.broke()
	seen.broke += 1
end

-- You took a health pack.
function Onboarding.healed()
	seen.healed += 1
end

function Onboarding.start()
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(place)
	place()
end

return Onboarding
