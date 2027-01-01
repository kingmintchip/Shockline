-- What the shop sells: prices, bundles, and which items are in it today. The items themselves are in Cosmetics.luau. The
-- server sells (server Shop.luau); clients only show it and ask (client Shop.luau).
-- Nothing in here may change a fight, and nothing is random: players see exactly what they pay for.
local Cosmetics = require(script.Parent.Cosmetics)
local Levels = require(script.Parent.Levels)
local Seasons = require(script.Parent.Seasons)

local Shop = {}

-- Every offer has an id: the item's own, or the bundle's name. Ids are saved in players' data (which purchase was which), so
-- never rename or reuse one.
--   items    what it gives. Once a player has any of them, it isn't sold to them any more, so nobody pays twice.
--   robux    the planned price. The real one is set on the product in the Creator Hub, and clients show that.
--   bolts    the price in Bolts, which are earned by playing (server Bolts.luau)
--   season   in stock only during this season
--   needs    an item you must have first
export type Offer = { items: { string }, robux: number?, bolts: number?, name: string?, about: string?, season: string?, needs: string? }

-- The developer product behind each Robux offer: [offer id] = product id. An offer without one shows as "Coming soon" and can't be
-- bought. Changing a price means changing it on the product too: roblox/README.md, "Shop".
Shop.PRODUCTS = {
	carbine_gunmetal = 3758199973,
	pistol_gunmetal = 3758200547,
	blade_gunmetal = 3758200587,
	set_gunmetal = 3758200627,
	carbine_starlite = 3758200640,
	pistol_starlite = 3758200652,
	blade_starlite = 3758200660,
	set_starlite = 3758200669,
	carbine_confetti = 3758200681,
	pistol_confetti = 3758200693,
	blade_confetti = 3758200703,
	set_confetti = 3758200712,
	helmet_mast = 3758200719,
	helmet_bulwark = 3758200727,
	helmet_hare = 3758200735,
	starter = 3758200746,
} :: { [string]: number }

local GUNS = { "carbine", "pistol", "blade" } -- weapon ids: the blade is the Ion Cleaver
local LINES = {
	{ id = "gunmetal", name = "Gunmetal set", skin = 299, set = 699 },
	{ id = "starlite", name = "Starlite set", skin = 449, set = 999 },
	{ id = "confetti", name = "Confetti set", skin = 599, set = 1299 },
}
local WRAPS = { "carbine_slate", "pistol_slate", "trim_rose", "carbine_mint", "pistol_mint", "trim_midnight" }
local EXTRAS = { "emote_wave", "kill_confetti", "emote_dance", "kill_bubbles", "emote_robot", "kill_sparkle" }

local offers: { [string]: Offer } = {
	starter = {
		items = { "pistol_starter", "trim_starter", "emote_starter" },
		robux = 99,
		name = "Starter pack",
		about = "A Pistol skin, a trim and an emote you can't get any other way. Once per player.",
	},
}
for _, line in LINES do
	local set = {}
	for i, gun in GUNS do
		set[i] = `{gun}_{line.id}`
		offers[set[i]] = { items = { set[i] }, robux = line.skin }
	end
	offers["set_" .. line.id] = { items = set, robux = line.set, name = line.name, about = "Carbine, Pistol and Ion Cleaver skins, for less than one by one." }
end
for _, id in { "helmet_mast", "helmet_bulwark", "helmet_hare" } do
	offers[id] = { items = { id }, robux = 249 }
end
for _, id in WRAPS do
	offers[id] = { items = { id }, bolts = 200 }
end
for _, id in EXTRAS do
	offers[id] = { items = { id }, bolts = if string.sub(id, 1, 5) == "emote" then 300 else 600 }
end
-- Hats: those that can be found are also sold, to show all year. One that was earned or found can be kept on all year.
for _, s in Seasons.list do
	for _, hat in s.find do
		offers[hat] = { items = { hat, Seasons.yearOf(hat) }, robux = 249, name = Cosmetics.items[hat].name, about = `Shows all year. Here until {Seasons.day(s, true)}, and back every year.`, season = s.id }
	end
	for _, hat in { s.earn, table.unpack(s.find) } do
		offers[Seasons.yearOf(hat)] = { items = { Seasons.yearOf(hat) }, robux = 99, about = `Your hat shows all year, not only in {string.lower(s.name)}.`, needs = hat }
	end
end
Shop.offers = offers

Shop.ALWAYS = { "set_gunmetal", "set_starlite", "set_confetti", "helmet_mast", "helmet_bulwark", "helmet_hare", "starter" }

local GRACE = 60 -- seconds after the stock changes in which the old one can still be bought

-- Three skins, one of each rarity and each for another gun, and two Bolts items. A skin is back every third day, a Bolts item
-- about every sixth. The same for everyone, and changes with the daily challenges, at midnight UTC.
function Shop.today(day: number): { string }
	local list = {}
	for i, line in LINES do
		list[i] = `{GUNS[(day + i) % #GUNS + 1]}_{line.id}`
	end
	table.insert(list, WRAPS[day % #WRAPS + 1])
	table.insert(list, EXTRAS[(day + day // #WRAPS) % #EXTRAS + 1])
	return list
end

-- Can it be sold at all? False while one of its items isn't in the game yet, or is free for everyone.
function Shop.exists(id: string): boolean
	local offer = offers[id]
	if not offer then
		return false
	end
	for _, item in offer.items do
		if not Cosmetics.items[item] or Cosmetics.items[item].free then
			return false
		end
	end
	return true
end

function Shop.inStock(id: string, time: number): boolean
	local offer = offers[id]
	if offer and offer.season then
		return workspace:GetAttribute("Season") == offer.season
	end
	return (offer ~= nil and offer.needs ~= nil)
		or table.find(Shop.ALWAYS, id) ~= nil
		or table.find(Shop.today(Levels.day(time)), id) ~= nil
		or table.find(Shop.today(Levels.day(time - GRACE)), id) ~= nil
end

-- The hats a player can do something about: this season's, and any they have that don't show all year.
function Shop.hats(season: string?, owns: (string) -> boolean): { string }
	local list = {}
	for _, s in Seasons.list do
		for _, hat in { s.earn, table.unpack(s.find) } do
			local year = Seasons.yearOf(hat)
			if owns(hat) and not owns(year) then
				table.insert(list, year)
			elseif offers[hat] and s.id == season then
				table.insert(list, hat)
			end
		end
	end
	return list
end

-- The offer a product id belongs to.
function Shop.offerOf(product: number): string?
	for id, p in Shop.PRODUCTS do
		if p == product then
			return id
		end
	end
	return nil
end

-- "Gunmetal Carbine", "Mast Helmet", "Starter pack"
function Shop.name(id: string): string
	local offer = offers[id]
	if offer and offer.name then
		return offer.name
	end
	return Cosmetics.title(id)
end

return Shop
