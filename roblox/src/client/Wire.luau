-- Draws Live Wire (server Wire.luau): the core where it lies, a beam to find it by, and a marker you can see through walls,
-- which says what to do about it. Whoever holds the core shows it in their hands (ViewModel, HeldGuns).
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Hitbox = require(Shared.Characters.Hitbox)
local CoreLook = require(script.Parent.CoreLook)
local Hud = require(script.Parent.Hud)
local S = T.S

local Wire = {}

local FLOAT = 0.9 * S -- how high the core floats over the floor
local BEAM = 40 * S
local AWAY = CFrame.new(0, -500, 0)

local folder = Instance.new("Folder")
folder.Name = "WireLook"

local core = CoreLook.make(1, Vector3.zero, true)
for _, d in core:GetDescendants() do
	if d:IsA("BasePart") then
		d.Anchored = true
	end
end
core.Parent = folder

local beam = Instance.new("Part")
beam.Name = "Beam"
beam.Shape = Enum.PartType.Cylinder
beam.Anchored = true
beam.CanCollide = false
beam.CanQuery = false
beam.CanTouch = false
beam.CastShadow = false
beam.Material = Enum.Material.Neon
beam.Transparency = 0.65
beam.Size = Vector3.new(BEAM, 0.6, 0.6) -- a cylinder's length is its X axis
beam.Parent = folder

-- The marker hangs on a part of its own: Roblox draws a billboard only while its part is on screen, whatever the offset,
-- and the beam's middle is far overhead.
local pin = Instance.new("Part")
pin.Name = "Pin"
pin.Anchored = true
pin.CanCollide = false
pin.CanQuery = false
pin.CanTouch = false
pin.CastShadow = false
pin.Transparency = 1
pin.Size = Vector3.one * 0.2
pin.Parent = folder

local marker = Instance.new("BillboardGui")
marker.Adornee = pin
marker.AlwaysOnTop = true
marker.LightInfluence = 0
marker.Size = UDim2.fromOffset(160, 44)
marker.Parent = folder
local text = Instance.new("TextLabel")
text.BackgroundTransparency = 1
text.Size = UDim2.fromScale(1, 1)
text.Font = Enum.Font.GothamBold
text.TextSize = 18
text.TextStrokeTransparency = 0.2
text.Parent = marker

local nextSpark = 0

local function findCarrier(): Model?
	for _, d in CollectionService:GetTagged("ShocklineUnit") do
		local hum = d:FindFirstChildOfClass("Humanoid")
		if d:GetAttribute("Gun") == "core" and hum and hum.Health > 0 and d:FindFirstChild("HumanoidRootPart") then
			return d :: Model
		end
	end
	return nil
end

-- Every frame.
function Wire.step(now: number)
	local part = workspace:FindFirstChild("ShocklineWire") :: BasePart?
	if not part then
		if folder.Parent then
			folder.Parent = nil
			Hud.hill("", T.Wire.color)
		end
		return
	end
	if not folder.Parent then
		folder.Parent = workspace
	end
	local owner = part:GetAttribute("Owner") or 0
	local loose = owner == 0
	local carrier = if loose then nil else findCarrier()
	local mine = Players.LocalPlayer.Character
	local yours = carrier ~= nil and carrier == mine
	local color = if loose then T.Wire.color elseif T.Teams[owner] then T.Teams[owner].color elseif yours then T.Held.mine else T.Held.theirs
	local feet = part.Position
	if carrier then
		feet = (carrier:FindFirstChild("HumanoidRootPart") :: BasePart).Position - Vector3.new(0, Hitbox.rootHeight(carrier), 0)
	end
	local at = feet + Vector3.new(0, FLOAT + math.sin(now * 2) * 0.1 * S, 0)
	core:PivotTo(if loose then CFrame.new(at) * CFrame.Angles(0, now * 2, 0) else AWAY)
	if loose and now >= nextSpark then
		nextSpark = now + 0.05
		CoreLook.spark(at, 1)
	end

	-- nothing to point you to while you have it yourself
	local shown = not yours and (loose or carrier ~= nil)
	marker.Enabled = shown
	beam.CFrame = if shown then CFrame.new(feet + Vector3.new(0, BEAM / 2, 0)) * CFrame.Angles(0, 0, math.pi / 2) else AWAY
	beam.Color = color
	pin.CFrame = if shown then CFrame.new(feet + Vector3.new(0, if loose then 1.8 * S else 2.8 * S, 0)) else AWAY
	text.TextColor3 = color
	local back = part:GetAttribute("ReturnsIn")
	text.Text = if not loose then (if Hitbox.areFoes(mine, carrier) then "KILL" else "ESCORT")
		elseif back and back <= 10 then `GRAB\ngoes back in {back}`
		else "GRAB"
	Hud.hill(if yours then "You have the Live Wire · Fire to swing it" else "", color)
end

return Wire
