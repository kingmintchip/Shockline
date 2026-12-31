-- The friends panel: invite friends, join one who is playing in another server, and, for the owner of a private server, pick
-- the map and mode. In the lobby it is open for mouse players. Friends who join land on your team (server Friends.luau and
-- Roster.luau). Menus.luau does the panel itself.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SocialService = game:GetService("SocialService")
local UserInputService = game:GetService("UserInputService")

local Remotes = ReplicatedStorage:WaitForChild("Shockline"):WaitForChild("Remotes")

local Menus = require(script.Parent.Menus)

local player = Players.LocalPlayer

local Social = {}

local MOST_FRIENDS = 4
local LOOK_EVERY = 30 -- seconds; Roblox remembers its answer that long too

type Friend = { id: number, name: string }

local canInvite = false
local friends: { Friend } = {}
local joining: number? = nil
local private = nil -- the server's settings, or nil if this isn't a private server with its owner in

local function isOwner(): boolean
	return private ~= nil and private.owner == player.UserId
end

local function draw(page: Menus.Page)
	-- the owner's settings take two columns, so they fit a phone
	page.width = if isOwner() then Menus.WIDE else Menus.NARROW
	if isOwner() then
		-- maps and the regular modes on the left, party modes on the right, so the two are about as long
		local top = page.y
		local function list(title: string, what: string, choices, column: number)
			if #choices == 0 then
				return
			end
			Menus.heading(title, column)
			for _, choice in choices do
				Menus.button(`{what}_{choice.id}`, choice.name, private[what] == choice.id, function()
					Remotes.Host:FireServer(what, choice.id)
				end, column)
			end
		end
		local regular, party = {}, {}
		for _, mode in private.modes do
			table.insert(if mode.party then party else regular, mode)
		end
		list("Map", "map", private.maps, 1)
		list("Mode", "mode", regular, 1)
		local bottom = page.y
		page.y = top
		list("Party modes", "mode", party, 2)
		bottom = math.max(bottom, page.y)
		page.y = bottom
		local playing = workspace:GetAttribute("Phase") == "Playing"
		Menus.button("vote", "Let everyone vote", private.map == nil, function()
			Remotes.Host:FireServer("vote")
		end, if playing then 1 else nil)
		if playing then
			page.y = bottom -- beside it
			Menus.button("start", "Start next match", false, function()
				Remotes.Host:FireServer("start")
			end, 2)
		end
	elseif private then
		Menus.heading(`{private.name}'s server`)
	end
	if canInvite then
		Menus.heading("Friends join your team")
		Menus.button("invite", "Invite friends", true, Social.invite)
	end
	if #friends > 0 then
		Menus.heading("Playing now")
		for _, f in friends do
			Menus.button("friend_" .. f.id, if joining == f.id then "Joining..." else `Join {f.name}`, false, function()
				Social.join(f.id)
			end)
		end
	elseif not canInvite and not private then
		Menus.heading("No friends playing right now")
	end
end

Menus.add("friends", {
	title = "Friends",
	key = Enum.KeyCode.P,
	order = 1,
	draw = draw,
	shown = function()
		return if isOwner() then "Your server" else "Friends"
	end,
})

local function redraw()
	Menus.draw("friends")
end

-- ---------------------------------------------------------------- friends
function Social.invite()
	if canInvite then
		pcall(function()
			SocialService:PromptGameInvite(player)
		end)
	end
end

function Social.join(id: number)
	if joining then
		return
	end
	joining = id
	Remotes.JoinFriend:FireServer(id)
	redraw()
	task.delay(8, function() -- we are still here, so it didn't work; the server has said why
		joining = nil
		redraw()
	end)
end

-- Friends playing in other servers of this game.
local function look()
	local ok, online = pcall(function()
		return player:GetFriendsOnlineAsync(200)
	end)
	if not ok then
		return
	end
	local list: { Friend } = {}
	for _, f in online do
		if f.PlaceId == game.PlaceId and f.GameId and f.GameId ~= "" and f.GameId ~= game.JobId and #list < MOST_FRIENDS then
			table.insert(list, { id = f.VisitorId, name = f.DisplayName or f.UserName })
		end
	end
	friends = list
	redraw()
end

-- ---------------------------------------------------------------- on screen
-- Open on arriving in the lobby, for a mouse; closed when the match starts. Another menu that is open stays.
local function moved()
	local lobby = player:GetAttribute("InLobby") == true and player:GetAttribute("Practice") ~= true
	if lobby and not Menus.isOpen() and UserInputService.PreferredInput == Enum.PreferredInput.KeyboardAndMouse then
		Menus.open("friends")
	elseif not lobby and Menus.isOpen("friends") then
		Menus.close()
	end
end

local function onPrivate()
	local json = workspace:GetAttribute("Private")
	local ok, new = pcall(function()
		return HttpService:JSONDecode(json)
	end)
	private = if json and ok then new else nil
	redraw()
end

function Social.start()
	player:GetAttributeChangedSignal("InLobby"):Connect(moved)
	workspace:GetAttributeChangedSignal("Private"):Connect(onPrivate)
	workspace:GetAttributeChangedSignal("Phase"):Connect(redraw)
	onPrivate()
	moved()
	task.spawn(function()
		local ok, can = pcall(function()
			return SocialService:CanSendGameInviteAsync(player)
		end)
		canInvite = ok and can
		redraw()
	end)
	task.spawn(function()
		while true do
			look()
			task.wait(LOOK_EVERY)
		end
	end)
end

return Social
