-- Watches how players move. Roblox lets each player's own machine move their character, so a cheat can run, fly, teleport
-- or walk through walls. Every frame this compares where a player is with where they could have got to:
--   speed   ground covered, against walking speed. Going over fills a bucket that drains again, so a hiccup is forgiven.
--   height  against the highest a jump, pad or blast could have taken them since they last stood on something
--   wall    a step that crossed the map's collision
-- Someone who fails goes back to where they last stood, and can't hit anyone or pick anything up for a moment.
-- The game tells it about honest fast moves: Guard.push (blasts and melee shoves) and Guard.lunge. Jump pads and speed
-- lanes it finds on the map. Anything new that moves players fast must tell it too. Low Orbit's lighter gravity and Big
-- Hands' longer lunge come from shared/Party.luau, and Spindle's light atrium from shared/Float.luau, as they do on the
-- players' own machines.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Hitbox = require(Shared.Characters.Hitbox)
local Float = require(Shared.Float)
local Party = require(Shared.Party)
local Pads = require(Shared.Pads)
local Flight = require(Shared.Projectiles)
local Config = require(script.Parent.Config)
local Match = require(script.Parent.Match)
local Suspicion = require(script.Parent.Suspicion)
local Units = require(script.Parent.Units)
local World = require(script.Parent.World)
local F = T.FairPlay
local S = T.S

local Guard = {}

type Track = {
	char: Model,
	pos: Vector3, -- last seen
	safe: Vector3, -- where they last stood with nothing wrong
	settle: number, -- until then they are only just placed, and are not checked
	sentBack: boolean, -- placed by us, after a failed check
	over: number, -- the bucket: studs covered beyond what walking allows
	spare: number, -- studs they may cover on top: a lunge, or catching up after their connection stalled
	spareUntil: number,
	still: number, -- how long no movement has arrived
	push: Vector3, -- blasts that may still be carrying them: sideways speed in X, upward in Y
	pushAt: number,
	laneUntil: number,
	frost: number, -- how much of the Chill Ray's slowing they should be showing by now, 0 to 1
	top: number, -- the highest their HumanoidRootPart can be, and how fast that is still rising
	rise: number,
}
local tracks: { [Player]: Track } = {}

local mapParams: RaycastParams
local touchParams = OverlapParams.new()
touchParams.FilterType = Enum.RaycastFilterType.Include
touchParams.MaxParts = 1
local pads: { Pads.Pad } = {}
local lanes: { BasePart } = {}
World.onLoad(function()
	mapParams = Flight.mapParams(World.root)
	touchParams.FilterDescendantsInstances = mapParams.FilterDescendantsInstances
	pads = Pads.list(World.root)
	local folder = World.root:FindFirstChild("Lanes")
	lanes = {}
	for _, d in if folder then folder:GetChildren() else {} do
		if d.Name == "Lane" then
			table.insert(lanes, d)
		end
	end
	table.clear(tracks)
end)

local function rootOf(u): BasePart?
	local c = u.Character
	return c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

-- Standing on the map, or on someone's head. The server can't read Humanoid.FloorMaterial for players.
local function grounded(p: Player, pos: Vector3, height: number): boolean
	-- A flat box as wide as the body, for its corners can rest on the edge of a ledge or ramp that its middle is not over.
	-- It starts above their middle: a cast ignores what it starts in, and such an edge can be as high as their waist.
	local up = F.footLift
	local down = Vector3.new(0, -up - height - F.footSlack, 0)
	if workspace:Blockcast(CFrame.new(pos + Vector3.new(0, up, 0)), Vector3.new(F.footWidth, 0.1, F.footWidth), down, mapParams) then
		return true
	end
	for u, st in Units.state do
		local other = u ~= p and st.alive and rootOf(u)
		if other then
			local off = pos - other.CFrame.Position
			if flat(off).Magnitude < 1 * S and off.Y > 1 * S and off.Y < 2.4 * S then
				return true
			end
		end
	end
	return false
end

-- Against a wall or the edge of a ledge, with any part of the body.
local function touching(pos: Vector3, height: number): boolean
	local size = Vector3.new(F.touchWidth, height + F.footLift, F.touchWidth)
	return #workspace:GetPartBoundsInBox(CFrame.new(pos + Vector3.new(0, (F.footLift - height) / 2, 0)), size, touchParams) > 0
end

-- The fastest upward speed they can have from a pad at `feet`, or 0. If their connection stalled, `was` is where they were
-- before, and a pad also counts if they could have walked by it on the way: `walked` studs at most.
local function padRise(feet: Vector3, was: Vector3, walked: number): number
	local best = 0
	for _, pad in pads do
		local off, before = feet - pad.pos, was - pad.pos
		local near = flat(off).Magnitude < T.padRadius + F.padSlack and math.abs(off.Y) < F.padSlack
		local passed = walked > 0 and flat(off).Magnitude + flat(before).Magnitude < 2 * T.padRadius + F.padSlack + walked
			and math.abs(before.Y) < F.padSlack + walked
		if near or passed then
			best = math.max(best, Pads.speed(pad))
		end
	end
	return best
end

local function onLane(feet: Vector3): boolean
	for _, lane in lanes do
		local off = lane.CFrame:PointToObjectSpace(feet)
		local half = lane.Size / 2
		if math.abs(off.X) < half.X + 1 * S and math.abs(off.Z) < half.Z + 1 * S and math.abs(off.Y) < 2 * S then
			return true
		end
	end
	return false
end

-- Starts afresh from `pos`: a new life, or put back by us.
local function place(t: Track, pos: Vector3, now: number, sentBack: boolean)
	t.pos, t.safe = pos, pos
	t.settle, t.sentBack = now + F.settle, sentBack
	t.over, t.spare, t.spareUntil, t.still = 0, 0, 0, 0
	t.push, t.pushAt, t.laneUntil, t.frost = Vector3.zero, -math.huge, 0, 0
	t.top, t.rise = pos.Y, T.padUp * Float.padScale(pos)
end

local function fail(p: Player, t: Track, root: BasePart, now: number, kind: string, detail: string)
	Suspicion.strike(p, kind, detail)
	if Config.cheatChecks == "on" then
		local safe = t.safe
		t.char:PivotTo(t.char:GetPivot() + (safe - root.CFrame.Position))
		root.AssemblyLinearVelocity = Vector3.zero
		place(t, safe, now, true)
	else
		place(t, root.CFrame.Position, now, false)
	end
end

local function check(p: Player, t: Track, root: BasePart, now: number, dt: number)
	local pos = root.CFrame.Position
	local walk = T.walkSpeed * F.speedSlack
	local height = Hitbox.rootHeight(t.char)
	local weight = Float.weight(pos - Vector3.new(0, height, 0), F.floatRoom)
	local airtime = 1 / weight -- how much longer everyone stays in the air
	if now < t.settle then
		t.pos = pos -- their machine may not have heard yet that they were moved
		return
	elseif t.settle > 0 then
		t.settle = 0
		local d = flat(pos - t.safe).Magnitude
		if not (d <= (walk + flat(t.push).Magnitude) * F.settle + F.settleReach + t.spare) then
			fail(p, t, root, now, "speed", `{math.floor(d / S)} m from where they were put`)
			return
		end
		t.pos, t.sentBack = pos, false
		t.top = math.max(t.top, pos.Y)
	end

	local step = pos - t.pos
	-- the Chill Ray slows players on their own machine, and it takes a moment to get there
	local chill = Units.state[p].chill
	t.frost = math.min(chill, t.frost + dt * F.frostRate)
	walk *= 1 - T.Chill.slow * t.frost
	local allowed = walk + flat(t.push).Magnitude + (if now < t.laneUntil then T.walkSpeed else 0)
	if step.Magnitude < 1e-3 then
		-- Standing still, or their connection has stalled. If it has, the next step covers everything they did meanwhile.
		t.still += dt
		t.spare = math.min(math.max(t.spare, allowed * F.stallTime), t.spare + allowed * dt)
		t.spareUntil = math.max(t.spareUntil, now + 0.3)
		if t.still < F.hangTime then
			return
		end
	end

	-- speed
	local over = flat(step).Magnitude - allowed * dt
	if now > t.spareUntil then
		t.spare = 0
	end
	if over > 0 then
		local used = math.min(over, t.spare)
		t.spare -= used
		over -= used
	end
	t.over = math.max(0, t.over + over)
	if not (t.over <= F.speedRoom) then
		fail(p, t, root, now, "speed", `{math.floor(t.over / S)} m too far, last step {math.floor(flat(step).Magnitude / S * 10) / 10} m`)
		return
	end

	-- walls
	if step.Magnitude > 0.2 and workspace:Raycast(t.pos, step, mapParams) then
		if t.still < F.wallStall then
			fail(p, t, root, now, "wall", `at {math.floor(pos.X)}, {math.floor(pos.Y)}, {math.floor(pos.Z)}`)
			return
		end
		Suspicion.strike(p, "blink") -- most likely they went round a corner while their connection stalled
	end

	-- height
	local feet = pos - Vector3.new(0, height, 0)
	local stands = grounded(p, pos, height)
	local gravity = T.gravity * weight
	if t.push ~= Vector3.zero and (now - t.pushAt > F.pushMax * airtime or (stands and now - t.pushAt > F.pushMin)) then
		t.push = Vector3.zero
	end
	if stands then
		t.top, t.rise = pos.Y, Party.jumpVel() * F.jumpSlack + t.push.Y
	else
		t.top += t.rise * dt
		t.rise -= gravity * dt
		if t.rise < -F.slideFall and touching(pos, height) then
			t.rise = -F.slideFall -- rubbing down a wall, or caught on an edge for a moment, they fall slower than through air
		end
	end
	local walked = if t.still > 0.1 then walk * math.min(t.still, F.stallTime) else 0
	local pad = padRise(feet, t.pos - Vector3.new(0, height, 0), walked)
	if pad > 0 then
		pad += t.push.Y -- thrown by a blast on the way up
		t.top, t.rise = math.max(t.top, pos.Y), math.max(t.rise, pad)
	end
	-- while it still rises, count the whole climb: a stalled connection can show them further along than this
	local peak = t.top + (if t.rise > 0 then t.rise * t.rise / (2 * gravity) else 0)
	if not (pos.Y <= peak + F.heightRoom * airtime) then -- small errors add up for as long as they are in the air
		fail(p, t, root, now, "height", `{math.floor((pos.Y - peak) / S * 10) / 10} m too high`)
		return
	end

	if onLane(feet) then
		t.laneUntil = now + airtime
	end
	if stands and t.over < 1 then
		t.safe = pos
	end
	t.pos, t.still = pos, if step.Magnitude < 1e-3 then t.still else 0
end

-- Every frame.
function Guard.step(now: number, dt: number)
	if Config.cheatChecks == "off" then
		return
	end
	for p in tracks do
		if not Units.state[p] then
			tracks[p] = nil
		end
	end
	for u, st in Units.state do
		if not Units.isPlayer(u) then
			continue
		end
		local root = st.alive and not Match.over and rootOf(u)
		if not root or not u.Character:FindFirstChildOfClass("Humanoid") then
			tracks[u] = nil
			continue
		end
		local t = tracks[u]
		if not t or t.char ~= u.Character then
			t = { char = u.Character } :: any
			tracks[u] = t
			place(t, root.CFrame.Position, now, false)
		end
		check(u, t, root, now, dt)
	end
end

-- A blast or a melee strike throws this player.
function Guard.push(p: Player, velocity: Vector3)
	local t = tracks[p]
	if not t then
		return
	end
	local side = flat(t.push).Magnitude + flat(velocity).Magnitude
	t.push = Vector3.new(side, t.push.Y + math.max(0, velocity.Y), 0)
	t.pushAt = os.clock()
	t.rise = math.max(0, t.rise) + math.max(0, velocity.Y)
end

-- This player's screen may be flying them at `target`. `rule` is T.Weapons.blade or Party.melee(). Call it before checking
-- whether the strike counts: their screen has started the lunge either way.
function Guard.lunge(p: Player, target: any, rule: any)
	local t = tracks[p]
	local a, b = rootOf(p), target and rootOf(target)
	if not t or not a or not b or not Units.isFoe(p, target) then
		return
	end
	local off = b.CFrame.Position - a.CFrame.Position
	if off.Magnitude > rule.lungeRange + 4 * S then
		return
	end
	t.spare = math.max(t.spare, rule.lungeSpeed * (rule.lungeTime + 0.05))
	t.spareUntil = os.clock() + rule.lungeTime + 0.8
	t.top = math.max(t.top, a.CFrame.Position.Y, b.CFrame.Position.Y) + 1 * S
	t.rise = math.max(t.rise, rule.rise)
end

-- True for a moment after someone was sent back. What they do meanwhile doesn't count.
function Guard.held(u): boolean
	local t = tracks[u]
	return t ~= nil and t.sentBack
end

return Guard
