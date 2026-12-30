-- The same hitbox for every player and bot, whatever their avatar looks like. Sizes come from rayEntity in src/game.js:
-- a head ball and a body box. Roblox bodies hold their arms further out than the Mk2, so there is an arm box too.
--
-- The boxes hang off the HumanoidRootPart, measured from the feet, so poses and body shapes never move them. Avatar parts
-- can't be left out of raycasts one by one (the Humanoid keeps turning collision back on for the head and torso), so shots
-- must use Hitbox.shotParams, which only sees the map and these boxes.
local CollectionService = game:GetService("CollectionService")

local Party = require(script.Parent.Parent.Party)
local T = require(script.Parent.Parent.Tuning)
local S = T.S

local Hitbox = {}

local TAG = "ShocklineHitbox"
Hitbox.TAG = TAG
Hitbox.HEAD = 1.6 * S -- height of the middle of the head above the feet, and so of the eyes, however big the head is
Hitbox.CHEST = 1.15 * S -- a good height to aim at the body

local BOXES = {
	{ name = "Head", shape = Enum.PartType.Ball, size = Vector3.new(0.48, 0.48, 0.48), y = 1.6 }, -- shots look for this name
	{ name = "Body", shape = Enum.PartType.Block, size = Vector3.new(0.76, 1.42, 0.76), y = 0.71 },
	{ name = "Arms", shape = Enum.PartType.Block, size = Vector3.new(1.1, 0.54, 0.4), y = 1.07 },
}

-- How far the middle of the HumanoidRootPart is above the ground.
function Hitbox.rootHeight(char: Model): number
	local hum = char:FindFirstChildOfClass("Humanoid") :: Humanoid
	local root = char:FindFirstChild("HumanoidRootPart") :: BasePart
	return hum.HipHeight + root.Size.Y / 2
end

-- Where to aim at the head: higher when Funhouse has made it bigger.
function Hitbox.headHeight(): number
	local _, _, rise = Party.head()
	return Hitbox.HEAD + rise
end

function Hitbox.attach(char: Model)
	local old = char:FindFirstChild("Hitbox")
	if old then
		old:Destroy()
	end
	local root = char:FindFirstChild("HumanoidRootPart") :: BasePart
	local hum = char:FindFirstChildOfClass("Humanoid") :: Humanoid
	local feet = -Hitbox.rootHeight(char)
	local folder = Instance.new("Folder")
	folder.Name = "Hitbox"
	local _, bigger = Party.head()
	for _, b in BOXES do
		local head = b.name == "Head"
		local p = Instance.new("Part")
		p.Name = b.name
		p.Shape = b.shape
		p.Size = b.size * S * (if head then bigger else 1)
		p.Transparency = 1
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = true
		p.CastShadow = false
		p.Massless = true
		local at = CFrame.new(0, feet + (if head then Hitbox.headHeight() else b.y * S), 0)
		p.CFrame = root.CFrame * at
		p.Parent = folder
		local w = Instance.new("Weld")
		w.Part0, w.Part1 = root, p
		w.C0 = at
		w.Parent = p
	end
	folder.Parent = char
	CollectionService:AddTag(folder, TAG)
	hum.Died:Once(function()
		folder:Destroy() -- a body on the floor doesn't stop shots
	end)
end

-- The character whose hitbox a shot hit, or nil if it hit the map.
function Hitbox.ownerOf(part: Instance): Model?
	local folder = part.Parent
	return if folder and folder.Name == "Hitbox" then folder.Parent :: Model? else nil
end

-- Are these two characters on different sides? In free-for-all nobody has a team.
function Hitbox.areFoes(a: Model?, b: Model?): boolean
	local team = a and a:GetAttribute("Team")
	return a ~= b and (team == nil or b == nil or b:GetAttribute("Team") ~= team)
end

-- Everyone's hitbox folder; its Parent is the character.
function Hitbox.all(): { Instance }
	return CollectionService:GetTagged(TAG)
end

-- What a shot can hit: the map and everyone's hitbox except the shooter's.
function Hitbox.shotParams(shooter: Model?): RaycastParams
	local list: { Instance } = {}
	local map = workspace:FindFirstChild("ShocklineMap")
	if map then
		table.insert(list, map:FindFirstChild("Collision") :: Instance)
	end
	for _, folder in Hitbox.all() do
		if folder.Parent ~= shooter then
			table.insert(list, folder)
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = list
	return params
end

return Hitbox
