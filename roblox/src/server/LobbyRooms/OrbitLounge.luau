-- Orbit Lounge: a bright space-age lounge of the 1960s, round a table that shows an arena.
local Kit = require(script.Parent.Kit)
local at, box, cylinder, ball = Kit.at, Kit.box, Kit.cylinder, Kit.ball
local light, solid, move, glow, couch, plant = Kit.light, Kit.solid, Kit.move, Kit.glow, Kit.couch, Kit.plant

local hex = Color3.fromHex
local M = Enum.Material
local WHITE, STEEL, BRASS = hex("ddd3c1"), hex("dcdcdc"), hex("c9a04a")
local RED, ORANGE, YELLOW, TEAL = hex("e8542c"), hex("f2912e"), hex("f7c948"), hex("2f9c95")
-- Not white: the map's own light nearly fills a pale room, and with the lamps on top (high graphics quality only) it burns
-- out and hides the white text on screen.
local WALL, FLOOR, CEILING = hex("cfb994"), hex("bdab8d"), hex("c6b9a2")
local STRIPES = { RED, ORANGE, YELLOW, TEAL }
local HOLOGRAM = hex("8feaff")
local PIT = -0.9 -- z of the middle of the round couch

local function walls()
	Kit.shell({ FLOOR, M.SmoothPlastic }, { WALL, M.SmoothPlastic }, { CEILING, M.SmoothPlastic })
	Kit.windows(WALL)
	for i, c in STRIPES do
		local y = 0.05 + i * 0.16
		for _, side in { -1, 1 } do
			light(box(at(side * 10.97, y, 0), Vector3.new(0.08, 0.16, 16), c))
		end
		light(box(at(0, y, 7.97), Vector3.new(22, 0.16, 0.08), c))
		light(box(at(0, 4.4 - i * 0.16, 7.97), Vector3.new(22, 0.16, 0.08), c))
	end
end

-- A couch in a ring, open towards the scores and towards where players arrive.
local function pit()
	light(cylinder(0, 0, PIT, 9.6, 0.03, TEAL, M.Carpet))
	light(cylinder(0, 0.012, PIT, 8.2, 0.03, RED, M.Carpet))
	light(cylinder(0, 0.024, PIT, 4.2, 0.03, YELLOW, M.Carpet))
	for i = 0, 15 do
		if i % 8 == 0 or i % 8 == 7 then
			continue
		end
		-- one cushion each, facing the middle
		local where = CFrame.new(0, 0, PIT) * CFrame.Angles(0, math.rad(i * 22.5 + 11.25), 0) * CFrame.new(0, 0, 3.4) * CFrame.Angles(0, math.pi, 0)
		couch(where, 1.3, if i % 2 == 0 then RED else hex("f2722e"), ORANGE, true)
	end
	cylinder(0, 0, PIT, 1.1, 0.12, WHITE)
	cylinder(0, 0.12, PIT, 0.45, 0.45, WHITE)
	solid(cylinder(0, 0.57, PIT, 1.7, 0.1, WHITE))
	light(cylinder(0, 0.67, PIT, 1.45, 0.02, hex("6fe3ff"), M.Neon))
	for _, b in { { -0.3, -0.1, 0.35, 0.18 }, { 0.32, 0.15, 0.3, 0.28 }, { 0, -0.3, 0.16, 0.4 } } do
		light(box(at(b[1], 0.69, PIT + b[2]), Vector3.new(b[3], b[4], 0.25), HOLOGRAM)).Transparency = 0.45
	end
	move(light(ball(0, 1.22, PIT, 0.18, ORANGE, M.Neon)), "Lava")
end

local function eggChair(x: number, z: number, turn: number, color: Color3)
	light(cylinder(x, 0, z, 0.8, 0.06, WHITE))
	light(cylinder(x, 0.06, z, 0.12, 0.35, STEEL, M.Metal))
	solid(ball(x, 1, z, 1.35, WHITE))
	local front = at(x, 1, z, turn) * CFrame.new(0, 0, 0.2)
	light(ball(front.X, 1, front.Z, 1.12, color))
end

local function furniture()
	eggChair(-8.6, -5.8, 35, RED)
	eggChair(-6.8, -6.4, 10, YELLOW)
	eggChair(8.6, -5.8, -35, TEAL)
	eggChair(6.8, -6.4, -10, RED)
	for _, spot in { { -7.4, -4.4 }, { 7.4, -4.4 }, { -8, 3.8 } } do
		light(cylinder(spot[1], 0, spot[2], 0.6, 0.05, WHITE))
		cylinder(spot[1], 0.05, spot[2], 0.12, 0.55, WHITE)
		solid(cylinder(spot[1], 0.6, spot[2], 0.8, 0.07, YELLOW))
	end
	-- soda bar
	solid(box(at(7, 0, 6.6), Vector3.new(5, 1.05, 0.7), WHITE))
	box(at(7, 1.05, 6.55), Vector3.new(5.3, 0.1, 0.95), RED)
	for i, c in STRIPES do
		light(box(at(7, 0.12 + i * 0.13, 6.23), Vector3.new(5, 0.13, 0.04), c))
	end
	for i = 0, 3 do
		local x = 5.2 + i * 1.2
		light(cylinder(x, 0, 5.5, 0.5, 0.05, STEEL, M.Metal))
		light(cylinder(x, 0.05, 5.5, 0.08, 0.65, STEEL, M.Metal))
		cylinder(x, 0.7, 5.5, 0.5, 0.14, if i % 2 == 0 then TEAL else YELLOW)
	end
	light(box(at(7, 1.66, 7.75), Vector3.new(5, 0.08, 0.4), ORANGE))
	for i = 0, 6 do
		light(cylinder(5 + i * 0.65, 1.74, 7.75, 0.16, 0.4, STRIPES[i % 4 + 1]))
	end
	couch(at(-7.8, 0, 7, 180), 4, TEAL, hex("47b3ab"))
	for _, spot in { { -10.3, 5 }, { -10.2, -7.1 }, { 10.2, -7.1 } } do
		plant(spot[1], spot[2], WHITE)
	end
	-- hanging globes: over the bar and the couch, and one high over the table, where they cover no board
	light(cylinder(0, 4.5, PIT, 0.03, 0.5, BRASS, M.Metal))
	light(ball(0, 4.45, PIT, 0.7, hex("fff0c8"), M.Neon))
	for _, side in { -1, 1 } do
		for _, globe in { { 8.6, 3.6, 6.4 }, { 5.6, 3.8, 6.4 } } do
			light(cylinder(side * globe[1], globe[2], globe[3], 0.03, 5 - globe[2], BRASS, M.Metal))
			light(ball(side * globe[1], globe[2], globe[3], 0.7, hex("fff0c8"), M.Neon))
		end
		glow(side * 7, 2.4, 3, hex("ffe6c0"), 0.25, 12)
	end
	glow(0, 2.6, -1, hex("fff4e2"), 0.35, 16.8)
end

return function(): Part
	walls()
	pit()
	furniture()
	return Kit.boards(ORANGE)
end
