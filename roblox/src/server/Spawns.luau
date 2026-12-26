-- Spawning: where a unit comes in, and setting up its character.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterPlayer = game:GetService("StarterPlayer")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Spaceman = require(Shared.Spaceman)
local Bots = require(script.Parent.Bots)
local Match = require(script.Parent.Match)
local Units = require(script.Parent.Units)
local World = require(script.Parent.World)
local S = T.S

local Spawns = {}

-- Pick the spawn whose nearest living enemy is farthest away (own team's spawns first in team mode).
local function pickSpawn(u): Vector3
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
	local best, bestScore = list[1] or Vector3.new(0, 5, 0), -math.huge
	for _, pos in list do
		local nearest = 60 * S
		for other, st in Units.state do
			local c = other.Character
			if st.alive and c and c.Parent and Units.isFoe(u, other) then
				nearest = math.min(nearest, (c:GetPivot().Position - pos).Magnitude)
			end
		end
		local score = nearest + math.random() * 4 * S
		if score > bestScore then
			best, bestScore = pos, score
		end
	end
	return best
end

local function makeBotCharacter(u): Model?
	local sc = StarterPlayer:FindFirstChild("StarterCharacter")
	local char: Model
	if sc then
		char = sc:Clone()
	else
		char = Players:CreateHumanoidModelFromDescription(Instance.new("HumanoidDescription"), Enum.HumanoidRigType.R15)
	end
	char.Name = u.DisplayName
	return char
end

-- Sets a new character's movement and stands it at `pos`, looking toward `look`.
function Spawns.place(char: Model, pos: Vector3, look: Vector3)
	local hum = char:WaitForChild("Humanoid") :: Humanoid
	hum.WalkSpeed = T.walkSpeed
	hum.UseJumpPower = true
	hum.JumpPower = T.jumpVel
	hum.MaxHealth = 100
	hum.Health = 100
	hum.BreakJointsOnDeath = true -- the robot falls apart when it dies
	hum:SetStateEnabled(Enum.HumanoidStateType.Climbing, false) -- walls are not climbable in Shockline
	local up = Vector3.new(0, hum.HipHeight + 1.5, 0)
	char:PivotTo(CFrame.lookAt(pos + up, Vector3.new(look.X, pos.Y, look.Z) + up))
end

-- How a unit is dressed: the colour of its trim.
function Spawns.paint(u, char: Model)
	local ti = Units.teamIndex(u)
	Spaceman.paint(char, if ti then T.Teams[ti].color else T.FfaColors[(u.UserId % #T.FfaColors) + 1])
end

function Spawns.spawn(u)
	local st = Units.state[u]
	if Match.over or (Units.isPlayer(u) and not u.Parent) or not st then
		return
	end
	st.weapons = Units.freshWeapons()
	st.slot = 1
	st.shield, st.health = T.maxShield, T.maxHealth
	st.lastAttacker = nil
	local old = u.Character
	if old then
		Units.byChar[old] = nil
	end
	local char: Model?
	if Units.isPlayer(u) then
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
	local pos = pickSpawn(u)
	Spawns.place(char, pos, Vector3.new(0, pos.Y, 0)) -- facing the middle of the map
	if not Units.isPlayer(u) then
		char.Parent = workspace
		local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart
		hrp:SetNetworkOwner(nil)
		Bots.spawned(u)
	end
	Units.byChar[char] = u
	st.alive = true
	Spawns.paint(u, char)
	Units.setVitals(u)
	Units.sendAmmo(u)
end

-- Everyone at once, for the start of a match.
function Spawns.all()
	for u in Units.state do
		task.spawn(Spawns.spawn, u)
	end
end

return Spawns
