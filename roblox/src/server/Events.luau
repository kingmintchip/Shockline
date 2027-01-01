-- What happens in a match, for modules that only want to know: Progress (levels, challenges), Boards
-- (leaderboards), Recap (the card after a match), Analytics and others.
-- The modules that run the match call Events.tell and never wait for, or break on, whoever is listening.
--   landed    (unit)                      they are on the map, at the start of a life
--   shot      (unit, gun id)              one shot of a burst counts as one
--   hurt      (victim, attacker, how, kind)   kind: "shield", "pop" (that broke the shield) or "body"
--   killed    (victim, killer or nil, how)    how: as in the kill feed, such as "Mag Pistol (headshot)"
--   hill      (unit, seconds)             they scored for that long, on the hill or with the Live Wire
--   finished  (winner)                    the match is over; a unit, a team's number or nil, as in Match.onFinish
--   skipped   ()                          it was cut short
--   left      (player, shutdown)          they are leaving in the middle of it, or the whole server is closing
--   level     (player, level)             they reached it
--   challenge (player, challenge id)      they completed it
--   bolts     (player, amount, balance, why, item or nil)   earned, or spent if the amount is below zero
--   crown     (player)                    they wore the crown at the end of a match
--   rival     (player, human)             they beat their rival; whether that was a player and not a bot
--   reward    (player, kind, which)       they claimed one: "daily" and which day, "playtime" and minutes, "code" or "group"
--   played    (player)                    they took part in the match that has just finished
--   note      (player, note)              something to say about it on their card (server Recap.luau)
--   item      (player, item id)           something new in their locker, from anywhere
local Events = {}

type Name = "landed" | "shot" | "hurt" | "killed" | "hill" | "finished" | "skipped" | "left" | "level" | "challenge" | "bolts" | "reward" | "crown" | "rival" | "played" | "note" | "item"

local listeners: { [string]: { (...any) -> () } } = {}

function Events.on(name: Name, fn: (...any) -> ())
	listeners[name] = listeners[name] or {}
	table.insert(listeners[name], fn)
end

function Events.tell(name: Name, ...)
	for _, fn in listeners[name] or {} do
		task.spawn(fn, ...)
	end
end

return Events
