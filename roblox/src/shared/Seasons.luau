-- The seasons, and the hats each one brings. They come back every year on the same days.
--   * Finish enough matches in a season and its first hat is yours (`earn`).
--   * Any finished match may turn up one of the others (`find`), free, at most one a season. The shop sells those too.
--   * A hat shows only in its season, unless its owner has it for the whole year: the year_ item that belongs to it
--     (Cosmetics.luau). The shop sells that as well, and gives it with a hat that is bought.
-- Nothing random is ever sold. The server counts and decides (server Seasons.luau) and sets the attribute Season on workspace:
-- the season's id, or nil between two of them.
-- To add a season, add its hats to Cosmetics.luau and Characters/Hats.luau, then a line here. Ids are saved, so never rename one.
export type Season = {
	id: string, name: string,
	from: { number }, to: { number }, -- month and day, both included, UTC. It may run over New Year.
	earn: string, find: { string },
}

local Seasons = {}

Seasons.MATCHES = 10 -- finished in the season, for the hat you earn
Seasons.CHANCE = 1 / 15 -- of finding one after a match
Seasons.SURE = 30 -- the match by which you have found one

Seasons.list = {
	{ id = "spring", name = "Spring", from = { 3, 20 }, to = { 4, 20 }, earn = "hat_propeller", find = { "hat_flowers", "hat_rain" } },
} :: { Season }

local MONTHS = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }

function Seasons.get(id: string?): Season?
	for _, s in Seasons.list do
		if s.id == id then
			return s
		end
	end
	return nil
end

-- The season at this time, and the year it began in. nil between two.
function Seasons.at(time: number): (Season?, number)
	local d = os.date("!*t", time) :: any
	local today = d.month * 100 + d.day
	for _, s in Seasons.list do
		local from, to = s.from[1] * 100 + s.from[2], s.to[1] * 100 + s.to[2]
		if from <= to then
			if today >= from and today <= to then
				return s, d.year
			end
		elseif today >= from then
			return s, d.year
		elseif today <= to then
			return s, d.year - 1
		end
	end
	return nil, d.year
end

-- "Mar 20": its first day, or its last.
function Seasons.day(s: Season, last: boolean?): string
	local on = if last then s.to else s.from
	return `{MONTHS[on[1]]} {on[2]}`
end

-- The item that keeps a hat on all year.
function Seasons.yearOf(hat: string): string
	return "year_" .. string.sub(hat, 5)
end

-- Does this hat show now? `owns` says whether its wearer has an item, `now` is the season's id.
function Seasons.shows(hat: string, seasonOfHat: string?, now: string?, owns: (string) -> boolean): boolean
	return seasonOfHat == nil or seasonOfHat == now or owns(Seasons.yearOf(hat))
end

return Seasons
