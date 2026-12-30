-- Poses an R15 character holding a gun: aiming, reloading and striking. Works on any body shape, because the arms are
-- solved from the rig's own joints instead of played from an animation.
--
-- GunPose.rig(char) finds the joints once. GunPose.apply(rig, pose) then sets their Transforms, and must run every frame
-- after Roblox's animations (RunService.PreSimulation) and only on clients: Transforms don't replicate.
-- Avatars are joined by Motor6Ds or, since Roblox's joint upgrade, by AnimationConstraints. Both work here.
local T = require(script.Parent.Parent.Tuning)
local S = T.S

local GunPose = {}

export type Pose = {
	pitch: number, -- up is positive, radians
	reload: number?, -- 0 to 1 through a reload
	melee: number?, -- 0 to 1 through a strike
	slash: number?, -- 0 to 1 through a swing of the Ion Cleaver
	side: number?, -- 1 for a forehand slash, -1 for a backhand
	throw: number?, -- 0 to 1 through throwing a grenade, with the left hand
	oneHanded: boolean?, -- the left hand stays off the gun
	kick: number?, -- recoil, 0 to 1
	flinch: number?, -- just been hit, 0 to 1
	support: Vector3?, -- where the left hand holds the gun, from its grip
	magWell: Vector3?, -- where the magazine goes in
}

type Joint = { inst: any, c0: CFrame, c1: CFrame, parent: BasePart? }

local JOINTS = {
	Root = "LowerTorso", Waist = "UpperTorso", Neck = "Head",
	LeftShoulder = "LeftUpperArm", LeftElbow = "LeftLowerArm", LeftWrist = "LeftHand",
	RightShoulder = "RightUpperArm", RightElbow = "RightLowerArm", RightWrist = "RightHand",
}

-- The joint's frame on its parent part and on its own part, for either kind of joint.
function GunPose.joint(char: Model, name: string, partName: string): Joint?
	local part = char:FindFirstChild(partName)
	for _, d in if part then part:GetChildren() else {} do
		if d.Name == name and d:IsA("Motor6D") then
			return { inst = d, c0 = d.C0, c1 = d.C1, parent = d.Part0 }
		elseif d.Name == name and d:IsA("AnimationConstraint") then
			local a0, a1 = (d :: any).Attachment0, (d :: any).Attachment1
			if a0 and a1 then
				return { inst = d, c0 = a0.CFrame, c1 = a1.CFrame, parent = a0.Parent }
			end
		end
	end
	return nil
end

function GunPose.rig(char: Model)
	local joints: { [string]: Joint } = {}
	for name, partName in JOINTS do
		local j = GunPose.joint(char, name, partName)
		if not j then
			return nil
		end
		joints[name] = j
	end
	local function grip(hand: string, attachment: string): Vector3
		local h = char:FindFirstChild(hand)
		local a = h and h:FindFirstChild(attachment)
		return if a then (a :: Attachment).CFrame.Position else Vector3.zero
	end
	return {
		root = char:FindFirstChild("HumanoidRootPart") :: BasePart,
		lower = char:FindFirstChild("LowerTorso") :: BasePart,
		joints = joints,
		gripR = grip("RightHand", "RightGripAttachment"),
		gripL = grip("LeftHand", "LeftGripAttachment"),
		-- Blocky hands are far bigger than a gun's grip and would swallow it, so the gun rides high in the fist
		lift = math.max(0, (char:FindFirstChild("RightHand") :: BasePart).Size.Z / 2 - 0.05 * S),
	}
end

-- A hand hangs with its fingers down (-Y). Holding a gun they point along the barrel (-Z).
local HAND_TO_GUN = CFrame.Angles(-math.pi / 2, 0, 0)

-- Where the gun's grip sits in the right hand, for welding the gun there.
function GunPose.gunInHand(rig): CFrame
	return CFrame.new(rig.gripR) * HAND_TO_GUN * CFrame.new(0, rig.lift, 0)
end

local function basis(along: Vector3, hinge: Vector3): CFrame
	local z = along:Cross(hinge).Unit
	return CFrame.fromMatrix(Vector3.zero, hinge, z:Cross(hinge), z)
end

-- Two-bone reach. Given where the shoulder is and where the wrist should be, returns the upper and lower arm.
local function reach(torso: CFrame, shoulder: Joint, elbow: Joint, wrist: Joint, target: Vector3, out: Vector3): (CFrame, CFrame)
	local from = (torso * shoulder.c0).Position
	local upperBone = elbow.c0.Position - shoulder.c1.Position
	local lowerBone = wrist.c0.Position - elbow.c1.Position
	local a, b = upperBone.Magnitude, lowerBone.Magnitude
	local to = target - from
	local d = math.clamp(to.Magnitude, math.abs(a - b) + 0.01, (a + b) * 0.995)
	local dir = to.Unit
	-- the elbow bends towards `out`
	local side = (out - dir * out:Dot(dir)).Unit
	local along = (a * a - b * b + d * d) / (2 * d)
	local elbowAt = from + dir * along + side * math.sqrt(math.max(0, a * a - along * along))
	local wristAt = from + dir * d
	local upperDir, lowerDir = (elbowAt - from).Unit, (wristAt - elbowAt).Unit
	local hinge = upperDir:Cross(lowerDir).Unit
	local function place(bone: Vector3, along2: Vector3, pivot: Vector3, at: Vector3): CFrame
		local x = Vector3.xAxis -- arms bend about their own X
		local localHinge = (x - bone.Unit * x:Dot(bone.Unit)).Unit
		local turn = basis(along2, hinge) * basis(bone.Unit, localHinge):Inverse()
		return CFrame.new(at) * turn * CFrame.new(-pivot)
	end
	return place(upperBone, upperDir, shoulder.c1.Position, from), place(lowerBone, lowerDir, elbow.c1.Position, elbowAt)
end

local function ease(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

-- How far a slash has swung at t (0 to 1): back to -1 as it cocks, through to 1, and home. Same timing as the first-person
-- one in client GunAnim.luau.
local function swing(t: number): number
	if t < 0.14 then
		return -ease(t / 0.14)
	elseif t < 0.35 then
		return -1 + 2 * ease((t - 0.14) / 0.21)
	elseif t < 0.5 then
		return 1
	end
	return 1 - ease((t - 0.5) / 0.5)
end

local function solve(joint: Joint, parent: CFrame, part: CFrame)
	joint.inst.Transform = joint.c0:Inverse() * (parent:Inverse() * part) * joint.c1
end

-- Sets the joints for this frame. Returns the gun's place in the world.
function GunPose.apply(rig, pose: Pose): CFrame
	local J = rig.joints
	-- everything below is measured from the root part: -Z is where the character faces
	local lower = rig.root.CFrame:ToObjectSpace(rig.lower.CFrame)
	local strike = 0
	if pose.melee then
		strike = if pose.melee < 0.3 then ease(pose.melee / 0.3) else 1 - ease((pose.melee - 0.3) / 0.7)
	end
	local r = pose.reload
	local tilt = if r then ease(r / 0.15) * (1 - ease((r - 0.85) / 0.15)) else 0

	-- Side-on, left shoulder forward, so the left hand reaches the barrel. A strike swings the shoulders round.
	local cut = if pose.slash then swing(pose.slash) * (pose.side or 1) else 0
	local twist = math.rad((if pose.oneHanded then -10 else -38) + 60 * strike + 35 * cut)
	local waistAt = lower * J.Waist.c0
	local upright = CFrame.new(waistAt.Position)
	local flinch = pose.flinch or 0 -- rocks the body back and round
	local lean = CFrame.Angles(math.clamp(pose.pitch, -0.9, 0.9) * 0.25 + 0.22 * flinch, 0.18 * flinch, 0)
	local torso = upright * lean * CFrame.Angles(0, twist, 0) * J.Waist.c1.Rotation:Inverse() * CFrame.new(-J.Waist.c1.Position)
	solve(J.Waist, lower, torso)

	local neckAt = (torso * J.Neck.c0).Position
	local look = CFrame.Angles(pose.pitch * 0.8 + 0.3 * flinch, 0, 0)
	solve(J.Neck, torso, CFrame.new(neckAt) * look * CFrame.new(-J.Neck.c1.Position))

	-- the gun: in front of the chest, along the aim
	local shoulders = (torso * J.LeftShoulder.c0).Position:Lerp((torso * J.RightShoulder.c0).Position, 0.5)
	local arm = (J.RightElbow.c0.Position - J.RightShoulder.c1.Position).Magnitude
		+ (J.RightWrist.c0.Position - J.RightElbow.c1.Position).Magnitude
	local size = math.clamp(arm / (0.58 * S), 0.7, 1.15)
	local aim = CFrame.new(shoulders) * CFrame.Angles(pose.pitch, 0, 0)
	local gun = aim
		* CFrame.new(Vector3.new(0.15, -0.10, -0.33 + 0.05 * (pose.kick or 0)) * S * size)
		* CFrame.new(Vector3.new(-0.12, 0.06, -0.20) * S * strike)
		* CFrame.new(Vector3.new(-0.04, -0.03, 0.05) * S * tilt)
		-- the Cleaver is carried point up, and a slash sweeps it flat across from one shoulder to the other
		* (if pose.oneHanded then CFrame.new(Vector3.new(-0.16 * cut, 0.02 - 0.08 * cut, -0.06 * math.abs(cut)) * S * size)
			* CFrame.Angles(0.5 - 0.45 * math.abs(cut), 0.15 + 1.0 * cut, -0.4 + 0.9 * cut) else CFrame.identity)
		* CFrame.Angles(0.45 * tilt + 0.05 * (pose.kick or 0), 1.15 * strike, -0.6 * tilt)

	local function hand(name: string, wrist: Joint, handCf: CFrame, out: Vector3): CFrame
		local shoulder, elbow = J[name .. "Shoulder"], J[name .. "Elbow"]
		local upper, fore = reach(torso, shoulder, elbow, wrist, (handCf * wrist.c1).Position, out)
		-- an arm that is too short stops on the way, and the hand stays on the end of it
		local held = CFrame.new((fore * wrist.c0).Position) * handCf.Rotation * CFrame.new(-wrist.c1.Position)
		solve(shoulder, torso, upper)
		solve(elbow, upper, fore)
		solve(wrist, fore, held)
		return held
	end

	local right = hand("Right", J.RightWrist, gun * GunPose.gunInHand(rig):Inverse(), Vector3.new(0.7, -1, 0.3))
	gun = right * GunPose.gunInHand(rig)

	-- the left hand: on the gun, or fetching a magazine from the belt during a reload
	local hold = gun * CFrame.new(pose.support or Vector3.zero)
	if r then
		local belt = lower * CFrame.new(rig.lower.Size * Vector3.new(-0.5, 0.2, -0.6)) * CFrame.Angles(-0.9, 0, 0)
		local well = gun * CFrame.new((pose.magWell or Vector3.zero) + Vector3.new(0, -0.10 * S, 0))
		if r < 0.4 then
			hold = hold:Lerp(belt, ease((r - 0.1) / 0.3))
		elseif r < 0.75 then
			hold = belt:Lerp(well, ease((r - 0.4) / 0.25))
		else
			hold = well:Lerp(hold, ease((r - 0.75) / 0.2))
		end
	end
	if pose.oneHanded then -- held out to balance
		hold = aim * CFrame.new(Vector3.new(-0.24, -0.26, -0.22 + 0.10 * cut) * S * size)
	end
	if pose.throw then -- back past the ear, over the top, and away
		local t = pose.throw
		local back = aim * CFrame.new(Vector3.new(-0.30, 0.22, 0.05) * S * size) * CFrame.Angles(0.9, 0, 0)
		local away = aim * CFrame.new(Vector3.new(-0.12, 0.12, -0.50) * S * size) * CFrame.Angles(-0.4, 0, 0)
		if t < 0.3 then
			hold = hold:Lerp(back, ease(t / 0.3))
		elseif t < 0.55 then
			hold = back:Lerp(away, ease((t - 0.3) / 0.25))
		else
			hold = away:Lerp(hold, ease((t - 0.55) / 0.45))
		end
	end
	hand("Left", J.LeftWrist, hold * CFrame.new(0, -rig.lift, 0) * HAND_TO_GUN:Inverse() * CFrame.new(-rig.gripL), Vector3.new(-0.5, -1, 0.2))
	return rig.root.CFrame * gun
end

return GunPose
