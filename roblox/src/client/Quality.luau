-- How much this device can draw. Effects ask before they add extras, so weak phones keep their frame rate.
local Quality = {}

local level = 1
local frame = 1 / 60 -- seconds a frame takes, averaged over a second or so
local since = 0

-- 1 for everything, 0.5 for half as many sparks and bodies, 0.25 for the bare minimum.
function Quality.level(): number
	return level
end

-- Every frame. Drops quickly when frames get slow, and comes back only after a good while, so it doesn't flicker.
function Quality.step(dt: number)
	frame += (math.min(dt, 0.2) - frame) * math.min(1, dt)
	since += dt
	local fits = if frame > 1 / 28 then 0.25 elseif frame > 1 / 42 then 0.5 else 1
	if fits < level and since > 2 or fits > level and since > 15 then
		level = if fits < level then fits else level * 2
		since = 0
	end
end

return Quality
