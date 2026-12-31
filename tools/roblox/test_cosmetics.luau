-- Checks the locker's server side and the catalogue without Studio: the real server/Cosmetics.luau and shared/Cosmetics.luau,
-- with a pretend Profile and players.
-- Usage: lune run tools/roblox/test_cosmetics.luau (from the repository's root)
local fs, luau, serde, roblox = require("@lune/fs"), require("@lune/luau"), require("@lune/serde"), require("@lune/roblox")
local SRC = "roblox/src/"

local function run(path: string, env)
	return luau.load(fs.readFile(SRC .. path), { debugName = path, environment = setmetatable(env, { __index = getfenv() }) })()
end
local any = setmetatable({}, { __index = function(self) return self end }) -- stands in for `script` and its parents

local HttpService = {
	JSONEncode = function(_, v) return serde.encode("json", v) end,
	JSONDecode = function(_, v) return serde.decode("json", v) end,
}
local Catalogue = run("shared/Cosmetics.luau", { game = { GetService = function() return HttpService end } })
local Rules = run("shared/Seasons.luau", {})
local Hats = fs.readFile(SRC .. "shared/Characters/Hats.luau")
local GunRig, ArmorRig, SkinRig = run("shared/Weapons/GunRig.luau", {}), run("shared/Characters/ArmorRig.luau", {}), run("shared/Weapons/SkinRig.luau", {})
-- the effects and emotes themselves are checked by test_armor.py; here, only that each item has one
local EMOTES, KILLS = fs.readFile(SRC .. "client/Emotes.luau"), fs.readFile(SRC .. "client/KillFx.luau")
local Tuning = run("shared/Tuning.luau", { Color3 = roblox.Color3, Vector3 = roblox.Vector3, Enum = roblox.Enum })

-- ---------------------------------------------------------------- the catalogue keeps its rules
local slots = { year = 0 } -- keeps a hat on all year; nobody wears it
for _, slot in Catalogue.slots do
	slots[slot.id] = 0
end
local function hue(r: number, g: number, b: number): (number, number)
	local h, s = roblox.Color3.fromRGB(r, g, b):ToHSV()
	return h * 360, s
end
local function allowed(id: string, what: string, paint)
	local h, s = hue(table.unpack(paint.color))
	assert(not paint.neon or s < 0.3 or not (h < 25 or h > 335 or (h > 160 and h < 205)), `{id}: {what} glows like a shield`)
	for _, team in Tuning.Teams do
		local c = team.color
		local th = hue(c.R * 255, c.G * 255, c.B * 255)
		local off = math.abs(h - th)
		assert(s < 0.4 or math.min(off, 360 - off) > 18, `{id}: {what} is too close to {team.name}`)
	end
end
for id, item in Catalogue.items do
	assert(slots[item.slot], `{id}: no slot "{item.slot}"`)
	slots[item.slot] += 1
	assert(id:sub(1, #item.slot + 1) == item.slot .. "_", `{id} should start with its slot`)
	if item.slot == "hat" then
		assert(Hats:find(`\t{id} = `, 1, true), `{id} has no shape`)
		assert(Rules.get(item.season), `{id} belongs to no season`)
		assert(Catalogue.items[Rules.yearOf(id)].slot == "year", `{id} can't be kept on all year`)
		allowed(id, "its colour", { color = item.color })
		continue
	elseif item.slot == "year" then
		assert(Catalogue.items["hat" .. id:sub(5)], `{id} belongs to no hat`)
		continue
	end
	assert(not item.model or (item.slot == "helmet" and ArmorRig.helmets[item.model]), `{id}: no helmet "{item.model}"`)
	if item.slot == "emote" or item.slot == "kill" then
		assert((if item.slot == "emote" then EMOTES else KILLS):find(`\t{id} = \{`, 1, true), `{id} does nothing`)
		continue
	end
	assert(item.model or item.paints, `{id} looks like the standard one`)
	assert((item.pattern or item.cycle) == nil or SkinRig[id], `{id} has colours for a pattern, but no pattern`)
	local rig = if item.slot == "helmet" or item.slot == "trim" then ArmorRig else GunRig
	local used = {}
	local places = if item.slot == "helmet" then { if item.model then ArmorRig.helmets[item.model] else ArmorRig.slots.helmet }
		elseif item.slot == "trim" then ArmorRig.slots
		else { GunRig.guns[item.slot] }
	for _, place in places do
		for _, piece in place.pieces do
			used[piece.mat] = true
		end
	end
	for mat, paint in item.paints or {} do
		assert(used[mat], `{id} paints "{mat}", which isn't on it`)
		assert(mat ~= rig.team and mat ~= "ShieldGlow" and mat:sub(1, 9) ~= "PackLight", `{id} paints over {mat}`)
		allowed(id, mat, paint)
	end
	for group, paint in item.pattern or item.cycle or {} do
		allowed(id, `pattern {group}`, paint)
	end
end
for id, skin in SkinRig do
	local item = Catalogue.items[id]
	assert(item and (item.pattern or item.cycle), `no item wears the pattern {id}`)
	for _, pc in skin.pieces do
		assert(item.cycle or item.pattern[pc.group], `{id} has no colour for {pc.group}`)
	end
end
for slot, n in slots do
	assert(n > 0, `nothing for {slot}`)
end

-- ---------------------------------------------------------------- owning and wearing
local onLoaded, onEquip, onEmote, onFinished
local shown, phase, clock = {}, "Playing", 100
local data = {}
local dressed, hatted, season = {}, {}, nil
local Config = { unlockAll = false }
local MODULES = {
	Armor = { wear = function(char, look) dressed[char] = look end },
	Cosmetics = Catalogue,
	Hats = { wear = function(char, id) hatted[char] = id or "none" end },
	Seasons = Rules,
	Config = Config,
	Profile = { get = function(p) return data[p] end, onLoaded = function(fn) onLoaded = fn end },
	Remotes = { Equip = "Equip", Emote = { FireAllClients = function(_, char, id) table.insert(shown, { char, id }) end } },
	Suspicion = { listen = function(remote, fn) if remote == "Equip" then onEquip = fn else onEmote = fn end end },
	Events = { on = function(_, fn) onFinished = fn end, tell = function() end },
	Units = { state = {}, isPlayer = function(u) return u.GetAttribute ~= nil end, teamIndex = function(u) return u.team end },
}
local tree = setmetatable({}, { __index = function(self, k) return MODULES[k] or self end })
local ReplicatedStorage = { WaitForChild = function() return tree end }
local Cosmetics = run("server/Cosmetics.luau", {
	script = { Parent = tree },
	game = { GetService = function(_, name) return if name == "HttpService" then HttpService else ReplicatedStorage end },
	require = function(m) return m end,
	workspace = { GetAttribute = function(_, k) return if k == "Season" then season else phase end },
	os = { clock = function() return clock end },
})
Cosmetics.start()

local function player(health: number?)
	local at = {}
	local on = {}
	local char = { FindFirstChildOfClass = function() return { Health = health or 100 } end, GetAttribute = function(_, k) return on[k] end, on = on }
	return { Character = char, GetAttribute = function(_, k) return at[k] end, SetAttribute = function(_, k, v) at[k] = v end }
end
local function profile(owned, equipped)
	return { owned = owned or {}, equipped = equipped or {} }
end
local function has(p, slot, id): boolean
	return table.find(Catalogue.choices(p, slot), id) ~= nil
end

-- before the data is in: nothing can be given, worn or listed
local p = player()
assert(Catalogue.choices(p, "helmet") == nil)
assert(not Cosmetics.grant(p, "helmet_dome") and not Cosmetics.equip(p, "carbine", "carbine_slate"))
assert(Catalogue.worn(p, "carbine") == nil and Catalogue.worn(nil, "carbine") == nil and Catalogue.worn(p, "rail") == nil)

data[p] = profile()
onLoaded(p)
assert(has(p, "helmet", "helmet_night") and not has(p, "helmet", "helmet_dome") and not has(p, "carbine", "carbine_slate"))

-- a skin of their own, and one that isn't
onEquip(p, "carbine", "carbine_mint")
assert(Catalogue.worn(p, "carbine") == nil)
Cosmetics.grant(p, "carbine_slate")
onEquip(p, "carbine", "carbine_slate")
assert(Catalogue.worn(p, "carbine") == "carbine_slate" and data[p].equipped.carbine == "carbine_slate")
assert(Catalogue.paints(Catalogue.worn(p, "carbine")) == Catalogue.items.carbine_slate.paints)

-- a helmet they must earn first
onEquip(p, "helmet", "helmet_dome")
assert(Catalogue.worn(p, "helmet") == nil and data[p].equipped.helmet == nil)
assert(Cosmetics.grant(p, "helmet_dome") and Cosmetics.grant(p, "helmet_dome") and not Cosmetics.grant(p, "helmet_none"))
assert(data[p].owned.helmet_dome and has(p, "helmet", "helmet_dome") and Catalogue.worn(p, "helmet") == nil, "given, not put on")
onEquip(p, "helmet", "helmet_dome")
assert(Catalogue.worn(p, "helmet") == "helmet_dome" and dressed[p.Character].model == "dome", "on their body at once")
Cosmetics.grant(p, "trim_gold")
onEquip(p, "trim", "trim_gold")
assert(dressed[p.Character].model == "dome" and dressed[p.Character].trim == Catalogue.items.trim_gold.paints)
onEquip(p, "helmet", nil)
assert(Catalogue.worn(p, "helmet") == nil and data[p].equipped.helmet == nil and dressed[p.Character].model == nil)

-- a hat: in its season, or all year for those who have that too, and never with the crown
Cosmetics.grant(p, "hat_rain")
onEquip(p, "hat", "hat_rain")
assert(Catalogue.worn(p, "hat") == "hat_rain" and hatted[p.Character] == "none", "out of season")
season = "spring"
Cosmetics.hat(p)
assert(hatted[p.Character] == "hat_rain", "in season")
p.Character.on.Crown = true
Cosmetics.hat(p)
assert(hatted[p.Character] == "none", "under the crown")
p.Character.on.Crown = nil
season = nil
Cosmetics.hat(p)
assert(hatted[p.Character] == "none")
Cosmetics.grant(p, "year_rain")
assert(hatted[p.Character] == "hat_rain", "all year, at once")
onEquip(p, "year", "year_rain")
assert(data[p].equipped.year == nil, "nobody wears a year")
onEquip(p, "hat", nil)
assert(hatted[p.Character] == "none")

-- whatever a cheat sends
for _, junk in { { "carbine", "pistol_mint" }, { "carbine", 5 }, { "carbine", false }, { "carbine", {} }, { "nose", "carbine_mint" }, { 5, "carbine_mint" }, { {}, {} }, { "carbine", "nope" }, {} } do
	onEquip(p, junk[1], junk[2])
end
assert(Catalogue.worn(p, "carbine") == "carbine_slate" and serde.encode("json", data[p].equipped, false):find("nose") == nil)

-- coming back: worn again; an item that is gone or not theirs isn't shown, but isn't forgotten either
local back = player(0)
data[back] = profile({ helmet_porthole = true, retired_thing = true }, { helmet = "helmet_porthole", carbine = "retired_thing", pistol = "carbine_mint", trim = "trim_gold" })
onLoaded(back)
assert(Catalogue.worn(back, "helmet") == "helmet_porthole")
assert(not Catalogue.worn(back, "carbine") and not Catalogue.worn(back, "pistol") and not Catalogue.worn(back, "trim"))
assert(data[back].equipped.carbine == "retired_thing" and data[back].owned.retired_thing)
assert(not dressed[back.Character], "the dead aren't dressed")

-- emotes: only what they wear, only in the lobby or after the match, and not all the time
local state = MODULES.Units.state
state[p] = {}
onEmote(p)
Cosmetics.grant(p, "emote_wave")
onEquip(p, "emote", "emote_wave")
onEmote(p)
assert(#shown == 0, "not in a fight")
p:SetAttribute("InLobby", true)
onEmote(p)
onEmote(p)
assert(#shown == 1 and shown[1][2] == "emote_wave" and shown[1][1] == p.Character)
clock += 2
p:SetAttribute("Practice", true)
onEmote(p)
assert(#shown == 1, "not on the practice range")
p:SetAttribute("InLobby", nil)
p:SetAttribute("Practice", nil)
phase = "Results"
p.team = 2
local bot = {}
state[bot] = {}
onFinished(1)
onFinished(nil)
assert(#shown == 1, "only winners celebrate")
onFinished(2)
clock += 2
onFinished(p)
clock += 2
onFinished(bot)
assert(#shown == 3)

-- everything, for a test in Studio, without it being saved as owned
Config.unlockAll = true
local tester = player()
data[tester] = profile()
onLoaded(tester)
onEquip(tester, "helmet", "helmet_porthole")
assert(Catalogue.worn(tester, "helmet") == "helmet_porthole" and next(data[tester].owned) == nil)

local n = 0
for _ in Catalogue.items do
	n += 1
end
print(`ok: {n} items follow the rules; granting, wearing, coming back and bad messages all behave`)
