-- Draws the hill in Hill Hop where the server says it is (server Hill.luau): a ring on the floor, a faint wall, a beam to
-- find it by, and a marker you can see through walls. All of it takes the colour of whoever holds it.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local T = require(ReplicatedStorage:WaitForChild("Shockline").Tuning)
local Hud = require(script.Parent.Hud)
local S = T.S
local H = T.Hill

local Hill = {}

local SEGMENTS = 32
local WHITE, RED = Color3.new(1, 1, 1), Color3.fromRGB(255, 79, 106)

local function piece(parent: Instance, size: Vector3, cf: CFrame, transparency: number, shape: Enum.PartType?): BasePart
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Shape = shape or Enum.PartType.Block
	p.Size = size
	p.CFrame = cf
	p.Transparency = transparency
	p.Parent = parent
	return p
end

local parts: { BasePart } = {}
local model = Instance.new("Model")
model.Name = "HillLook"
local center = Instance.new("Part") -- what the model is moved by
center.Anchored = true
center.CanCollide = false
center.CanQuery = false
center.CanTouch = false
center.Transparency = 1
center.Size = Vector3.one * 0.2
center.CFrame = CFrame.new()
center.Parent = model
model.PrimaryPart = center
for i = 1, SEGMENTS do
	local turn = CFrame.Angles(0, i / SEGMENTS * 2 * math.pi, 0)
	local length = 2 * math.pi * H.radius / SEGMENTS + 0.05
	table.insert(parts, piece(model, Vector3.new(length, 0.12, 0.5), turn * CFrame.new(0, 0.12, H.radius), 0.1))
end
local upright = CFrame.Angles(0, 0, math.rad(90)) -- a cylinder's length is its X axis
table.insert(parts, piece(model, Vector3.new(H.height, H.radius * 2, H.radius * 2), CFrame.new(0, H.height / 2, 0) * upright, 0.88, Enum.PartType.Cylinder))
table.insert(parts, piece(model, Vector3.new(40 * S, 0.8, 0.8), CFrame.new(0, 20 * S, 0) * upright, 0.65, Enum.PartType.Cylinder))

local marker = Instance.new("BillboardGui")
marker.Adornee = center
marker.AlwaysOnTop = true
marker.LightInfluence = 0
marker.Size = UDim2.fromOffset(140, 44)
marker.StudsOffsetWorldSpace = Vector3.new(0, H.height + 0.6 * S, 0)
marker.Parent = model
local text = Instance.new("TextLabel")
text.BackgroundTransparency = 1
text.Size = UDim2.fromScale(1, 1)
text.Font = Enum.Font.GothamBold
text.TextSize = 18
text.TextStrokeTransparency = 0.2
text.Parent = marker

local shown: Color3? = nil

local function stateColor(owner: number, holder: number?, now: number): Color3
	if owner == 3 then
		return if now * 4 % 2 < 1 then WHITE else RED
	elseif T.Teams[owner] then
		return T.Teams[owner].color
	elseif owner == 4 then
		return if holder == Players.LocalPlayer.UserId then T.Held.mine else T.Held.theirs
	end
	return H.color
end

-- Whether your feet are in the zone: the same test as the server's.
local function inside(char: Model?, spot: Vector3): boolean
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hum or not root or hum.Health <= 0 then
		return false
	end
	local off = root.Position - Vector3.new(0, hum.HipHeight + root.Size.Y / 2, 0) - spot
	return Vector2.new(off.X, off.Z).Magnitude <= H.radius and off.Y > -1 * S and off.Y < H.height
end

-- Every frame.
function Hill.step(now: number, char: Model?)
	local zone = workspace:FindFirstChild("ShocklineHill") :: BasePart?
	if not zone then
		if model.Parent then
			model.Parent = nil
			Hud.hill("", WHITE)
		end
		return
	end
	if not model.Parent then
		model.Parent = workspace
	end
	if center.Position ~= zone.Position then
		model:PivotTo(CFrame.new(zone.Position))
	end
	local owner = zone:GetAttribute("Owner") or 0
	local color = stateColor(owner, zone:GetAttribute("Holder"), now)
	if color ~= shown then
		shown = color
		for _, p in parts do
			p.Color = color
		end
		text.TextColor3 = color
	end
	local here = inside(char, zone.Position)
	local left = zone:GetAttribute("MovesIn") or 0
	text.Text = (if here then "" else "HILL") .. (if left <= 10 then `\nmoves in {left}` else "")
	Hud.hill(if not here then "" elseif owner == 3 then "Contested" else "Holding the hill", color)
end

return Hill
