-- What each player owns and wears. The catalogue, and the attributes that show it to clients, are in shared/Cosmetics.luau.
-- To hand something out (levels, codes, the shop):
--   if Cosmetics.grant(p, "helmet_dome") then ... end
-- It changes the saved data but doesn't save. For a purchase, call Profile.save after it and confirm only if that is true.
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local Armor = require(Shared.Characters.Armor)
local Hats = require(Shared.Characters.Hats)
local Catalogue = require(Shared.Cosmetics)
local Seasons = require(Shared.Seasons)
local Config = require(script.Parent.Config)
local Events = require(script.Parent.Events)
local Profile = require(script.Parent.Profile)
local Remotes = require(script.Parent.Remotes)
local Suspicion = require(script.Parent.Suspicion)
local Units = require(script.Parent.Units)

local Cosmetics = {}

function Cosmetics.owns(p: Player, id: string): boolean
	local item, data = Catalogue.items[id], Profile.get(p)
	return item ~= nil and data ~= nil and (item.free or Config.unlockAll or data.owned[id]) == true
end

-- The hat to draw: the one they wear, if it shows now and the crown isn't in its place.
local function hatOn(p: Player, char: Model): string?
	local id = Catalogue.worn(p, "hat")
	local shows = id and not char:GetAttribute("Crown") and Seasons.shows(id, Catalogue.items[id].season, workspace:GetAttribute("Season"), function(item)
		return Cosmetics.owns(p, item)
	end)
	return if shows then id else nil
end

-- Puts a player's helmet, hat and trim on a body that already has its armor and its Color.
function Cosmetics.dress(p: Player, char: Model)
	local helmet = Catalogue.worn(p, "helmet")
	Armor.wear(char, {
		model = if helmet then Catalogue.items[helmet].model else nil,
		helmet = Catalogue.paints(helmet),
		trim = Catalogue.paints(Catalogue.worn(p, "trim")),
	})
	Hats.wear(char, hatOn(p, char))
end

local function showOwned(p: Player)
	local list = {}
	for id in Catalogue.items do
		if Cosmetics.owns(p, id) then
			table.insert(list, id)
		end
	end
	table.sort(list)
	p:SetAttribute("Owned", HttpService:JSONEncode(list))
end

local function redress(p: Player)
	local char = p.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if char and hum and hum.Health > 0 then -- the dead have left a ragdoll, and their own body is hidden
		Cosmetics.dress(p, char)
	end
end

-- Puts their hat on or takes it off, after anything that decides whether it shows.
function Cosmetics.hat(p: Player)
	local char = p.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if char and hum and hum.Health > 0 then
		Hats.wear(char, hatOn(p, char))
	end
end

-- Their data has arrived, perhaps after they came in. Items that are gone or no longer theirs show as the standard look, but
-- stay in the saved data in case they come back.
local function loaded(p: Player)
	local data = Profile.get(p)
	for slot, attribute in Catalogue.attribute do
		local id = data.equipped[slot]
		local ok = type(id) == "string" and Cosmetics.owns(p, id) and Catalogue.items[id].slot == slot
		p:SetAttribute(attribute, if ok then id else nil)
	end
	showOwned(p)
	redress(p)
end

-- Gives a player an item. True if they have it now, also if they had it already. False if their data isn't in yet or there
-- is no such item.
function Cosmetics.grant(p: Player, id: string): boolean
	local data = Profile.get(p)
	if not data or not Catalogue.items[id] then
		return false
	end
	if not data.owned[id] then
		data.owned[id] = true
		showOwned(p)
		if Catalogue.items[id].slot == "year" then
			Cosmetics.hat(p)
		end
		Events.tell("item", p, id)
	end
	return true
end

-- Wears an item, or the standard look if `id` is nil. Takes anything, since clients send it.
function Cosmetics.equip(p: Player, slot: any, id: any): boolean
	local attribute = if type(slot) == "string" then Catalogue.attribute[slot] else nil
	local data = Profile.get(p)
	if not attribute or not data then
		return false
	end
	if id ~= nil and not (type(id) == "string" and Cosmetics.owns(p, id) and Catalogue.items[id].slot == slot) then
		return false
	end
	data.equipped[slot] = id
	if p:GetAttribute(attribute) ~= id then
		p:SetAttribute(attribute, id)
		if slot == "helmet" or slot == "trim" or slot == "hat" then
			redress(p) -- clients paint the guns
		end
	end
	return true
end

-- ---------------------------------------------------------------- emotes
local EMOTE_GAP = 1 -- seconds between two from the same player
local lastEmote: { [Player]: number } = setmetatable({}, { __mode = "k" }) :: any

-- Plays one of a player's emotes, or the one they wear, for everyone: in the lobby, or once the match is over. Never in a
-- fight. Takes anything as `which`, since clients send it.
function Cosmetics.emote(p: Player, which: any): boolean
	local id, char = Catalogue.worn(p, "emote"), p.Character
	if which ~= nil then
		id = if type(which) == "string" and Cosmetics.owns(p, which) and Catalogue.items[which].slot == "emote" then which else nil
	end
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local idle = p:GetAttribute("Practice") ~= true and (p:GetAttribute("InLobby") == true or workspace:GetAttribute("Phase") == "Results")
	local now = os.clock()
	if not id or not hum or hum.Health <= 0 or not idle or now - (lastEmote[p] or -math.huge) < EMOTE_GAP then
		return false
	end
	lastEmote[p] = now
	Remotes.Emote:FireAllClients(char, id)
	return true
end

-- The winners show theirs without being asked.
local function finished(winner)
	for u in Units.state do
		if Units.isPlayer(u) and winner ~= nil and (u == winner or Units.teamIndex(u) == winner) then
			Cosmetics.emote(u)
		end
	end
end

function Cosmetics.start()
	Profile.onLoaded(loaded)
	Suspicion.listen(Remotes.Equip, Cosmetics.equip)
	Suspicion.listen(Remotes.Emote, Cosmetics.emote)
	Events.on("finished", finished)
end

return Cosmetics
