-- Match settings, read once from the attributes on the Main script (set them in Studio's Properties window).
--   TeamMode: true for Team Slayer (Ember vs Tide), otherwise free-for-all
--   Bots: how many bots (default 5)
--   BotDifficulty: easy, normal or hard
local main = script.Parent:WaitForChild("Main")

return {
	teamMode = main:GetAttribute("TeamMode") == true,
	botCount = main:GetAttribute("Bots") or 5,
	botTier = main:GetAttribute("BotDifficulty") or "normal",
}
