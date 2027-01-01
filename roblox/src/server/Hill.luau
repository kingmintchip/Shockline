-- Hill Hop: a zone that scores for the team, or in free-for-all the one player, standing in it with no enemies inside. It hops
-- to a new spot every minute.
-- Clients draw it (client Hill.luau) from an unseen part, workspace.ShocklineHill, and its attributes:
--   Owner    0 nobody, 1 Ember, 2 Tide, 3 contested, 4 one player in free-for-all
--   Holder   that player's id
--   MovesIn  seconds until it hops
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Hitbox = require(Shared.Characters.Hitbox)
local Events = require(script.Parent.Events)
local Match = require(script.Parent.Match)
local Modes = require(script.Parent.Modes)
local Units = require(script.Parent.Units)
local World = require(script.Parent.World)
local S = T.S
local H = T.Hill

local Hill = {}

local MIN_FLOOR = 0.5 -- a spot needs floor under at least this much of the zone, so tiny platforms are left out

local spots: { Vector3 } = {}
local at = 0 -- which spot the hill is on
local moveAt = 0
local syncAt = 0
local zone: BasePart? = nil

-- How much of the zone would have floor under it, 0 to 1.
local function floorAround(spot: Vector3): number
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { World.root.Collision }
	local hits, tries = 0, 0
	for x = -3, 3 do
		for z = -3, 3 do
			local off = Vector3.new(x, 0, z) / 3 * H.radius
			if off.Magnitude <= H.radius then
				tries += 1
				-- from just above knee height, so the top of a wall doesn't count as floor
				if workspace:Raycast(spot + off + Vector3.new(0, 0.6 * S, 0), Vector3.new(0, -1.6 * S, 0), params) then
					hits += 1
				end
			end
		end
	end
	return hits / tries
end

-- The hill lands where pickups do (the places people fight over), as in the browser game.
local function findSpots()
	spots = {}
	for _, m in World.root.Markers:GetChildren() do
		if m:GetAttribute("Kind") == "Pickup" then
			local clear = true
			for _, s in spots do
				clear = clear and (s - m.Position).Magnitude >= 6 * S
			end
			if clear and floorAround(m.Position) >= MIN_FLOOR then
				table.insert(spots, m.Position)
			end
		end
	end
	if #spots == 0 then
		warn(`[Shockline] No room for a hill at any pickup on {World.map.title}. Using the middle.`)
		spots = { Vector3.zero }
	end
end
World.onLoad(findSpots)

local function moveTo(i: number)
	at = i
	moveAt = os.clock() + H.moveEvery;
	(zone :: BasePart).Position = spots[i]
end

local function hop()
	local far, others = {}, {}
	for i, s in spots do
		if i ~= at then
			table.insert(others, i)
			if (s - spots[at]).Magnitude >= H.minHop then
				table.insert(far, i)
			end
		end
	end
	local pool = if #far > 0 then far else others
	moveTo(if #pool > 0 then pool[math.random(#pool)] else at)
	if #pool > 0 then
		for u in Units.state do
			Units.hud(u, "center", "The hill moved", 2)
		end
	end
end

-- Where the hill is, or nil when there isn't one. Bots head for it.
function Hill.spot(): Vector3?
	return if zone then zone.Position else nil
end

function Hill.contains(u): boolean
	local char = u.Character
	if not zone or not char or not char:FindFirstChild("HumanoidRootPart") then
		return false
	end
	local off = char:GetPivot().Position - Vector3.new(0, Hitbox.rootHeight(char), 0) - zone.Position -- from the feet
	return Vector2.new(off.X, off.Z).Magnitude <= H.radius and off.Y > -1 * S and off.Y < H.height
end

-- As a match begins. The first hill is the spot nearest the middle, so neither side starts closer to it.
function Hill.start()
	if zone then
		zone:Destroy()
		zone = nil
	end
	if Modes.now.points ~= "hill" then
		return
	end
	local first = 1
	for i, s in spots do
		if Vector2.new(s.X, s.Z).Magnitude < Vector2.new(spots[first].X, spots[first].Z).Magnitude then
			first = i
		end
	end
	local p = Instance.new("Part")
	p.Name = "ShocklineHill"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Transparency = 1
	p.Size = Vector3.one
	p:SetAttribute("Owner", 0)
	p:SetAttribute("MovesIn", H.moveEvery)
	zone = p
	moveTo(first)
	p.Parent = workspace
end

-- Every frame.
function Hill.step(now: number, dt: number)
	if not zone then
		return
	end
	if Match.over then
		zone:Destroy()
		zone = nil
		return
	end
	if now >= moveAt then
		hop()
	end
	local inside, contested = {}, false
	for u, st in Units.state do
		if st.alive and Hill.contains(u) then
			contested = contested or (inside[1] ~= nil and Units.isFoe(u, inside[1]))
			table.insert(inside, u)
		end
	end
	local holder = if contested then nil else inside[1]
	local owner = if contested then 3 elseif holder then Units.teamIndex(holder) or 4 else 0
	zone:SetAttribute("Owner", owner)
	zone:SetAttribute("Holder", if owner == 4 then holder.UserId else nil)
	zone:SetAttribute("MovesIn", math.max(0, math.ceil(moveAt - now)))
	if holder then
		for _, u in inside do
			Units.state[u].hill += dt
			Events.tell("hill", u, dt)
		end
		if now >= syncAt then
			syncAt = now + 1
			Units.syncBoard()
		end
		Match.addHillTime(holder, dt)
	end
end

return Hill
