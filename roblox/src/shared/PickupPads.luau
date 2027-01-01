-- What waits on each map's pads (PADS and placePickups in src/world.js). The map plans only say where a pad is.
-- Each entry is {x, z, what}, in metres, and takes over the nearest pad. A list of guns takes turns, one per respawn.
-- Guns that aren't in Tuning.Weapons yet (the Swarm Pod) are left out; add the gun to Tuning and it appears here.
local T = require(script.Parent.Tuning)
local S = T.S

local PickupPads = {}

local LAYOUT = {
	confetti = {
		{ 0, 3.5, { "scatter", "blade" } }, -- under the Big Top, in the sunken food court
		{ 0, -23.8, { "rail", "swarm" } }, -- north balcony
		{ 0, 23.8, { "orb", "rocket" } }, -- south balcony
		{ -14, 14, { "saucer", "marksman" } }, { 14, 14, { "saucer", "marksman" } },
		{ -14, -14, { "chill", "arc" } }, { 14, -14, { "chill", "arc" } },
		{ -23, 0, "grenade" }, { 23, 0, "grenade" }, -- Ember and Tide stages
	},
	starlite = {
		{ 0, 0, { "orb", "rocket" } }, -- the rocket sign's star, only reached by jump pad
		{ 0, -19.5, { "rail", "swarm" } }, -- Rail Alley
		{ -14, -11, { "saucer", "marksman" } }, { 14, 11, { "saucer", "marksman" } },
		{ -10, -17, { "chill", "arc" } }, { 10, 17, { "chill", "arc" } },
		{ 0, 19.5, { "scatter", "blade" } }, -- Scatter Alley
		{ -24, 8, "grenade" }, { 24, -8, "grenade" }, -- motel wing decks
	},
	gunmetal = {
		{ 0, 0, { "orb", "rocket" } }, -- floating platform, only reached by the shaft's jump pads
		{ -2.5, 5.2, { "scatter", "blade" } }, -- shaft floor
		{ 2.5, -5.2, { "rail", "swarm" } }, -- shaft floor, the other side
		{ 0, -3.75, { "saucer", "marksman" } }, { 0, 3.75, { "saucer", "marksman" } },
		{ -10, -8, { "chill", "arc" } }, { 10, 8, { "chill", "arc" } },
	},
	halcyon = {
		{ 0, -3.5, { "scatter", "blade" } }, -- by the Swoosh, on the dome floor
		{ 0, -18.5, { "rail", "swarm" } }, -- Rail Alley, a dead end behind the north catwalk
		{ 0, 18.5, { "orb", "rocket" } }, -- Orb Alley
		{ 12.2, -10.2, { "saucer", "marksman" } }, { -12.2, 10.2, { "saucer", "marksman" } }, -- display pods
		{ -10, -15, { "chill", "arc" } }, { 10, 15, { "chill", "arc" } },
		{ -18.5, 0, "grenade" }, { 18.5, 0, "grenade" }, -- in front of each base
	},
	kosmograd = {
		{ 0, 4.5, { "scatter", "blade" } }, -- bottom of the test trench: low, exposed, and smoked out every 90 s
		{ 0, 0, { "rail", "swarm" } }, -- saucer roof, only reached by the rim's jump pads
		{ 0, -17, { "orb", "rocket" } }, -- gantry over the engine, only reached by jump pad
		{ -14, -17, { "chill", "arc" } }, { 14, -17, { "chill", "arc" } }, -- dish yard
		{ -14, 17, { "saucer", "marksman" } }, { 14, 17, { "saucer", "marksman" } }, -- statue court
		{ -26, 0, "grenade" }, { 26, 0, "grenade" }, -- lab decks
	},
	palmside = {
		{ 0, 3, { "rocket", "scatter" } }, -- food court by the fountain: low, and overlooked from both galleries
		{ 0, 0, { "rail", "swarm" } }, -- skylight bridge, only reached by the two glass lifts
		{ 1, -19, { "saucer", "marksman" } }, { -1, 19, { "saucer", "marksman" } }, -- service corridors, behind the shops
		{ -6, -9.5, { "chill", "arc" } }, { 6, 9.5, { "chill", "arc" } }, -- north and south galleries
		{ -4, -14, "health" }, { 4, 14, "health" }, -- inside two shops
		{ -24, -13, "health" }, { 24, 13, "health" }, -- beside each court
		{ -25, 0, "grenade" }, { 25, 0, "grenade" }, -- base decks
	},
	whirligig = {
		{ 0, 0, { "scatter", "blade" } }, -- vat floor: low, exposed, and flooded with goo every 50 s
		{ 4, -6.75, { "rail", "swarm" } }, -- north rim, over the vat
		{ -4, 6.75, { "orb", "rocket" } }, -- south rim
		{ -12, -18, { "saucer", "marksman" } }, { 12, 18, { "saucer", "marksman" } }, -- pipe galleries
		{ -9, 9, { "chill", "arc" } }, { 9, -9, { "chill", "arc" } }, -- factory floor between the docks
		{ -21, 17, "health" }, { 21, -17, "health" },
		{ -23, 0, "grenade" }, { 23, 0, "grenade" }, -- dock decks
	},
	spindle = {
		{ 0, 0, { "orb", "rocket", "swarm" } }, -- atrium floor, in low gravity: the lowest, most exposed spot
		{ -17, -15, { "chill", "arc" } }, { 17, -15, { "chill", "arc" } }, -- on top of the glass-block planters
		{ 0, -15, { "saucer", "marksman" } }, -- north ring corridor: banked discs
		{ 0, 15, { "blade" } }, -- south ring corridor: short sightlines and corners, made for the Cleaver
		{ -24, 0, "grenade" }, { 24, 0, "grenade" }, -- docks
	},
	cistern = {
		{ 0, -7, { "rail", "swarm" } }, -- all three power weapons wait down in the slow coolant channel, between the bridges
		{ 0, 7, { "scatter", "blade" } },
		{ 0, 20, { "orb", "rocket" } },
		{ -10, -18, { "saucer", "marksman" } }, { 10, -18, { "saucer", "marksman" } }, -- north lane
		{ -10, 18, { "chill", "arc" } }, { 10, 18, { "chill", "arc" } }, -- south lane
		{ -22, 0, "grenade" }, { 22, 0, "grenade" }, -- middle lane, by each intake
	},
	coralline = {
		{ 0, 5.5, { "scatter", "blade" } }, -- flooded pit: half speed and muffled, so diving in is a real risk
		{ 0, -21, { "rail", "swarm" } }, -- Rail Grotto, a dead end
		{ 0, 21, { "orb", "rocket" } }, -- Orb Grotto, the other one
		{ 0, 0, { "saucer", "marksman" } }, -- tower top
		{ -16, -16, { "chill", "arc" } }, { 16, -16, { "chill", "arc" } }, -- side grottos
		{ -20, -10, "health" }, { 20, -10, "health" }, -- beside each base
	},
	lumen = {
		{ 0, 0, { "rocket", "scatter" } }, -- Time Capsule pit under the observatory: a dead end with one ramp out
		{ 0, 2.4, { "rail", "swarm" } }, -- observatory: ride a planet up, or take the one jump pad in full view
		{ -14, -18, { "saucer", "marksman" } }, { 14, -18, { "saucer", "marksman" } }, -- Hall of Maps
		{ -14, 15.5, { "chill", "arc" } }, { 14, 15.5, { "chill", "arc" } }, -- Greenhouse Walk
		{ -30, 0, "grenade" }, { 30, 0, "grenade" }, -- base decks
	},
	relay = {
		{ 0, 0, { "rail", "rocket" } }, -- tower top: sees both decks, with no hard cover from the catwalks
		{ 0, -19, { "blade" } }, -- Dish pit: under the bridge, so the Cleaver has to fight its way out
		{ 0, 19, { "scatter", "swarm" } }, -- Solar pit
		{ -13, -3, { "chill", "arc" } }, { 13, -3, { "chill", "arc" } }, -- courtyards, between each base and the tower
		{ 0, -23.5, { "saucer", "marksman" } }, { 0, 23.5, { "saucer", "marksman" } }, -- both bridges, in the long catwalk lane
		{ -26.5, 0, "grenade" }, { 26.5, 0, "grenade" }, -- base decks
	},
}

-- What a pad holds when the layout doesn't mention it, by the plan's name for it.
local PLAN = {
	Rail = { "rail" }, Scatter = { "scatter" }, Orb = { "orb" }, Marksman = { "marksman" }, Arc = { "arc" },
	Health = "health", Grenades = "grenade", -- a Carbine pad stays empty: everyone starts with one
}

export type Pad = {
	kind: string, -- "weapon", "grenade" or "health"
	pos: Vector3, -- on the floor, in studs
	items: { string }, -- what takes turns here: weapon ids, or grenade kinds
	respawn: number,
}

local function known(guns: { string }): { string }
	local list = {}
	for _, id in guns do
		if T.Weapons[id] then
			table.insert(list, id)
		end
	end
	return list
end

-- The pads of a map (a table from shared/Maps) that have something on them.
function PickupPads.list(map): { Pad }
	local pads, holds = {}, {}
	for _, m in map.markers do
		if m.kind == "Pickup" then
			local pos = Vector3.new(m.pos[1], m.pos[2], m.pos[3])
			table.insert(pads, pos)
			holds[pos] = PLAN[m.sub]
		end
	end
	for _, e in LAYOUT[map.name] or {} do
		local best: Vector3?, bestD = nil, 2.5 -- metres
		for _, pos in pads do
			local d = Vector2.new(pos.X - e[1], pos.Z - e[2]).Magnitude
			if d < bestD then
				best, bestD = pos, d
			end
		end
		if best then
			holds[best] = e[3]
		else
			warn(`[Shockline] {map.name}: no pickup pad near {e[1]}, {e[2]}`)
		end
	end
	local out: { Pad } = {}
	for _, pos in pads do
		local what = holds[pos]
		if what == "health" then
			table.insert(out, { kind = "health", pos = pos * S, items = {}, respawn = T.healthPackRespawn })
		elseif what == "grenade" then
			-- the browser's pads hold frags; here Frag and Pulse take turns
			table.insert(out, { kind = "grenade", pos = pos * S, items = T.Grenades.order, respawn = T.Grenades.respawn })
		elseif what then
			local guns = known(what)
			local respawn = 0
			for _, id in guns do
				respawn = math.max(respawn, T.Weapons[id].respawn)
			end
			if #guns > 0 then
				table.insert(out, { kind = "weapon", pos = pos * S, items = guns, respawn = respawn })
			end
		end
	end
	return out
end

return PickupPads
