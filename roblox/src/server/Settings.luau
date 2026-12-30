-- Keeps each player's settings with their saved data. The client gets them once, as JSON in the player attribute Settings,
-- when the data has loaded, and sends the whole lot back when something changes (client Settings.luau).
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Rules = require(ReplicatedStorage:WaitForChild("Shockline").Settings)
local Profile = require(script.Parent.Profile)
local Remotes = require(script.Parent.Remotes)
local Suspicion = require(script.Parent.Suspicion)

local Settings = {}

local function tell(p: Player)
	local data = Profile.get(p)
	if data and p:GetAttribute("Settings") == nil then
		p:SetAttribute("Settings", HttpService:JSONEncode(Rules.clean(data.settings)))
	end
end

local function joined(p: Player)
	p:GetAttributeChangedSignal("MatchesPlayed"):Connect(function() -- set when their data loads
		tell(p)
	end)
	tell(p)
end

function Settings.start()
	-- Before their data has loaded there is nowhere to put this; the client sends it again once it has.
	Suspicion.listen(Remotes.Settings, function(p: Player, new: any)
		local data = Profile.get(p)
		if data then
			data.settings = Rules.clean(new)
		end
	end)
	Players.PlayerAdded:Connect(joined)
	for _, p in Players:GetPlayers() do
		joined(p)
	end
end

return Settings
