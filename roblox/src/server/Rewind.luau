-- Where everyone was over the last second. A player shoots at what their own screen shows, which is a little in the past,
-- so a hit is checked against every place the victim has just been. That is fair to slow connections, and still catches
-- hits that were never on the body (enlarged hitboxes, silent aim).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Hitbox = require(Shared.Characters.Hitbox)
local Units = require(script.Parent.Units)
local F = T.FairPlay

local Rewind = {}

type Track = { char: Model, times: { number }, poses: { CFrame } } -- oldest first
local tracks: { [any]: Track } = {}

local function rootOf(u): BasePart?
	local c = u.Character
	return c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
end

-- Every frame.
function Rewind.step(now: number)
	for u in tracks do
		if not Units.state[u] then
			tracks[u] = nil
		end
	end
	for u, st in Units.state do
		local root = st.alive and rootOf(u)
		if not root then
			tracks[u] = nil
			continue
		end
		local t = tracks[u]
		if not t or t.char ~= u.Character then
			t = { char = u.Character, times = {}, poses = {} }
			tracks[u] = t
		end
		local n = #t.times
		if n == 0 or now - t.times[n] >= F.sampleEvery then
			table.insert(t.times, now)
			table.insert(t.poses, root.CFrame)
			while now - t.times[1] > F.rewind do
				table.remove(t.times, 1)
				table.remove(t.poses, 1)
			end
		end
	end
end

-- Runs `test` on where a unit is now, then on where it was, newest first, until one passes.
local function ever(u, test: (CFrame) -> boolean): boolean
	local root = rootOf(u)
	if root and test(root.CFrame) then
		return true
	end
	local t = tracks[u]
	if t and t.char == u.Character then
		for i = #t.poses, 1, -1 do
			if test(t.poses[i]) then
				return true
			end
		end
	end
	return false
end

-- Could `at` have been on this hitbox part (Characters/Hitbox.luau) in the last second, give or take `slack` studs?
function Rewind.onBody(u, part: BasePart, at: Vector3, slack: number): boolean
	local weld = part:FindFirstChildOfClass("Weld")
	if not weld then
		return false
	end
	local reach = part.Size / 2 + Vector3.one * slack
	return ever(u, function(pose)
		local off = (pose * weld.C0):PointToObjectSpace(at)
		-- written so that a NaN fails
		return math.abs(off.X) <= reach.X and math.abs(off.Y) <= reach.Y and math.abs(off.Z) <= reach.Z
	end)
end

-- Could this player's eyes have been at `origin`? Their own screen is a little ahead of the server, so a fast mover gets
-- more room.
function Rewind.nearEyes(p: Player, origin: Vector3): boolean
	local root = rootOf(p)
	local char = p.Character
	if not root or not char or not char:FindFirstChildOfClass("Humanoid") then
		return false
	end
	local reach = F.eyeSlack
	local t = tracks[p]
	if t and t.char == char and #t.times >= 4 then
		local n = #t.times
		local speed = (t.poses[n].Position - t.poses[n - 3].Position).Magnitude / (t.times[n] - t.times[n - 3])
		reach += math.min(speed, 80) * F.eyeLead
	end
	local up = Vector3.new(0, Hitbox.HEAD - Hitbox.rootHeight(char), 0)
	return ever(p, function(pose)
		return (pose.Position + up - origin).Magnitude <= reach
	end)
end

-- Did this player's body face `dir` at any time since `since`? The body turns with the camera in first person. Looking
-- nearly straight up or down says nothing about facing, and counts as yes.
function Rewind.faced(p: Player, dir: Vector3, since: number): boolean
	local t = tracks[p]
	local flat = Vector3.new(dir.X, 0, dir.Z)
	if not t or t.char ~= p.Character or flat.Magnitude < 0.4 then
		return true
	end
	local want = flat.Unit
	for i = #t.poses, 1, -1 do
		local look = t.poses[i].LookVector
		local face = Vector3.new(look.X, 0, look.Z)
		if face.Magnitude < 0.1 or face.Unit:Dot(want) >= F.facing then
			return true
		end
		if t.times[i] < since then
			break
		end
	end
	return false
end

return Rewind
