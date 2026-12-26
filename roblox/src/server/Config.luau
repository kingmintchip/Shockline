-- Match settings, read once from the attributes on the Main script (set them in Studio's Properties window).
--   TeamMode: true for Team Slayer (Ember vs Tide), otherwise free-for-all
--   Map: which map to play, by its name in shared/Maps (default confetti)
--   Slots: how many fighters a match is filled up to (default 6). Players come first; bots take what is left.
--   Bots: the most bots there may be (default: no limit beyond Slots). 0 turns them off.
--   BotDifficulty: easy, normal or hard
--   ResultsTime, LobbyTime: seconds of final scores, then of lobby, between two matches (default 8 and 15)
local main = script.Parent:WaitForChild("Main")

local slots = main:GetAttribute("Slots") or 6

return {
	teamMode = main:GetAttribute("TeamMode") == true,
	map = string.lower(main:GetAttribute("Map") or "confetti"),
	slots = slots,
	maxBots = main:GetAttribute("Bots") or slots,
	botTier = main:GetAttribute("BotDifficulty") or "normal",
	resultsTime = main:GetAttribute("ResultsTime") or 8,
	lobbyTime = main:GetAttribute("LobbyTime") or 15,
}
