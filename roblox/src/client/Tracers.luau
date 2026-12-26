-- Tracers: a quick bright line from a muzzle to where the shot landed.
local Tracers = {}

function Tracers.show(from: Vector3, to: Vector3, color: Color3)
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
	p.Size = Vector3.new(0.05, 0.05, len)
	p.CFrame = CFrame.lookAt((from + to) / 2, to)
	p.Parent = workspace
	task.spawn(function()
		for i = 1, 6 do
			p.Transparency = i / 6
			task.wait(1 / 60)
		end
		p:Destroy()
	end)
end

return Tracers
