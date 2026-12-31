-- Match settings, read once from the attributes on the Main script (set them in Studio's Properties window).
--   Mode: the first match's mode (default: any but the party modes, at random): slayer (Team Slayer), hill (Hill Hop), ffa (free-for-all), wire (Live
--     Wire), or hillffa or wireffa (those two in free-for-all). Add party rules with a +: slayer+grabbag+orbit+bighead+bighands+bobble+confetti
--   Party: always, weekend or off: when party modes are in the vote (default: what Playlist.luau says)
--   Map: the first match's map, by its name in shared/Maps (default: at random)
--   Vote: false to play the first map and mode every time, instead of letting players vote between matches
--   Codes: codes to try, in place of those on the Configs page: TEST=100, MINTY=carbine_mint (Codes.luau)
--   Slots: how many fighters a match is filled up to (default: the mode's own, 8 for teams and 6 for free-for-all).
--     Players come first; bots take what is left.
--   Bots: the most bots there may be (default: no limit beyond Slots). 0 turns them off.
--   Private: true to try a private server in Studio, with the first player as its owner. Ignored outside Studio.
--   BotDifficulty: easy, normal or hard
--   ResultsTime, LobbyTime: seconds of final scores, then of lobby, between two matches (default 8 and 15)
--   Lobby: rec, orbit or arcade to always have that lobby room (default: a different one every hour)
--   CheatChecks: on (the default) sends players who move impossibly back and logs it; log only logs movement; off for
--     neither. Shots that break the rules never count, whatever this says.
--   CheatKicks: true to disconnect players whose cheat score gets very high (default false)
--   AnalyticsLog: true to print what would go to Roblox's analytics to the server log instead (default false)
--   UnlockAll: true to own every skin, helmet and trim. Ignored outside Studio.
--   Season: spring to try a season's hats at any time of year. Ignored outside Studio.
--   ShopTest: true to buy things in the shop that have no product yet, for nothing. Ignored outside Studio.
local RunService = game:GetService("RunService")

local main = script.Parent:WaitForChild("Main")

local function lower(s: string?): string?
	return if s and s ~= "" then string.lower(s) else nil
end

return {
	mode = lower(main:GetAttribute("Mode")), -- nil: at random (Modes.luau)
	map = lower(main:GetAttribute("Map")), -- nil: at random (World.luau)
	party = main:GetAttribute("Party") :: string?,
	codes = main:GetAttribute("Codes") :: string?,
	vote = main:GetAttribute("Vote") ~= false,
	testPrivate = main:GetAttribute("Private") == true and RunService:IsStudio(),
	slots = main:GetAttribute("Slots"),
	maxBots = main:GetAttribute("Bots") or math.huge,
	botTier = main:GetAttribute("BotDifficulty") or "normal",
	resultsTime = main:GetAttribute("ResultsTime") or 8,
	lobbyTime = main:GetAttribute("LobbyTime") or 15,
	lobby = main:GetAttribute("Lobby") :: string?,
	cheatChecks = string.lower(main:GetAttribute("CheatChecks") or "on"),
	analyticsLog = main:GetAttribute("AnalyticsLog") == true,
	cheatKicks = main:GetAttribute("CheatKicks") == true,
	shopTest = main:GetAttribute("ShopTest") == true and RunService:IsStudio(),
	season = if RunService:IsStudio() then main:GetAttribute("Season") :: string? else nil,
	unlockAll = main:GetAttribute("UnlockAll") == true and RunService:IsStudio(),
}
