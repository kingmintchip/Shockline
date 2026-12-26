-- Tracers: a quick bright line from a muzzle to where the shot landed.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local T = require(ReplicatedStorage:WaitForChild("Shockline").Tuning)
local S = T.S

local Tracers = {}

-- One shot of a weapon (its Tuning entry): the Rail burns a thick beam that lingers, and pellets show only as they leave.
function Tracers.shot(def, from: Vector3, to: Vector3)
	if def.id == "rail" then
		Tracers.show(from, to, def.tracer, 0.22, 0.35)
	elseif def.kind == "pellets" then
		local off = to - from
		Tracers.show(from, if off.Magnitude > 7 * S then from + off.Unit * 7 * S else to, def.tracer, 0.08)
	else
		Tracers.show(from, to, def.tracer)
	end
end

function Tracers.show(from: Vector3, to: Vector3, color: Color3, width: number?, seconds: number?)
	local len = (to - from).Magnitude
	if len < 0.5 then
		return
	end
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Size = Vector3.new(width or 0.05, width or 0.05, len)
	p.CFrame = CFrame.lookAt((from + to) / 2, to)
	p.Parent = workspace
	task.spawn(function()
		for i = 1, 6 do
			p.Transparency = i / 6
			task.wait((seconds or 0.1) / 6)
		end
		p:Destroy()
	end)
end

return Tracers
