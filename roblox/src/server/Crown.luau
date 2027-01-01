-- The crown: one fighter wears it, and whoever kills them takes it. It is only for show and changes nothing in a fight.
--   * With nobody wearing it, the next kill takes it. Falling to your death drops it, and so does leaving.
--   * It stays on through the lobby into the next match, so there is something to come back and defend.
--   * Wear it at the final whistle, with at least one kill in that match, for Bolts and XP. Every such match counts towards
--     an item (T.Crown). Bots can take it too, and get nothing.
-- Saved as `stats.crowns`. Units.crown is who has it. Clients see the attribute Crown on that body (client Crown.luau).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local T = require(ReplicatedStorage:WaitForChild("Shockline").Tuning)
local Cosmetics = require(script.Parent.Cosmetics)
local Events = require(script.Parent.Events)
local Profile = require(script.Parent.Profile)
local Progress = require(script.Parent.Progress)
local Units = require(script.Parent.Units)

local Crown = {}

local told: { [Player]: boolean } = {} -- reminded in this match that they are wearing it

local function mark(u, on: boolean)
	if u and u.Character then
		u.Character:SetAttribute("Crown", if on then true else nil)
		if Units.isPlayer(u) then
			Cosmetics.hat(u) -- the crown takes its place
		end
	end
end

local function give(u)
	mark(Units.crown, false)
	Units.crown = u
	mark(u, true)
	Units.syncBoard()
end

local function onKilled(victim, killer)
	local holder = Units.crown
	if killer == victim or not Units.state[killer] then
		killer = nil -- a fall, or whoever did it has left
	end
	if holder == nil then
		if killer then
			give(killer)
			Units.hud(killer, "say", "You have the crown! Keep it to the end", "crown")
		end
	elseif holder == victim then
		give(killer)
		if killer then
			Units.hud(killer, "say", `You stole {victim.DisplayName}'s crown! Keep it to the end`, "crown")
			Units.hud(victim, "say", `{killer.DisplayName} stole your crown. Take it back!`, "crown")
		else
			Units.hud(victim, "say", "You dropped the crown", "crown")
		end
	end
end

local function onLanded(u)
	if u == Units.crown then
		mark(u, true)
		if Units.isPlayer(u) and not told[u] then
			told[u] = true
			Units.hud(u, "say", `You still have the crown. Keep it to the end: +{T.Crown.bolts} Bolts`, "crown")
		end
	end
end

-- The item for having kept it often enough. Granting twice does no harm.
local function reward(p: Player)
	local data = Profile.get(p)
	if data and data.stats.crowns >= T.Crown.goal then
		Cosmetics.grant(p, T.Crown.item)
	end
end

local function onFinished()
	table.clear(told)
	local p = Units.crown
	if not p or not Units.isPlayer(p) or Units.state[p].kills == 0 then
		return
	end
	Profile.addStat(p, "crowns", 1)
	Progress.earn(p, T.Crown.xp, T.Crown.bolts)
	Events.tell("note", p, { icon = "crown", text = "You kept the crown!", bolts = T.Crown.bolts })
	reward(p)
	Events.tell("crown", p)
end

function Crown.start()
	Profile.onLoaded(reward)
	Events.on("killed", onKilled)
	Events.on("landed", onLanded)
	Events.on("finished", onFinished)
	Events.on("skipped", function()
		table.clear(told)
	end)
	-- a new body in the lobby
	local function watch(p: Player)
		p.CharacterAdded:Connect(function(char)
			if p == Units.crown then
				char:SetAttribute("Crown", true)
				Cosmetics.hat(p)
			end
		end)
	end
	Players.PlayerAdded:Connect(watch)
	for _, p in Players:GetPlayers() do
		watch(p)
	end
	Players.PlayerRemoving:Connect(function(p)
		told[p] = nil
	end)
end

return Crown
