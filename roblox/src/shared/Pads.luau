-- Jump pads: straight up, then a drift onto the catwalk or platform once clear of its edge. Step off and on again to
-- ride again. The same code flies players (on their own machine) and bots (on the server).
local Float = require(script.Parent.Float)
local T = require(script.Parent.Tuning)
local S = T.S

local Pads = {}

export type Pad = { pos: Vector3, push: Vector3?, rise: number?, lift: boolean }

-- Reads the pads from the built map (workspace.ShocklineMap).
function Pads.list(root: Instance): { Pad }
	local pads = {}
	for _, m in root:WaitForChild("Markers"):GetChildren() do
		local kind = m:GetAttribute("Kind")
		if kind == "JumpPad" or kind == "Lift" then
			table.insert(pads, { pos = m.Position, push = m:GetAttribute("Push"), rise = m:GetAttribute("Rise"), lift = kind == "Lift" })
		end
	end
	return pads
end

-- How fast a pad throws you up. One with a Rise throws 1.2 m higher than the platform it serves.
function Pads.speed(pad: Pad): number
	if pad.rise then
		return math.sqrt(2 * T.gravity * Float.weight(pad.pos) * (pad.rise + 1.2 * S))
	end
	return T.padUp * Float.padScale(pad.pos) * (if pad.lift then 12.2 / 11.2 else 1)
end

-- Landing against the edge of a ledge, Roblox lifts a body onto it so hard (60 studs/s) that it flies off the top. Limits
-- that lift. Call every frame while alive; jumps, pads and blasts are in other states, so it leaves them alone.
function Pads.steady(hum: Humanoid, hrp: BasePart)
	local state = hum:GetState()
	if state == Enum.HumanoidStateType.Landed or state == Enum.HumanoidStateType.Running then
		local v = hrp.AssemblyLinearVelocity
		if v.Y > T.stepUp then
			hrp.AssemblyLinearVelocity = Vector3.new(v.X, T.stepUp, v.Z)
		end
	end
end

-- One flier's pad state. Call step every frame while alive, reset on a new life.
-- hold: stay over the pad's middle on the way up on every pad (bots, which would steer into the edge above), instead of
-- only on the high ones.
function Pads.rider(pads: { Pad }, hold: boolean?)
	local rider = {}
	local last, over, drift, clearY = nil, nil, nil, nil
	local rising = false -- on the way up from a pad. FloorMaterial still names the floor until you are well clear of it

	function rider.reset()
		last, over, drift, clearY = nil, nil, nil, nil
		rising = false
	end

	function rider.step(hum: Humanoid, hrp: BasePart)
		local feet = hrp.Position - Vector3.new(0, hum.HipHeight + hrp.Size.Y / 2, 0)
		local v = hrp.AssemblyLinearVelocity
		rising = rising and v.Y > 1
		if not rising and hum.FloorMaterial ~= Enum.Material.Air then
			local here: Pad? = nil
			for _, p in pads do
				local off = feet - p.pos
				if Vector2.new(off.X, off.Z).Magnitude < T.padRadius and math.abs(off.Y) < 1.5 then
					here = p
					break
				end
			end
			if here and here ~= last then
				hrp.AssemblyLinearVelocity = Vector3.new(0, Pads.speed(here), 0)
				hum:ChangeState(Enum.HumanoidStateType.Freefall)
				rising = true
				over = if here.push and (here.rise or hold) then here.pos else nil
				drift = if here.push then here.push * T.padDrift * Float.padScale(here.pos) else nil
				clearY = if here.push then here.pos.Y + (here.rise or T.padRise) else nil
			elseif not here then
				over, drift, clearY = nil, nil, nil
			end
			last = here
		elseif clearY then
			if feet.Y > clearY then
				hrp.AssemblyLinearVelocity = Vector3.new(drift.X, v.Y, drift.Z)
				over, clearY = nil, nil
			elseif over then
				-- a high pad goes up between a bridge and a platform: off its middle, you hit your head
				hrp.AssemblyLinearVelocity = Vector3.new((over.X - feet.X) * 8, v.Y, (over.Z - feet.Z) * 8)
			end
		elseif drift then
			-- the Humanoid brakes in the air when no key is held; keep drifting unless the player steers
			if hum.MoveDirection.Magnitude > 0.1 then
				drift = nil
			else
				hrp.AssemblyLinearVelocity = Vector3.new(drift.X, v.Y, drift.Z)
			end
		end
	end

	return rider
end

-- A way from `a` to `b` for Roblox's pathfinding. It only sees a link whose ends sit on parts that bodies can stand on: with ends
-- on unsolid parts it silently leaves the link out. So each end is an attachment on the floor there.
local function link(root: Instance, a: Vector3, b: Vector3, label: string, bothWays: boolean, params: RaycastParams)
	local ends = {}
	for i, at in { a, b } do
		local hit = workspace:Raycast(at + Vector3.new(0, 0.5 * S, 0), Vector3.new(0, -1 * S, 0), params)
		if not hit then
			warn(`[Shockline] The {label} link at {at} has no floor, so bots won't use it.`)
			return
		end
		local att = Instance.new("Attachment")
		att.Name = label .. i
		att.Position = hit.Instance.CFrame:PointToObjectSpace(hit.Position)
		att.Parent = hit.Instance
		ends[i] = att
	end
	local l = Instance.new("PathfindingLink")
	l.Attachment0, l.Attachment1 = ends[1], ends[2]
	l.Label = label
	l.IsBidirectional = bothWays
	l.Parent = root
end

-- Tells Roblox's pathfinding about pad rides, and about the map's own hops (map.hops: gaps worth jumping, in metres).
-- Without these, a bot that drops into Gunmetal's shaft can never leave it. Hop waypoints carry the label "Hop".
function Pads.addLinks(map, root: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "PathLinks"
	folder.Parent = root
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { root:WaitForChild("Collision") }
	for _, p in Pads.list(root) do
		if p.push then
			-- as far as it can carry you, or nearer in on a narrow balcony that this would miss
			local rise = p.rise or T.padRise
			local hit
			for _, reach in { 2.9, 2.1 } do
				local top = p.pos + p.push * reach * S + Vector3.new(0, rise + 1 * S, 0)
				local found = workspace:Raycast(top, Vector3.new(0, -3 * S, 0), params)
				if found and (not hit or found.Position.Y > hit.Position.Y + 1 * S) then
					hit = found
				end
			end
			if hit and hit.Position.Y > p.pos.Y + 1 * S then
				link(folder, p.pos, hit.Position, "Pad", false, params)
			else
				warn(`[Shockline] The jump pad at {p.pos} lands on nothing.`)
			end
		end
	end
	for _, h in map.hops or {} do
		link(folder, Vector3.new(h[1], h[2], h[3]) * S, Vector3.new(h[4], h[5], h[6]) * S, "Hop", true, params)
	end
end

return Pads
