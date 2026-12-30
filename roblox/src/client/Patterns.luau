-- Puts a skin on a gun: its colours, and the raised pattern from ReplicatedStorage.ShocklineSkins (shared/Weapons/Guns.luau).
-- The colours of a moving pattern (Cosmetics.luau, `cycle`) run along the gun from back to front.
--   Patterns.wear(gun, "carbine_confetti", trimPaints)    nil for the standard look; call it again to change
--   Patterns.step(now)                                    every frame, for the moving ones
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local Cosmetics = require(Shared.Cosmetics)
local Guns = require(Shared.Weapons.Guns)

local Patterns = {}

local BEAT = 0.6 -- seconds each colour stays
local BLEND = 0.35 -- how much of that it takes to turn into the next

type Moving = { cycle: { Cosmetics.Paint }, parts: { { part: BasePart, group: number } }, still: number? }
local moving: { [Model]: Moving } = {}

export type Piece = { part: BasePart, at: CFrame } -- `at`: where it sits from the gun's grip

local function rgb(p: Cosmetics.Paint): Color3
	return Color3.fromRGB(p.color[1], p.color[2], p.color[3])
end

-- Dresses a gun and returns the parts it added. `trim`: colours for the sleeves, in first person.
function Patterns.wear(gun: Model, id: string?, trim: any): { Piece }
	Guns.wear(gun, Cosmetics.paints(id), trim)
	moving[gun] = nil
	for _, d in gun:GetChildren() do
		if d:GetAttribute("Group") then
			d:Destroy()
		end
	end
	local item = if id then Cosmetics.items[id] else nil
	local folder = ReplicatedStorage:FindFirstChild("ShocklineSkins")
	local src = id and folder and folder:FindFirstChild(id)
	local grip = gun.PrimaryPart
	local added: { Piece } = {}
	if not item or not src or not grip or grip.Name ~= "Grip" then
		return added
	end
	local scale = gun:GetScale()
	local m: Moving = { cycle = item.cycle or {}, parts = {} }
	for _, d in src:GetChildren() do
		local p = d:Clone() :: BasePart
		local at = CFrame.new(p.CFrame.Position * scale) * p.CFrame.Rotation
		local group = p:GetAttribute("Group") :: string
		local n = string.byte(group) - 65
		p.Size *= scale
		p.CFrame = grip.CFrame * at
		local paint = if item.cycle then item.cycle[n % #item.cycle + 1] else (item.pattern :: any)[group]
		Guns.coat(p, paint)
		if grip.Anchored then
			p.Anchored = true
		else
			local w = Instance.new("Weld")
			w.Part0, w.Part1, w.C0 = grip, p, at
			w.Parent = p
			p.Anchored = false
		end
		p.Parent = gun
		table.insert(added, { part = p, at = at })
		table.insert(m.parts, { part = p, group = n })
	end
	if item.cycle then
		moving[gun] = m
	end
	return added
end

function Patterns.step(now: number)
	local beat = now // BEAT
	local t = (now / BEAT - beat - (1 - BLEND)) / BLEND
	for gun, m in moving do
		if not gun.Parent then
			moving[gun] = nil
		elseif t > 0 or m.still ~= beat then -- between two blends nothing changes
			m.still = if t > 0 then nil else beat
			local n = #m.cycle
			for _, p in m.parts do
				local from, to = m.cycle[(p.group - beat) % n + 1], m.cycle[(p.group - beat - 1) % n + 1]
				p.part.Color = rgb(from):Lerp(rgb(to), math.clamp(t, 0, 1))
			end
		end
	end
end

return Patterns
