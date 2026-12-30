-- Emotes: short moves to show off with in the lobby and after a win. Posed in code like the gun holds (GunPose.luau), so they
-- fit every avatar and need no uploaded animations. The server says who plays one (server Cosmetics.luau, Remotes.Emote).
-- Walking or jumping ends it. Picked on the wheel (EmoteWheel.luau) or in the locker.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Cosmetics = require(Shared.Cosmetics)
local GunPose = require(Shared.Characters.GunPose)
local Remotes = Shared:WaitForChild("Remotes")
local Round = require(script.Parent.Round)

local player = Players.LocalPlayer

local Emotes = {}

local EASE = 0.25 -- seconds to get into the first pose, and out of the last
local STILL = 0.42 -- how far into a move its picture is taken
local MOVING = 2 * T.S -- faster than this, and it ends

-- Where a move has got to: joint name -> { pitch, yaw, roll } in degrees, and `drop`, how far the hips sink in metres.
-- Seen from the character: a positive pitch swings an arm or a leg forwards, bends an elbow, and tips a head or chest back. A
-- positive roll swings a limb to the right, and tips a head or chest to the left.
type Pose = { [string]: any }

local function wave(t: number, every: number): number
	return math.sin(t / every * 2 * math.pi)
end

-- Holds each pose for most of a beat, then snaps to the next.
local function steps(t: number, beat: number, values: { number }): number
	local i = t // beat
	local k = math.clamp((t / beat - i - 0.72) / 0.28, 0, 1)
	k = k * k * (3 - 2 * k)
	local a, b = values[i % #values + 1], values[(i + 1) % #values + 1]
	return a + (b - a) * k
end

type Emote = { time: number, pose: (number) -> Pose }
local MOVES: { [string]: Emote } = {
	emote_wave = {
		time = 2.8,
		pose = function(t)
			local w = wave(t, 0.55)
			return {
				LeftShoulder = { 10, 0, -148 - 6 * w }, LeftElbow = { 0, 0, 12 + 28 * w }, LeftWrist = { 0, 0, 10 * w },
				RightShoulder = { -8, 0, 16 }, RightElbow = { 30, 0, 0 },
				Waist = { 0, 0, -5 + 2 * w }, Neck = { 8, 0, 8 }, drop = 0.015 * math.abs(wave(t, 1.1)),
			}
		end,
	},
	emote_dance = {
		time = 4.8,
		pose = function(t)
			local w = wave(t, 0.8) -- side to side
			local bounce = math.abs(wave(t, 0.8))
			return {
				Waist = { -4, 24 * w, 7 * w }, Neck = { 4, -20 * w, -5 * w },
				LeftShoulder = { 35 + 50 * w, 0, -22 }, LeftElbow = { 85, 0, 0 },
				RightShoulder = { 35 - 50 * w, 0, 22 }, RightElbow = { 85, 0, 0 },
				drop = 0.03 + 0.05 * bounce,
			}
		end,
	},
	emote_robot = {
		time = 4.8,
		pose = function(t)
			local b = 0.4
			return {
				LeftShoulder = { steps(t, b, { 0, 0, 90, 90, 0, 0 }), 0, steps(t, b, { -80, -80, -8, -8, -80, -80 }) },
				LeftElbow = { steps(t, b, { 90, 0, 0, 90, 90, 0 }), 0, 0 },
				RightShoulder = { steps(t, b, { 90, 90, 0, 0, 0, 90 }), 0, steps(t, b, { 8, 8, 80, 80, 80, 8 }) },
				RightElbow = { steps(t, b, { 0, 90, 90, 0, 90, 90 }), 0, 0 },
				Waist = { 0, steps(t, b, { 0, 28, 28, 0, -28, -28 }), 0 },
				Neck = { 0, steps(t, b, { 35, 0, -35, 0, 35, -35 }), 0 }, drop = steps(t, b, { 0, 0.04, 0, 0.04, 0, 0.04 }),
			}
		end,
	},
	emote_starter = {
		time = 3.2,
		pose = function(t)
			local pump = 0.5 + 0.5 * wave(t, 0.8)
			return {
				LeftShoulder = { 0, 0, -92 }, LeftElbow = { 0, 0, -72 - 34 * pump },
				RightShoulder = { 0, 0, 92 }, RightElbow = { 0, 0, 72 + 34 * pump },
				Waist = { 6, 14 * wave(t, 1.6), 0 }, Neck = { 4, 26 * wave(t, 1.6), 0 }, drop = 0.03 * pump,
			}
		end,
	},
}
Emotes.moves = MOVES

type Playing = { rig: any, legs: { [string]: any }, move: Emote, start: number }
local playing: { [Model]: Playing } = {}

local LEGS = { Hip = "UpperLeg", Knee = "LowerLeg", Ankle = "Foot" }

local function setJoint(joint: any, turn: CFrame, move: Vector3?)
	-- turned about the parent part's own axes, whichever way the joint itself is built
	local r = joint.c0.Rotation
	joint.inst.Transform = r:Inverse() * (CFrame.new(move or Vector3.zero) * turn) * r
end

-- The joints for `t` seconds into a move. `much`: 0 to 1, how far into it from standing still.
function Emotes.apply(p: { rig: any, legs: any }, move: Emote, t: number, much: number)
	local pose = move.pose(t)
	for name, joint in p.rig.joints do
		if name ~= "Root" then
			local a = pose[name] or { 0, 0, 0 }
			setJoint(joint, CFrame.Angles(0, math.rad(a[2]) * much, 0) * CFrame.Angles(0, 0, math.rad(a[3]) * much) * CFrame.Angles(math.rad(a[1]) * much, 0, 0))
		end
	end
	-- the hips sink and the knees bend by as much, so the feet stay where they are
	local thigh = p.legs.LeftKnee.c0.Position.Y - p.legs.LeftHip.c1.Position.Y
	local shin = p.legs.LeftAnkle.c0.Position.Y - p.legs.LeftKnee.c1.Position.Y
	local long = math.abs(thigh) + math.abs(shin)
	local drop = math.min((pose.drop or 0) * T.S * much, long * 0.3)
	-- both bones lean by the same angle, one forwards and one back
	local bend = math.acos(1 - drop / long)
	setJoint(p.rig.joints.Root, CFrame.identity, Vector3.new(0, -drop, 0))
	for _, side in { "Left", "Right" } do
		setJoint(p.legs[side .. "Hip"], CFrame.Angles(bend, 0, 0))
		setJoint(p.legs[side .. "Knee"], CFrame.Angles(-2 * bend, 0, 0))
		setJoint(p.legs[side .. "Ankle"], CFrame.Angles(bend, 0, 0))
	end
end

function Emotes.rig(char: Model): { rig: any, legs: any }?
	local rig = GunPose.rig(char)
	local legs = {}
	for _, side in { "Left", "Right" } do
		for joint, part in LEGS do
			legs[side .. joint] = GunPose.joint(char, side .. joint, side .. part)
			if not legs[side .. joint] then
				return nil
			end
		end
	end
	return if rig then { rig = rig, legs = legs } else nil
end

-- Where every body part is in the middle of a move, for a picture (Preview.luau). nil if the character can't do it.
function Emotes.still(char: Model, id: string): { [string]: CFrame }?
	local move, found = MOVES[id], Emotes.rig(char)
	if not move or not found then
		return nil
	end
	-- the same joints, but writing down their turns instead of making them
	local posed = { rig = { joints = {} }, legs = {} } :: any
	local all = {}
	for from, to in { [found.rig.joints] = posed.rig.joints, [found.legs] = posed.legs } do
		for name, j in from :: any do
			to[name] = { inst = { Transform = CFrame.identity }, c0 = j.c0, c1 = j.c1, parent = j.parent }
			all[name] = { joint = to[name], part = j.inst.Parent.Name }
		end
	end
	Emotes.apply(posed, move, move.time * STILL, 1)
	local places = { [found.rig.root.Name] = found.rig.root.CFrame }
	for _, names in { { "Root" }, { "Waist", "LeftHip", "RightHip" }, { "Neck", "LeftShoulder", "RightShoulder", "LeftKnee", "RightKnee" }, { "LeftElbow", "RightElbow", "LeftAnkle", "RightAnkle" }, { "LeftWrist", "RightWrist" } } do
		for _, name in names do
			local j = all[name].joint
			places[all[name].part] = places[j.parent.Name] * j.c0 * j.inst.Transform * j.c1:Inverse()
		end
	end
	return places
end

local function stop(char: Model)
	playing[char] = nil
	if char == player.Character then
		Round.celebrate(false)
	end
end

-- From the server: someone plays an emote.
function Emotes.play(char: Model?, id: string)
	local move = MOVES[id]
	local found = if char and move and char:IsDescendantOf(workspace) then Emotes.rig(char) else nil
	if char and found then
		playing[char] = { rig = found.rig, legs = found.legs, move = move, start = os.clock() }
		if char == player.Character then
			Round.celebrate(true)
		end
	end
end

-- Plays one of yours, or the one you wear. The server knows when it is allowed.
function Emotes.ask(id: string?)
	if id or Cosmetics.worn(player, "emote") then
		Remotes.Emote:FireServer(id)
	end
end

-- Every frame, after Roblox's own animations and HeldGuns (RunService.PreSimulation).
function Emotes.step(now: number)
	for char, p in playing do
		local hum = char:FindFirstChildOfClass("Humanoid")
		local t = now - p.start
		if not hum or hum.Health <= 0 or not char:IsDescendantOf(workspace) or t > p.move.time or p.rig.root.AssemblyLinearVelocity.Magnitude > MOVING then
			stop(char)
			continue
		end
		local much = math.clamp(math.min(t, p.move.time - t) / EASE, 0, 1)
		Emotes.apply(p, p.move, t, much * much * (3 - 2 * much))
	end
end

function Emotes.start()
	Remotes.Emote.OnClientEvent:Connect(Emotes.play)
end

return Emotes
