-- Checks the lobby's rooms (server/Lobby.luau and LobbyRooms) without Studio: lune run tools/roblox/test_lobby.luau [folder]
-- With a folder it also writes each room's parts there as JSON, in metres, to draw them.
local fs, luau, process, roblox, serde = require("@lune/fs"), require("@lune/luau"), require("@lune/process"), require("@lune/roblox"), require("@lune/serde")
local Vector3, CFrame, Instance = roblox.Vector3, roblox.CFrame, roblox.Instance
local S = 1 / 0.28
local ROOT = "roblox/src/"
local place = Instance.new("DataModel")
local workspace = place:GetService("Workspace")
local function is(got, want, what) assert(got == want, `{what}: got {got}, not {want}`) end

-- a script stands for its path, so that script.Parent.X and Shared.X can be required
local clock = 0
local heard, players = {}, {}
local Config = {}
local T = { S = S, Teams = { { name = "Ember", color = roblox.Color3.fromRGB(255, 106, 31) }, { name = "Tide", color = roblox.Color3.fromRGB(47, 164, 217) } } }
local stubs = {
	["shared/Tuning"] = T, ["server/Config"] = Config, ["server/Match"] = { over = true }, ["server/Modes"] = { now = {} }, ["server/Newcomers"] = {},
	["server/Events"] = { on = function(name, fn) heard[name] = fn end },
	["server/Spawns"] = {}, ["server/Units"] = { state = players, isPlayer = function() return true end },
}
local function node(path)
	return setmetatable({ path = path }, { __index = function(_, key)
		if key == "Parent" then
			return node((string.gsub(path, "/?[^/]+$", "")))
		elseif key == "WaitForChild" then
			return function(self, name) return self[name] end
		end
		return node(if path == "" then key else `{path}/{key}`)
	end })
end
local loaded
local function load(path)
	if stubs[path] then
		return stubs[path]
	end
	if loaded[path] == nil then
		loaded[path] = luau.load(fs.readFile(ROOT .. path .. ".luau"), { debugName = path, environment = {
			Vector3 = Vector3, CFrame = CFrame, Instance = Instance, Color3 = roblox.Color3, UDim2 = roblox.UDim2, Enum = roblox.Enum, workspace = workspace,
			-- not Roblox's own numbers, but the same every time
			Random = { new = function(seed)
				return { NextNumber = function(_, low, high)
					seed = seed * 16807 % 2147483647
					return low + (high - low) * seed / 2147483647
				end }
			end },
			os = { time = function() return clock end },
			game = { GetService = function() return { WaitForChild = function() return node("shared") end } end },
			script = node(path), require = function(n) return load(n.path) end,
		} })()
	end
	return loaded[path]
end
local function start(room, time)
	for _, old in workspace:GetChildren() do old:Destroy() end
	loaded, clock, Config.lobby = {}, time or 0, room
	load("server/Lobby")
	return workspace:FindFirstChild("ShocklineLobby")
end

-- how far a point (metres, from the middle of the floor) is from a part
local CENTER = Vector3.new(0, 60, 700) * S
local function gap(p, at)
	local o = p.CFrame:PointToObjectSpace(CENTER + at * S)
	if p.Shape == roblox.Enum.PartType.Ball then
		return math.max(0, o.Magnitude - p.Size.X / 2) / S
	end
	local x, y, z = math.abs(o.X) - p.Size.X / 2, math.abs(o.Y) - p.Size.Y / 2, math.abs(o.Z) - p.Size.Z / 2
	return Vector3.new(math.max(x, 0), math.max(y, 0), math.max(z, 0)).Magnitude / S
end

for _, name in { "rec", "orbit", "arcade" } do
	local room = start(name)
	is(room:GetAttribute("Room"), name, "room")
	assert(room:FindFirstChild("Scores"):FindFirstChildOfClass("SurfaceGui"), "the scores hang in the room")
	assert(room:FindFirstChild("WeekWall") and room:FindFirstChild("AllTimeWall"), "both leaderboards")
	local parts, solid, shadows, lights, seats = {}, {}, 0, 0, 0
	for _, p in room:GetDescendants() do
		if p:IsA("PointLight") then
			lights += 1
		elseif p:IsA("Seat") then
			seats += 1
		elseif p:IsA("BasePart") then
			table.insert(parts, p)
			shadows += if p.CastShadow then 1 else 0
			if p.CanCollide then table.insert(solid, p) end
			assert(p.Anchored, "anchored")
		end
	end
	print(`{name}: {#parts} parts, {#solid} solid, {shadows} with shadows, {lights} lamps, {seats} seats`)
	assert(#parts < 350 and lights <= 3, "phones: too much in the room")
	-- where players arrive (Lobby.send), and the way from there to the practice targets (Range.luau) at eye height
	for i = 1, 8 do
		local x, z = (i - 4.5) * 1.1, if i % 2 == 0 then 4 else 4.8
		for _, p in solid do
			for _, y in { 0.4, 1, 1.8 } do
				assert(gap(p, Vector3.new(x, y, z)) > 0.35, `{name}: place {i} is in {p.Name} {p.CFrame.Position / S} {p.Size / S}`)
			end
		end
		for _, target in { Vector3.new(-6, 1.5, -6), Vector3.new(-3, 2.6, -7), Vector3.new(0, 1.5, -5.5), Vector3.new(3, 2.6, -7), Vector3.new(6, 1.5, -6) } do
			for step = 0, 40 do
				local at = Vector3.new(x, 1.6, z):Lerp(target, step / 40)
				for _, p in parts do
					assert(not p.CanQuery or gap(p, at) > 0.02, `{name}: from place {i}, {p.CFrame.Position / S} {p.Size / S} hides a target`)
				end
			end
		end
	end
	-- the camera stands behind whoever arrives
	for x = -4.2, 4.2, 0.4 do
		for z = 5.4, 7.8, 0.4 do
			for _, p in parts do
				for _, y in { 0.7, 1.4, 2.1, 2.8 } do
					assert(gap(p, Vector3.new(x, y, z)) > 0.15, `{name}: {p.CFrame.Position / S} {p.Size / S} is in the camera's way`)
				end
			end
		end
	end
	if process.args[1] then
		local out = {}
		for _, p in parts do
			local at, lamp = (p.CFrame.Position - CENTER) / S, p:FindFirstChildOfClass("PointLight")
			local r, u, b = p.CFrame.RightVector, p.CFrame.UpVector, -p.CFrame.LookVector
			table.insert(out, { name = p.Name, shape = p.Shape.Name, size = { p.Size.X / S, p.Size.Y / S, p.Size.Z / S }, pos = { at.X, at.Y, at.Z },
				axes = { r.X, r.Y, r.Z, u.X, u.Y, u.Z, b.X, b.Y, b.Z }, color = "#" .. p.Color:ToHex(), mat = p.Material.Name, clear = p.Transparency,
				shadow = p.CastShadow, lamp = lamp and { color = "#" .. lamp.Color:ToHex(), power = lamp.Brightness, range = lamp.Range / S } })
		end
		fs.writeFile(`{process.args[1]}/{name}.json`, serde.encode("json", out))
	end
end

-- the turns: another room every hour, each of the three on three evenings in a row, and no change while someone is inside
local HOUR = 3600
local room = start(nil, 0)
local last, atEight = room:GetAttribute("Room"), {}
for h = 1, 72 do
	clock = h * HOUR
	heard.finished()
	local now = room:GetAttribute("Room")
	assert(now ~= last, `hour {h} has the same room as the one before`)
	last = now
	if h % 24 == 20 then atEight[now] = true end
end
assert(atEight.rec and atEight.orbit and atEight.arcade, "8 o'clock has the same room every day")
is(#room:GetChildren(), 5, "only one room is there: two boards, the scores, Decor and Alive")
local someone = { GetAttribute = function() return true end }
players[someone] = {}
clock += HOUR
heard.finished()
is(room:GetAttribute("Room"), last, "room with someone in it")
players[someone] = nil
heard.finished()
assert(room:GetAttribute("Room") ~= last, "changes once they are gone")
print("ok")
