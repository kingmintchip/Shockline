-- Tracers: what a shot looks like on its way from the muzzle to where it landed. A quick bright line for most guns, a
-- jagged bolt for the Arc Repeater and a steady beam for the Chill Ray.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local T = require(ReplicatedStorage:WaitForChild("Shockline").Tuning)
local S = T.S

local Tracers = {}

local WHITE = Color3.new(1, 1, 1)
local AWAY = CFrame.new(0, -500, 0)
local SPARE = 60 -- how many unused lines to keep: the fast guns need a lot of them

type Line = { part: Part, start: number, time: number }
local lines: { Line } = {}
local spare: { Part } = {}

local function newPart(): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Parent = workspace
	return p
end

function Tracers.show(from: Vector3, to: Vector3, color: Color3, width: number?, seconds: number?)
	local len = (to - from).Magnitude
	if len < 0.05 then
		return
	end
	local p = table.remove(spare) or newPart()
	p.Color = color
	p.Transparency = 0
	p.Size = Vector3.new(width or 0.05, width or 0.05, len)
	p.CFrame = CFrame.lookAt((from + to) / 2, to)
	table.insert(lines, { part = p, start = os.clock(), time = seconds or 0.1 })
end

-- A crooked bolt, different every time (lightning in src/game.js).
local function lightning(from: Vector3, to: Vector3, color: Color3)
	local len = (to - from).Magnitude
	local n = math.clamp(math.floor(len / (2 * S)), 3, 7)
	local wobble = 0.12 * S + len * 0.004
	local last = from
	for i = 1, n do
		local at = from:Lerp(to, i / n)
		if i < n then
			at += Vector3.new(math.random() * 2 - 1, math.random() * 2 - 1, math.random() * 2 - 1) * wobble
		end
		Tracers.show(last, at, if i % 3 == 0 then WHITE else color, 0.09, 0.07)
		last = at
	end
end

-- One shot of a weapon (its Tuning entry). The Rail burns a thick beam that lingers, and pellets show only as they leave.
function Tracers.shot(def, from: Vector3, to: Vector3)
	if (to - from).Magnitude < 0.5 then
		return
	elseif def.id == "rail" then
		Tracers.show(from, to, def.tracer, 0.22, 0.35)
	elseif def.id == "marksman" then
		Tracers.show(from, to, def.tracer, 0.09, 0.2)
	elseif def.id == "arc" then
		lightning(from, to, def.tracer)
	elseif def.chill then -- each piece lasts until the next, so it looks like one beam
		Tracers.show(from, to, def.tracer, 0.2, 0.14)
		Tracers.show(from, to, WHITE, 0.07, 0.14)
	elseif def.kind == "pellets" then
		local off = to - from
		Tracers.show(from, if off.Magnitude > 7 * S then from + off.Unit * 7 * S else to, def.tracer, 0.08)
	else
		Tracers.show(from, to, def.tracer)
	end
end

-- Every frame: they fade out.
function Tracers.step(now: number)
	for i = #lines, 1, -1 do
		local l = lines[i]
		local t = (now - l.start) / l.time
		if t < 1 then
			l.part.Transparency = math.max(0, t)
			continue
		end
		lines[i] = lines[#lines]
		lines[#lines] = nil
		if #spare < SPARE then
			l.part.CFrame = AWAY
			table.insert(spare, l.part)
		else
			l.part:Destroy()
		end
	end
end

return Tracers
