-- Everything a player can wear: gun skins, helmets and armor trims. None of it changes a fight.
-- The server says what each player owns and wears (server Cosmetics.luau), in attributes on the Player:
--   Owned              the ids they own, as JSON; nil until their saved data is in. Free items are not listed.
--   Equipped_<slot>    the id worn in that slot, or nil for the standard look
-- Guns are painted by each client (ViewModel and HeldGuns), armor by the server (Characters/Armor.luau).
--
-- To add an item, add a line to `items`. Its id is saved in players' data, so never rename or reuse one.
--   paints   new colours by material name. Guns: GunCeramic (the shell), GunOrange (accents), GunDark, GunChrome.
--            Armor: Shell (the cream pieces), Metal, Brass. What isn't named keeps its standard colour.
--   model    helmets only: the shape, from ArmorRig.helmets
--   free     everyone has it
-- Rules, checked by tools/roblox/test_cosmetics.luau: never paint Team (it shows whose side you're on), or anything cyan or
-- red that glows (shields up, shields broken), and never use a colour close to either team's.
local HttpService = game:GetService("HttpService")

export type Paint = { color: { number }, neon: boolean?, metal: boolean? }
export type Item = { name: string, slot: string, free: boolean?, model: string?, paints: { [string]: Paint }? }

local Cosmetics = {}

Cosmetics.slots = {
	{ id = "carbine", name = "Carbine", standard = "Standard" },
	{ id = "pistol", name = "Pistol", standard = "Standard" },
	{ id = "helmet", name = "Helmet", standard = "Slot" },
	{ id = "trim", name = "Trim", standard = "Cream" },
}

-- Placeholders until the launch cosmetics are made (roadmap R31).
local SLATE = { GunCeramic = { color = { 82, 88, 104 } }, GunOrange = { color = { 238, 206, 84 } } }
local MINT = { GunCeramic = { color = { 150, 214, 172 } }, GunOrange = { color = { 246, 240, 226 } } }
local GOLD = { color = { 214, 172, 62 }, metal = true }

Cosmetics.items = {
	carbine_slate = { name = "Slate", slot = "carbine", free = true, paints = SLATE },
	carbine_mint = { name = "Mint", slot = "carbine", free = true, paints = MINT },
	pistol_slate = { name = "Slate", slot = "pistol", free = true, paints = SLATE },
	pistol_mint = { name = "Mint", slot = "pistol", free = true, paints = MINT },
	helmet_night = { name = "Night Slot", slot = "helmet", free = true, paints = { Shell = { color = { 44, 46, 60 } }, Metal = GOLD } },
	helmet_dome = { name = "Dome", slot = "helmet", model = "dome" },
	helmet_porthole = { name = "Porthole", slot = "helmet", model = "porthole" },
	trim_gold = { name = "Gold", slot = "trim", paints = { Shell = GOLD } },
	trim_mint = { name = "Mint", slot = "trim", paints = { Shell = { color = { 150, 214, 172 } } } },
	trim_violet = { name = "Violet", slot = "trim", paints = { Shell = { color = { 132, 96, 190 } } } },
	trim_pearl = { name = "Pearl", slot = "trim", paints = { Shell = { color = { 236, 226, 240 }, metal = true } } },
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
