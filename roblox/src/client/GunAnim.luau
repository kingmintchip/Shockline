-- How the gun in your hands moves when you reload or melee. Only shapes and timing: ViewModel.luau plays them.
-- A track is a list of keys: { time 0..1, right, up, back (metres), pitch, yaw, roll (degrees) }, offsets from rest.
-- Positive pitch lifts the muzzle, positive yaw swings it left, positive roll tips the top of the gun left.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local T = require(ReplicatedStorage:WaitForChild("Shockline").Tuning)
local S = T.S

export type Key = { number }
export type Pose = { [string]: CFrame } -- "Gun" moves everything; HandL, Mag, RingMag and Slide move on the gun

local GunAnim = {}

GunAnim.meleeTime = 0.5

-- Reloads stretch to the weapon's reload time, so the magazine is home just before the gun can fire again.
local RELOAD: { [string]: { [string]: { Key } } } = {
	carbine = {
		-- tip the gun over to show the magazine, jolt as the new one seats, settle
		Gun = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.14, -0.07, 0.06, -0.06, 16, 10, -32 }, { 0.24, -0.07, 0.05, -0.06, 14, 10, -34 },
			{ 0.29, -0.07, 0.07, -0.05, 18, 10, -32 }, { 0.62, -0.08, 0.06, -0.06, 17, 12, -34 },
			{ 0.67, -0.08, 0.10, -0.05, 22, 12, -30 }, { 0.75, -0.06, 0.05, -0.05, 14, 8, -24 }, { 0.95, 0, 0, 0, 0, 0, 0 },
		},
		-- foregrip to magazine, down with the empty one, up with a full one, back to the foregrip
		HandL = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.18, 0, -0.115, 0.215, 0, 0, 0 }, { 0.24, 0, -0.115, 0.215, 0, 0, 0 },
			{ 0.40, -0.10, -0.55, 0.32, -20, 0, 0 }, { 0.46, -0.10, -0.55, 0.32, -20, 0, 0 },
			{ 0.60, 0, -0.165, 0.225, 0, 0, 0 }, { 0.67, 0, -0.115, 0.215, 0, 0, 0 }, { 0.73, 0, -0.115, 0.215, 0, 0, 0 },
			{ 0.88, 0, 0, 0, 0, 0, 0 },
		},
		Mag = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.24, 0, 0, 0, 0, 0, 0 }, { 0.40, -0.10, -0.435, 0.105, -20, 0, 0 },
			{ 0.46, -0.10, -0.435, 0.105, -20, 0, 0 }, { 0.60, 0, -0.05, 0.01, 0, 0, 0 }, { 0.67, 0, 0, 0, 0, 0, 0 },
		},
	},
	pistol = {
		Gun = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.14, -0.08, 0.07, -0.04, 18, 14, -26 }, { 0.22, -0.08, 0.06, -0.04, 15, 14, -28 },
			{ 0.27, -0.08, 0.08, -0.04, 20, 14, -26 }, { 0.50, -0.08, 0.07, -0.04, 18, 14, -26 },
			{ 0.55, -0.08, 0.11, -0.04, 24, 14, -22 }, { 0.68, -0.09, 0.05, -0.06, 6, 16, 8 },
			{ 0.76, -0.09, 0.05, -0.02, 10, 16, 8 }, { 0.80, -0.09, 0.05, -0.08, 3, 14, 6 }, { 0.96, 0, 0, 0, 0, 0, 0 },
		},
		-- off the grip to the ring magazine, swap it, then rack the slide
		HandL = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.16, -0.01, -0.02, -0.12, 0, 0, 0 }, { 0.22, -0.01, -0.02, -0.12, 0, 0, 0 },
			{ 0.34, -0.10, -0.42, 0.02, -20, 0, 0 }, { 0.38, -0.10, -0.42, 0.02, -20, 0, 0 },
			{ 0.50, -0.01, -0.07, -0.12, 0, 0, 0 }, { 0.55, -0.01, -0.02, -0.12, 0, 0, 0 }, { 0.59, -0.01, -0.02, -0.12, 0, 0, 0 },
			{ 0.69, -0.01, 0.125, -0.03, 0, 0, 0 }, { 0.76, -0.01, 0.125, 0.025, 0, 0, 0 }, { 0.82, -0.05, 0.10, 0.05, 0, 0, 0 },
			{ 0.95, 0, 0, 0, 0, 0, 0 },
		},
		RingMag = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.22, 0, 0, 0, 0, 0, 0 }, { 0.34, -0.09, -0.40, 0.14, -20, 0, 0 },
			{ 0.38, -0.09, -0.40, 0.14, -20, 0, 0 }, { 0.50, 0, -0.05, 0, 0, 0, 0 }, { 0.55, 0, 0, 0, 0, 0, 0 },
		},
		Slide = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.69, 0, 0, 0, 0, 0, 0 }, { 0.76, 0, 0, 0.055, 0, 0, 0 }, { 0.78, 0, 0, 0, 0, 0, 0 },
		},
	},
}

-- The hit lands on the server as you press, so both strikes connect early and spend their time coming back.
local MELEE: { [string]: { [string]: { Key } } } = {
	carbine = { -- swing the whole gun across and into them
		Gun = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.10, 0.05, 0.05, 0.06, 12, -22, -14 }, { 0.30, -0.26, 0.12, -0.10, 4, 58, 26 },
			{ 0.42, -0.30, 0.10, -0.12, 0, 64, 28 }, { 0.70, -0.10, -0.06, -0.04, -6, 24, 10 }, { 1, 0, 0, 0, 0, 0, 0 },
		},
	},
	pistol = { -- one-handed whip with the grip
		Gun = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.10, 0.05, 0.10, 0.08, 38, -18, -12 }, { 0.30, -0.22, 0.15, -0.14, 14, 40, 38 },
			{ 0.42, -0.26, 0.10, -0.16, 2, 46, 42 }, { 0.70, -0.10, -0.07, -0.06, -8, 18, 14 }, { 1, 0, 0, 0, 0, 0, 0 },
		},
		HandL = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.20, -0.10, -0.55, 0.15, 0, 0, 0 }, { 0.70, -0.10, -0.55, 0.15, 0, 0, 0 }, { 1, 0, 0, 0, 0, 0, 0 },
		},
	},
}

local function sample(track: { Key }, t: number): CFrame
	local a, b = track[1], track[#track]
	for i = 2, #track do
		if t < track[i][1] then
			a, b = track[i - 1], track[i]
			break
		end
		a = track[i]
	end
	local span = b[1] - a[1]
	local k = if span > 0 then math.clamp((t - a[1]) / span, 0, 1) else 1
	k = k * k * (3 - 2 * k)
	local v = {}
	for i = 2, 7 do
		v[i] = a[i] + (b[i] - a[i]) * k
	end
	return CFrame.new(v[2] * S, v[3] * S, v[4] * S) * CFrame.Angles(math.rad(v[5]), math.rad(v[6]), math.rad(v[7]))
end

local function poseOf(tracks: { [string]: { Key } }, t: number): Pose
	local pose: Pose = {}
	for name, track in tracks do
		pose[name] = sample(track, t)
	end
	return pose
end

-- t runs from 0 to 1 over the whole move. Unknown guns use the Carbine's.
function GunAnim.reload(id: string, t: number): Pose
	return poseOf(RELOAD[id] or RELOAD.carbine, t)
end

function GunAnim.melee(id: string, t: number): Pose
	return poseOf(MELEE[id] or MELEE.carbine, t)
end

return GunAnim
