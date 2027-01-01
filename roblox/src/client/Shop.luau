-- The shop (B): what is in it today, with a countdown to the next stock, and what is always there. Pick something to see it
-- on the gun or on yourself, and buy it for Robux or Bolts. The server decides and delivers (server Shop.luau); prices and
-- stock are in shared/Shop.luau.
local HttpService = game:GetService("HttpService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local ArmorRig = require(Shared.Characters.ArmorRig)
local Cosmetics = require(Shared.Cosmetics)
local GunRig = require(Shared.Weapons.GunRig)
local Levels = require(Shared.Levels)
local Catalogue = require(Shared.Shop)
local Remotes = Shared:WaitForChild("Remotes")
local Menus = require(script.Parent.Menus)
local Preview = require(script.Parent.Preview)
local Progress = require(script.Parent.Progress)

local player = Players.LocalPlayer

local Shop = {}

local CARD = Vector2.new(134, 52)
local GAP = 6
local WIDTH = 2 * (CARD.X + GAP) + 230 -- two columns of cards, then the one you picked
local BODY = 4 * CARD.Y + 3 * GAP
local PICTURE = 116
local ASKING_LASTS = 10 -- seconds until the button works again, should the server not answer
local ROBUX = utf8.char(0xE002) -- Roblox's own sign for it
local GREEN = Color3.fromRGB(120, 255, 160)
local RARITY = {
	common = { name = "Common", color = Color3.fromRGB(190, 196, 214) },
	rare = { name = "Rare", color = Color3.fromRGB(190, 140, 255) },
	legendary = { name = "Legendary", color = Color3.fromRGB(255, 214, 92) },
}

local page = "today" -- or "always" or "hats"
local picked: string? = nil
local sure = false -- pressed Buy once for something that costs Bolts
local asking: string? = nil -- the offer we wait for an answer on
local note: { id: string, text: string }? = nil -- what came of the last try, shown while that offer is picked
local prices: { [string]: number } = {} -- what Roblox charges this player, which can differ by country
local closed: { [string]: boolean } = {} -- products that aren't for sale

local preview = Preview.new(WIDTH - 2 * (CARD.X + GAP), PICTURE)

-- ---------------------------------------------------------------- what we know
local function now(): number
	return math.floor(workspace:GetServerTimeNow())
end

local function listOf(attribute: string): { string }
	local json = player:GetAttribute(attribute)
	return if json then HttpService:JSONDecode(json :: string) else {}
end

-- How many of an offer's items you have, and whether one of them is on its way.
local function have(id: string): (number, boolean)
	local owned, paying = listOf("Owned"), listOf("Paying")
	local n, coming = 0, false
	for _, item in Catalogue.offers[id].items do
		if table.find(owned, item) then
			n += 1
		end
		for _, other in paying do
			if Catalogue.offers[other] and table.find(Catalogue.offers[other].items, item) then
				coming = true
			end
		end
	end
	return n, coming
end

local function forSale(id: string): boolean
	return Catalogue.offers[id].bolts ~= nil or workspace:GetAttribute("ShopTest") == true or (Catalogue.PRODUCTS[id] ~= nil and not closed[id])
end

local function price(id: string): string
	local offer = Catalogue.offers[id]
	return if offer.bolts then `{offer.bolts} Bolts` else `{ROBUX}{prices[id] or offer.robux}`
end

-- The price for you, once a product exists. Asked for the first time the shop opens.
local asked = false
local function askPrices()
	if asked then
		return
	end
	asked = true
	for id, product in Catalogue.PRODUCTS do
		task.spawn(function()
			local ok, info = pcall(function()
				return MarketplaceService:GetProductInfoAsync(product, Enum.InfoType.Product)
			end)
			if ok and info then
				prices[id] = info.PriceInRobux
				closed[id] = info.IsForSale == false
				Menus.draw("shop")
			else
				asked = false -- try again next time
			end
		end)
	end
end

-- ---------------------------------------------------------------- drawing
local function text(parent: Instance, words: string, size: number, color: Color3, x: number, y: number, w: number, h: number): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Position = UDim2.fromOffset(x, y)
	l.Size = UDim2.fromOffset(w, h)
	l.Font = Enum.Font.GothamBold
	l.TextSize = size
	l.TextColor3 = color
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextWrapped = true
	l.Text = words
	l.Parent = parent
	return l
end

-- The colour that says most about an offer.
local function swatch(id: string): Color3
	local first = Catalogue.offers[id].items[1]
	if string.sub(first, 1, 5) == "year_" then
		first = "hat" .. string.sub(first, 5)
	end
	local item, paints = Cosmetics.items[first], (Cosmetics.paints(first) or {}) :: any
	local c = if item.color then { color = item.color } elseif GunRig.guns[item.slot] then paints.GunCeramic or GunRig.paints.GunCeramic else paints.Shell or ArmorRig.paints.Shell
	return Color3.fromRGB(c.color[1], c.color[2], c.color[3])
end

local function pick(id: string)
	picked, sure, note = id, false, nil
	Remotes.Shop:FireServer("look", id)
	Menus.draw("shop")
end

local function card(body: Instance, id: string, i: number)
	local on = id == picked
	local b = Menus.makeButton("offer_" .. id, "", on, function()
		pick(id)
	end)
	b.Size = UDim2.fromOffset(CARD.X, CARD.Y)
	b.Position = UDim2.fromOffset((i - 1) % 2 * (CARD.X + GAP), (i - 1) // 2 * (CARD.Y + GAP))
	local dot = Instance.new("Frame")
	dot.Position = UDim2.fromOffset(8, 10)
	dot.Size = UDim2.fromOffset(12, 32)
	dot.BackgroundColor3 = swatch(id)
	Menus.round(dot)
	dot.Parent = b
	local n, coming = have(id)
	local all = n == #Catalogue.offers[id].items
	local ink = if on then Menus.NAVY else Menus.WHITE
	text(b, Catalogue.name(id), 13, ink, 28, 4, CARD.X - 32, 28)
	text(b, if all then "Owned" elseif coming then "On its way" else price(id), 13, if on then Menus.NAVY elseif all then GREEN else Menus.GREY, 28, 32, CARD.X - 32, 16)
	b.Parent = body
end

local ANSWERS = {
	gone = "Sold out: the stock has just changed.",
	poor = "You don't have enough Bolts.",
	soon = "This isn't on sale yet.",
	wait = "Your items are still loading. Try again in a moment.",
	need = "You need the hat itself first.",
	owned = "You already have this, or part of it.",
	paying = "You've just bought this. It's on its way.",
}

local function buy(id: string)
	if Catalogue.offers[id].bolts and not sure then
		sure = true -- the button now asks if you mean it
	else
		sure, note, asking = false, nil, id
		task.delay(ASKING_LASTS, function()
			if asking == id then
				asking = nil
				Menus.draw("shop")
			end
		end)
		Remotes.Shop:FireServer("buy", id)
	end
	Menus.draw("shop")
end

-- The big button: what it says, and what it does if it does anything.
local function action(id: string): (string, (() -> ())?)
	local offer = Catalogue.offers[id]
	local n, coming = have(id)
	local item = Cosmetics.items[offer.items[1]]
	if n == #offer.items then
		if n > 1 or not Cosmetics.attribute[item.slot] then
			return "Owned", nil
		elseif Cosmetics.worn(player, item.slot) == offer.items[1] then
			return "In use", nil
		end
		return "Use it", function()
			Remotes.Equip:FireServer(item.slot, offer.items[1])
		end
	elseif coming then
		return "On its way...", nil
	elseif n > 0 then
		return "You have part of this", nil
	elseif not forSale(id) then
		return "Coming soon", nil
	elseif asking == id then
		return "One moment...", nil
	elseif offer.bolts and ((player:GetAttribute("Bolts") or 0) :: number) < offer.bolts then
		return `{offer.bolts - (player:GetAttribute("Bolts") :: number)} more Bolts needed`, nil
	end
	return (if sure then `Spend {price(id)}?` else `Buy for {price(id)}`), function()
		buy(id)
	end
end

local function about(id: string): (string, Color3)
	local offer = Catalogue.offers[id]
	if note and note.id == id then
		return note.text, Menus.WHITE
	elseif offer.about then
		return offer.about, Menus.GREY
	end
	local item = Cosmetics.items[offer.items[1]]
	local rarity = RARITY[(item :: any).rarity]
	if rarity then
		return rarity.name, rarity.color
	elseif item.slot == "emote" then
		return "A short move for the lobby and after a win.", Menus.GREY
	elseif item.slot == "kill" then
		return "Plays on players you eliminate.", Menus.GREY
	end
	return "", Menus.GREY
end

local countdown: TextLabel? = nil
local function showCountdown()
	if countdown then
		local left = Levels.resets(now())
		countdown.Text = string.format("New stock in %d:%02d:%02d", left // 3600, left // 60 % 60, left % 60)
	end
end

local function draw(p: Menus.Page)
	p.width = WIDTH
	countdown = nil
	if not player:GetAttribute("Owned") then
		Menus.heading("Getting your items...")
		return
	end
	local top = Menus.row(34)
	local tabs = { { id = "today", name = "Today" }, { id = "always", name = "Always here" } }
	local hats = Catalogue.hats(workspace:GetAttribute("Season"), function(item)
		return Cosmetics.owns(player, item)
	end)
	if #hats > 0 then
		table.insert(tabs, { id = "hats", name = "Hats" })
	elseif page == "hats" then
		page = "today"
	end
	local tabWidth = 2 * (CARD.X + GAP) / #tabs - GAP
	for i, tab in tabs do
		local b = Menus.makeButton("shop_" .. tab.id, tab.name, tab.id == page, function()
			page, picked, sure, note = tab.id, nil, false, nil
			Menus.draw("shop")
		end)
		b.Size = UDim2.fromOffset(tabWidth, 34)
		b.TextSize = if #tabs > 2 then 13 else b.TextSize
		b.Position = UDim2.fromOffset((i - 1) * (tabWidth + GAP), 0)
		b.Parent = top
	end
	local x = 2 * (CARD.X + GAP)
	text(top, `{player:GetAttribute("Bolts") or 0} Bolts`, 15, Menus.CYAN, x, 0, WIDTH - x, 17)
	countdown = text(top, "", 13, Menus.GREY, x, 18, WIDTH - x, 16)
	showCountdown()

	local offers = {}
	for _, id in if page == "today" then Catalogue.today(Levels.day(now())) elseif page == "hats" then hats else Catalogue.ALWAYS do
		if Catalogue.exists(id) then
			table.insert(offers, id)
		end
	end
	if #offers == 0 then
		Menus.heading(if page == "today" then "Nothing today. Look in again tomorrow." else "Coming soon")
		return
	end
	if not picked or not table.find(offers, picked) then
		picked, sure, note = offers[1], false, nil
	end
	local id = picked :: string
	local y = p.y
	local body = Menus.row(BODY)
	for i, offer in offers do
		card(body, offer, i)
	end
	-- the one you picked
	local bottom = p.y
	p.y = y
	local picture = Preview.items(Catalogue.offers[id].items)
	preview:show(picture)
	Menus.mount(preview.view)
	preview.view.Position = UDim2.fromOffset(x, y)
	p.y = bottom
	local words, color = about(id)
	if not picture then
		words = if words == "" then "No picture yet." else words
	end
	text(body, Catalogue.name(id), 16, Menus.WHITE, x, PICTURE + 4, WIDTH - x, 20)
	local l = text(body, words, 13, color, x, PICTURE + 24, WIDTH - x, 42)
	l.TextYAlignment = Enum.TextYAlignment.Top
	local label, press = action(id)
	local b = Menus.makeButton("buy", label, press ~= nil, press or function() end)
	b.AutoButtonColor = press ~= nil
	b.Position = UDim2.fromOffset(x, BODY - 40)
	b.Size = UDim2.fromOffset(WIDTH - x, 40)
	b.Parent = body
end

-- ---------------------------------------------------------------- what the server says
local function onAnswer(what: string, id: string, n: number?)
	if asking == id then
		asking = nil
	end
	local words = ANSWERS[what]
	if what == "bought" or what == "refund" then
		local name = Catalogue.name(id)
		words = if what == "bought" then `{name} is yours.` else `You already had some of this, so here are {n} Bolts.`
		if not Menus.isOpen("shop") then -- a purchase from last time, perhaps
			Progress.say(if what == "bought" then `New in your locker: {name}` else `You already had {name}: +{n} Bolts`, if what == "bought" then "new" else "bolts")
		end
	end
	if words then
		note = { id = id, text = words }
	end
	Menus.draw("shop")
end

local visit = 0
Menus.add("shop", {
	title = "Shop",
	key = Enum.KeyCode.B,
	order = 3.5, -- after the locker
	quick = true,
	draw = draw,
	right = true,
	toggled = function(open: boolean)
		visit += 1
		if not open then
			preview:show(nil)
			sure, note = false, nil
			return
		end
		Remotes.Shop:FireServer("open")
		askPrices()
		local this, day = visit, Levels.day(now())
		task.spawn(function()
			while this == visit do
				task.wait(0.5)
				if Levels.day(now()) ~= day then
					day = Levels.day(now())
					Menus.draw("shop")
				end
				showCountdown()
			end
		end)
	end,
})

function Shop.start()
	local function redraw()
		Menus.draw("shop")
	end
	workspace:GetAttributeChangedSignal("Season"):Connect(redraw)
	for _, attribute in { "Owned", "Bolts", "Paying" } do
		player:GetAttributeChangedSignal(attribute):Connect(redraw)
	end
	for _, attribute in Cosmetics.attribute do
		player:GetAttributeChangedSignal(attribute):Connect(redraw)
	end
	Remotes.Shop.OnClientEvent:Connect(onAnswer)
end

return Shop
