-- Who an Ion Cleaver slash will go for: the nearest foe in reach, close to the crosshair and in sight (bladeTarget in
-- src/game.js). The client uses it for the red crosshair and the bots for their swings.
local T = require(script.Parent.Tuning)
local Hitbox = require(script.Parent.Characters.Hitbox)

local CHEST = 1.08 * T.S -- height of the point it aims at, above the feet

-- foes: characters that may be hit. params: the map.
return function(eye: Vector3, aim: Vector3, foes: { Model }, params: RaycastParams): (Model?, number)
	local def = T.Weapons.blade
	local best: Model?, bestD = nil, def.lungeRange
	for _, char in foes do
		local root = char:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root and char:FindFirstChildOfClass("Humanoid") then
			local chest = root.CFrame.Position + Vector3.new(0, CHEST - Hitbox.rootHeight(char), 0)
			local off = chest - eye
			local d = off.Magnitude
			local cone = def.lockCone - (if d < def.hitRange then 0.15 else 0)
			if d < bestD and d > 0.01 and off.Unit:Dot(aim) >= cone and not workspace:Raycast(eye, off, params) then
				best, bestD = char, d
			end
		end
	end
	return best, bestD
end
