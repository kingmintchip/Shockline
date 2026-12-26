-- How the gun in your hands moves when you reload, melee, slash, throw or pump. Only shapes and timing: ViewModel.luau
-- plays them.
-- A track is a list of keys: { time 0..1, right, up, back (metres), pitch, yaw, roll (degrees) }, offsets from rest.
-- Positive pitch lifts the muzzle, positive yaw swings it left, positive roll tips the top of the gun left.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local T = require(ReplicatedStorage:WaitForChild("Shockline").Tuning)
local S = T.S

export type Key = { number }
export type Pose = { [string]: CFrame } -- "Gun" moves everything; HandL, Mag, Cell, Round and the rest move on the gun

local GunAnim = {}

GunAnim.meleeTime = 0.5
GunAnim.meleeCock = 0.1 -- how far into a strike the gun is drawn back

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
	rail = {
		-- tip it over, draw the spent cell, slap in a full one, settle
		Gun = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.12, -0.06, 0.06, -0.02, 14, 12, -34 }, { 0.22, -0.06, 0.05, -0.02, 12, 12, -36 },
			{ 0.27, -0.06, 0.08, -0.01, 17, 12, -34 }, { 0.62, -0.07, 0.06, -0.02, 15, 14, -36 },
			{ 0.67, -0.07, 0.11, -0.01, 21, 14, -31 }, { 0.76, -0.05, 0.05, -0.01, 12, 8, -22 }, { 0.95, 0, 0, 0, 0, 0, 0 },
		},
		HandL = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.16, 0, -0.12, 0.25, 0, 0, 0 }, { 0.22, 0, -0.12, 0.25, 0, 0, 0 },
			{ 0.38, -0.12, -0.56, 0.34, -20, 0, 0 }, { 0.45, -0.12, -0.56, 0.34, -20, 0, 0 },
			{ 0.60, 0, -0.18, 0.26, 0, 0, 0 }, { 0.67, 0, -0.12, 0.25, 0, 0, 0 }, { 0.73, 0, -0.12, 0.25, 0, 0, 0 },
			{ 0.88, 0, 0, 0, 0, 0, 0 },
		},
		Cell = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.22, 0, 0, 0, 0, 0, 0 }, { 0.38, -0.12, -0.44, 0.09, -20, 0, 0 },
			{ 0.45, -0.12, -0.44, 0.09, -20, 0, 0 }, { 0.60, 0, -0.06, 0.01, 0, 0, 0 }, { 0.67, 0, 0, 0, 0, 0, 0 },
		},
	},
	scatter = {
		-- roll it to show the loading port, push three handfuls of shells home, then rack the pump
		Gun = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.12, -0.05, 0.05, 0.02, 14, 8, -42 }, { 0.26, -0.05, 0.05, 0.02, 14, 8, -42 },
			{ 0.29, -0.05, 0.075, 0.02, 17, 8, -40 }, { 0.33, -0.05, 0.05, 0.02, 14, 8, -42 }, { 0.46, -0.05, 0.05, 0.02, 14, 8, -42 },
			{ 0.49, -0.05, 0.075, 0.02, 17, 8, -40 }, { 0.53, -0.05, 0.05, 0.02, 14, 8, -42 }, { 0.66, -0.05, 0.05, 0.02, 14, 8, -42 },
			{ 0.69, -0.05, 0.075, 0.02, 17, 8, -40 }, { 0.80, -0.02, 0.02, 0, 8, 4, 10 }, { 0.86, -0.02, 0, 0.05, 11, 5, 16 },
			{ 0.91, -0.02, 0, 0, 5, 4, 10 }, { 1, 0, 0, 0, 0, 0, 0 },
		},
		HandL = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.16, -0.12, -0.42, 0.28, -20, 0, 0 }, { 0.26, 0, -0.07, 0.25, 0, 0, 0 },
			{ 0.29, 0, -0.025, 0.25, 0, 0, 0 }, { 0.38, -0.10, -0.38, 0.30, -20, 0, 0 }, { 0.46, 0, -0.07, 0.25, 0, 0, 0 },
			{ 0.49, 0, -0.025, 0.25, 0, 0, 0 }, { 0.58, -0.10, -0.38, 0.30, -20, 0, 0 }, { 0.66, 0, -0.07, 0.25, 0, 0, 0 },
			{ 0.69, 0, -0.025, 0.25, 0, 0, 0 }, { 0.79, 0, 0, 0, 0, 0, 0 }, { 0.81, 0, 0, 0, 0, 0, 0 },
			{ 0.86, 0, 0, 0.075, 0, 0, 0 }, { 0.91, 0, 0, 0, 0, 0, 0 },
		},
		Pump = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.81, 0, 0, 0, 0, 0, 0 }, { 0.86, 0, 0, 0.075, 0, 0, 0 }, { 0.91, 0, 0, 0, 0, 0, 0 },
		},
	},
	rocket = {
		-- swing the bell in front of you, feed a Comet down the front, shove it home
		Gun = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.18, -0.10, -0.04, 0.06, 24, 26, -10 }, { 0.62, -0.10, -0.04, 0.06, 23, 27, -10 },
			{ 0.70, -0.09, -0.03, 0.12, 27, 25, -9 }, { 0.78, -0.09, -0.04, 0.06, 22, 24, -8 }, { 0.96, 0, 0, 0, 0, 0, 0 },
		},
		HandL = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.20, -0.16, -0.40, 0.10, -10, 0, 0 }, { 0.32, -0.30, -0.36, -0.30, 0, 0, 0 },
			{ 0.52, -0.02, 0.10, -0.52, 0, 0, 0 }, { 0.60, 0, 0.10, -0.50, 0, 0, 0 }, { 0.70, 0, 0.10, -0.32, 0, 0, 0 },
			{ 0.76, -0.04, 0.02, -0.34, 0, 0, 0 }, { 0.90, 0, 0, 0, 0, 0, 0 },
		},
		-- a round still in the tube slides back out of sight; the next key brings the new one from below
		Round = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.16, 0, 0, 0.20, 0, 0, 0 }, { 0.30, 0, 0, 0.20, 0, 0, 0 }, { 0.3001, -0.30, -0.48, 0.05, 0, 0, 0 },
			{ 0.52, -0.02, 0, -0.20, 0, 0, 0 }, { 0.60, 0, 0, -0.18, 0, 0, 0 }, { 0.70, 0, 0, 0, 0, 0, 0 },
		},
	},
	orb = {
		-- lean the empty chamber over and press a fresh core in through its side
		Gun = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.18, -0.06, 0.03, 0.02, 10, 14, -26 }, { 0.58, -0.06, 0.03, 0.02, 10, 15, -27 },
			{ 0.68, -0.03, 0.03, 0.02, 12, 10, -18 }, { 0.76, -0.05, 0.02, 0.02, 8, 12, -20 }, { 0.95, 0, 0, 0, 0, 0, 0 },
		},
		HandL = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.22, -0.30, -0.36, 0.20, -15, 0, 0 }, { 0.32, -0.36, -0.36, 0.20, -15, 0, 0 },
			{ 0.56, -0.29, 0.06, 0.13, 0, 0, 0 }, { 0.68, -0.18, 0.08, 0.13, 0, 0, 0 }, { 0.74, -0.20, 0.06, 0.13, 0, 0, 0 },
			{ 0.92, 0, 0, 0, 0, 0, 0 },
		},
		Core = {
			{ 0, -0.24, -0.46, 0.05, 0, 0, 0 }, { 0.32, -0.24, -0.46, 0.05, 0, 0, 0 }, { 0.56, -0.16, 0, 0, 0, 0, 0 },
			{ 0.68, 0, 0, 0, 0, 0, 0 },
		},
	},
	arc = {
		-- roll it right over, rip the flat battery out of its belly, ram in a full one with a jolt, twist back
		Gun = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.13, -0.08, 0.05, -0.04, 10, 14, -48 }, { 0.20, -0.08, 0.05, -0.04, 10, 14, -50 },
			{ 0.25, -0.07, 0.08, -0.03, 15, 13, -46 }, { 0.58, -0.09, 0.05, -0.04, 11, 15, -52 },
			{ 0.63, -0.09, 0.11, -0.03, 20, 15, -46 }, { 0.72, -0.06, 0.04, -0.04, 9, 10, -30 }, { 0.93, 0, 0, 0, 0, 0, 0 },
		},
		HandL = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.15, 0, -0.145, 0.085, 0, 0, 0 }, { 0.20, 0, -0.145, 0.085, 0, 0, 0 },
			{ 0.34, -0.14, -0.52, 0.20, -20, 0, 0 }, { 0.41, -0.14, -0.52, 0.20, -20, 0, 0 },
			{ 0.56, 0, -0.205, 0.09, 0, 0, 0 }, { 0.63, 0, -0.145, 0.085, 0, 0, 0 }, { 0.70, 0, -0.145, 0.085, 0, 0, 0 },
			{ 0.86, 0, 0, 0, 0, 0, 0 },
		},
		Cell = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.20, 0, 0, 0, 0, 0, 0 }, { 0.34, -0.14, -0.375, 0.115, -20, 0, 0 },
			{ 0.41, -0.14, -0.375, 0.115, -20, 0, 0 }, { 0.56, 0, -0.06, 0.005, 0, 0, 0 }, { 0.63, 0, 0, 0, 0, 0, 0 },
		},
	},
	marksman = {
		-- slow and careful: tip it up, change the short magazine, bring it back level
		Gun = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.16, -0.06, 0.05, -0.03, 20, 8, -26 }, { 0.26, -0.06, 0.04, -0.03, 18, 8, -28 },
			{ 0.31, -0.06, 0.06, -0.02, 21, 8, -26 }, { 0.64, -0.07, 0.05, -0.03, 20, 10, -28 },
			{ 0.69, -0.07, 0.09, -0.02, 25, 10, -25 }, { 0.78, -0.05, 0.04, -0.02, 14, 6, -18 }, { 0.97, 0, 0, 0, 0, 0, 0 },
		},
		HandL = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.19, 0, -0.125, 0.09, 0, 0, 0 }, { 0.26, 0, -0.125, 0.09, 0, 0, 0 },
			{ 0.42, -0.12, -0.54, 0.22, -20, 0, 0 }, { 0.49, -0.12, -0.54, 0.22, -20, 0, 0 },
			{ 0.62, 0, -0.18, 0.10, 0, 0, 0 }, { 0.69, 0, -0.125, 0.09, 0, 0, 0 }, { 0.75, 0, -0.125, 0.09, 0, 0, 0 },
			{ 0.90, 0, 0, 0, 0, 0, 0 },
		},
		Mag = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.26, 0, 0, 0, 0, 0, 0 }, { 0.42, -0.12, -0.415, 0.13, -20, 0, 0 },
			{ 0.49, -0.12, -0.415, 0.13, -20, 0, 0 }, { 0.62, 0, -0.055, 0.01, 0, 0, 0 }, { 0.69, 0, 0, 0, 0, 0, 0 },
		},
	},
	saucer = {
		-- lift the whole drum off the top, drop it, set a full one down and thump it home
		Gun = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.16, -0.05, 0.02, -0.02, 6, 8, 8 }, { 0.26, -0.05, 0.03, -0.02, 8, 8, 9 },
			{ 0.60, -0.05, 0.02, -0.02, 6, 9, 8 }, { 0.67, -0.05, -0.05, -0.02, -2, 9, 5 }, { 0.75, -0.04, 0.02, -0.02, 5, 7, 5 },
			{ 0.95, 0, 0, 0, 0, 0, 0 },
		},
		HandL = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.17, -0.135, 0.20, 0.15, 0, 0, 0 }, { 0.21, -0.135, 0.20, 0.15, 0, 0, 0 },
			{ 0.28, -0.155, 0.27, 0.15, 0, 0, 0 }, { 0.42, -0.50, -0.30, 0.25, 0, 0, 20 }, { 0.46, -0.50, -0.30, 0.25, 0, 0, 20 },
			{ 0.60, -0.145, 0.27, 0.15, 0, 0, 0 }, { 0.67, -0.135, 0.20, 0.15, 0, 0, 0 }, { 0.73, -0.135, 0.20, 0.15, 0, 0, 0 },
			{ 0.90, 0, 0, 0, 0, 0, 0 },
		},
		Drum = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.21, 0, 0, 0, 0, 0, 0 }, { 0.28, -0.02, 0.07, 0, 0, 0, 0 },
			{ 0.42, -0.365, -0.50, 0.10, 0, 0, 20 }, { 0.46, -0.365, -0.50, 0.10, 0, 0, 20 }, { 0.60, -0.01, 0.07, 0, 0, 0, 0 },
			{ 0.67, 0, 0, 0, 0, 0, 0 },
		},
	},
	chill = {
		-- tip the coolant canister towards you, lift it off to the side, clip a fresh one on, shake the frost off
		Gun = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.15, -0.02, 0.05, -0.08, 4, 4, 24 }, { 0.27, -0.01, 0.04, -0.08, 2, 3, 20 },
			{ 0.58, -0.02, 0.05, -0.08, 4, 4, 24 }, { 0.66, 0, 0.02, -0.08, 0, 2, 14 }, { 0.74, -0.03, 0.05, -0.05, 9, 4, -10 },
			{ 0.82, 0, 0.03, -0.03, 4, 0, 8 }, { 0.95, 0, 0, 0, 0, 0, 0 },
		},
		HandL = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.16, -0.095, 0.19, -0.06, 0, 0, 0 }, { 0.20, -0.095, 0.19, -0.06, 0, 0, 0 },
			{ 0.28, -0.175, 0.22, -0.06, 0, 0, 0 }, { 0.41, -0.42, -0.36, 0.06, 0, 0, 0 }, { 0.46, -0.42, -0.36, 0.06, 0, 0, 0 },
			{ 0.58, -0.175, 0.22, -0.06, 0, 0, 0 }, { 0.66, -0.095, 0.19, -0.06, 0, 0, 0 }, { 0.71, -0.095, 0.19, -0.06, 0, 0, 0 },
			{ 0.86, 0, 0, 0, 0, 0, 0 },
		},
		Cell = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.20, 0, 0, 0, 0, 0, 0 }, { 0.28, -0.08, 0.03, 0, 0, 0, 0 }, { 0.41, -0.325, -0.55, 0.12, 0, 0, 0 },
			{ 0.46, -0.325, -0.55, 0.12, 0, 0, 0 }, { 0.58, -0.08, 0.03, 0, 0, 0, 0 }, { 0.66, 0, 0, 0, 0, 0, 0 },
		},
	},
}

-- After a shot, for the guns that need working by hand.
local FIRE: { [string]: { [string]: { Key } } } = {
	scatter = {
		Gun = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.45, 0, 0, 0, 0, 0, 0 }, { 0.67, 0, -0.04, 0.05, 8.6, 5.7, 20 }, { 0.92, 0, 0, 0, 0, 0, 0 },
		},
		Pump = { { 0, 0, 0, 0, 0, 0, 0 }, { 0.45, 0, 0, 0, 0, 0, 0 }, { 0.65, 0, 0, 0.075, 0, 0, 0 }, { 0.84, 0, 0, 0, 0, 0, 0 } },
		HandL = { { 0, 0, 0, 0, 0, 0, 0 }, { 0.45, 0, 0, 0, 0, 0, 0 }, { 0.65, 0, 0, 0.075, 0, 0, 0 }, { 0.84, 0, 0, 0, 0, 0, 0 } },
	},
	saucer = { -- the drum drops a disc into the slot
		Drum = { { 0, 0, 0, 0, 0, 0, 0 }, { 0.20, 0, 0, 0, 0, 0, 0 }, { 0.32, 0, -0.018, 0, 0, 0, 0 }, { 0.45, 0, 0, 0, 0, 0, 0 } },
	},
}
GunAnim.fireTime = 0.72 -- seconds, just inside the Scatter Cannon's cooldown

-- The Arc Repeater shakes harder the faster it spins (0 to 1).
function GunAnim.shiver(spin: number): CFrame
	local function r(): number
		return (math.random() * 2 - 1) * 0.004 * spin * S
	end
	return CFrame.new(r(), r(), 0)
end

-- The left hand comes off the gun and lobs a grenade past the camera, while the right pulls the gun aside.
GunAnim.throwTime = 0.5
local THROW: { [string]: { Key } } = {
	Gun = {
		{ 0, 0, 0, 0, 0, 0, 0 }, { 0.20, 0.05, -0.05, 0.05, -4, -14, -12 }, { 0.45, 0.06, -0.07, 0.02, -7, -18, -14 }, { 1, 0, 0, 0, 0, 0, 0 },
	},
	HandL = {
		{ 0, 0, 0, 0, 0, 0, 0 }, { 0.16, -0.26, 0.05, 0.30, 40, 0, 0 }, { 0.34, -0.22, 0.24, -0.02, 30, 0, 0 },
		{ 0.48, -0.12, 0.14, -0.22, -25, 0, 0 }, { 0.70, -0.20, -0.34, 0.05, -20, 0, 0 }, { 1, 0, 0, 0, 0, 0, 0 },
	},
}

-- The Ion Cleaver's slash, straight from src/blade.js: { seconds, right, up, back, pitch, yaw, roll (radians) }. Slashes
-- alternate between a forehand (right to left, high to low) and a backhand.
GunAnim.slashTime = 0.55
local COCK, CUT = 0.075, 0.12 -- the blade is cocked; the contact frame
local FORE: { Key } = {
	{ 0, 0, 0, 0, 0, 0, 0 },
	{ COCK, 0.1, 0.1, 0.06, 0.45, -0.35, -0.75 },
	{ CUT, -0.06, 0.02, -0.2, -0.15, 0.55, 0.65 },
	{ 0.19, -0.2, -0.06, -0.12, -0.3, 1.0, 1.3 },
	{ 0.27, -0.19, -0.07, -0.08, -0.28, 0.95, 1.25 },
	{ GunAnim.slashTime, 0, 0, 0, 0, 0, 0 },
}
local BACK: { Key } = {
	{ 0, 0, 0, 0, 0, 0, 0 },
	{ COCK, -0.2, 0.02, 0.04, 0.2, 0.45, 0.6 },
	{ CUT, 0.02, 0.04, -0.2, 0.0, -0.45, -0.5 },
	{ 0.19, 0.12, -0.02, -0.1, -0.15, -0.75, -0.95 },
	{ 0.27, 0.11, -0.03, -0.06, -0.12, -0.7, -0.9 },
	{ GunAnim.slashTime, 0, 0, 0, 0, 0, 0 },
}
local SLASH_EASE = {
	function(k: number): number return 1 - (1 - k) ^ 2 end, -- wind-up: snap back, slow into the cock
	function(k: number): number return k * k end, -- strike: accelerate into contact
	function(k: number): number return 1 - (1 - k) ^ 3 end, -- follow-through
	function(k: number): number return k end,
	function(k: number): number return k * k * (3 - 2 * k) end, -- recover
}

-- The blow lands just after you press, so strikes connect early and spend their time coming back.
local MELEE: { [string]: { [string]: { Key } } } = {
	carbine = { -- swing the whole gun across and into them
		Gun = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.10, 0.05, 0.05, 0.06, 12, -22, -14 }, { 0.30, -0.26, 0.12, -0.10, 4, 58, 26 },
			{ 0.42, -0.30, 0.10, -0.12, 0, 64, 28 }, { 0.70, -0.10, -0.06, -0.04, -6, 24, 10 }, { 1, 0, 0, 0, 0, 0, 0 },
		},
	},
	orb = { -- too fat to swing: shove the chamber into them
		Gun = {
			{ 0, 0, 0, 0, 0, 0, 0 }, { 0.10, 0.02, 0, 0.08, 6, -6, 0 }, { 0.30, -0.14, 0.10, -0.24, 10, 14, 6 },
			{ 0.42, -0.14, 0.09, -0.22, 8, 16, 6 }, { 0.70, -0.04, -0.03, 0, -2, 6, 2 }, { 1, 0, 0, 0, 0, 0, 0 },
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

-- Working the gun after a shot, or nil if this one needs no working.
function GunAnim.fire(id: string, t: number): Pose?
	return if FIRE[id] then poseOf(FIRE[id], t) else nil
end

function GunAnim.throw(t: number): Pose
	return poseOf(THROW, t)
end

-- `seconds` since the slash began; side is 1 for a forehand and -1 for a backhand. A lunge holds the blade cocked:
-- keep passing GunAnim.cock until it ends.
GunAnim.cock = COCK
function GunAnim.slash(seconds: number, side: number): CFrame
	local keys = if side < 0 then BACK else FORE
	if seconds <= 0 or seconds >= GunAnim.slashTime then
		return CFrame.identity
	end
	local i = 1
	while keys[i + 1][1] < seconds do
		i += 1
	end
	local a, b = keys[i], keys[i + 1]
	local k = SLASH_EASE[i]((seconds - a[1]) / (b[1] - a[1]))
	local v = {}
	for n = 2, 7 do
		v[n] = a[n] + (b[n] - a[n]) * k
	end
	return CFrame.new(v[2] * S, v[3] * S, v[4] * S) * CFrame.Angles(v[5], v[6], v[7])
end

-- Pieces that aren't there while the gun is empty, and how far into a reload the new one shows up.
GunAnim.loads = { Round = 0.3, Core = 0.2 }

return GunAnim
