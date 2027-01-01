-- Everything a player can wear or show off: gun skins, helmets, armor trims, emotes and kill effects. None of it changes a
-- fight.
-- The server says what each player owns and wears (server Cosmetics.luau), in attributes on the Player:
--   Owned              the ids they own, as JSON; nil until their saved data is in. Free items are not listed.
--   Equipped_<slot>    the id worn in that slot, or nil for the standard look
-- Guns are painted by each client (client Patterns.luau), armor by the server (Characters/Armor.luau). Emotes and kill
-- effects are drawn by client Emotes.luau and KillFx.luau, under the same ids.
--
-- To add an item, add a line to `items`. Its id is saved in players' data, so never rename or reuse one.
--   paints   new colours by material name. Guns: GunCeramic (the shell), GunOrange (accents), GunDark, GunChrome.
--            Armor: Shell (the cream pieces), Metal, Brass. What isn't named keeps its standard colour.
--   model    helmets only: the shape, from ArmorRig.helmets
--   pattern  gun skins with raised shapes (tools/roblox/export_skins.py): a colour for each group of them
--   cycle    the same, for shapes whose colours move along the gun
--   color    hats only: the dot beside its name. Its shape is in Characters/Hats.luau
--   season   hats only: when it shows (Seasons.luau). Its year_ item, which nobody wears, makes it show all year
--   rarity   "common", "rare" or "legendary", for the shop
--   free     everyone has it
-- Rules, checked by tools/roblox/test_cosmetics.luau: never paint Team (it shows whose side you're on), or anything cyan or
-- red that glows (shields up, shields broken), and never use a colour close to either team's.
local HttpService = game:GetService("HttpService")

export type Paint = { color: { number }, neon: boolean?, metal: boolean? }
export type Item = {
	name: string, slot: string, free: boolean?, model: string?, rarity: string?,
	color: { number }?, season: string?,
	paints: { [string]: Paint }?, pattern: { [string]: Paint }?, cycle: { Paint }?,
}

local Cosmetics = {}

Cosmetics.slots = {
	{ id = "carbine", name = "Carbine", standard = "Standard" },
	{ id = "pistol", name = "Pistol", standard = "Standard" },
	{ id = "blade", name = "Ion Cleaver", standard = "Standard" },
	{ id = "helmet", name = "Helmet", standard = "Slot" },
	{ id = "hat", name = "Hat", standard = "None" },
	{ id = "trim", name = "Trim", standard = "Cream" },
	{ id = "emote", name = "Emote", standard = "None" },
	{ id = "kill", name = "Kill effect", standard = "None" },
}

local function paint(r: number, g: number, b: number, look: string?): Paint
	return { color = { r, g, b }, neon = look == "neon" or nil, metal = look == "metal" or nil }
end

local function with(base: { [string]: Paint }, more: { [string]: Paint }): { [string]: Paint }
	local all = table.clone(base)
	for mat, p in more do
		all[mat] = p
	end
	return all
end

-- Wraps: one plain colour with an accent.
local SLATE = { GunCeramic = paint(82, 88, 104), GunOrange = paint(238, 206, 84) }
local MINT = { GunCeramic = paint(150, 214, 172), GunOrange = paint(246, 240, 226) }

-- Gunmetal, Common: bare steel, hazard yellow and stencils.
local GUNMETAL = { GunCeramic = paint(112, 118, 128, "metal"), GunDark = paint(38, 38, 44), GunOrange = paint(244, 196, 38) }
local GUNMETAL_PATTERN = { A = paint(244, 196, 38), B = paint(226, 224, 214) }
-- Starlite, Rare: diner chrome, plum upholstery and a neon sign.
local STARLITE = { GunCeramic = paint(214, 218, 232, "metal"), GunDark = paint(70, 34, 82), GunOrange = paint(255, 96, 206, "neon") }
local STARLITE_PATTERN = { A = paint(255, 96, 206, "neon"), B = paint(255, 226, 92, "neon"), C = paint(70, 34, 82) }
-- Confetti, Legendary: Memphis shapes whose colours run along the gun.
local CONFETTI = { GunCeramic = paint(62, 38, 108), GunDark = paint(236, 70, 168), GunOrange = paint(255, 222, 74) }
local CONFETTI_CYCLE = { paint(255, 222, 74), paint(255, 104, 196), paint(250, 246, 238), paint(120, 232, 150), paint(186, 142, 255) }
local CONFETTI_GLOW = {} -- on the blade, which would drown plain colours
for i, p in CONFETTI_CYCLE do
	CONFETTI_GLOW[i] = { color = p.color, neon = true }
end

local GOLD = { color = { 214, 172, 62 }, metal = true }

Cosmetics.items = {
	carbine_gunmetal = { name = "Gunmetal", slot = "carbine", rarity = "common", paints = GUNMETAL, pattern = GUNMETAL_PATTERN },
	pistol_gunmetal = { name = "Gunmetal", slot = "pistol", rarity = "common", paints = GUNMETAL, pattern = GUNMETAL_PATTERN },
	blade_gunmetal = { name = "Gunmetal", slot = "blade", rarity = "common", paints = with(GUNMETAL, {
		BladeEdge = paint(255, 190, 40, "neon"), BladeCore = paint(255, 240, 196, "neon") }), pattern = GUNMETAL_PATTERN },
	carbine_starlite = { name = "Starlite", slot = "carbine", rarity = "rare", paints = STARLITE, pattern = STARLITE_PATTERN },
	pistol_starlite = { name = "Starlite", slot = "pistol", rarity = "rare", paints = STARLITE, pattern = STARLITE_PATTERN },
	blade_starlite = { name = "Starlite", slot = "blade", rarity = "rare", paints = with(STARLITE, {
		BladeEdge = paint(255, 96, 206, "neon"), BladeCore = paint(255, 214, 244, "neon") }), pattern = STARLITE_PATTERN },
	carbine_confetti = { name = "Confetti", slot = "carbine", rarity = "legendary", paints = CONFETTI, cycle = CONFETTI_CYCLE },
	pistol_confetti = { name = "Confetti", slot = "pistol", rarity = "legendary", paints = CONFETTI, cycle = CONFETTI_CYCLE },
	blade_confetti = { name = "Confetti", slot = "blade", rarity = "legendary", paints = with(CONFETTI, {
		BladeEdge = paint(176, 84, 255, "neon"), BladeCore = paint(74, 30, 150, "neon") }), cycle = CONFETTI_GLOW },
	carbine_slate = { name = "Slate", slot = "carbine", paints = SLATE },
	carbine_mint = { name = "Mint", slot = "carbine", paints = MINT },
	pistol_slate = { name = "Slate", slot = "pistol", paints = SLATE },
	pistol_mint = { name = "Mint", slot = "pistol", paints = MINT },
	pistol_starter = { name = "First Light", slot = "pistol", paints = {
		GunCeramic = paint(250, 214, 96), GunDark = paint(58, 44, 96), GunOrange = paint(250, 246, 238) } },
	pistol_grudge = { name = "Grudge", slot = "pistol", paints = { -- for beating rivals
		GunCeramic = paint(46, 42, 52), GunDark = paint(92, 86, 100), GunOrange = paint(196, 40, 72) } },
	helmet_mast = { name = "Mast", slot = "helmet", model = "mast" },
	helmet_bulwark = { name = "Bulwark", slot = "helmet", model = "bulwark" },
	helmet_hare = { name = "Hare", slot = "helmet", model = "hare" },
	helmet_night = { name = "Night Slot", slot = "helmet", free = true, paints = { Shell = { color = { 44, 46, 60 } }, Metal = GOLD } },
	helmet_dome = { name = "Dome", slot = "helmet", model = "dome" },
	helmet_porthole = { name = "Porthole", slot = "helmet", model = "porthole" },
	helmet_regent = { name = "Regent", slot = "helmet", paints = { Shell = paint(92, 58, 128), Metal = GOLD } }, -- for keeping the crown
	hat_propeller = { name = "Propeller cap", slot = "hat", season = "spring", color = { 104, 190, 98 } },
	hat_flowers = { name = "Flower crown", slot = "hat", season = "spring", color = { 245, 150, 205 } },
	hat_rain = { name = "Rain hat", slot = "hat", season = "spring", color = { 255, 214, 74 } },
	year_propeller = { name = "Propeller cap all year", slot = "year" },
	year_flowers = { name = "Flower crown all year", slot = "year" },
	year_rain = { name = "Rain hat all year", slot = "year" },
	trim_gold = { name = "Gold", slot = "trim", paints = { Shell = GOLD } },
	trim_mint = { name = "Mint", slot = "trim", paints = { Shell = { color = { 150, 214, 172 } } } },
	trim_violet = { name = "Violet", slot = "trim", paints = { Shell = { color = { 132, 96, 190 } } } },
	trim_pearl = { name = "Pearl", slot = "trim", paints = { Shell = { color = { 236, 226, 240 }, metal = true } } },
	trim_rose = { name = "Rose", slot = "trim", paints = { Shell = paint(238, 134, 188) } },
	trim_midnight = { name = "Midnight", slot = "trim", paints = { Shell = paint(48, 44, 68) } },
	trim_starter = { name = "First Light", slot = "trim", paints = { Shell = paint(250, 214, 96) } },
	trim_crew = { name = "Crew", slot = "trim", paints = { Shell = paint(172, 206, 84) } }, -- for members of our community
	emote_wave = { name = "Big Wave", slot = "emote" },
	emote_dance = { name = "Diner Shuffle", slot = "emote" },
	emote_robot = { name = "The Robot", slot = "emote" },
	emote_starter = { name = "Flex", slot = "emote" },
	kill_confetti = { name = "Confetti Pop", slot = "kill" },
	kill_bubbles = { name = "Bubbles", slot = "kill" },
	kill_sparkle = { name = "Starburst", slot = "kill" },
} :: { [string]: Item }

local ATTRIBUTE = {}
for _, slot in Cosmetics.slots do
	ATTRIBUTE[slot.id] = "Equipped_" .. slot.id
end
Cosmetics.attribute = ATTRIBUTE

-- The id a player wears in a slot, or nil for the standard look (and for bots, and slots that don't exist).
function Cosmetics.worn(p: Player?, slot: string): string?
	local name = ATTRIBUTE[slot]
	return if p and name then p:GetAttribute(name) :: string? else nil
end

-- What an item paints, or nil.
function Cosmetics.paints(id: string?): { [string]: Paint }?
	local item = if id then Cosmetics.items[id] else nil
	return item and item.paints
end

-- What to call an item in a sentence: "Dome Helmet", "Grudge Pistol", "Rain hat".
function Cosmetics.title(id: string): string
	local item = Cosmetics.items[id]
	for _, slot in Cosmetics.slots do
		if item and slot.id == item.slot and slot.id ~= "hat" then
			return `{item.name} {slot.name}`
		end
	end
	return if item then item.name else id
end

-- Has a player got this item? For clients; false until their saved data is in.
function Cosmetics.owns(p: Player, id: string): boolean
	local json = p:GetAttribute("Owned")
	return json ~= nil and table.find(HttpService:JSONDecode(json :: string), id) ~= nil
end

-- What a player may wear in a slot, by name. nil until their saved data is in.
function Cosmetics.choices(p: Player, slot: string): { string }?
	local json = p:GetAttribute("Owned")
	if not json then
		return nil
	end
	local owned = {}
	for _, id in HttpService:JSONDecode(json :: string) do
		owned[id] = true
	end
	local list = {}
	for id, item in Cosmetics.items do
		if item.slot == slot and (item.free or owned[id]) then
			table.insert(list, id)
		end
	end
	table.sort(list, function(a, b)
		return Cosmetics.items[a].name < Cosmetics.items[b].name
	end)
	return list
end

return Cosmetics
