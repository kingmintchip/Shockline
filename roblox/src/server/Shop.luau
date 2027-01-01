-- Selling: checks every request, takes Bolts or opens Roblox's own purchase prompt, and delivers. What is for sale is in
-- shared/Shop.luau.
--
-- Robux. Roblox holds the money until ProcessReceipt below says the purchase was delivered, and asks again on the player's
-- next visit if it wasn't. So:
--   * We say so only once the items AND the receipt's id are safely saved, together, in the player's own data. If they leave
--     or the server crashes before that, the next server delivers.
--   * A receipt whose id is already saved has been delivered: it is confirmed again, and nothing is given twice.
--   * Roblox doesn't ask again during a visit, so we keep trying for as long as they are here.
-- Nobody pays twice: an offer isn't sold to someone who has any item in it, or while a purchase of one is on its way
-- (`paying` in their data, so that also holds after a quick rejoin). Should Roblox still take money for something they have
-- (a product sold outside the game, where we can't stop it), they get Bolts for it.
--
-- Bolts: price and item are in the same saved record, so they can't come apart.
local HttpService = game:GetService("HttpService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local Catalogue = require(Shared.Shop)
local Analytics = require(script.Parent.Analytics)
local Bolts = require(script.Parent.Bolts)
local Config = require(script.Parent.Config)
local Cosmetics = require(script.Parent.Cosmetics)
local Profile = require(script.Parent.Profile)
local Remotes = require(script.Parent.Remotes)
local Suspicion = require(script.Parent.Suspicion)

local Shop = {}

local PAYING_LASTS = 600 -- seconds an offer stays closed after Roblox said "bought", if no receipt comes
local BOLTS_PER_ROBUX = 2 -- for someone who paid for what they already had
local RETRY_MAX = 30
local NEXT_VISIT = 10 -- seconds before opening the shop again counts as another visit

local function say(p: Player, what: string, id: string?, n: number?)
	Remotes.Shop:FireClient(p, what, id, n)
end

-- ---------------------------------------------------------------- what they may buy
local function showPaying(p: Player, data)
	local list = {}
	for id in data.paying do
		table.insert(list, id)
	end
	p:SetAttribute("Paying", if #list > 0 then HttpService:JSONEncode(list) else nil)
end

local function setPaying(p: Player, id: string, on: boolean)
	local data = Profile.get(p)
	if data and (data.paying[id] == true) ~= on then
		data.paying[id] = if on then true else nil
		showPaying(p, data)
	end
end

local function closeFor(p: Player, id: string)
	setPaying(p, id, true)
	task.delay(PAYING_LASTS, setPaying, p, id, false)
end

-- Why they can't buy it: "owned" (some of it, or all) "paying", or "need" for something they must have first. nil if they can.
local function refusal(p: Player, data, id: string): string?
	local items, needs = Catalogue.offers[id].items, Catalogue.offers[id].needs
	if needs and not Cosmetics.owns(p, needs) then
		return "need"
	end
	for _, item in items do
		if Cosmetics.owns(p, item) then
			return "owned"
		end
	end
	for other in data.paying do
		for _, item in Catalogue.offers[other] and Catalogue.offers[other].items or {} do
			if table.find(items, item) then
				return "paying"
			end
		end
	end
	return nil
end

-- ---------------------------------------------------------------- Robux
-- Gives what a receipt is for, unless that has been done.
local function deliver(p: Player, data, purchase: string, id: string, spent: number)
	if data.receipts[purchase] then
		return
	end
	local items, had = Catalogue.offers[id].items, 0
	for _, item in items do
		if data.owned[item] then
			had += 1
		end
		Cosmetics.grant(p, item) -- first, since it only tells the client about items that are new
		data.owned[item] = true -- even if it has left the catalogue, so it is theirs if it comes back
	end
	data.receipts[purchase] = id
	setPaying(p, id, false)
	if had > 0 then
		local back = math.floor(spent * BOLTS_PER_ROBUX * had / #items)
		Bolts.earn(p, back, "refund")
		warn(`[Shockline] {p.Name} paid for {id} but already had {had} of {#items} items. Gave {back} Bolts.`)
		say(p, "refund", id, back)
	else
		say(p, "bought", id)
	end
	Analytics.shop(p, 4, id)
end

-- True once a purchase is delivered and saved. False if they left before that.
local function receive(p: Player, purchase: string, id: string, spent: number): boolean
	local tries = 0
	while p.Parent do
		local data = Profile.get(p)
		if not data then
			task.wait(0.5)
			continue
		end
		deliver(p, data, purchase, id, spent) -- each time, since a failed save can mean their data was loaded afresh
		if Profile.save(p) then
			return true
		end
		tries += 1
		task.wait(math.min(2 ^ tries, RETRY_MAX))
	end
	return false
end

local function processReceipt(info): Enum.ProductPurchaseDecision
	local p, id = Players:GetPlayerByUserId(info.PlayerId), Catalogue.offerOf(info.ProductId)
	if not id then
		warn(`[Shockline] A purchase of product {info.ProductId}, which isn't in shared/Shop.luau. It stays open until it is.`)
	elseif p and receive(p, info.PurchaseId, id, info.CurrencySpent) then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	return Enum.ProductPurchaseDecision.NotProcessedYet
end

local function buyWithRobux(p: Player, id: string)
	local product = Catalogue.PRODUCTS[id]
	if product then
		local ok, err = pcall(function()
			MarketplaceService:PromptProductPurchase(p, product)
		end)
		if not ok then
			warn(`[Shockline] Could not open the purchase of {id}: {err}`)
			say(p, "closed", id)
		end
	elseif Config.shopTest then -- as if they had paid
		closeFor(p, id)
		task.delay(1, receive, p, "test_" .. HttpService:GenerateGUID(false), id, Catalogue.offers[id].robux)
	else
		say(p, "soon", id)
	end
end

-- ---------------------------------------------------------------- requests
local function buy(p: Player, id: string)
	local offer, data = Catalogue.offers[id], Profile.get(p)
	if not data then
		say(p, "wait", id)
		return
	elseif not Catalogue.inStock(id, os.time()) then
		say(p, "gone", id)
		return
	end
	local no = refusal(p, data, id)
	if no then
		say(p, no, id)
		return
	end
	Analytics.shop(p, 3, id)
	if offer.robux then
		buyWithRobux(p, id)
	elseif Bolts.spend(p, offer.bolts :: number, id) then
		for _, item in offer.items do
			Cosmetics.grant(p, item)
		end
		Analytics.shop(p, 4, id)
		say(p, "bought", id)
		Profile.save(p)
	else
		say(p, "poor", id)
	end
end

type Visit = { at: number, seen: { [string]: boolean } }
local visits: { [Player]: Visit } = {}

-- Takes anything, since clients send it: "open", "look" and an offer, or "buy" and an offer.
local function onRequest(p: Player, what: any, id: any)
	local visit = visits[p]
	if what == "open" then
		if not visit or os.clock() - visit.at > NEXT_VISIT then
			visits[p] = { at = os.clock(), seen = {} }
			Analytics.shop(p, 1)
		end
	elseif type(id) ~= "string" or not Catalogue.exists(id) then
		return
	elseif what == "look" and visit and not visit.seen[id] then
		visit.seen[id] = true
		Analytics.shop(p, 2, id)
	elseif what == "buy" then
		buy(p, id)
	end
end

function Shop.start()
	workspace:SetAttribute("ShopTest", Config.shopTest)
	Profile.onLoaded(function(p: Player)
		local data = Profile.get(p)
		for id in data.paying do
			task.delay(PAYING_LASTS, setPaying, p, id, false)
		end
		showPaying(p, data)
	end)
	Suspicion.listen(Remotes.Shop, onRequest)
	Players.PlayerRemoving:Connect(function(p)
		visits[p] = nil
	end)
	-- This says only that the prompt closed, never that something was paid for: the receipt does that. "Bought" means one
	-- should be on its way.
	MarketplaceService.PromptProductPurchaseFinished:Connect(function(userId: number, product: number, bought: boolean)
		local p, id = Players:GetPlayerByUserId(userId), Catalogue.offerOf(product)
		local data = p and Profile.get(p)
		if p and id and data and bought and not refusal(p, data, id) then
			closeFor(p, id)
		end
		if p and id then
			say(p, "closed", id)
		end
	end)
	MarketplaceService.ProcessReceipt = processReceipt
end

return Shop
