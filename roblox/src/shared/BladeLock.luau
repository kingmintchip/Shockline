-- Who an Ion Cleaver slash or a melee strike will go for: the nearest foe in reach, close to the crosshair and in sight
-- (bladeTarget and meleeStrike in src/game.js). The client uses it for the red crosshair and to pick who to lunge at, and
-- the bots for their swings.
local T = require(script.Parent.Tuning)
local Hitbox = require(script.Parent.Characters.Hitbox)

local CHEST = 1.08 * T.S -- height of the point it aims at, above the feet

-- foes: characters that may be hit. params: the map. rule: Party.melee() for a melee strike; the Cleaver's if left out.
return function(eye: Vector3, aim: Vector3, foes: { Model }, params: RaycastParams, rule: any?): (Model?, number)
	local def = rule or T.Weapons.blade
	local best: Model?, bestD = nil, def.lungeRange
	for _, char in foes do
		local root = char:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root and char:FindFirstChildOfClass("Humanoid") then
			local chest = root.CFrame.Position + Vector3.new(0, CHEST - Hitbox.rootHeight(char), 0)
			local off = chest - eye
			local d = off.Magnitude
			local cone = if d < def.nearRange then def.nearCone else def.lockCone
			if d < bestD and d > 0.01 and off.Unit:Dot(aim) >= cone and not workspace:Raycast(eye, off, params) then
				best, bestD = char, d
			end
		end
	end
	return best, bestD
end
