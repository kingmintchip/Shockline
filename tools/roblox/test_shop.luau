-- Checks the shop without Studio:  lune run tools/roblox/test_shop.luau (from the repository's root)
-- Runs the real shared Shop, Cosmetics and Levels and server Profile, Cosmetics, Bolts and Shop on pretend servers that share
-- one data store, with a pretend Roblox that holds a payment until it is confirmed and asks again only when the player next
-- joins. Then things go wrong: people leave mid-purchase, servers crash, saves fail or only seem to.
local fs, luau, serde = require("@lune/fs"), require("@lune/luau"), require("@lune/serde")
local SRC = "roblox/src/"

local function check(ok, what)
	if not ok then
		error("FAILED: " .. what, 0)
	end
end

-- ---------------------------------------------------------------- pretend clock
local DAY = 86400
local NOON = 20822 * DAY + 43200
local clock, order, queue = NOON, 0, {}
local current: any = nil -- the server whose code is running
local function later(t, server, thread, ...)
	order += 1
	table.insert(queue, { t = t, n = order, server = server, thread = thread, args = table.pack(...) })
end
local function resume(server, thread, ...)
	if server and server.dead then
		return
	end
	local before = current
	current = server
	local ok, err = coroutine.resume(thread, ...)
	current = before
	if not ok then
		error(debug.traceback(thread, tostring(err)), 0)
	end
end
local task_ = {
	wait = function(seconds)
		later(clock + (seconds or 0), current, coroutine.running())
		coroutine.yield()
	end,
	spawn = function(f, ...)
		resume(current, if type(f) == "function" then coroutine.create(f) else f, ...)
	end,
	delay = function(seconds, f, ...)
		later(clock + seconds, current, coroutine.create(f), ...)
	end,
}
local function run(seconds: number)
	local stop = clock + seconds
	while true do
		local best
		for i, e in queue do
			if e.t <= stop and (not best or e.t < queue[best].t or (e.t == queue[best].t and e.n < queue[best].n)) then
				best = i
			end
		end
		if not best then
			break
		end
		local e = table.remove(queue, best)
		clock = math.max(clock, e.t)
		resume(e.server, e.thread, table.unpack(e.args, 1, e.args.n))
	end
	clock = stop
end

local seed = 11
local function random(): number
	seed = (seed * 1103515245 + 12345) % 2147483648
	return seed / 2147483648
end

-- ---------------------------------------------------------------- pretend data store
local stored = {}
local failBefore, failAfter = 0, 0 -- chances of failing before and after the change goes through
local STORE = {
	UpdateAsync = function(_, key, change)
		task_.wait(0.05 + random() * 0.4)
		if random() < failBefore then
			error("502: pretend outage")
		end
		local new = change(stored[key] and serde.decode("json", stored[key]))
		if new ~= nil then
			stored[key] = serde.encode("json", new)
		end
		task_.wait(0.05 + random() * 0.4)
		if random() < failAfter then
			error("500: failed, but the change went through")
		end
	end,
}
local function saved(id: number)
	return serde.decode("json", stored["player_" .. id]).data
end

-- ---------------------------------------------------------------- the catalogue, with every launch item in it
local HttpService = {
	JSONEncode = function(_, v) return serde.encode("json", v) end,
	JSONDecode = function(_, v) return serde.decode("json", v) end,
	GenerateGUID = function() return tostring(random()) end,
}
local function load(path: string, env)
	for _, k in { "math", "table", "string", "type", "tostring", "next", "pcall", "error", "assert", "warn", "print" } do
		env[k] = env[k] or getfenv()[k]
	end
	return luau.load(fs.readFile(SRC .. path), { debugName = path, environment = env })()
end
local Items = load("shared/Cosmetics.luau", { game = { GetService = function() return HttpService end } })
local Levels = load("shared/Levels.luau", {})
local SeasonRules = load("shared/Seasons.luau", { os = os })
local season = nil -- the one that is on
local function loadCatalogue()
	return load("shared/Shop.luau", { script = { Parent = { Cosmetics = Items, Levels = Levels, Seasons = SeasonRules } }, require = function(m) return m end,
		workspace = { GetAttribute = function() return season end } })
end
local Catalogue = loadCatalogue()
local real = table.clone(Items.items)
for _, offer in Catalogue.offers do
	for _, id in offer.items do
		local slot = string.match(id, "^(%a+)_")
		Items.items[id] = { name = id, slot = slot, paints = {} }
	end
end
local onSale = Catalogue.PRODUCTS -- the real ids; everything below uses pretend ones
local PRODUCTS, n = {}, 1000
for id, offer in Catalogue.offers do
	if offer.robux then
		n += 1
		PRODUCTS[id] = n
	end
end
Catalogue.PRODUCTS = PRODUCTS

-- ---------------------------------------------------------------- pretend Roblox and servers
local payments = {} -- { id, user, product, spent, granted }
local function signal()
	local s = { fns = {} }
	function s.Connect(_, f) table.insert(s.fns, f) end
	function s.fire(...) for _, f in s.fns do task_.spawn(f, ...) end end
	return s
end
local function newServer(o: any?)
	local options = o or {}
	local s: any = { players = {}, prompts = {}, said = {}, steps = {}, warnings = {} }
	local request: any = nil
	local market = { PromptProductPurchaseFinished = signal(), PromptProductPurchase = function(_, p, product)
		check(not options.noPrompt, "pretend prompt error")
		table.insert(s.prompts, { p, product })
	end } :: any
	local removing = signal()
	local services = {
		HttpService = HttpService, MarketplaceService = market,
		DataStoreService = { GetDataStore = function() return STORE end },
		RunService = { IsStudio = function() return false end },
		Players = { PlayerRemoving = removing, GetPlayerByUserId = function(_, id)
			for _, p in s.players do
				if p.UserId == id then return p end
			end
			return nil
		end },
	}
	local names = setmetatable({}, { __index = function(_, k) return k end })
	services.ReplicatedStorage = { WaitForChild = function() return { Shop = "Catalogue", Cosmetics = "Items", Characters = { Armor = "Armor", Hats = "Hats" }, Seasons = "Seasons" } end }
	local modules: any = {
		Catalogue = Catalogue, Items = Items, Armor = { wear = function() end }, Hats = { wear = function() end }, Seasons = SeasonRules, Config = { shopTest = options.test == true, unlockAll = false },
		Remotes = { Equip = "Equip", Emote = "Emote", Shop = { FireClient = function(_, p, ...) table.insert(s.said, { p.UserId, ... }) end } },
		Suspicion = { listen = function(remote, f) if remote ~= "Equip" and remote ~= "Emote" then request = f end end },
		Analytics = { shop = function(_, step, id) table.insert(s.steps, `{step} {id or ""}`) end },
		Events = { tell = function() end, on = function() end },
		Units = { state = {} },
	}
	local function module(name)
		modules[name] = load(`server/{name}.luau`, {
			game = { GetService = function(_, k) return services[k] end, BindToClose = function() end }, script = { Parent = names },
			require = function(m) return modules[m] end, task = task_, workspace = { SetAttribute = function() end },
			os = { time = function() return math.floor(clock) end, clock = function() return clock end },
			warn = function(m) table.insert(s.warnings, m) end,
			Enum = { ProductPurchaseDecision = { PurchaseGranted = "granted", NotProcessedYet = "not yet" } },
		})
	end
	function s.call(f, ...)
		resume(s, coroutine.create(f), ...)
	end
	for _, name in { "Profile", "Cosmetics", "Bolts", "Shop" } do
		module(name)
	end
	s.Profile, s.Bolts = modules.Profile, modules.Bolts
	s.call(function()
		s.Profile.start()
		modules.Cosmetics.start()
		modules.Bolts.start()
		modules.Shop.start()
	end)
	local function receipt(pay)
		s.call(function()
			local answer = market.ProcessReceipt({ PlayerId = pay.user, ProductId = pay.product, PurchaseId = pay.id, CurrencySpent = pay.spent })
			if answer == "granted" then
				-- the promise that matters: Roblox takes the money only for what is safely stored
				check(saved(pay.user).receipts[pay.id], "confirmed before it was saved")
				pay.granted = true
			end
		end)
	end
	function s.join(id: number)
		local at = {}
		local p: any = { UserId = id, Name = "P" .. id, Parent = true, GetAttribute = function(_, k) return at[k] end, SetAttribute = function(_, k, v) at[k] = v end }
		table.insert(s.players, p)
		s.call(s.Profile.open, p)
		for _, pay in payments do
			if pay.user == id and not pay.granted then
				receipt(pay)
			end
		end
		return p
	end
	function s.leave(p)
		p.Parent = nil
		table.remove(s.players, table.find(s.players, p))
		s.call(s.Profile.close, p)
		s.call(removing.fire, p)
	end
	function s.ask(p, what, id) s.call(request, p, what, id) end
	-- The player says yes to a purchase. `slow`: Roblox sends no receipt until they join again.
	function s.pay(user: number, product: number, slow: boolean?)
		local spent = 0
		for id, x in PRODUCTS do
			if x == product then spent = Catalogue.offers[id].robux end
		end
		local pay = { id = "buy" .. #payments + 1, user = user, product = product, spent = spent, granted = false }
		table.insert(payments, pay)
		if not slow then
			receipt(pay)
		end
		s.call(market.PromptProductPurchaseFinished.fire, user, product, true)
		return pay
	end
	function s.cancel(user, product) s.call(market.PromptProductPurchaseFinished.fire, user, product, false) end
	function s.heard(p, what): any
		for _, m in s.said do
			if m[1] == p.UserId and m[2] == what then return m end
		end
		return nil
	end
	return s
end

local function reset()
	stored, queue, payments, failBefore, failAfter, clock = {}, {}, {}, 0, 0, NOON
end
local passed = 0
local function test(name, f)
	reset()
	f()
	passed += 1
	print("ok  " .. name)
end
local TODAY = Catalogue.today(Levels.day(NOON))

-- ---------------------------------------------------------------- the stock
test("the launch list is the approved one: 16 offers for Robux and 12 for Bolts, at the approved prices", function()
	local robux, bolts, seen = {}, {}, {}
	for id, o in Catalogue.offers do
		if o.season or o.needs then
			continue -- hats: see below
		end
		check((o.robux == nil) ~= (o.bolts == nil), id .. " needs one price")
		local list = if o.robux then robux else bolts
		list[o.robux or o.bolts] = (list[o.robux or o.bolts] or 0) + 1
		if #o.items == 1 then seen[o.items[1]] = true end
	end
	for price, count in { [299] = 3, [449] = 3, [599] = 3, [699] = 1, [999] = 1, [1299] = 1, [249] = 3, [99] = 1 } do
		check(robux[price] == count, `offers at {price} Robux`)
	end
	check(bolts[200] == 6 and bolts[300] == 3 and bolts[600] == 3, "offers for Bolts")
	for _, item in Catalogue.offers.starter.items do
		check(not seen[item], item .. " is sold apart from the starter pack too")
	end
end)

test("hats: two for sale in their season, and the whole year for any that you have", function()
	local list = {}
	for id, o in Catalogue.offers do
		if o.season or o.needs then
			list[id] = o.robux
			check(not table.find(TODAY, id) and not table.find(Catalogue.ALWAYS, id), id .. " is on another page")
		end
	end
	check(list.hat_flowers == 249 and list.hat_rain == 249 and list.hat_propeller == nil, "hats for sale")
	check(list.year_flowers == 99 and list.year_rain == 99 and list.year_propeller == 99, "whole years")
	check(Catalogue.inStock("hat_rain", NOON) == false and Catalogue.inStock("year_rain", NOON), "out of season")
	season = "spring"
	check(Catalogue.inStock("hat_rain", NOON), "in season")
	season = nil
	local function page(now, ...)
		local has = { ... }
		return table.concat(Catalogue.hats(now, function(id) return table.find(has, id) ~= nil end), " ")
	end
	check(page(nil) == "", "nothing between seasons")
	check(page("spring") == "hat_flowers hat_rain", "for sale in spring")
	check(page(nil, "hat_rain") == "year_rain", "a hat you found")
	check(page("spring", "hat_propeller", "hat_rain") == "year_propeller hat_flowers year_rain", "some of each")
	check(page(nil, "hat_rain", "year_rain") == "", "a hat you bought")
end)

test("five slots a day: three skins for different guns and two for Bolts, and everything comes round", function()
	local last = {}
	local gap = 0
	for day = 20000, 20400 do
		local list, guns, here = Catalogue.today(day), {}, {}
		check(#list == 5, "five")
		for i, id in list do
			local o = Catalogue.offers[id]
			check(o and not here[id], "unknown or twice: " .. id)
			here[id] = true
			check((o.robux ~= nil) == (i <= 3), "order")
			if o.robux then
				guns[Items.items[id].slot] = true
			end
			check(last[id] ~= day - 1, `{id} two days running`)
			if last[id] then
				gap = math.max(gap, if i <= 3 then day - last[id] else 0)
				check(day - last[id] <= 11, id .. " is away too long")
			end
			last[id] = day
		end
		check(guns.carbine and guns.pistol and guns.blade, "three guns")
	end
	check(gap == 3, "skins away for " .. gap)
	local count = 0
	for _ in last do count += 1 end
	check(count == 21, "all 9 skins and 12 Bolts items get a turn, got " .. count)
	for _, id in Catalogue.ALWAYS do
		check(Catalogue.offers[id] and not last[id], id)
	end
	local midnight = 20001 * DAY
	local old = Catalogue.today(20000)[1]
	check(Catalogue.inStock(old, midnight + 30) and not Catalogue.inStock(old, midnight + 90), "a minute's grace")
	check(Catalogue.inStock("starter", midnight) and not Catalogue.inStock("nonsense", midnight), "always there")
end)

test("offers wait for their items, and nothing free is sold", function()
	local all = Items.items
	Items.items = real
	for id, item in real do
		check(not (item.free and Catalogue.exists(id)), id .. " is free")
	end
	Items.items = table.clone(all)
	Items.items.blade_starlite = nil
	check(not Catalogue.exists("set_starlite") and Catalogue.exists("carbine_starlite") and not Catalogue.exists("blade_starlite"), "a set with a piece missing")
	Items.items = all
	check(Catalogue.name("helmet_mast") == "helmet_mast Helmet" and Catalogue.name("set_confetti") == "Confetti set", "names")
end)

-- ---------------------------------------------------------------- Bolts
test("Bolts buy an item once, for exactly its price, and both are saved", function()
	local s = newServer()
	local p = s.join(1)
	local id = TODAY[4]
	s.ask(p, "buy", id)
	check(s.heard(p, "wait"), "bought before their data came")
	run(3)
	check(p:GetAttribute("Bolts") == 0, "shown")
	s.ask(p, "buy", id)
	check(s.heard(p, "poor") and not s.Profile.get(p).owned[id], "bought without Bolts")
	s.call(s.Bolts.earn, p, 450, "match")
	s.ask(p, "buy", id)
	s.ask(p, "buy", id)
	s.ask(p, "buy", id)
	run(5)
	check(saved(1).currency == 250 and saved(1).owned[id] and saved(1).currencyEarned == 450, "price")
	check(p:GetAttribute("Bolts") == 250 and s.heard(p, "owned"), "bought twice")
end)

test("only what is in stock, and no nonsense", function()
	local s = newServer()
	local p = s.join(1)
	run(3)
	s.call(s.Bolts.earn, p, 9999, "match")
	local away = nil
	for id, o in Catalogue.offers do
		if o.bolts and not table.find(TODAY, id) then away = id end
	end
	s.ask(p, "buy", away)
	check(s.heard(p, "gone"), "sold something that isn't in today")
	for _, junk in { { "buy" }, { "buy", 5 }, { "buy", {} }, { "buy", "helmet_dome" }, { "buy", "nope" }, { 7, TODAY[4] }, { "look", "starter" }, {} } do
		s.ask(p, junk[1], junk[2])
	end
	run(3)
	check(#s.prompts == 0 and s.Profile.get(p).currency == 9999 and next(s.Profile.get(p).owned) == nil, "nonsense did something")
	check(#s.steps == 0, "counted a look before the shop was opened")
	s.ask(p, "open"); s.ask(p, "open"); s.ask(p, "look", "starter"); s.ask(p, "look", "starter"); s.ask(p, "buy", "starter")
	check(table.concat(s.steps, ",") == "1 ,2 starter,3 starter", "steps: " .. table.concat(s.steps, ","))
end)

-- ---------------------------------------------------------------- Robux
test("a purchase for Robux: prompt, delivery, saved, then confirmed", function()
	local s = newServer()
	local p = s.join(1)
	run(3)
	s.ask(p, "buy", TODAY[1])
	check(#s.prompts == 1 and s.prompts[1][2] == PRODUCTS[TODAY[1]] and not s.Profile.get(p).owned[TODAY[1]], "prompt")
	s.cancel(1, PRODUCTS[TODAY[1]])
	check(s.heard(p, "closed") and p:GetAttribute("Paying") == nil, "cancelled")
	s.ask(p, "buy", TODAY[1])
	local pay = s.pay(1, PRODUCTS[TODAY[1]])
	run(5)
	check((p:GetAttribute("Owned") or ""):find(TODAY[1], 1, true), "not in the locker until they rejoin")
	check(pay.granted and saved(1).owned[TODAY[1]] and s.heard(p, "bought") and p:GetAttribute("Paying") == nil, "delivered")
	s.ask(p, "buy", TODAY[1])
	check(#s.prompts == 2 and s.heard(p, "owned"), "offered again")
end)

test("a set isn't sold to someone with part of it, nor a part to someone with the set, and the starter pack only once", function()
	local s = newServer()
	local p, q = s.join(1), s.join(2)
	run(3)
	local set = nil
	for _, id in Catalogue.ALWAYS do
		if table.find(Catalogue.offers[id].items, TODAY[1]) then set = id end
	end
	s.pay(1, PRODUCTS[TODAY[1]])
	s.pay(2, PRODUCTS[set])
	s.pay(2, PRODUCTS.starter)
	run(5)
	s.ask(p, "buy", set)
	s.ask(q, "buy", TODAY[1])
	s.ask(q, "buy", "starter")
	check(#s.prompts == 0, "asked to pay again")
	check(saved(2).owned.pistol_starter and saved(2).owned.trim_starter and saved(2).owned.emote_starter, "the whole pack")
end)

test("a purchase on its way closes the offer, also after rejoining, but not for ever", function()
	local s = newServer()
	local p = s.join(1)
	run(3)
	s.pay(1, PRODUCTS[TODAY[1]], true)
	s.ask(p, "buy", TODAY[1])
	check(#s.prompts == 0 and s.heard(p, "paying") and p:GetAttribute("Paying"), "asked to pay while it was on its way")
	s.leave(p)
	run(3)
	payments[1].granted = true -- pretend no receipt comes at all
	p = s.join(1)
	run(3)
	s.ask(p, "buy", TODAY[1])
	check(#s.prompts == 0, "asked to pay after rejoining")
	run(601)
	s.ask(p, "buy", TODAY[1])
	check(#s.prompts == 1 and p:GetAttribute("Paying") == nil, "closed for ever")
end)

test("leaving at any moment of a purchase: delivered on the next visit, once", function()
	for i = 0, 40 do
		reset()
		local s = newServer()
		local p = s.join(1)
		run(3)
		local pay = s.pay(1, PRODUCTS[TODAY[1]])
		run(i * 0.05)
		s.leave(p)
		run(i % 5)
		local s2 = newServer()
		local p2 = s2.join(1)
		run(20)
		check(pay.granted and saved(1).owned[TODAY[1]] and saved(1).currency == 0, `left after {i * 0.05} s`)
		check(p2:GetAttribute("Owned"):find(TODAY[1]) ~= nil, "not in the locker")
	end
end)

test("a server crash at any moment: delivered by the next server, once", function()
	for i = 0, 40 do
		reset()
		local s = newServer()
		s.join(1)
		run(3)
		local pay = s.pay(1, PRODUCTS[TODAY[1]])
		run(i * 0.05)
		s.dead = true
		local s2 = newServer()
		s2.join(1)
		run(200) -- the crashed server's lock has to run out
		check(pay.granted and saved(1).owned[TODAY[1]] and saved(1).currency == 0, `crashed after {i * 0.05} s`)
	end
end)

test("saves that fail, or only seem to: still delivered and confirmed during the visit, once", function()
	for i = 1, 60 do
		reset()
		local s = newServer()
		local p = s.join(1)
		run(3)
		failBefore, failAfter = 0.35, 0.35
		local pay = s.pay(1, PRODUCTS[TODAY[2]])
		if i % 3 == 0 then
			run(random() * 4)
			s.leave(p)
			run(40)
			s = newServer()
			p = s.join(1)
		end
		run(900)
		check(pay.granted, "never confirmed, round " .. i)
		check(saved(1).currency == 0 and saved(1).owned[TODAY[2]], "given twice, round " .. i)
	end
end)

test("someone who paid for what they have gets Bolts for it, once", function()
	local s = newServer()
	local p = s.join(1)
	run(3)
	s.pay(1, PRODUCTS.helmet_mast)
	run(3)
	failAfter = 0.5
	local again = s.pay(1, PRODUCTS.helmet_mast)
	run(300)
	check(again.granted and saved(1).currency == 498 and #s.warnings >= 1 and s.heard(p, "refund")[4] == 498, "Bolts back: " .. saved(1).currency)
	failAfter = 0
	s.pay(1, PRODUCTS.carbine_gunmetal)
	run(3)
	s.pay(1, PRODUCTS.set_gunmetal)
	run(3)
	check(saved(1).currency == 498 + 466 and saved(1).owned.blade_gunmetal, "a third of the set's price: " .. saved(1).currency)
end)

test("each real product id belongs to one Robux offer", function()
	local seen = {}
	for id, product in onSale do
		check(Catalogue.offers[id] and Catalogue.offers[id].robux, `{id} isn't sold for Robux`)
		check(type(product) == "number" and product > 0 and product % 1 == 0, `{id} has no proper product id`)
		check(not seen[product], `{id} and {seen[product]} share a product`)
		seen[product] = id
	end
end)

test("without products nothing opens and nothing is charged; a product we don't know stays unconfirmed", function()
	Catalogue.PRODUCTS = {}
	local s = newServer()
	local p = s.join(1)
	run(3)
	s.ask(p, "buy", "starter")
	check(#s.prompts == 0 and s.heard(p, "soon") and next(s.Profile.get(p).owned) == nil, "sold without a product")
	local pay = s.pay(1, 424242)
	run(5)
	check(not pay.granted and #s.warnings == 1, "confirmed something unknown")
	-- Studio's test mode delivers as if paid
	reset()
	s = newServer({ test = true })
	p = s.join(1)
	run(3)
	s.ask(p, "buy", "starter")
	s.ask(p, "buy", "starter")
	check(p:GetAttribute("Paying"), "on its way")
	run(5)
	check(saved(1).owned.emote_starter and s.heard(p, "bought") and saved(1).currency == 0, "test purchase")
	Catalogue.PRODUCTS = PRODUCTS
	s = newServer({ noPrompt = true })
	p = s.join(2)
	run(3)
	s.ask(p, "buy", "starter")
	check(s.heard(p, "closed"), "prompt failed and the button stays stuck")
end)

print(`all {passed} passed`)
