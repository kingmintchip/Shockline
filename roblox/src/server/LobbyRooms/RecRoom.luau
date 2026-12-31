-- Rec Room: a wood-panelled basement on a space station, set up for a LAN party.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local T = require(ReplicatedStorage:WaitForChild("Shockline").Tuning)
local Kit = require(script.Parent.Kit)
local at, box, cylinder, ball = Kit.at, Kit.box, Kit.cylinder, Kit.ball
local light, solid, move, lamp, glow = Kit.light, Kit.solid, Kit.move, Kit.lamp, Kit.glow
local couch, television, cabinet, plant, airHockey = Kit.couch, Kit.television, Kit.cabinet, Kit.plant, Kit.airHockey

local hex = Color3.fromHex
local M = Enum.Material
local WOOD, DARK_WOOD, BEAM = hex("8a5a34"), hex("4a3324"), hex("6b4327")
local CREAM, MUSTARD, ORANGE, TEAL = hex("f0dcb4"), hex("e0a23c"), hex("e8622c"), hex("2f8f8a")
local BRASS, NAVY = hex("c9a04a"), hex("1f3d7a")
local GLOWS = { hex("6fe3ff"), hex("ffb04a"), hex("a6ff7a"), hex("ff7ab0") }

local function lavaLamp(x: number, z: number, color: Color3)
	solid(box(at(x, 0, z), Vector3.new(0.6, 0.55, 0.6), BEAM, M.WoodPlanks))
	light(cylinder(x, 0.55, z, 0.2, 0.12, BRASS, M.Metal))
	light(cylinder(x, 0.67, z, 0.17, 0.36, color)).Transparency = 0.6
	light(cylinder(x, 1.03, z, 0.12, 0.07, BRASS, M.Metal))
	for i, width in { 0.11, 0.07 } do
		local blob = light(ball(x, 0.62 + i * 0.13, z, width, color, M.Neon))
		move(blob, "Lava")
	end
end

local function walls()
	Kit.shell({ hex("9a4a2a"), M.Carpet }, { WOOD, M.WoodPlanks }, { DARK_WOOD, M.WoodPlanks })
	Kit.windows(WOOD, M.WoodPlanks)
	-- wallpaper, a rail under it, and beams
	for _, side in { -1, 1 } do
		light(box(at(side * 10.96, 3.95, 0), Vector3.new(0.1, 1.05, 16), MUSTARD, M.Fabric))
		light(box(at(side * 10.93, 3.85, 0), Vector3.new(0.16, 0.1, 16), CREAM))
	end
	light(box(at(0, 3.95, 7.96), Vector3.new(22, 1.05, 0.1), MUSTARD, M.Fabric))
	light(box(at(0, 3.85, 7.93), Vector3.new(22, 0.1, 0.16), CREAM))
	for i = -2, 2 do
		light(box(at(0, 4.8, i * 3.4), Vector3.new(22, 0.2, 0.3), BEAM, M.WoodPlanks))
	end
end

local function lanParty()
	local z = -0.8
	for i, c in { CREAM, MUSTARD, ORANGE, TEAL } do
		light(cylinder(0, (i - 1) * 0.012, z + 0.2, 11.3 - i * 1.9, 0.03, c, M.Carpet))
	end
	solid(box(at(0, 0.42, z), Vector3.new(3, 0.1, 1.7), BEAM, M.WoodPlanks))
	for _, x in { -1.3, 1.3 } do
		for _, dz in { -0.65, 0.65 } do
			box(at(x, 0, z + dz), Vector3.new(0.12, 0.42, 0.12), DARK_WOOD)
		end
		light(cylinder(x + 0.1, 0.52, z, 0.09, 0.16, T.Teams[if x < 0 then 1 else 2].color, M.Metal))
	end
	television(at(-0.75, 0.52, z + 0.52), hex("3a3530"), GLOWS[1])
	television(at(0.75, 0.52, z + 0.52), hex("c9bfa8"), GLOWS[2])
	television(at(-0.75, 0.52, z - 0.52, 180), hex("c9bfa8"), GLOWS[3])
	television(at(0.75, 0.52, z - 0.52, 180), hex("3a3530"), GLOWS[4])
	couch(at(0, 0, z + 3.1, 180), 3.8, hex("c8862a"), hex("dc9c3c"))
	couch(at(-4.1, 0, z, 90), 3, hex("2b7a76"), hex("3a918c"))
	couch(at(4.1, 0, z, -90), 3, hex("c4512a"), hex("d9683c"))
	for i, c in { ORANGE, MUSTARD, TEAL } do
		ball((i - 2) * 1.5, 0.28, z - 2.9, 1, c, M.Fabric)
	end
	for i, x in { -4.1, 4.1 } do
		lavaLamp(x, z + 2.2, hex(if i == 1 then "ff5a3c" else "5affc8"))
		lavaLamp(x, z - 2.2, hex(if i == 1 then "c86aff" else "ffb03c"))
	end
	light(box(at(2.7, 0.03, z + 2.6), Vector3.new(0.65, 0.05, 0.65), CREAM)) -- pizza
	light(cylinder(2.7, 0.08, z + 2.6, 0.55, 0.03, hex("ffcf7a")))
	light(cylinder(2.7, 0.09, z + 2.6, 0.45, 0.03, ORANGE))
end

local function corners()
	cabinet(at(-9.6, 0, -6.9, 20), NAVY, hex("ffcf4a"))
	cabinet(at(-8.5, 0, -7.25, 10), hex("7a1f3d"), GLOWS[1])
	cabinet(at(-7.4, 0, -7.4), hex("2a5c3a"), GLOWS[4])
	-- soda machine and fridge
	solid(box(at(9.8, 0, -7.1), Vector3.new(1.15, 2.1, 0.9), hex("d8402c")))
	light(box(at(9.65, 0.75, -6.64), Vector3.new(0.7, 1.15, 0.04), hex("fff0d0"), M.Neon))
	solid(box(at(8.5, 0, -7.2), Vector3.new(0.95, 1.7, 0.75), hex("6fb7a8")))
	light(box(at(8.17, 0.9, -6.8), Vector3.new(0.05, 0.5, 0.05), CREAM, M.Metal))
	airHockey(at(7.6, 0, 5.4), NAVY, MUSTARD)
	couch(at(-7.4, 0, 7, 180), 3, hex("7a4a8a"), hex("9360a4"))
	plant(-4.6, 7.2, ORANGE)
	plant(4.6, 7.2, TEAL)
	plant(-10.1, 5, MUSTARD)
	plant(10.2, -5, MUSTARD)
	for _, side in { -1, 1 } do
		local x = side * 10
		light(cylinder(x, 0, 7, 0.45, 0.06, DARK_WOOD))
		cylinder(x, 0.06, 7, 0.06, 1.6, BRASS, M.Metal)
		local shade = light(cylinder(x, 1.6, 7, 0.7, 0.5, hex("ffe0a0"), M.Neon))
		lamp(shade, hex("ffb060"), 1.2, 10)
	end
	-- string lights, and the room's main light over the table
	local colors = { hex("ff6a4a"), hex("ffd24a"), hex("6affb0"), hex("5ac8ff"), hex("ff7ac8") }
	for i = 0, 15 do
		local t = i / 15
		local sag = 0.35 * math.sin((t * 3 % 1) * math.pi)
		for j, z in { -5.1, 3.4 } do
			light(ball(-10.6 + 21.2 * t, 4.68 - sag, z, 0.13, colors[(i + j) % 5 + 1], M.Neon))
		end
	end
	glow(0, 3.7, 0, hex("ffd2a0"), 1.6, 16.8)
end

return function(): Part
	walls()
	lanParty()
	corners()
	return Kit.boards(DARK_WOOD, M.WoodPlanks)
end
