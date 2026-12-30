-- Measures how smoothly the game ran on this device, once a match, for the server's statistics (server Analytics.luau).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = ReplicatedStorage:WaitForChild("Shockline"):WaitForChild("Remotes")

local Frames = {}

local LEAST = 30 -- seconds of play worth reporting
local AWAY = 1 -- a frame this long means the game was in the background, not slow

local seconds: { number } = {} -- the frame rate in each second of the match so far
local n, time = 0, 0

-- The average, and the rate it stayed above for 95% of the match.
local function report()
	table.sort(seconds)
	local sum = 0
	for _, rate in seconds do
		sum += rate
	end
	Remotes.Frames:FireServer(sum / #seconds, seconds[math.ceil(#seconds * 0.05)])
end

-- Every frame. `playing`: in the arena, while a match is on.
function Frames.step(dt: number, playing: boolean)
	if playing and dt < AWAY then
		n += 1
		time += dt
		if time >= 1 then
			table.insert(seconds, n / time)
			n, time = 0, 0
		end
		return
	end
	n, time = 0, 0
	if not playing and #seconds > 0 then
		if #seconds >= LEAST then
			report()
		end
		table.clear(seconds)
	end
end

return Frames
