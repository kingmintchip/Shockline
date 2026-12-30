-- Codes players type in for Bolts or an item, once each. They are on the experience's Configs page (Configs.luau), so one can be
-- added or ended without a new build, and nobody can read them in the game's files:
--   Codes   text: LAUNCH=100, MINTY=carbine_mint, SPRING=150 until 2027-03-01
-- That is Bolts, or an item's id from shared/Cosmetics.luau, and perhaps the last day (UTC) it works. Capitals and spaces
-- don't matter to players. Used codes are saved by name, so a name that comes back won't work for those who had it.
-- In Studio, set the Codes attribute on the Main script to the same kind of text instead.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local Items = require(Shared.Cosmetics)
local Shop = require(Shared.Shop)
local Bolts = require(script.Parent.Bolts)
local Config = require(script.Parent.Config)
local Configs = require(script.Parent.Configs)
local Cosmetics = require(script.Parent.Cosmetics)
local Events = require(script.Parent.Events)
local Profile = require(script.Parent.Profile)

local Codes = {}

local DAY = 86400
local LONGEST = 24 -- letters in a code
local MOST = 1000 -- Bolts, so a typing mistake can't give away a fortune
local ITEM_BOLTS = 200 -- for someone who has the item, if the shop has no price in Bolts for it

type Code = { bolts: number?, item: string?, last: number? } -- `last`: the last day it works, counted from 1970
local codes: { [string]: Code } = {}

local function clean(text: string): string
	return (string.gsub(string.upper(text), "%s", ""))
end

-- Days from 1970 to a date, or nil if there is no such date.
local function dayOf(year: number, month: number, day: number): number?
	local long = { 31, if year % 4 == 0 and (year % 100 ~= 0 or year % 400 == 0) then 29 else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
	if year < 1970 or not long[month] or day < 1 or day > long[month] then
		return nil
	end
	local y = year - 1
	local days = (year - 1970) * 365 + (y // 4 - y // 100 + y // 400) - 477 + day - 1 -- 477 leap days before 1970
	for m = 1, month - 1 do
		days += long[m]
	end
	return days
end

-- Items sold for Robux stay out of codes: people paid for those, and the starter pack is promised to be the only way.
local function isPaid(item: string): boolean
	for _, offer in Shop.offers do
		if offer.robux and table.find(offer.items, item) then
			return true
		end
	end
	return false
end

-- One "NAME=what" or "NAME=what until 2027-03-01". Without a code, why it is wrong.
local function parse(entry: string): (string?, Code?, string?)
	local name, what, rest = string.match(entry, "^%s*(%w+)%s*=%s*([%w_]+)%s*(.-)%s*$")
	if not name or #name > LONGEST then
		return nil, nil, `should look like NAME=100, with at most {LONGEST} letters and digits before the =`
	end
	local code: Code = {}
	local n = tonumber(what)
	if n then
		if n < 1 or n > MOST or n % 1 ~= 0 then
			return nil, nil, `can give 1 to {MOST} Bolts`
		end
		code.bolts = n
	elseif not Items.items[what] or Items.items[what].free then
		return nil, nil, `there is no item "{what}" to give`
	elseif isPaid(what) then
		return nil, nil, `"{what}" is sold for Robux, so a code can't give it`
	else
		code.item = what
	end
	if rest ~= "" then
		local y, m, d = string.match(rest, "^until%s+(%d%d%d%d)%-(%d%d?)%-(%d%d?)$")
		code.last = if y then dayOf(tonumber(y) :: number, tonumber(m) :: number, tonumber(d) :: number) else nil
		if not code.last then
			return nil, nil, "should end with a date like: until 2027-03-01"
		end
	end
	return clean(name), code, nil
end

local function read()
	codes = {}
	for _, entry in string.split(Config.codes or Configs.read("Codes", "string") or "", ",") do
		if string.find(entry, "%S") then
			local name, code, wrong = parse(entry)
			if name and code then
				codes[name] = code
			else
				Configs.complain(`The code "{entry}" is left out: it {wrong}.`)
			end
		end
	end
end

-- Uses a code. Returns what came of it: "wait" (their data isn't in yet), "wrong", "over", "used", or "ok" with the Bolts or
-- the item they got.
function Codes.use(p: Player, text: string): (string, (number | string)?)
	local data = Profile.get(p)
	if not data then
		return "wait"
	end
	local name = if #text <= 4 * LONGEST then clean(text) else ""
	local code = codes[name]
	if not code then
		return "wrong"
	elseif data.codes[name] then
		return "used"
	elseif code.last and os.time() // DAY > code.last then
		return "over"
	end
	-- all of it at once, so the saved data has both the reward and the mark or neither
	data.codes[name] = true
	local got: number | string
	if code.item and not data.owned[code.item] then
		Cosmetics.grant(p, code.item)
		got = code.item
	else
		local offer = if code.item then Shop.offers[code.item] else nil
		got = code.bolts or (offer and offer.bolts) or ITEM_BOLTS
		Bolts.gift(p, got :: number, "code")
	end
	Events.tell("reward", p, "code", name)
	task.spawn(Profile.save, p)
	return "ok", got
end

function Codes.start()
	Configs.onChange(read)
	read()
end

return Codes
