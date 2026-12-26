-- The Chill Ray's frost: it creeps in from the edges of your own screen, and flakes fall off anyone else who is chilled.
-- The server keeps how cold everyone is in the Chill attribute of their character, 0 to 1.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local T = require(ReplicatedStorage:WaitForChild("Shockline").Tuning)
local Quality = require(script.Parent.Quality)
local S = T.S

local player = Players.LocalPlayer

local Frost = {}

local ICE = Color3.fromRGB(215, 242, 255)
local RATE = 26 -- flakes a second when frozen through

-- ---------------------------------------------------------------- your screen
local gui = Instance.new("ScreenGui")
gui.Name = "ShocklineFrost"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.DisplayOrder = -2 -- under the rest of the HUD
gui.Enabled = false
local cold = Instance.new("CanvasGroup") -- fades all four edges as one
cold.Size = UDim2.fromScale(1, 1)
cold.BackgroundTransparency = 1
cold.GroupTransparency = 1
cold.Parent = gui
for _, edge in {
	{ x = 0, y = 0, w = 0.24, h = 1, turn = 0 }, { x = 0.76, y = 0, w = 0.24, h = 1, turn = 180 }, -- left, right
	{ x = 0, y = 0, w = 1, h = 0.3, turn = 90 }, { x = 0, y = 0.7, w = 1, h = 0.3, turn = 270 }, -- top, bottom
} do
	local f = Instance.new("Frame")
	f.Position = UDim2.fromScale(edge.x, edge.y)
	f.Size = UDim2.fromScale(edge.w, edge.h)
	f.BackgroundColor3 = ICE
	f.BorderSizePixel = 0
	local fade = Instance.new("UIGradient")
	fade.Rotation = edge.turn
	fade.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(0.35, 0.6), NumberSequenceKeypoint.new(1, 1),
	})
	fade.Parent = f
	f.Parent = cold
end
gui.Parent = player:WaitForChild("PlayerGui")

local shown = 0

-- ---------------------------------------------------------------- everyone else
local function flakes(body: BasePart): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Name = "Frost"
	e.Color = ColorSequence.new(ICE)
	e.LightEmission = 0.8
	e.LightInfluence = 0
	e.Size = NumberSequence.new(0.09 * S, 0.02 * S)
	e.Transparency = NumberSequence.new(0.1, 1)
	e.Lifetime = NumberRange.new(0.5, 0.9)
	e.Speed = NumberRange.new(0.2 * S, 0.8 * S)
	e.SpreadAngle = Vector2.new(180, 180)
	e.Acceleration = Vector3.new(0, -2.5 * S, 0)
	e.Rate = 0
	e.Parent = body
	return e
end

-- Every frame.
function Frost.step(dt: number)
	local mine = player.Character
	for _, char in CollectionService:GetTagged("ShocklineUnit") do
		local body = char ~= mine and char:FindFirstChild("UpperTorso")
		if body then
			local chill = char:GetAttribute("Chill") or 0
			local e = body:FindFirstChild("Frost") :: ParticleEmitter?
			if chill > 0 and not e then
				e = flakes(body :: BasePart)
			end
			if e then
				e.Rate = RATE * chill * Quality.level()
			end
		end
	end
	local hum = mine and mine:FindFirstChildOfClass("Humanoid")
	local chill = if mine and hum and hum.Health > 0 then mine:GetAttribute("Chill") or 0 else 0
	shown += (chill - shown) * math.min(1, dt * 12) -- the server sends it in steps
	gui.Enabled = shown > 0.01
	cold.GroupTransparency = 1 - math.min(0.85, shown * 0.9)
end

return Frost
