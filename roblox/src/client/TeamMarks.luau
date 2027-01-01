-- Tells the two sides apart on any map: an outline in the team's colour round everyone, and a name over teammates, which
-- you can see through walls. Enemies get no name, and walls and smoke hide their outline. Free-for-all has neither.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Smoke = require(Shared.Smoke)
local Quality = require(script.Parent.Quality)

local player = Players.LocalPlayer

local TeamMarks = {}

-- The name sits just over the head. The crown (Crown.luau) goes there too, so on whoever wears it the name stands on top of that:
-- it is as big from far away as from close by, so it has to grow upward from the crown.
local function placeTag(char: Model)
	local tag = char:FindFirstChild("TeamName") :: BillboardGui?
	if tag then
		local crowned = char:GetAttribute("Crown") == true
		tag.StudsOffsetWorldSpace = Vector3.new(0, if crowned then 2.5 else 2.4, 0)
		tag.SizeOffset = Vector2.new(0, if crowned then 0.5 else 0)
	end
end

local function clear(char: Model)
	for _, name in { "TeamOutline", "TeamName" } do
		local old = char:FindFirstChild(name)
		if old then
			old:Destroy()
		end
	end
end

local function mark(char: Model)
	clear(char)
	local team = T.Teams[char:GetAttribute("Team")]
	local mine = player.Character
	if not team or not mine or char == mine then
		return
	end
	local line = Instance.new("Highlight")
	line.Name = "TeamOutline"
	line.FillTransparency = 1
	line.OutlineColor = team.color
	line.OutlineTransparency = 0
	line.DepthMode = Enum.HighlightDepthMode.Occluded
	line.Parent = char

	local head = char:FindFirstChild("Head")
	if not head or char:GetAttribute("Team") ~= mine:GetAttribute("Team") then
		return
	end
	local tag = Instance.new("BillboardGui")
	tag.Name = "TeamName"
	tag.Adornee = head
	tag.AlwaysOnTop = true
	tag.LightInfluence = 0
	tag.Size = UDim2.fromOffset(140, 34)
	local who = Players:GetPlayerFromCharacter(char)
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = UDim2.fromScale(1, 1)
	l.Font = Enum.Font.GothamBold
	l.TextSize = 14
	l.TextColor3 = team.color
	l.TextStrokeTransparency = 0.2
	l.TextYAlignment = Enum.TextYAlignment.Bottom
	l.Text = `{if who then who.DisplayName else char.Name}\n▼`
	l.Parent = tag
	tag.Parent = char
	placeTag(char)
end

local function markAll()
	for _, char in CollectionService:GetTagged("ShocklineUnit") do
		mark(char)
	end
end

-- The Team attribute can arrive after the body does, and who is a teammate changes with your own body.
local function watch(char: Model)
	local humanoid = char:WaitForChild("Humanoid", 10) :: Humanoid?
	if not humanoid or not char:WaitForChild("Head", 10) then
		return
	end
	humanoid.Died:Connect(function()
		clear(char)
	end)
	local function refresh()
		if char == player.Character then
			markAll()
		else
			mark(char)
		end
	end
	char:GetAttributeChangedSignal("Team"):Connect(refresh)
	char:GetAttributeChangedSignal("Crown"):Connect(function()
		placeTag(char)
	end)
	refresh()
end

-- Every frame: an outline would show through smoke, so an enemy in it loses theirs.
-- Outlines draw every fighter a second time, so a device at its limit does without: the trim still has the team's colour and
-- teammates their names. Hits still flash, which the same Highlight does (Impacts.luau).
function TeamMarks.step()
	local bare = Quality.level() <= 0.25
	local mine = player.Character
	local eye = workspace.CurrentCamera.CFrame.Position
	for _, char in CollectionService:GetTagged("ShocklineUnit") do
		local line = char:FindFirstChild("TeamOutline") :: Highlight?
		local chest = line and char:FindFirstChild("HumanoidRootPart") :: BasePart?
		if line and chest then
			local foe = not mine or char:GetAttribute("Team") ~= mine:GetAttribute("Team")
			local spared = bare and line.FillTransparency >= 1
			line.Enabled = not spared and not (foe and Smoke.hides(eye, chest.Position))
		end
	end
end

function TeamMarks.start()
	CollectionService:GetInstanceAddedSignal("ShocklineUnit"):Connect(watch)
	for _, char in CollectionService:GetTagged("ShocklineUnit") do
		task.spawn(watch, char)
	end
end

return TeamMarks
