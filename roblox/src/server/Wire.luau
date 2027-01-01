-- Live Wire: one glowing core on the map. Whoever carries it scores every second, for their team if they have one, but has to swing it instead
-- of shooting, so everyone comes for them. It falls where they die, and goes back to its place if nobody picks it up.
-- Clients draw it (client Wire.luau) from an unseen part, workspace.ShocklineWire, which lies where the core does, and its
-- attributes:
--   Owner      0 nobody, 1 Ember, 2 Tide, 4 one player in free-for-all. The one who has it is the character whose Gun attribute is "core".
--   ReturnsIn  seconds until a dropped one goes back; nil otherwise
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Hitbox = require(Shared.Characters.Hitbox)
local Orrery = require(Shared.Orrery)
local Flight = require(Shared.Projectiles)
local Events = require(script.Parent.Events)
local Guard = require(script.Parent.Guard)
local Match = require(script.Parent.Match)
local Modes = require(script.Parent.Modes)
local Units = require(script.Parent.Units)
local World = require(script.Parent.World)
local S = T.S
local W = T.Wire

local Wire = {}

local home = Vector3.zero -- on the floor, as is the core when it lies loose
local core: BasePart? = nil
local carrier: any = nil
local last = Vector3.zero -- where the carrier's feet were
local returnAt = math.huge
local syncAt = 0
local mapParams: RaycastParams

-- Where power weapons go, at the pad nearest the middle of all the spawns, so neither side starts closer to it.
local function findHome()
	mapParams = Flight.mapParams(World.root)
	local pads, sum, spawns = {}, Vector3.zero, 0
	for _, m in World.root.Markers:GetChildren() do
		local kind = m:GetAttribute("Kind")
		if kind == "Pickup" then
			table.insert(pads, m.Position)
		elseif kind == "Spawn" then
			sum += m.Position
			spawns += 1
		end
	end
	local middle = sum / math.max(1, spawns)
	home = pads[1] or middle
	for _, at in pads do
		if (at - middle).Magnitude < (home - middle).Magnitude then
			home = at
		end
	end
end
World.onLoad(findHome)

local function feetOf(u): Vector3?
	local char = u.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root or not char:FindFirstChildOfClass("Humanoid") then
		return nil
	end
	return root.CFrame.Position - Vector3.new(0, Hitbox.rootHeight(char), 0)
end

local function tellAll(text: string)
	for u in Units.state do
		Units.hud(u, "center", text, 2)
	end
end

local function lie(at: Vector3, returns: number)
	(core :: BasePart).Position = at
	returnAt = returns
end

local function take(u)
	carrier = u
	returnAt = math.huge
	last = feetOf(u) or last
	Units.setCore(u, true)
	tellAll(`{u.DisplayName} has the Live Wire`)
end

-- To the floor below where the carrier was, or straight home if there is none.
local function drop(now: number)
	local st = Units.state[carrier]
	if st and st.core then
		Units.setCore(carrier, false)
	end
	carrier = nil
	local floor = Orrery.floor(last + Vector3.new(0, 0.5 * S, 0), 40 * S, mapParams)
	if floor then
		lie(floor, now + W.returnAfter)
	else
		lie(home, math.huge)
	end
end

local function clear()
	if carrier and Units.state[carrier] then
		Units.setCore(carrier, false)
	end
	carrier = nil
	if core then
		core:Destroy()
		core = nil
	end
end

-- As a match begins.
function Wire.start()
	clear()
	if Modes.now.points ~= "wire" then
		return
	end
	local p = Instance.new("Part")
	p.Name = "ShocklineWire"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Transparency = 1
	p.Size = Vector3.one
	p:SetAttribute("Owner", 0)
	core = p
	lie(home, math.huge)
	p.Parent = workspace
end

-- ---------------------------------------------------------------- for bots
-- Where a bot should be: at the core, after the enemy who has it, or beside the teammate who does. Also how close is close
-- enough, in studs. nil if they have it themselves (they keep moving), or in another mode.
function Wire.goal(u): (Vector3?, number)
	if not core or carrier == u then
		return nil, 0
	elseif carrier then
		return last, if Units.isFoe(u, carrier) then 0 else 3 * S
	end
	return core.Position, 0
end

-- The core, if anyone could pick it up.
function Wire.loose(): Vector3?
	return if core and not carrier then core.Position else nil
end

-- Beside the teammate they are looking after?
function Wire.escorting(u): boolean
	local feet = feetOf(u)
	return core ~= nil and carrier ~= nil and carrier ~= u and feet ~= nil and not Units.isFoe(u, carrier) and (feet - last).Magnitude < 5 * S
end

-- ---------------------------------------------------------------- every frame
function Wire.step(now: number, dt: number)
	if not core then
		return
	elseif Match.over then
		clear()
		return
	end
	if carrier then
		local st = Units.state[carrier]
		local feet = st and st.alive and st.core and feetOf(carrier)
		if feet then
			last = feet
		else
			drop(now)
		end
	end
	if not carrier then
		if now >= returnAt then
			lie(home, math.huge)
			tellAll("The Live Wire reset")
		end
		local best, bestD = nil, W.reach
		for u, st in Units.state do
			local feet = st.alive and not Guard.held(u) and feetOf(u)
			local off = if feet then core.Position - feet else nil
			if off and off.Y > -0.8 * S and off.Y < 2 * S then
				local d = Vector2.new(off.X, off.Z).Magnitude
				if d < bestD then
					best, bestD = u, d
				end
			end
		end
		if best then
			take(best)
		end
	end
	core:SetAttribute("Owner", if carrier then Units.teamIndex(carrier) or 4 else 0)
	core:SetAttribute("ReturnsIn", if returnAt < math.huge then math.max(0, math.ceil(returnAt - now)) else nil)
	if carrier then
		Units.state[carrier].hill += dt
		Events.tell("hill", carrier, dt)
		if now >= syncAt then
			syncAt = now + 1
			Units.syncBoard()
		end
		Match.addHillTime(carrier, dt)
	end
end

return Wire
