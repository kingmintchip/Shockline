-- The rewards page of the Level menu (J): the daily reward, Bolts for playtime, codes, and joining our community. The server
-- decides and pays (server Rewards.luau and Codes.luau); the numbers are in shared/Rewards.luau.
local GroupService = game:GetService("GroupService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local Cosmetics = require(Shared.Cosmetics)
local Levels = require(Shared.Levels)
local R = require(Shared.Rewards)
local Remotes = Shared:WaitForChild("Remotes")
local Menus = require(script.Parent.Menus)

local player = Players.LocalPlayer

local Rewards = {}

local GREEN = Color3.fromRGB(120, 255, 160)
local ROW, GAP = 38, 6
local COLUMNS = 4 -- days to a line
local LONGEST = 24 -- letters in a code

type State = { ready: boolean, days: number, minutes: number, group: boolean }
local state: State? = nil -- nil until your data has loaded
local note: string? = nil -- short, since it shows in half the panel: what came of the last thing they did here

local function draw()
	Menus.draw("challenges")
end

local function tell(text: string)
	note = text
	draw()
end

-- Is there something to claim?
function Rewards.isReady(): boolean
	return state ~= nil and state.ready
end

-- The menu has closed: what was said about the last code is old news.
function Rewards.closed()
	note = nil
end

local function itemName(id: string): string
	local item = Cosmetics.items[id]
	return if item then `{item.name} {item.slot}` else "a reward"
end

-- ---------------------------------------------------------------- the code box, kept between draws with what is typed in it
local entry = Instance.new("Frame")
entry.Name = "Code"
entry.BackgroundTransparency = 1
local box = Instance.new("TextBox")
box.Name = "CodeBox"
box.Size = UDim2.new(1, -96, 1, 0)
box.BackgroundColor3 = Menus.BUTTON
box.Font = Enum.Font.GothamBold
box.TextSize = 15
box.TextColor3 = Menus.WHITE
box.PlaceholderText = "Type a code"
box.PlaceholderColor3 = Menus.GREY
box.ClearTextOnFocus = false
box.ClipsDescendants = true
box.Text = ""
Menus.round(box)
box.Parent = entry

local function redeem()
	if string.find(box.Text, "%S") then
		Remotes.Rewards:FireServer("code", string.sub(box.Text, 1, 4 * LONGEST))
	end
end
local use = Menus.makeButton("use_code", "Redeem", true, redeem)
use.AnchorPoint = Vector2.new(1, 0)
use.Position = UDim2.fromScale(1, 0)
use.Size = UDim2.new(0, 90, 1, 0)
use.Parent = entry
box.FocusLost:Connect(function(enter: boolean)
	if enter then
		redeem()
	end
end)

-- ---------------------------------------------------------------- the community
local joining = false
local function join()
	if joining then
		return
	end
	joining = true
	task.spawn(function()
		local ok, status = pcall(function()
			return (GroupService :: any):PromptJoinAsync(R.GROUP)
		end)
		joining = false
		if not ok then
			tell("Couldn't open that. Try later.")
		elseif status == Enum.GroupMembershipStatus.Joined or status == Enum.GroupMembershipStatus.AlreadyMember then
			Remotes.Rewards:FireServer("group")
		elseif status == Enum.GroupMembershipStatus.JoinRequestPending then
			tell("Your request to join is waiting")
		end
	end)
end

-- ---------------------------------------------------------------- the page
-- One of the boxes in a row: a day, or a stretch of playtime.
local function put(b: TextButton, parent: Instance, i: number, across: number, done: boolean)
	b.Size = UDim2.new(1 / across, if i < across then -GAP else 0, 1, 0)
	b.Position = UDim2.fromScale((i - 1) / across, 0)
	b.TextSize = 13
	b.TextTruncate = Enum.TextTruncate.None
	if done then
		b.TextColor3 = GREEN
	end
	b.Parent = parent
end

local function idle(id: string, text: string): TextButton
	local b = Menus.makeButton(id, text, false, function() end)
	b.Active, b.AutoButtonColor, b.Selectable = false, false, false
	return b
end

local function drawDays(s: State)
	local day = Levels.resets(math.floor(workspace:GetServerTimeNow()))
	Menus.heading(if s.ready then "Your daily reward" else `Next daily reward in {if day >= 3600 then `{day // 3600} h` else `{math.max(1, day // 60)} min`}`, 1)
	local next = R.nextDay(s.days)
	-- once today's is claimed, the seventh stays on show until tomorrow
	local claimed = if not s.ready and next == 1 then #R.DAILY else next - 1
	local line
	for i, bolts in R.DAILY do
		local x = (i - 1) % COLUMNS + 1
		if x == 1 then
			line = Menus.row(ROW, 1)
			line.Size -= UDim2.fromOffset(2 * GAP, 0)
		end
		if s.ready and i == next then
			put(Menus.makeButton("claim_daily", `Claim\n+{bolts}`, true, function()
				Remotes.Rewards:FireServer("daily")
			end), line, x, COLUMNS, false)
		else
			put(idle(`day_{i}`, `Day {i}\n{if i <= claimed then "✓" else `+{bolts}`}`), line, x, COLUMNS, i <= claimed)
		end
	end
end

local function drawCode(page: Menus.Page, s: State)
	Menus.heading(note or "Got a code?", 2)
	local half = (page.width - GAP) / 2
	entry.Size = UDim2.fromOffset(half, ROW)
	local y = page.y
	Menus.mount(entry)
	entry.Position = UDim2.fromOffset(half + GAP, y)
	if R.GROUP == 0 then
		return
	elseif s.group then
		put(idle("group", `✓  {itemName(R.GROUP_ITEM)} for joining us`), Menus.row(ROW, 2), 1, 1, true)
	else
		Menus.button("group", `Join us: {itemName(R.GROUP_ITEM)}`, false, join, 2)
	end
end

-- Draws under the level, at page.y, in Progress.luau's menu.
function Rewards.draw(page: Menus.Page)
	local s = state
	if not s then
		Menus.heading("Getting your rewards...")
		return
	end
	local top = page.y
	drawDays(s)
	local below = page.y
	page.y = top
	drawCode(page, s)
	page.y = below
	Menus.heading(`Played today: {s.minutes} min. Bolts for time in matches:`)
	local line = Menus.row(ROW)
	for i, step in R.PLAYTIME do
		local done = s.minutes >= step.minutes
		put(idle(`play_{i}`, `{step.minutes} min\n{if done then "✓" else `+{step.bolts}`}`), line, i, #R.PLAYTIME, done)
	end
end

-- ---------------------------------------------------------------- news from the server
local CODE_NOTES = {
	wait = "Still loading. Try again soon.",
	slow = "One moment, then try again",
	wrong = "That code doesn't work",
	over = "That code has ended",
	used = "You already used that code",
}

-- `say` shows a short message during a match (Progress.say).
function Rewards.start(say: (string, string?, number?, boolean?) -> ())
	local function onState()
		local json = player:GetAttribute("Rewards")
		if json then
			local list = HttpService:JSONDecode(json :: string)
			state = { ready = list[1], days = list[2], minutes = list[3], group = list[4] }
			Menus.draw() -- the menu's button says when there is something to claim
		end
	end
	player:GetAttributeChangedSignal("Rewards"):Connect(onState)
	onState()
	Remotes.Rewards.OnClientEvent:Connect(function(what: string, a: any, b: any)
		if what == "code" then
			if a == "ok" then
				box.Text = ""
				if type(b) == "number" then
					say("Code", "bolts", b, true)
				end
				tell(if type(b) == "number" then `You got {b} Bolts!` else `In your locker: {itemName(b)}`)
			else
				tell(CODE_NOTES[a] or "Try again")
			end
		elseif what == "daily" then
			tell(`Daily reward: +{a} Bolts`)
			say("Daily reward", "bolts", a, true)
		elseif what == "playtime" then
			say(`{b} minutes played today`, "bolts", a)
		elseif what == "group" then
			tell(if a then `In your locker: {itemName(R.GROUP_ITEM)}` else "Not a member yet. Try in a minute.")
		end
	end)
end

return Rewards
