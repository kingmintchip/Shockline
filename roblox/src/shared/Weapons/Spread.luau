-- Random spread, for players (client) and bots (server).
local Spread = {}

-- A direction inside a cone of `spread` radians round `aim`, denser in the middle.
function Spread.cone(aim: Vector3, spread: number): Vector3
	local turn = math.random() * math.pi * 2
	local r = math.sqrt(math.random()) * spread
	return (CFrame.lookAt(Vector3.zero, aim) * CFrame.Angles(math.sin(turn) * r, math.cos(turn) * r, 0)).LookVector
end

return Spread
