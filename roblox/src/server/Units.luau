-- Everyone who fights, and what the server knows about them.
-- A "unit" is a Player, or a bot (a table that looks enough like a Player: DisplayName, Character, IsBot).
-- Also the teams, who is whose enemy, and the messages that keep one unit's HUD up to date.
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Teams = game:GetService("Teams")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Armor = require(Shared.Characters.Armor)
local Modes = require(script.Parent.Modes)
local Remotes = require(script.Parent.Remotes)

export type WeaponState = { mag: number, reserve: number, nextShot: number, reloadDone: number, burstLeft: number, spin: number, lastShot: number }
export type UState = {
	slot: number, -- which of the two guns is in hand
	carry: { string }, -- the two guns, by id
	grenades: { [string]: number },
	nextThrow: number,
	lastGun: string?, -- the gun last fired, and when (Weapons.takeShot)
	lastShot: number,
	ahead: number, -- how far their shots run ahead of the gun's rate, in seconds, and when that was worked out
	aheadAt: number,
	weapons: { [string]: WeaponState },
	shield: number,
	health: number,
	lastHit: number,
	lastAttacker: any,
	alive: boolean,
	nextMelee: number,
	kills: number,
	deaths: number,
	hill: number, -- seconds spent holding the hill
	chill: number, -- frost from the Chill Ray, 0 to 1
	chillAt: number, -- when it last hit
}

local Units = {}

local state: { [any]: UState } = {}
Units.state = state
local byChar: { [Model]: any } = {} -- character model -> unit
Units.byChar = byChar

local teamObjs = {}
for i, t in T.Teams do
	local team = Instance.new("Team")
	team.Name = t.name
	team.TeamColor = BrickColor.new(t.color)
	team.AutoAssignable = false -- Roster picks, so bots count too
	team.Parent = Teams
	teamObjs[i] = team
end

function Units.isPlayer(u): boolean
	return typeof(u) == "Instance"
end

function Units.newWeapon(mag: number, reserve: number): WeaponState
	return { mag = mag, reserve = reserve, nextShot = 0, reloadDone = 0, burstLeft = 0, spin = 0, lastShot = 0 }
end

-- What everyone starts a life with.
function Units.arm(st)
	st.slot = 1
	st.carry = table.clone(T.Loadout)
	st.weapons = {}
	for _, id in st.carry do
		st.weapons[id] = Units.newWeapon(T.Weapons[id].mag, T.Weapons[id].reserve)
	end
	st.grenades = table.clone(T.Grenades.start)
	st.nextThrow = 0
	st.lastGun, st.lastShot = nil, 0
	st.ahead, st.aheadAt = 0, 0
	st.chill, st.chillAt = 0, 0
end

-- The gun in hand: its definition and its ammo.
function Units.held(u): (any, WeaponState)
	local st = state[u]
	local id = st.carry[st.slot]
	return T.Weapons[id], st.weapons[id]
end

-- Cuts a burst short. The rest of it is lost, and the full wait still applies: otherwise swapping or striking after every
-- shot would fire faster than the gun allows.
function Units.endBurst(def, w: WeaponState)
	if w.burstLeft > 0 then
		w.burstLeft = 0
		w.nextShot += def.cooldown - def.burstGap
	end
end

-- Puts another gun in hand. A reload that was under way is lost.
function Units.setSlot(u, slot: number)
	local st = state[u]
	local def, old = Units.held(u)
	Units.endBurst(def, old)
	old.reloadDone = 0
	st.slot = slot
	Units.showGun(u)
end

-- Starts tracking a unit. It is not alive until Spawns.spawn puts it on the map.
function Units.add(u)
	local st = {
		shield = T.maxShield, health = T.maxHealth, lastHit = 0,
		lastAttacker = nil, alive = false, nextMelee = 0, kills = 0, deaths = 0, hill = 0,
	}
	Units.arm(st)
	state[u] = st :: any
end

function Units.remove(u)
	if u.Character then
		byChar[u.Character] = nil
	end
	state[u] = nil
end

-- Takes a bot's body off the map.
function Units.removeCharacter(u)
	local char = u.Character
	if char then
		byChar[char] = nil
		u.Character = nil
		char:Destroy()
	end
end

-- ---------------------------------------------------------------- teams
-- 1 for Ember, 2 for Tide, nil in free-for-all.
function Units.teamIndex(u): number?
	if not Modes.now.team then
		return nil
	end
	if not Units.isPlayer(u) then
		return u.TeamIndex
	end
	for i, t in teamObjs do
		if t == u.Team then
			return i
		end
	end
	return nil
end

-- `team` is nil for no team (free-for-all).
function Units.setTeam(u, team: number?)
	if Units.isPlayer(u) then
		u.Team = if team then teamObjs[team] else nil
	else
		u.TeamIndex = team
	end
end

function Units.isFoe(a, b): boolean
	if a == b then
		return false
	end
	local ta, tb = Units.teamIndex(a), Units.teamIndex(b)
	return ta == nil or ta ~= tb
end

function Units.fromPart(part: Instance?)
	local m = part and part:FindFirstAncestorOfClass("Model")
	while m do
		if byChar[m] then
			return byChar[m]
		end
		m = m:FindFirstAncestorOfClass("Model")
	end
	return nil
end

-- ---------------------------------------------------------------- telling clients
function Units.hud(u, ...)
	if Units.isPlayer(u) and u.Parent then
		Remotes.Hud:FireClient(u, ...)
	end
end

function Units.sendAmmo(u)
	local st = state[u]
	if not st or not Units.isPlayer(u) then
		return
	end
	local id = st.carry[st.slot]
	local w = st.weapons[id]
	Remotes.Hud:FireClient(u, "ammo", id, w.mag, w.reserve)
end

-- Which guns a player has, which one is up, and all their ammo.
function Units.sendCarry(u)
	local st = state[u]
	if not st or not Units.isPlayer(u) then
		return
	end
	local ammo = {}
	for id, w in st.weapons do
		ammo[id] = { mag = w.mag, reserve = w.reserve }
	end
	Remotes.Hud:FireClient(u, "carry", st.carry, st.slot, ammo)
end

function Units.sendGrenades(u)
	local st = state[u]
	if st and Units.isPlayer(u) then
		Remotes.Hud:FireClient(u, "grenades", st.grenades)
	end
end

function Units.setVitals(u)
	local st = state[u]
	local char = u.Character
	if st and char then
		char:SetAttribute("Shield", st.shield)
		char:SetAttribute("Health", st.health)
		Armor.showShield(char, st.shield / T.maxShield)
	end
end

-- Frost slows you: players slow themselves by this attribute (client Movement.luau), the server slows the bots.
function Units.showChill(u)
	local st = state[u]
	local char = u.Character
	if not st or not char then
		return
	end
	local shown = math.ceil(st.chill * 20) / 20 -- in steps, so a thaw isn't a message every frame
	if (char:GetAttribute("Chill") or 0) ~= shown then
		char:SetAttribute("Chill", shown)
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum and not Units.isPlayer(u) then
			hum.WalkSpeed = T.walkSpeed * (1 - T.Chill.slow * shown)
		end
	end
end

-- Tells clients which gun to draw in the unit's hands (client HeldGuns.luau).
function Units.showGun(u)
	local st = state[u]
	if st and u.Character then
		u.Character:SetAttribute("Gun", st.carry[st.slot])
	end
end

function Units.addLeaderstats(p: Player)
	local ls = Instance.new("Folder")
	ls.Name = "leaderstats"
	local k = Instance.new("IntValue")
	k.Name = "Kills"
	k.Parent = ls
	local d = Instance.new("IntValue")
	d.Name = "Deaths"
	d.Parent = ls
	ls.Parent = p
end

-- Everyone, best first: most time on the hill (in Hill Hop), then most kills, then fewest deaths.
function Units.standings()
	local list = {}
	for u, st in state do
		table.insert(list, { unit = u, kills = st.kills, deaths = st.deaths, hill = math.floor(st.hill) })
	end
	table.sort(list, function(a, b)
		if a.hill ~= b.hill then
			return a.hill > b.hill
		elseif a.kills ~= b.kills then
			return a.kills > b.kills
		elseif a.deaths ~= b.deaths then
			return a.deaths < b.deaths
		end
		return a.unit.UserId > b.unit.UserId
	end)
	return list
end

-- The standings for every client's scoreboard, bots included (Roblox's own player list can't show bots).
function Units.syncBoard()
	local board = {}
	for i, s in Units.standings() do
		local u = s.unit
		board[i] = {
			id = u.UserId, name = u.DisplayName, kills = s.kills, deaths = s.deaths, team = Units.teamIndex(u), bot = not Units.isPlayer(u),
			hill = if Modes.now.points == "hill" then s.hill else nil,
		}
	end
	workspace:SetAttribute("Board", HttpService:JSONEncode(board))
end

function Units.syncStats(u)
	local st = state[u]
	if not st then
		return
	end
	if Units.isPlayer(u) then
		local ls = u:FindFirstChild("leaderstats")
		if ls then
			ls.Kills.Value = st.kills
			ls.Deaths.Value = st.deaths
		end
	end
	Units.syncBoard()
end

return Units
