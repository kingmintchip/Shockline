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

export type WeaponState = { mag: number, reserve: number, nextShot: number, reloadDone: number, burstLeft: number }
export type UState = {
	slot: number,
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

function Units.freshWeapons(): { [string]: WeaponState }
	local w = {}
	for _, id in T.Loadout do
		local d = T.Weapons[id]
		w[id] = { mag = d.mag, reserve = d.reserve, nextShot = 0, reloadDone = 0, burstLeft = 0 }
	end
	return w
end

-- Starts tracking a unit. It is not alive until Spawns.spawn puts it on the map.
function Units.add(u)
	state[u] = {
		slot = 1, weapons = Units.freshWeapons(), shield = T.maxShield, health = T.maxHealth, lastHit = 0,
		lastAttacker = nil, alive = false, nextMelee = 0, kills = 0, deaths = 0, hill = 0,
	}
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
	local id = T.Loadout[st.slot]
	local w = st.weapons[id]
	Remotes.Hud:FireClient(u, "ammo", id, w.mag, w.reserve)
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

-- Tells clients which gun to draw in the unit's hands (client HeldGuns.luau).
function Units.showGun(u)
	local st = state[u]
	if st and u.Character then
		u.Character:SetAttribute("Gun", T.Loadout[st.slot])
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
