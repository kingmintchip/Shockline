-- Match settings, read once from the attributes on the Main script (set them in Studio's Properties window).
--   TeamMode: true for Team Slayer (Ember vs Tide), otherwise free-for-all
--   Map: which map to play, by its name in shared/Maps (default confetti)
--   Bots: how many bots (default 5)
--   BotDifficulty: easy, normal or hard
local main = script.Parent:WaitForChild("Main")

return {
	teamMode = main:GetAttribute("TeamMode") == true,
	map = string.lower(main:GetAttribute("Map") or "confetti"),
	botCount = main:GetAttribute("Bots") or 5,
	botTier = main:GetAttribute("BotDifficulty") or "normal",
}
