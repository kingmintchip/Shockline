-- Cosmic Arcade: neon, a snack bar and a carpet you could lose a token on.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local T = require(ReplicatedStorage:WaitForChild("Shockline").Tuning)
local Kit = require(script.Parent.Kit)
local at, box, cylinder, ball = Kit.at, Kit.box, Kit.cylinder, Kit.ball
local light, solid, glow, cabinet = Kit.light, Kit.solid, Kit.glow, Kit.cabinet

local hex = Color3.fromHex
local M = Enum.Material
local INK, STEEL = hex("15151f"), hex("dcdcdc")
local PINK, CYAN, YELLOW, PURPLE, ORANGE = hex("ff4fa3"), hex("38e0d0"), hex("ffd23c"), hex("8a5cff"), hex("ff7a2c")
local BRIGHT = { PINK, CYAN, YELLOW, PURPLE, ORANGE }
local RED, CUSHION = hex("d8304a"), hex("f04a62")
local CABINETS = { hex("1f4fb0"), hex("b02a5c"), hex("2a7a4a"), hex("c06a1c"), hex("5a2ab0") }
local WALL = hex("2a2358")

local function walls()
	Kit.shell({ hex("1c1838"), M.Carpet }, { WALL, M.SmoothPlastic }, { hex("141028"), M.SmoothPlastic })
	solid(box(at(0, 0, -8.15), Vector3.new(22.6, 5, 0.3), WALL))
	for i, c in { PINK, CYAN } do
		local y = 4.72 + i * 0.09
		for _, side in { -1, 1 } do
			light(box(at(0, y, side * 7.93), Vector3.new(21.8, 0.06, 0.08), c, M.Neon))
			light(box(at(side * 10.93, y, 0), Vector3.new(0.08, 0.06, 15.8), c, M.Neon))
		end
	end
	-- the pattern in the carpet, the same every time
	local random = Random.new(7)
	for i = 1, 70 do
		local x, z, turn, c = random:NextNumber(-10.3, 10.3), random:NextNumber(-7.3, 7.3), random:NextNumber(0, 180), BRIGHT[i % 5 + 1]
		local y = i * 0.0002 -- or two that overlap would flicker
		if i % 3 == 0 then
			light(cylinder(x, y, z, 0.45, 0.012, c))
		else
			light(box(at(x, y, z, turn), if i % 3 == 1 then Vector3.new(0.9, 0.012, 0.12) else Vector3.new(0.42, 0.012, 0.42), c))
		end
	end
end

local function booth(x: number, z: number)
	for _, side in { -1, 1 } do
		solid(box(at(x, 0, z + side), Vector3.new(3, 0.45, 0.7), RED))
		solid(box(at(x, 0.45, z + side * 1.28), Vector3.new(3, 0.75, 0.2), CUSHION))
		for _, dx in { -0.8, 0.8 } do
			Kit.seat(at(x + dx, 0.45, z + side * 0.95, if side < 0 then 0 else 180), 1.1)
		end
	end
	cylinder(x, 0, z, 0.14, 0.72, STEEL, M.Metal)
	solid(box(at(x, 0.72, z), Vector3.new(2.4, 0.07, 0.95), hex("f4f4f4")))
	light(cylinder(x - 0.5, 0.79, z, 0.55, 0.04, hex("ffcf7a")))
	light(cylinder(x - 0.5, 0.81, z, 0.45, 0.03, ORANGE))
	light(cylinder(x + 0.5, 0.79, z, 0.13, 0.28, T.Teams[1].color))
end

local function snackBar()
	for i = 0, 13 do
		for j = 0, 1 do
			box(at(-1.75 + i * 0.5, 0.05 + j * 0.5, 7), Vector3.new(0.5, 0.5, 0.5), if (i + j) % 2 == 0 then INK else hex("f4f4f4"))
		end
	end
	solid(box(at(1.5, 1.05, 6.95), Vector3.new(7.3, 0.1, 0.8), CYAN))
	for i = 0, 4 do
		local x = -0.5 + i
		light(cylinder(x, 0, 6.1, 0.08, 0.7, STEEL, M.Metal))
		cylinder(x, 0.7, 6.1, 0.48, 0.13, PINK)
	end
	-- popcorn
	box(at(-1, 1.15, 7), Vector3.new(0.7, 0.9, 0.6), RED)
	light(box(at(-1, 1.35, 6.69), Vector3.new(0.55, 0.5, 0.03), hex("ffe9a0"), M.Neon))
	local sign = light(box(at(1.5, 3.3, 7.85), Vector3.new(6.4, 0.9, 0.2), INK))
	for _, y in { 3.35, 4.08 } do
		light(box(at(1.5, y, 7.73), Vector3.new(6.2, 0.06, 0.05), YELLOW, M.Neon))
	end
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 25
	gui.LightInfluence = 0
	local text = Instance.new("TextLabel")
	text.BackgroundTransparency = 1
	text.Position = UDim2.fromScale(0.05, 0.2)
	text.Size = UDim2.fromScale(0.9, 0.6)
	text.Font = Enum.Font.GothamBold
	text.TextScaled = true
	text.TextColor3 = PINK
	text.Text = "SNACKS & SODA"
	text.Parent = gui
	gui.Parent = sign
end

local function machines()
	for i = 0, 3 do
		cabinet(at(-10 + i * 1.05, 0, -7.35), CABINETS[i + 1], BRIGHT[i + 1])
		cabinet(at(6.85 + i * 1.05, 0, -7.35), CABINETS[(i + 2) % 5 + 1], BRIGHT[(i + 3) % 5 + 1])
	end
	Kit.airHockey(at(0, 0, -1), hex("5a2ab0"), CYAN)
	-- claw machine
	local x, z = -5, 6.9
	solid(box(at(x, 0, z), Vector3.new(1.7, 0.9, 1.7), PINK))
	box(at(x, 0.9, z), Vector3.new(1.6, 1.4, 1.6), hex("bfefff")).Transparency = 0.8
	solid(box(at(x, 2.3, z), Vector3.new(1.7, 0.45, 1.7), PINK))
	light(box(at(x, 2.4, z - 0.87), Vector3.new(1.4, 0.25, 0.04), YELLOW, M.Neon))
	light(box(at(x, 1.95, z), Vector3.new(0.06, 0.35, 0.06), STEEL, M.Metal))
	local random = Random.new(3)
	for i = 1, 12 do
		light(ball(x + random:NextNumber(-0.6, 0.6), random:NextNumber(1.07, 1.4), z + random:NextNumber(-0.6, 0.6), 0.34, BRIGHT[i % 5 + 1], M.Fabric))
	end
end

return function(): Part
	walls()
	snackBar()
	machines()
	for _, side in { -1, 1 } do
		booth(side * 7.6, 0.8)
		booth(side * 7.6, 4)
	end
	-- disco ball
	light(cylinder(0, 4.6, -0.5, 0.03, 0.4, STEEL, M.Metal))
	local mirrors = light(ball(0, 4.3, -0.5, 0.75, hex("cfd6ff"), M.Glass))
	mirrors.Reflectance = 0.5
	glow(0, 3.4, 1, hex("d8c0ff"), 1.5, 16.8)
	glow(-8, 2.8, -4, PINK, 1.6, 11)
	glow(8, 2.8, -4, CYAN, 1.6, 11)
	return Kit.boards(PINK, M.Neon)
end
