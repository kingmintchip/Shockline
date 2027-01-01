-- Spawning: where a unit comes in, and setting up its character.
local CollectionService = game:GetService("CollectionService")
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Armor = require(Shared.Characters.Armor)
local BigParts = require(Shared.Characters.BigParts)
local Hitbox = require(Shared.Characters.Hitbox)
local Party = require(Shared.Party)
local Spaceman = require(Shared.Spaceman)
local Bots = require(script.Parent.Bots)
local Cosmetics = require(script.Parent.Cosmetics)
local Events = require(script.Parent.Events)
local Match = require(script.Parent.Match)
local Newcomers = require(script.Parent.Newcomers)
local Units = require(script.Parent.Units)
local World = require(script.Parent.World)
local S = T.S

local Spawns = {}

local FIRST_FIGHT = 16 * S -- how far from the nearest enemy a newcomer would best land

-- Pick the spawn whose nearest living enemy is farthest away (own team's spawns first in team mode). For someone's very
-- first life, pick the one nearest a fight instead, but not on top of it. Also returns where to look.
local function pickSpawn(u): (Vector3, Vector3)
	local first = Newcomers.isFirstLife(u)
	local list = {}
	local ti = Units.teamIndex(u)
	for _, m in World.root.Markers:GetChildren() do
		if m:GetAttribute("Kind") == "Spawn" then
			local sub = m:GetAttribute("Sub")
			if ti == nil or sub == T.Teams[ti].name then
				table.insert(list, m.Position)
			end
		end
	end
	local look = Vector3.zero -- the middle of the map
	local best, bestScore = list[1] or Vector3.new(0, 5, 0), -math.huge
	for _, pos in list do
		local nearest, foe = 60 * S, nil
		for other, st in Units.state do
			local c = other.Character
			if st.alive and c and c.Parent and Units.isFoe(u, other) then
				local d = (c:GetPivot().Position - pos).Magnitude
				if d < nearest then
					nearest, foe = d, c:GetPivot().Position
				end
			end
		end
		local score = if first then -math.abs(nearest - FIRST_FIGHT) else nearest + math.random() * 4 * S
		if score > bestScore then
			best, bestScore = pos, score
			look = if first and foe then foe else Vector3.zero
		end
	end
	return best, look
end

local function makeBotCharacter(u): Model?
	local char = Spaceman.new()
		or Players:CreateHumanoidModelFromDescription(Instance.new("HumanoidDescription"), Enum.HumanoidRigType.R15)
	char.Name = u.DisplayName
	return char
end

-- Who bumps into whom: ragdolls touch the map, but no fighter and no other ragdoll.
for _, name in { "Fighters", "Ragdolls" } do
	PhysicsService:RegisterCollisionGroup(name)
end
PhysicsService:CollisionGroupSetCollidable("Ragdolls", "Fighters", false)
PhysicsService:CollisionGroupSetCollidable("Ragdolls", "Ragdolls", false)

local function setGroup(char: Model, name: string)
	for _, d in char:GetDescendants() do
		if d:IsA("BasePart") then
			d.CollisionGroup = name
		end
	end
end

-- Sets a new character's movement and stands it at `pos`, looking toward `look`. Paint it first: armor changes its height.
function Spawns.place(char: Model, pos: Vector3, look: Vector3)
	local hum = char:WaitForChild("Humanoid") :: Humanoid
	hum.WalkSpeed = T.walkSpeed
	hum.UseJumpPower = true
	hum.JumpPower = Party.jumpVel()
	hum.MaxHealth = 100
	hum.Health = 100
	-- Clients drop a ragdoll and hide this body (client Ragdolls.luau). Breaking the joints would break the welds that hold
	-- the armor and the robot's skin as well, and those would fall through the floor.
	hum.BreakJointsOnDeath = false
	hum.Died:Once(function()
		setGroup(char, "Ragdolls") -- out of everyone's way
	end)
	hum:SetStateEnabled(Enum.HumanoidStateType.Climbing, false) -- walls are not climbable in Shockline
	local up = Vector3.new(0, hum.HipHeight + 1.5, 0)
	char:PivotTo(CFrame.lookAt(pos + up, Vector3.new(look.X, pos.Y, look.Z) + up))
end

-- One box to bump into the world with, the same for every avatar, so wide ones fit through the same gaps. Bots don't need
-- it: every robot has the same shape, and Roblox would put their box on the floor.
local COLLIDER = Vector3.new(2.5, 3, 1.3)

local function singleCollider(char: Model)
	local hum = char:FindFirstChildOfClass("Humanoid") :: Humanoid
	local ok, err = pcall(function()
		hum:ApplyAvatarRulesAsync({
			AvatarRules = {
				AvatarCollisionRules = {
					CollisionMode = Enum.AvatarSettingsCollisionMode.SingleCollider,
					SingleColliderSize = COLLIDER,
				},
			},
		})
	end)
	if not ok then
		warn(`Shockline: {char.Name} keeps Roblox's own collision: {err}`)
	end
end

-- Colours, armor, hitbox. Bots are Mk2 robots; players wear armor over their own avatar.
function Spawns.paint(u, char: Model)
	local ti = Units.teamIndex(u)
	local color = if ti then T.Teams[ti].color else T.FfaColors[(u.UserId % #T.FfaColors) + 1]
	if char:FindFirstChild("Skin") then
		Spaceman.paint(char, color)
	else
		Armor.dress(char, color)
		singleCollider(char)
	end
	char:SetAttribute("Color", color) -- for the sleeves in first person (client ViewModel.luau)
	if Units.isPlayer(u) then
		Cosmetics.dress(u, char)
	end
	BigParts.scale(char, (Party.head()), Party.handScale()) -- after dressing, or another helmet would stay small
	Hitbox.attach(char)
	setGroup(char, "Fighters")
	CollectionService:AddTag(char, "ShocklineUnit") -- client HeldGuns.luau looks for these
end

function Spawns.spawn(u)
	local st = Units.state[u]
	if Match.over or (Units.isPlayer(u) and not u.Parent) or not st then
		return
	end
	Units.arm(st)
	st.shield, st.health = T.maxShield, T.maxHealth
	st.lastAttacker = nil
	local old = u.Character
	if old then
		Units.byChar[old] = nil
	end
	local char: Model?
	if Units.isPlayer(u) then
		u:SetAttribute("Practice", false)
		u:SetAttribute("InLobby", false)
		u:LoadCharacter()
		char = u.Character
	else
		if old then
			old:Destroy()
		end
		char = makeBotCharacter(u)
		u.Character = char
	end
	if not char then
		return
	end
	char:WaitForChild("Humanoid")
	Spawns.paint(u, char)
	char:SetAttribute("Team", Units.teamIndex(u)) -- client TeamMarks.luau outlines both teams and names your side; Weapons.luau locks the
	-- Ion Cleaver on to the other one
	local hum = char:FindFirstChildOfClass("Humanoid") :: Humanoid
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None -- Roblox's name tags would give enemies away
	local pos, look = pickSpawn(u)
	Newcomers.landed(u)
	Spawns.place(char, pos, look)
	if not Units.isPlayer(u) then
		char.Parent = workspace
		local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart
		hrp:SetNetworkOwner(nil)
		Bots.spawned(u)
	end
	Units.byChar[char] = u
	st.alive = true
	Units.showGun(u)
	Units.setVitals(u)
	Units.sendCarry(u)
	Units.sendGrenades(u)
	Events.tell("landed", u)
end

-- Everyone at once, for the start of a match.
function Spawns.all()
	for u in Units.state do
		task.spawn(Spawns.spawn, u)
	end
end

return Spawns
