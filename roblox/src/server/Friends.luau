-- Playing with friends: who came together, so Roster can put them on one team, and joining a friend's match elsewhere.
-- People belong together if they are in the same Roblox party, one followed or was invited by the other, or they are friends
-- on Roblox. The invite button and the list of friends are on the client (client Social.luau).
local Players = game:GetService("Players")
local TeleportService = game:GetService("TeleportService")

local Remotes = require(script.Parent.Remotes)
local Suspicion = require(script.Parent.Suspicion)
local Units = require(script.Parent.Units)

local Friends = {}

local LOOKUP = 1 -- the most seconds a joining player waits for Roblox to say who their friends are
local JOIN_EVERY = 3 -- seconds between two tries to join a friend

local links: { [Player]: { [Player]: boolean } } = {}

local function link(a: Player, b: Player)
	if links[a] and links[b] then
		links[a][b], links[b][a] = true, true
	end
end

-- Finds out who `p` belongs with here. Waits for the answer, but never longer than LOOKUP: one that comes later still
-- counts, from the next match on.
function Friends.meet(p: Player)
	links[p] = {}
	local ok, data = pcall(function()
		return p:GetJoinData()
	end)
	local invitedBy = if ok and data then data.ReferredByPlayerId else nil
	local waiting = 0
	for q in links do
		if q == p then
			continue
		elseif q.UserId == invitedBy or q.UserId == p.FollowUserId then
			link(p, q)
			continue
		end
		waiting += 1
		task.spawn(function()
			local known, are = pcall(function()
				return p:IsFriendsWithAsync(q.UserId)
			end)
			if known and are then
				link(p, q)
			end
			waiting -= 1
		end)
	end
	local giveUp = os.clock() + LOOKUP
	while waiting > 0 and os.clock() < giveUp do
		task.wait()
	end
end

function Friends.left(p: Player)
	links[p] = nil
	for _, others in links do
		others[p] = nil
	end
end

-- Do these two belong together? Parties can change at any time, so that is asked anew each time.
function Friends.together(a: Player, b: Player): boolean
	if a == b then
		return false
	end
	local party = a.PartyId
	return (party ~= nil and party ~= "" and party == b.PartyId) or (links[a] ~= nil and links[a][b] == true)
end

-- ---------------------------------------------------------------- joining a friend in another server
local lastTry: { [Player]: number } = {}

local function join(p: Player, userId: any)
	local now = os.clock()
	if type(userId) ~= "number" or userId ~= math.floor(userId) or now - (lastTry[p] or -JOIN_EVERY) < JOIN_EVERY then
		return
	end
	lastTry[p] = now
	local ok, going = pcall(function()
		if not p:IsFriendsWithAsync(userId) then
			return false
		end
		local here, _, place, server = TeleportService:GetPlayerPlaceInstanceAsync(userId)
		if here or place ~= game.PlaceId or not server or server == "" then
			return false
		end
		local options = Instance.new("TeleportOptions")
		options.ServerInstanceId = server
		TeleportService:TeleportAsync(place, { p }, options)
		return true
	end)
	if not (ok and going) then
		Units.hud(p, "center", "Couldn't join your friend.\nThey may have left, or be in a private server.", 4)
	end
end

function Friends.start()
	Suspicion.listen(Remotes.JoinFriend, join)
	TeleportService.TeleportInitFailed:Connect(function(p: Player, why: Enum.TeleportResult)
		Units.hud(p, "center", if why == Enum.TeleportResult.GameFull then "Your friend's match is full." else "Couldn't join your friend. Try again.", 4)
	end)
	Players.PlayerRemoving:Connect(function(p)
		lastTry[p] = nil
	end)
end

return Friends
