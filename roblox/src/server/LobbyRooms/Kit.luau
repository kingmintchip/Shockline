-- What the lobby's rooms are built from: plain parts, so there is nothing to import, and the furniture they share.
-- Sizes here and in the rooms are in metres. Every room is 22 by 16 and 5 high, with the scores at z = -8. Players arrive at
-- z = 4 to 5 and |x| < 4 (server Lobby.luau), so keep that strip clear, and put nothing much taller than a couch between it and the
-- practice targets (client Range.luau). The camera stands behind them, so the back wall stays bare for |x| < 4.2.
-- Roblox's Fabric turns bright colors nearly brown, so soft things are SmoothPlastic too.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local S = T.S

local Kit = {}

Kit.X, Kit.Z, Kit.H = 11, 8, 5 -- half the width, half the depth, and the height
local X, Z, H = Kit.X, Kit.Z, Kit.H

local hex = Color3.fromHex
local M = Enum.Material
local CREAM, INK = hex("f0dcb4"), hex("15151f")

local root: Instance
local middle = CFrame.new()
local decor: Folder, alive: Folder

-- Starts a room round `center` (studs, on the floor).
function Kit.begin(newRoot: Instance, center: Vector3)
	root, middle = newRoot, CFrame.new(center)
	decor, alive = Instance.new("Folder"), Instance.new("Folder")
	decor.Name, alive.Name = "Decor", "Alive"
	decor.Parent, alive.Parent = root, root
end

-- Client LobbyLife.luau moves these: "Screen" changes colour, "Lava" goes up and down.
local function move(p: Part, how: string)
	p.Name = how
	p.Parent = alive
end

-- `at` is the middle of the part's bottom.
local function box(at: CFrame, size: Vector3, color: Color3, material: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.Size = size * S
	p.CFrame = middle * CFrame.new(at.Position * S) * at.Rotation * CFrame.new(0, size.Y / 2 * S, 0)
	p.Color = color
	p.Material = material or M.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CastShadow = false -- the shell and the big furniture turn it on
	p.Parent = decor
	return p
end

local function at(x: number, y: number, z: number, turn: number?): CFrame
	return CFrame.new(x, y, z) * CFrame.Angles(0, math.rad(turn or 0), 0)
end

local function cylinder(x: number, y: number, z: number, width: number, height: number, color: Color3, material: Enum.Material?): Part
	local p = box(at(x, y, z), Vector3.new(height, width, width), color, material) -- a cylinder lies along its x
	p.Shape = Enum.PartType.Cylinder
	p.CFrame = middle * CFrame.new(Vector3.new(x, y + height / 2, z) * S) * CFrame.Angles(0, 0, math.rad(90))
	return p
end

-- `y` is its middle.
local function ball(x: number, y: number, z: number, width: number, color: Color3, material: Enum.Material?): Part
	local p = box(at(x, y - width / 2, z), Vector3.one * width, color, material)
	p.Shape = Enum.PartType.Ball
	return p
end

-- Too small or too flat to bump into.
local function light(p: Part): Part
	p.CanCollide, p.CanQuery, p.CanTouch = false, false, false
	return p
end

local function solid(p: Part): Part
	p.CastShadow = true
	return p
end

local function lamp(p: Part, color: Color3, brightness: number, range: number)
	local l = Instance.new("PointLight")
	l.Color, l.Brightness, l.Range = color, brightness, math.min(range * S, 60)
	l.Parent = p
end

-- Somewhere to sit, facing z of `where`: you sit down by walking into it, and jump to get up.
local function seat(where: CFrame, width: number)
	local p = Instance.new("Seat")
	p.Anchored = true
	p.Transparency = 1
	p.CanCollide = false
	p.CanQuery = false
	p.CastShadow = false
	p.Size = Vector3.new(width * 0.7, 0.1, 0.45) * S
	p.CFrame = middle * CFrame.new(where.Position * S) * where.Rotation * CFrame.Angles(0, math.pi, 0) -- a seat faces its -z
	p.Parent = decor
end

-- A couch with its back to -z of `where`. `noArms`: for a row of them.
local function couch(where: CFrame, length: number, color: Color3, cushion: Color3, noArms: boolean?)
	solid(box(where * CFrame.new(0, 0.08, 0), Vector3.new(length, 0.34, 0.95), color))
	solid(box(where * CFrame.new(0, 0.42, -0.38), Vector3.new(length, 0.55, 0.28), color))
	for _, side in if noArms then {} else { -1, 1 } do
		box(where * CFrame.new(side * (length / 2 + 0.12), 0.08, 0), Vector3.new(0.26, 0.62, 1), cushion)
	end
	local n = math.max(1, math.floor(length / 0.95))
	for i = 1, n do
		local x = length * ((i - 0.5) / n - 0.5)
		box(where * CFrame.new(x, 0.42, 0.1), Vector3.new(length / n - 0.05, 0.14, 0.7), cushion)
		seat(where * CFrame.new(x, 0.56, 0.15), length / n)
	end
end

local function television(where: CFrame, color: Color3, glow: Color3)
	box(where, Vector3.new(0.95, 0.75, 0.5), color)
	box(where * CFrame.new(0, 0.08, -0.36), Vector3.new(0.6, 0.5, 0.3), color)
	local screen = light(box(where * CFrame.new(-0.09, 0.1, 0.245), Vector3.new(0.68, 0.54, 0.03), glow, M.Neon))
	move(screen, "Screen")
	for _, y in { 0.25, 0.42 } do
		light(box(where * CFrame.new(0.37, y, 0.25), Vector3.new(0.09, 0.09, 0.03), CREAM))
	end
end

local function cabinet(where: CFrame, color: Color3, glow: Color3)
	solid(box(where, Vector3.new(0.8, 0.95, 0.8), color))
	solid(box(where * CFrame.new(0, 0.95, -0.15), Vector3.new(0.8, 1, 0.5), color))
	box(where * CFrame.new(0, 0.95, 0.2), Vector3.new(0.8, 0.1, 0.42), INK)
	light(box(where * CFrame.new(0, 1.72, 0.12), Vector3.new(0.8, 0.3, 0.2), glow, M.Neon))
	local screen = light(box(where * CFrame.new(0, 1.12, 0.1), Vector3.new(0.62, 0.5, 0.05), glow, M.Neon))
	move(screen, "Screen")
	light(box(where * CFrame.new(-0.2, 1.03, 0.2), Vector3.new(0.07, 0.16, 0.07), T.Teams[1].color))
	light(box(where * CFrame.new(0.17, 1.04, 0.22), Vector3.new(0.2, 0.04, 0.08), T.Teams[2].color, M.Neon))
end

local function plant(x: number, z: number, pot: Color3)
	cylinder(x, 0, z, 0.55, 0.5, pot)
	for i = 0, 5 do
		local leaf = at(x, 0.45, z, i * 60) * CFrame.new(0, 0, 0.28) * CFrame.Angles(math.rad(28), 0, 0)
		light(box(leaf, Vector3.new(0.2, 1.1, 0.05), if i % 2 == 0 then hex("5aa85e") else hex("3f8a4c")))
	end
end

-- Floor, ceiling and the walls at the sides and behind you.
local function shell(floor: { any }, wall: { any }, ceiling: { any })
	solid(box(at(0, -0.4, 0), Vector3.new(2 * X + 0.6, 0.4, 2 * Z + 0.6), floor[1], floor[2]))
	solid(box(at(0, H, 0), Vector3.new(2 * X + 0.6, 0.3, 2 * Z + 0.6), ceiling[1], ceiling[2]))
	for _, side in { -1, 1 } do
		solid(box(at(side * (X + 0.15), 0, 0), Vector3.new(0.3, H, 2 * Z + 0.6), wall[1], wall[2]))
	end
	solid(box(at(0, 0, Z + 0.15), Vector3.new(2 * X + 0.6, H, 0.3), wall[1], wall[2]))
end

-- The wall with the scores, with a window each side of them. The glass keeps you in.
local function windows(color: Color3, material: Enum.Material?)
	solid(box(at(0, 0, -Z - 0.15), Vector3.new(12.6, H, 0.3), color, material))
	for _, side in { -1, 1 } do
		solid(box(at(side * 8.65, 0, -Z - 0.15), Vector3.new(4.7, 1, 0.3), color, material))
		solid(box(at(side * 8.65, H - 0.7, -Z - 0.15), Vector3.new(4.7, 0.7, 0.3), color, material))
		box(at(side * 8.65, 1, -Z - 0.15), Vector3.new(4.7, H - 1.7, 0.1), hex("bfe6ff")).Transparency = 0.88
	end
	-- the planet, its ring and a moon
	light(ball(-25, 8, -46, 18, hex("f2a24a")))
	local ring = light(cylinder(-25, 8, -46, 30, 0.1, CREAM))
	ring.CFrame = middle * CFrame.new(Vector3.new(-25, 8, -46) * S) * CFrame.Angles(math.rad(18), 0, math.rad(75))
	ring.Transparency = 0.35
	light(ball(28, 8, -46, 6, hex("8fd8d0")))
end

local function airHockey(where: CFrame, color: Color3, rim: Color3)
	solid(box(where, Vector3.new(2.6, 0.75, 1.3), color))
	light(box(where * CFrame.new(0, 0.75, 0), Vector3.new(2.4, 0.04, 1.1), hex("f4f4f4")))
	light(box(where * CFrame.new(0, 0.77, 0), Vector3.new(0.05, 0.03, 1.1), T.Teams[1].color))
	for i, side in { -1, 1 } do
		box(where * CFrame.new(0, 0.75, side * 0.62), Vector3.new(2.6, 0.12, 0.08), rim)
		local spot = where * CFrame.new(side * 0.8, 0.79, 0)
		light(cylinder(spot.X, spot.Y, spot.Z, 0.16, 0.09, T.Teams[i].color))
	end
end

-- A lamp with nothing to see, `y` metres up.
local function glow(x: number, y: number, z: number, color: Color3, brightness: number, range: number)
	local p = light(box(at(x, y, z), Vector3.one * 0.2, color))
	p.Transparency = 1
	lamp(p, color, brightness, range)
end

-- The dark boards: the leaderboards on the side walls, which client Boards.luau writes on, and the scores.
-- Returns the part whose Back faces the room, for the scores.
local function boards(frame: Color3, material: Enum.Material?): Part
	local function board(name: string, where: CFrame, size: Vector3, rim: Vector3): Part
		light(box(where * CFrame.new(0, -0.1, 0), size + rim, frame, material))
		local p = light(box(where, size, INK))
		p.Name = name
		p.Parent = root
		return p
	end
	board("WeekWall", at(-X + 0.1, 0.85, -1), Vector3.new(0.2, 3.8, 11.6), Vector3.new(-0.06, 0.2, 0.2))
	board("AllTimeWall", at(X - 0.1, 0.85, -1), Vector3.new(0.2, 3.8, 11.6), Vector3.new(-0.06, 0.2, 0.2))
	return board("Scores", at(0, 0.85, -Z + 0.1), Vector3.new(11.2, 3.8, 0.2), Vector3.new(0.2, 0.2, -0.06))
end

Kit.at = at
Kit.box = box
Kit.cylinder = cylinder
Kit.ball = ball
Kit.light = light
Kit.solid = solid
Kit.move = move
Kit.lamp = lamp
Kit.glow = glow
Kit.seat = seat
Kit.couch = couch
Kit.television = television
Kit.cabinet = cabinet
Kit.plant = plant
Kit.airHockey = airHockey
Kit.shell = shell
Kit.windows = windows
Kit.boards = boards

return Kit
