-- How much this device can draw. Effects ask before they add extras, so weak phones keep their frame rate.
local Quality = {}

local BACK = 15 -- seconds of good frames before the extras come back
local BACK_MOST = 240

local level = 1
local frame = 1 / 60 -- seconds a frame takes, averaged over a second or so
local since = 0
local patience = BACK
local raised = false -- the last change was for the better

-- 1 for everything, 0.5 for half as many sparks and bodies, 0.25 for the bare minimum.
function Quality.level(): number
	return level
end

local function set(to: number)
	raised = to > level
	level, since = to, 0
	-- the glow round bright things is redrawn over the whole screen, so it goes at the bare minimum
	local bloom = game:GetService("Lighting"):FindFirstChild("ShocklineBloom")
	if bloom then
		(bloom :: BloomEffect).Enabled = level > 0.25
	end
end

-- Phones and tablets start at half, so the first fight isn't the one that finds out they are slow.
function Quality.start(device: string)
	if device == "phone" or device == "tablet" then
		set(0.5)
	end
end

-- Every frame. Drops quickly when frames get slow, and comes back only after a good while. If coming back was too much,
-- it waits twice as long before the next try, so a phone on the edge doesn't go back and forth all match.
function Quality.step(dt: number)
	frame += (math.min(dt, 0.2) - frame) * math.min(1, dt)
	since += dt
	local fits = if frame > 1 / 28 then 0.25 elseif frame > 1 / 42 then 0.5 else 1
	if fits < level and since > 2 then
		if raised and since < BACK then
			patience = math.min(BACK_MOST, patience * 2)
		end
		set(fits)
	elseif fits > level and since > patience then
		set(level * 2)
	end
end

return Quality
