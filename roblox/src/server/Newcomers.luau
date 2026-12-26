-- Players in their first minutes. They land near a fight and facing it, bots go easy on them for a while, and if they join
-- between two matches they get a practice range instead of the lobby (client Range.luau). Other players are never slowed
-- down, and nothing here touches damage. The tips they see are the client's (client Onboarding.luau).
--
-- Roster.luau says who is new, from their saved data: anyone who has never finished a match. That can arrive after they are in,
-- so Newcomers.join(p, false) may follow a first call with true; the easy bots then stop at once. Never the other way round.
local Newcomers = {}

local EASY_TIME = 90 -- seconds of easy bots, from first landing on a map
local EASY_KILLS = 5 -- or until they have shown they can manage

type Start = { landed: number?, kills: number }
local starts: { [Player]: Start } = {}

function Newcomers.join(p: Player, isNew: boolean)
	p:SetAttribute("Newcomer", isNew)
	starts[p] = if isNew then { kills = 0 } else nil
end

function Newcomers.left(p: Player)
	starts[p] = nil
end

-- Hasn't been on a map yet.
function Newcomers.isFirstLife(u): boolean
	local s = starts[u]
	return s ~= nil and s.landed == nil
end

function Newcomers.landed(u)
	local s = starts[u]
	if s and not s.landed then
		s.landed = os.clock()
	end
end

function Newcomers.scored(u)
	local s = starts[u]
	if s then
		s.kills += 1
	end
end

-- Should bots go easy on this unit?
function Newcomers.isEasy(u): boolean
	local s = starts[u]
	return s ~= nil and s.kills < EASY_KILLS and (s.landed == nil or os.clock() - s.landed < EASY_TIME)
end

return Newcomers
