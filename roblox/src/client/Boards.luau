-- The leaderboards on the lobby's side walls: this week on one, all time on the other, each with most wins and most kills, and
-- your own number underneath. The server sends them (server Boards.luau). Also tells you when you are on a win streak.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")

local Menus = require(script.Parent.Menus)
local Progress = require(script.Parent.Progress)

local player = Players.LocalPlayer

local Boards = {}

local PLACES = 8 -- as many as the server sends
local TITLE, HEAD, ROW, FOOT = 62, 38, 33, 40 -- heights in pixels, 25 to a stud; the wall is about 446 high
local EDGE, MIDDLE = 40, 60 -- space at the sides, and between the two lists
local GOLD = Color3.fromRGB(255, 210, 90)

local WALLS = {
	{ wall = "WeekWall", face = Enum.NormalId.Right, title = "THIS WEEK", note = "Starts over on Monday", lists = { { "weekWins", "MOST WINS" }, { "weekKills", "MOST KILLS" } } },
	{ wall = "AllTimeWall", face = Enum.NormalId.Left, title = "ALL TIME", note = "Public matches only", lists = { { "allWins", "MOST WINS" }, { "allKills", "MOST KILLS" } } },
}

type Line = { back: Frame, name: TextLabel, number: TextLabel }
type List = { kind: string, lines: { Line }, mine: Line }
local lists: { List } = {}

local function label(parent: Instance, text: string, size: number, color: Color3, align: Enum.TextXAlignment): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = UDim2.fromScale(1, 1)
	l.Font = Enum.Font.GothamBold
	l.TextSize = size
	l.TextColor3 = color
	l.TextXAlignment = align
	l.TextTruncate = Enum.TextTruncate.AtEnd
	l.Text = text
	l.Parent = parent
	return l
end

local function strip(parent: Instance, y: number, height: number): Frame
	local f = Instance.new("Frame")
	f.BackgroundColor3 = Menus.CYAN
	f.BackgroundTransparency = 1
	f.BorderSizePixel = 0
	f.Position = UDim2.fromOffset(0, y)
	f.Size = UDim2.new(1, 0, 0, height)
	f.Parent = parent
	return f
end

local function line(parent: Instance, y: number, height: number, color: Color3): Line
	local back = strip(parent, y, height)
	local name = label(back, "", 26, color, Enum.TextXAlignment.Left)
	name.Position = UDim2.fromOffset(10, 0)
	name.Size = UDim2.new(1, -150, 1, 0)
	local number = label(back, "", 26, color, Enum.TextXAlignment.Right)
	number.Size = UDim2.new(1, -10, 1, 0)
	return { back = back, name = name, number = number }
end

local function build(spec): SurfaceGui
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Shockline" .. spec.wall
	gui.ResetOnSpawn = false
	gui.Face = spec.face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 25
	gui.LightInfluence = 0
	gui.Active = false -- only to look at: clicks and taps go through
	local back = Instance.new("Frame")
	back.BackgroundColor3 = Menus.NAVY
	back.BorderSizePixel = 0
	back.Position = UDim2.fromOffset(EDGE / 2, 8)
	back.Size = UDim2.new(1, -EDGE, 1, -16)
	back.Parent = gui
	local top = strip(back, 4, TITLE)
	top.Position = UDim2.fromOffset(EDGE, 4)
	top.Size = UDim2.new(1, -2 * EDGE, 0, TITLE)
	label(top, spec.title, 44, GOLD, Enum.TextXAlignment.Left)
	label(top, spec.note, 24, Menus.GREY, Enum.TextXAlignment.Right)
	for i, l in spec.lists do
		local half = Instance.new("Frame")
		half.BackgroundTransparency = 1
		half.Position = UDim2.new((i - 1) / 2, if i == 1 then EDGE else MIDDLE / 2, 0, TITLE)
		half.Size = UDim2.new(0.5, -EDGE - MIDDLE / 2, 1, -TITLE)
		half.Parent = back
		label(strip(half, 0, HEAD), l[2], 24, Menus.CYAN, Enum.TextXAlignment.Left)
		local lines = {}
		for place = 1, PLACES do
			lines[place] = line(half, HEAD + (place - 1) * ROW, ROW - 2, Menus.WHITE)
		end
		table.insert(lists, { kind = l[1], lines = lines, mine = line(half, HEAD + PLACES * ROW + 4, FOOT, GOLD) })
	end
	gui.Parent = player:WaitForChild("PlayerGui")
	return gui
end

-- 12345 -> "12,345"
local function commas(n: number): string
	local s = string.reverse(tostring(n))
	return (string.gsub(string.reverse((string.gsub(s, "(%d%d%d)", "%1,"))), "^,", ""))
end

local function decode(json: any): any
	return if json then HttpService:JSONDecode(json) else {}
end

local function draw()
	local tops, standing = decode(workspace:GetAttribute("Leaderboards")), decode(player:GetAttribute("Standing"))
	for _, l in lists do
		local entries = tops[l.kind] or {}
		for place, row in l.lines do
			local e = entries[place]
			row.name.Text = if e then `{place}.  {e.name}` elseif place == 1 then "Nobody yet. Be the first!" else ""
			row.number.Text = if e then commas(e.n) else ""
			row.back.BackgroundTransparency = if e and e.id == player.UserId then 0.75 else 1
		end
		local mine = standing[l.kind]
		l.mine.name.Text = if mine then "You" else ""
		l.mine.number.Text = if mine then commas(mine) else ""
	end
end

function Boards.start()
	local guis = {}
	for _, spec in WALLS do
		guis[spec.wall] = build(spec)
	end
	workspace:GetAttributeChangedSignal("Leaderboards"):Connect(draw)
	player:GetAttributeChangedSignal("Standing"):Connect(draw)
	draw()
	local streak = player:GetAttribute("WinStreak")
	player:GetAttributeChangedSignal("WinStreak"):Connect(function()
		local old, new = streak, player:GetAttribute("WinStreak")
		streak = new
		if old and new and new > old and new >= 2 then
			Progress.say(`{new} wins in a row!`)
		end
	end)
	-- The room is far from the map, so with streaming on its walls come and go.
	task.spawn(function()
		local room = workspace:WaitForChild("ShocklineLobby")
		local function hang(part: Instance)
			if guis[part.Name] then
				guis[part.Name].Adornee = part :: BasePart
			end
		end
		room.ChildAdded:Connect(hang)
		for _, part in room:GetChildren() do
			hang(part)
		end
	end)
end

return Boards
