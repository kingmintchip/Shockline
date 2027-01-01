-- Things to pick up: health packs, grenades and power weapons on the map's pads, and guns that people drop.
-- Walking over one takes it if you have room. Swapping one of your two guns for it takes a held button (Remotes.Take).
--
-- Each one is a small invisible part in ShocklineMap.Pickups, and clients draw what is there from its attributes
-- (client Pickups.luau): Kind, Item (what it holds, or will hold next), Ready, ReadyAt (server time) and Dropped.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Hitbox = require(Shared.Characters.Hitbox)
local Orrery = require(Shared.Orrery)
local Party = require(Shared.Party)
local PickupPads = require(Shared.PickupPads)
local Projectiles = require(Shared.Projectiles)
local Guard = require(script.Parent.Guard)
local Remotes = require(script.Parent.Remotes)
local Suspicion = require(script.Parent.Suspicion)
local Units = require(script.Parent.Units)
local World = require(script.Parent.World)
local S = T.S

local Pickups = {}

type Pickup = {
	kind: string,
	part: BasePart,
	pos: Vector3, -- on the floor
	items: { string },
	turn: number,
	respawn: number,
	ready: boolean,
	readyAt: number, -- os.clock
	mag: number,
	reserve: number,
	expires: number?, -- only on dropped guns
	off: boolean?, -- a gun on its pad, which stays away in Grab Bag
}
local all: { Pickup } = {}
local byPart: { [Instance]: Pickup } = {}

local folder: Folder -- on the map in play, as are the pickups
local mapParams: RaycastParams

local function item(p: Pickup): string
	return p.items[(p.turn - 1) % math.max(1, #p.items) + 1]
end

local function show(p: Pickup)
	p.part:SetAttribute("Item", item(p))
	p.part:SetAttribute("Ready", p.ready)
	p.part:SetAttribute("ReadyAt", if p.ready then nil else workspace:GetServerTimeNow() + p.readyAt - os.clock())
end

local function fill(p: Pickup)
	p.ready = true
	if p.kind == "weapon" then
		local d = T.Weapons[item(p)]
		p.mag, p.reserve = d.mag, d.reserve
	end
	show(p)
end

local function add(kind: string, pos: Vector3, items: { string }, respawn: number): Pickup
	local part = Instance.new("Part")
	part.Name = kind
	part.Size = Vector3.one * 0.5
	part.Position = pos
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Transparency = 1
	part:SetAttribute("Kind", kind)
	local p: Pickup = {
		kind = kind, part = part, pos = pos, items = items, turn = 1, respawn = respawn, ready = true, readyAt = 0, mag = 0, reserve = 0,
	}
	table.insert(all, p)
	byPart[part] = p
	return p
end

local function remove(p: Pickup)
	table.remove(all, table.find(all, p) :: number)
	byPart[p.part] = nil
	p.part:Destroy()
end

-- Puts a pad's gun away for Grab Bag, or back.
local function setOff(p: Pickup)
	p.off = p.kind == "weapon" and not p.expires and Party.has("grabbag")
	p.part.Parent = if p.off then nil else folder
end

-- Fills the pads of the map in play. The old map took its pickups with it.
local function place()
	table.clear(all)
	table.clear(byPart)
	mapParams = Projectiles.mapParams(World.root)
	folder = Instance.new("Folder")
	folder.Name = "Pickups"
	folder.Parent = World.root
	local health = 0
	for _, pad in PickupPads.list(World.map) do
		local p = add(pad.kind, pad.pos, pad.items, pad.respawn)
		fill(p)
		setOff(p)
		health += if pad.kind == "health" then 1 else 0
	end
	workspace:SetAttribute("HealthPacks", health)
end

function Pickups.start()
	World.onLoad(place)
	Suspicion.listen(Remotes.Take, Pickups.take)
end

-- Everything back in place and nothing left lying about, for a new match.
function Pickups.reset()
	for i = #all, 1, -1 do
		local p = all[i]
		if p.expires then
			remove(p)
		else
			p.turn = 1
			fill(p)
			setOff(p)
		end
	end
end

local function used(p: Pickup)
	if p.expires then
		remove(p)
		return
	end
	p.ready = false
	p.readyAt = os.clock() + p.respawn
	p.turn += 1 -- the pad already shows what comes next
	show(p)
end

local function feetOf(u): Vector3?
	local char = u.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root or not char:FindFirstChildOfClass("Humanoid") then
		return nil
	end
	return root.CFrame.Position - Vector3.new(0, Hitbox.rootHeight(char), 0)
end

local function inReach(p: Pickup, feet: Vector3, slack: number): boolean
	local off = p.pos - feet
	return Vector2.new(off.X, off.Z).Magnitude <= T.pickupReach + slack and off.Y <= 1.4 * S + slack and off.Y >= -0.9 * S - slack
end

-- Leaves a gun with its ammo on the floor under `at`. An empty one just disappears.
local function dropGun(id: string, w, at: Vector3)
	if w.mag + w.reserve <= 0 then
		return
	end
	local floor = Orrery.floor(at + Vector3.new(0, 0.3 * S, 0), 40 * S, mapParams)
	if not floor then
		return
	end
	local p = add("weapon", floor, { id }, 0)
	p.mag, p.reserve = w.mag, w.reserve
	p.expires = os.clock() + T.dropTime
	p.part:SetAttribute("Dropped", true)
	show(p)
	p.part.Parent = folder
end

-- A dying unit drops the gun in its hand.
function Pickups.drop(u)
	local feet = feetOf(u)
	if feet then
		local st = Units.state[u]
		local id = st.carry[st.slot]
		dropGun(id, st.weapons[id], feet)
	end
end

local function swapFor(u, p: Pickup, slot: number, feet: Vector3)
	local st = Units.state[u]
	local old = st.carry[slot]
	local oldAmmo = st.weapons[old]
	local id = item(p)
	st.weapons[old] = nil
	st.carry[slot] = id
	st.weapons[id] = Units.newWeapon(p.mag, p.reserve)
	st.weapons[id].nextShot = os.clock() + 0.3
	st.slot = slot
	used(p)
	dropGun(old, oldAmmo, feet + Vector3.new(math.random() - 0.5, 0, math.random() - 0.5) * 0.8 * S)
	Units.showGun(u)
	Units.sendCarry(u)
	Units.hud(u, "got", T.Weapons[id].name)
end

-- Taken just by standing on it. Returns true if it was.
local function touch(u, p: Pickup, feet: Vector3)
	local st = Units.state[u]
	if p.kind == "health" then
		if st.health < T.maxHealth then
			st.health = T.maxHealth
			used(p)
			Units.setVitals(u)
			Units.hud(u, "got", "Health restored")
		end
	elseif p.kind == "grenade" then
		local kind = item(p)
		if st.grenades[kind] < T.Grenades.max[kind] then
			st.grenades[kind] = math.min(T.Grenades.max[kind], st.grenades[kind] + T.Grenades.perPickup)
			used(p)
			Units.sendGrenades(u)
			Units.hud(u, "got", `{T.Projectiles[kind].name} grenades`)
		end
	elseif not st.core then
		local id = item(p)
		local d, have = T.Weapons[id], st.weapons[id]
		if have then
			-- the same gun again: take its ammo (the Cleaver recharges its battery)
			local blade = d.kind == "blade"
			local room = if blade then d.mag - have.mag else math.floor(d.reserve * 1.5) - have.reserve
			local take = math.min(room, p.mag + p.reserve)
			if take > 0 then
				if blade then
					have.mag += take
				else
					have.reserve += take
				end
				used(p)
				Units.sendCarry(u)
				Units.hud(u, "got", `{d.name} {if blade then "charge" else "ammo"}`)
			end
		elseif not Units.isPlayer(u) then
			local a, b = T.Weapons[st.carry[1]], T.Weapons[st.carry[2]]
			local worst = if a.priority <= b.priority then 1 else 2
			if d.priority > math.min(a.priority, b.priority) then
				swapFor(u, p, worst, feet)
			end
		end
	end
end

-- A player held the button to swap the gun in hand for this one.
function Pickups.take(u, part: Instance?)
	local p = if typeof(part) == "Instance" then byPart[part] else nil
	local st = Units.state[u]
	local feet = st and st.alive and feetOf(u)
	if p and feet and not p.off and not st.core and not Guard.held(u) and p.kind == "weapon" and p.ready and not st.weapons[item(p)] and inReach(p, feet, 1 * S) then
		swapFor(u, p, st.slot, feet)
	end
end

-- Somewhere on the map worth going for, for a bot: a better gun, health when hurt, grenades when out. Nearest first.
function Pickups.wanted(u): Vector3?
	local st, feet = Units.state[u], feetOf(u)
	if not st or not feet then
		return nil
	end
	local low = math.min(T.Weapons[st.carry[1]].priority, T.Weapons[st.carry[2]].priority)
	local best, bestD = nil, math.huge
	for _, p in all do
		local id = item(p)
		local want = p.ready and not p.off and (if p.kind == "health" then st.health < T.maxHealth * 0.7
			elseif p.kind == "grenade" then st.grenades[id] == 0
			else not st.core and not st.weapons[id] and T.Weapons[id].priority > low)
		local d = (p.pos - feet).Magnitude
		if want and d < bestD then
			best, bestD = p.pos, d
		end
	end
	return best
end

-- Every frame: units take what they stand on, and used pads fill up again.
function Pickups.step(now: number)
	for i = #all, 1, -1 do
		local p = all[i]
		if p.expires and now > p.expires then
			remove(p)
		elseif not p.ready and now >= p.readyAt then
			fill(p)
		end
	end
	for u, st in Units.state do
		local feet = st.alive and not Guard.held(u) and feetOf(u)
		if feet then
			for i = #all, 1, -1 do
				local p = all[i]
				if p and p.ready and not p.off and inReach(p, feet, 0) then
					touch(u, p, feet)
				end
			end
		end
	end
end

return Pickups
