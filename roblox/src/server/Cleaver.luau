-- The Ion Cleaver: a slash cocks the blade, then cuts. In reach, the cut lands then; at someone further off that you
-- have locked on to, you lunge and it lands on contact. Every hit kills.
-- Players aim and lunge on their own machine and say who they went for; the server checks it and lands the cut.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Flight = require(Shared.Projectiles)
local lock = require(Shared.BladeLock)
local Combat = require(script.Parent.Combat)
local Guard = require(script.Parent.Guard)
local Match = require(script.Parent.Match)
local Projectiles = require(script.Parent.Projectiles)
local Remotes = require(script.Parent.Remotes)
local Suspicion = require(script.Parent.Suspicion)
local Units = require(script.Parent.Units)
local Weapons = require(script.Parent.Weapons)
local World = require(script.Parent.World)
local state = Units.state
local S = T.S
local DEF = T.Weapons.blade

local Cleaver = {}

type Cut = { target: any, at: number, ends: number, lunge: boolean }
local cuts: { [any]: Cut } = {} -- by who swings
local mapParams: RaycastParams
World.onLoad(function()
	mapParams = Flight.mapParams(World.root)
end)

local function rootOf(u): BasePart?
	return u.Character and u.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function gap(u, target): number
	local a, b = rootOf(u), rootOf(target)
	return if a and b then (a.CFrame.Position - b.CFrame.Position).Magnitude else math.huge
end

-- `target` is a unit or nil for a swing at nothing, which still uses a charge.
local function slash(u, target)
	if not Weapons.takeShot(u) then
		return
	end
	state[u].nextMelee = os.clock() + DEF.cooldown
	Remotes.Act:FireAllClients(u.Character, "slash", 0.55)
	Units.sendAmmo(u)
	if target then
		local now = os.clock()
		local lunge = gap(u, target) > DEF.hitRange
		-- a player's lunge is seen here a little late, so give it a moment longer to arrive
		local late = if Units.isPlayer(u) then 0.25 else 0
		cuts[u] = { target = target, at = now + DEF.cock, ends = now + DEF.lungeTime + late, lunge = lunge }
	end
end

-- A bot swings, if someone is there to be cut.
function Cleaver.botSlash(u, eye: Vector3, aim: Vector3)
	local foes = {}
	for o, st in state do
		if st.alive and o.Character and Units.isFoe(u, o) then
			table.insert(foes, o.Character)
		end
	end
	local char = lock(eye, aim, foes, mapParams)
	if char then
		slash(u, Units.byChar[char])
	end
end

local function onSlash(p: Player, char: Instance?)
	local st, root = state[p], rootOf(p)
	if not st or not st.alive or not root or Units.held(p) ~= DEF then
		return
	end
	local target = if typeof(char) == "Instance" then Units.byChar[char] else nil
	Guard.lunge(p, target, DEF)
	if Guard.held(p) then
		return
	end
	local to = target and state[target] and state[target].alive and Units.isFoe(p, target) and rootOf(target)
	if to then
		local off = to.CFrame.Position - root.CFrame.Position
		local flat = Vector3.new(off.X, 0, off.Z)
		if off.Magnitude > DEF.lungeRange + 2 * S -- lag slack
			or (flat.Magnitude > 1 * S and flat.Unit:Dot(root.CFrame.LookVector) < 0.5)
			or workspace:Raycast(root.CFrame.Position, off, mapParams) then
			target = nil
		end
	else
		target = nil
	end
	slash(p, target)
end

local function land(u, target)
	local a, b = rootOf(u) :: BasePart, rootOf(target) :: BasePart
	local away = Vector3.new(b.CFrame.X - a.CFrame.X, 0, b.CFrame.Z - a.CFrame.Z)
	Remotes.Boom:FireAllClients(0, "cut", b.CFrame.Position)
	if away.Magnitude > 0.01 then
		Projectiles.push(target, away.Unit * 6 * S + Vector3.new(0, 2.5 * S, 0))
	end
	Combat.damage(target, u, DEF.damage, false, nil, DEF.name, { kill = true, heavy = "blade" })
end

-- Every frame: cuts that are due, and bots in mid lunge.
function Cleaver.step(now: number)
	for u, c in cuts do
		local st, their = state[u], state[c.target]
		if Match.over or not st or not st.alive or not their or not their.alive then
			cuts[u] = nil
			continue
		end
		local d = gap(u, c.target)
		if not c.lunge then
			if now >= c.at then
				cuts[u] = nil
				if d < DEF.hitRange * 1.4 then
					land(u, c.target)
				end
			end
		elseif d < DEF.hitRange * (if Units.isPlayer(u) then 1.1 else 0.75) then
			cuts[u] = nil
			land(u, c.target)
		elseif now > c.ends then
			cuts[u] = nil
		elseif not Units.isPlayer(u) then
			local root = rootOf(u) :: BasePart
			local dir = ((rootOf(c.target) :: BasePart).CFrame.Position - root.CFrame.Position).Unit
			root.AssemblyLinearVelocity = dir * DEF.lungeSpeed + Vector3.new(0, 1.5 * S, 0)
		end
	end
end

function Cleaver.start()
	Suspicion.listen(Remotes.Slash, onSlash)
end

return Cleaver
