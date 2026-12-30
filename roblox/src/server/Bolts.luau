-- Bolts: the currency players earn by playing and spend in the shop. They are never sold for Robux. How many a match or a
-- challenge gives is in shared/Levels.luau, and Progress.luau hands them out.
-- Saved as `currency`, `currencyEarned` for all they ever got, and `currencyGiven` for the part of that from codes and rewards
-- rather than from a match. Clients see the attribute Bolts, nil until loaded.
-- Like everything in a player's data, changes go out with the next save.
local Events = require(script.Parent.Events)
local Profile = require(script.Parent.Profile)

local Bolts = {}

-- `why`: "match", "challenge", "refund", or one of Bolts.gift's. False if their data isn't in yet.
function Bolts.earn(p: Player, n: number, why: string): boolean
	local data = Profile.get(p)
	if not data then
		return false
	end
	if n > 0 then
		data.currency += n
		data.currencyEarned += n
		p:SetAttribute("Bolts", data.currency)
		Events.tell("bolts", p, n, data.currency, why)
	end
	return true
end

-- The same for what isn't earned in a match, so the count after one leaves it out. `why`: "daily", "playtime" or "code".
function Bolts.gift(p: Player, n: number, why: string): boolean
	local data = Profile.get(p)
	if data then
		data.currencyGiven += n
	end
	return Bolts.earn(p, n, why)
end

-- Takes the price of an item, if they have that much.
function Bolts.spend(p: Player, n: number, item: string): boolean
	local data = Profile.get(p)
	if not data or data.currency < n then
		return false
	end
	data.currency -= n
	p:SetAttribute("Bolts", data.currency)
	Events.tell("bolts", p, -n, data.currency, "shop", item)
	return true
end

function Bolts.start()
	Profile.onLoaded(function(p: Player)
		p:SetAttribute("Bolts", Profile.get(p).currency)
	end)
end

return Bolts
