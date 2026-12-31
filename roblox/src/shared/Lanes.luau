-- Speed lanes (Gunmetal): floor strips that switch on and off on a timer and push whoever stands on them. With no time off
-- (Whirligig Works' conveyor) they never stop, and their arrows ride along (client Factory.luau).
-- Each lane is a thin anchored part with a velocity, which is how Roblox conveyors work, so players, bots and loose
-- parts are all carried without any code of their own. Runs on the server; the parts replicate.
local T = require(script.Parent.Tuning)
local S = T.S

local Lanes = {}

local THICK = 0.04 * S -- low enough to walk onto without noticing
local ON, OFF = Color3.fromRGB(255, 194, 26), Color3.fromRGB(58, 52, 34)

local function strip(parent: Instance, size: Vector3, cf: CFrame, name: string?): BasePart
	local p = Instance.new("Part")
	p.Name = name or "LaneMark"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Size = size
	p.CFrame = cf
	p.Parent = parent
	return p
end

-- Builds the lanes from map.lanes (metres) into root/Lanes and starts their timer. Does nothing on a map without them.
function Lanes.build(map, root: Instance)
	local data = map.lanes
	if not data then
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = "Lanes"
	folder.Parent = root
	folder:SetAttribute("Rolls", data.off <= 0 or nil)
	local belts, marks = {}, {}
	for k, l in data.list do
		local dir = Vector3.new(l.dir[1], 0, l.dir[2])
		local x0, z0, x1, z1 = l.box[1], l.box[2], l.box[3], l.box[4]
		local size = Vector3.new(x1 - x0, 0, z1 - z0) * S
		local length = math.abs(size:Dot(dir))
		local width = size.X + size.Z - length
		-- the belt's own axes: -Z is the way it pushes
		local top = Vector3.new((x0 + x1) / 2, l.y, (z0 + z1) / 2) * S
		local cf = CFrame.lookAt(top, top + dir)

		local belt = Instance.new("Part")
		belt.Name = "Lane"
		belt.Anchored = true
		belt.Transparency = 1
		belt.CanQuery = false -- the floor under it already stops shots
		belt.CanTouch = false
		belt.CastShadow = false
		belt.Size = Vector3.new(width, THICK, length)
		belt.CFrame = cf * CFrame.new(0, THICK / 2, 0)
		belt:SetAttribute("Belt", k)
		belt:SetAttribute("Speed", data.speed * T.walkSpeed)
		belt.Parent = folder
		table.insert(belts, { part = belt, push = dir * data.speed * T.walkSpeed })

		local y = THICK + 0.03
		for _, side in { -1, 1 } do
			table.insert(marks, strip(folder, Vector3.new(0.12 * S, 0.06, length), cf * CFrame.new(side * (width / 2 - 0.1 * S), y, 0)))
		end
		-- arrows down the middle, pointing the way it pushes
		local gap, arm = 2 * S, 0.8 * S
		local n = math.floor(length / gap)
		for i = 1, n do
			local at = cf * CFrame.new(0, y, (i - (n + 1) / 2) * gap)
			for _, side in { -1, 1 } do
				local turn = CFrame.Angles(0, side * math.rad(45), 0)
				local arrow = strip(folder, Vector3.new(0.14 * S, 0.06, arm), at * turn * CFrame.new(0, 0, arm / 2), "LaneArrow")
				arrow:SetAttribute("Belt", k)
				table.insert(marks, arrow)
			end
		end
	end

	local function set(on: boolean)
		folder:SetAttribute("On", on)
		for _, b in belts do
			b.part.AssemblyLinearVelocity = if on then b.push else Vector3.zero
		end
		for _, m in marks do
			m.Color = if on then ON else OFF
			m.Material = if on then Enum.Material.Neon else Enum.Material.SmoothPlastic
		end
	end
	set(true)
	if data.off <= 0 then
		return
	end
	task.spawn(function()
		local on = true
		while true do
			task.wait(if on then data.on else data.off)
			if not folder:IsDescendantOf(workspace) then
				return
			end
			on = not on
			set(on)
		end
	end)
end

return Lanes
