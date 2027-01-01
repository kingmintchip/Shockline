-- Shockline bots for the Roblox test, ported from src/bots.js (the human-like bot plan):
--   * eyes: a forward view cone, line of sight, and they see other players 0.15-0.3 s in the past
--   * a first reaction delay, and a re-reaction when the target reverses, starts, stops or jumps
--   * a springy aim "hand" that overshoots and settles, plus a slow tremor, so opening shots often miss
--   * strafe runs, standing shots and pushes; tap-firing at range
--   * in Hill Hop, most of them head for the hill, hold it, and edge onto it while they fight; in Live Wire they go for the
--     core, chase the enemy who has it, or stay by the teammate who does
--   * roaming between the places people fight over (pickups) with Roblox pathfinding when nobody is in view
--   * someone in their first minutes gets a slower, shakier fight, and no grenades (server Newcomers.luau)
-- Tuning (DIFFICULTY, BOT_PROFILES) is copied from src/config.js; distances there are metres, here studs.
local PathfindingService = game:GetService("PathfindingService")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Hitbox = require(Shared.Characters.Hitbox)
local Float = require(Shared.Float)
local Orrery = require(Shared.Orrery)
local Pads = require(Shared.Pads)
local Goo = require(Shared.Goo)
local Party = require(Shared.Party)
local Shutters = require(Shared.Shutters)
local Smoke = require(Shared.Smoke)
local Water = require(Shared.Water)
local S = T.S

local Bots = {}

Bots.NAMES = { "Bishop", "Kestrel", "Nomad", "Rook", "Talon", "Vesper", "Cinder" }

local PROFILES = {
	Bishop = { aggression = 0.5, strafe = 1.0, react = 1.0, aim = 0.9, overshoot = 0.8, range = 1.0, camper = 0.2 },
	Kestrel = { aggression = 0.75, strafe = 1.4, react = 0.9, aim = 1.1, overshoot = 1.2, range = 0.8, camper = 0.05 },
	Nomad = { aggression = 0.4, strafe = 0.8, react = 1.1, aim = 1.0, overshoot = 1.0, range = 1.1, camper = 0.25 },
	Rook = { aggression = 0.25, strafe = 0.5, react = 1.05, aim = 0.8, overshoot = 0.7, range = 1.4, camper = 0.6 },
	Talon = { aggression = 0.95, strafe = 1.3, react = 0.95, aim = 1.2, overshoot = 1.3, range = 0.6, camper = 0 },
	Vesper = { aggression = 0.55, strafe = 1.1, react = 1.0, aim = 1.0, overshoot = 1.0, range = 1.0, camper = 0.15 },
	Cinder = { aggression = 0.7, strafe = 0.9, react = 1.15, aim = 1.15, overshoot = 1.1, range = 0.9, camper = 0.1 },
}

local DIFFICULTY = {
	easy = { perceive = 0.30, react = { 0.8, 1.1 }, surprise = 0.35, aimFreq = 9, aimDamp = 0.48, aimMaxSpeed = 7,
		tremor = 0.07, fireCone = 0.14, vision = 1.57, headChance = 0.05, lead = 0, spread = 0.025, semiDelay = 0.4, grenadeChance = 0.12, swapDelay = { 4, 7 }, strafe = 0.25, jumpChance = 0.04 },
	normal = { perceive = 0.22, react = { 0.5, 0.7 }, surprise = 0.22, aimFreq = 13, aimDamp = 0.53, aimMaxSpeed = 10,
		tremor = 0.04, fireCone = 0.105, vision = 1.75, headChance = 0.12, lead = 0.3, spread = 0.012, semiDelay = 0.2, grenadeChance = 0.25, swapDelay = { 3, 5 }, strafe = 0.5, jumpChance = 0.08 },
	hard = { perceive = 0.15, react = { 0.3, 0.45 }, surprise = 0.12, aimFreq = 18, aimDamp = 0.62, aimMaxSpeed = 14,
		tremor = 0.02, fireCone = 0.07, vision = 2.1, headChance = 0.25, lead = 0.6, spread = 0.005, semiDelay = 0.08, grenadeChance = 0.4, swapDelay = { 2, 3.5 }, strafe = 0.7, jumpChance = 0.12 },
}

local WADE_HOPS = 1.5 -- jumps a second while fighting in water
local EASY = { react = 1.6, tremor = 2.5 } -- against a newcomer: times the usual reaction delay and tremor

-- Roblox's default R15 animations, so the robots walk instead of sliding.
local ANIMS = {
	idle = "rbxassetid://507766388",
	walk = "rbxassetid://507777826",
	jump = "rbxassetid://507765000",
	fall = "rbxassetid://507767968",
}

local ctx
local D
local bots = {} -- unit -> brain
local history = {} -- unit -> ring of { t, pos } at ~20 Hz, for delayed perception
local rng = Random.new()

local function rand(a: number, b: number): number
	return a + rng:NextNumber() * (b - a)
end

local function wrap(a: number): number
	return (a + math.pi) % (2 * math.pi) - math.pi
end

function Bots.init(c)
	ctx = c
	D = DIFFICULTY[c.tier] or DIFFICULTY.normal
end

-- The map has changed: bots forget the way round the old one.
function Bots.setMap(root: Instance)
	ctx.mapRoot = root
	for _, m in bots do
		m.pads, m.path, m.goal = nil, nil, nil
	end
end

-- `persona` is one of Bots.NAMES: how this bot plays.
function Bots.add(u, persona: string)
	bots[u] = { persona = PROFILES[persona] or PROFILES.Nomad }
end

-- Forgets a unit that has left (a bot's brain, and where bots remember seeing it).
function Bots.remove(u)
	bots[u] = nil
	history[u] = nil
end

local function resetBrain(u)
	local m = bots[u]
	m.yaw, m.pitch, m.yawVel, m.pitchVel = 0, 0, 0, 0
	m.target, m.visible, m.reactAt = nil, false, 0
	m.think, m.tremT, m.tremYaw, m.tremPitch, m.tremYawT, m.tremPitchT = 0, 0, 0, 0, 0, 0
	m.plan, m.planUntil, m.planDir, m.planStart = "strafe", 0, 1, 0
	m.frozenUntil, m.wasFrozen, m.lastVel, m.lastPos = 0, false, Vector3.zero, Vector3.zero
	m.burstUntil, m.pauseUntil, m.nextShot = 0, 0, 0
	m.nextSwap, m.nextGrenade = 0, os.clock() + rand(2, 6)
	m.path, m.wp, m.goal, m.pathBusy, m.repath = nil, 1, nil, false, 0
	m.lastSeen, m.lastSeenAt = nil, -99
	m.way, m.wayLeft, m.wayAt, m.farAt = nil, 0, 0, 0
	m.aimHead = false
	m.objective, m.holdUntil, m.holdYaw, m.pathWait = nil, 0, 0, 0
	m.fails, m.freeUntil, m.freeDir = 0, 0, Vector3.zero
end

function Bots.spawned(u)
	local m = bots[u]
	resetBrain(u)
	local char = u.Character
	local look = char:GetPivot().LookVector
	m.yaw = math.atan2(-look.X, -look.Z)
	local hum = char:FindFirstChildOfClass("Humanoid")
	hum.AutoRotate = false
	local animator = hum:FindFirstChildOfClass("Animator") or Instance.new("Animator", hum)
	m.tracks = {}
	for k, id in ANIMS do
		local a = Instance.new("Animation")
		a.AnimationId = id
		local ok, track = pcall(function()
			return animator:LoadAnimation(a)
		end)
		if ok then
			track.Looped = k ~= "jump"
			m.tracks[k] = track
		end
	end
	m.anim = nil
	history[u] = {}
end

function Bots.died(u)
	local m = bots[u]
	if m then
		m.target = nil
		m.path = nil
	end
end

-- Being hit turns a bot toward whoever did it (it notices, after its reaction delay).
function Bots.hurt(u, attacker)
	local m = bots[u]
	if m and attacker and attacker ~= u then
		m.lastAttacker, m.lastAttackedAt = attacker, os.clock()
	end
end

-- ---------------------------------------------------------------- perception
local function record(now: number)
	for u, st in ctx.state do
		local c = u.Character
		if st.alive and c and c.Parent then
			local h = history[u]
			if not h then
				h = {}
				history[u] = h
			end
			table.insert(h, { t = now, pos = c:GetPivot().Position })
			while #h > 30 do
				table.remove(h, 1)
			end
		end
	end
end

-- Where `u` was `delay` seconds ago, and how fast it was moving then.
local function perceive(u, delay: number): (Vector3?, Vector3)
	local h = history[u]
	if not h or #h == 0 then
		local c = u.Character
		return c and c:GetPivot().Position, Vector3.zero
	end
	local want = os.clock() - delay
	local a, b = h[1], h[#h]
	for i = #h, 1, -1 do
		if h[i].t <= want then
			a = h[i]
			b = h[math.min(i + 1, #h)]
			break
		end
	end
	local span = b.t - a.t
	local k = if span > 0 then math.clamp((want - a.t) / span, 0, 1) else 0
	local pos = a.pos:Lerp(b.pos, k)
	local vel = if span > 0 then (b.pos - a.pos) / span else Vector3.zero
	return pos, vel
end

local function eyeOf(u): Vector3?
	local c = u.Character
	local head = c and c:FindFirstChild("Head") :: BasePart?
	return head and head.Position
end

local function sight(from: Vector3, to: Vector3): boolean
	local p = RaycastParams.new()
	p.FilterType = Enum.RaycastFilterType.Include
	p.FilterDescendantsInstances = { ctx.mapRoot.Collision }
	return workspace:Raycast(from, to - from, p) == nil and not Smoke.hides(from, to)
end

local function aimDir(m): Vector3
	return CFrame.fromEulerAnglesYXZ(m.pitch, m.yaw, 0).LookVector
end

local function scan(u, m, eye: Vector3)
	local now = os.clock()
	local fwd = aimDir(m)
	local busy = m.target ~= nil and m.visible
	local best, bestScore = nil, math.huge
	for o, st in ctx.state do
		if st.alive and ctx.isFoe(u, o) and o.Character and o.Character.Parent then
			local pos = perceive(o, D.perceive)
			if pos then
				local chest = pos + Vector3.new(0, 0.3 * S, 0)
				local off = chest - eye
				local dist = off.Magnitude
				if dist < 80 * S and dist > 0.01 then
					local cos = off.Unit:Dot(fwd)
					local isTarget = o == m.target
					local half = if isTarget then math.min(math.pi * 0.9, D.vision * 0.75) elseif busy then D.vision * 0.25 else D.vision / 2
					local hitBy = m.lastAttacker == o and now - (m.lastAttackedAt or 0) < 1.2
					if (cos > math.cos(half) or dist < 3 * S or hitBy) and sight(eye, chest) then
						local score = dist / S - (if isTarget then 12 else 0) - (if st.shield <= 0 then 5 else 0) + (if cos < 0.5 then 6 else 0)
						if score < bestScore then
							best, bestScore = o, score
						end
					end
				end
			end
		end
	end
	if best ~= m.target then
		m.target = best
		if best then
			local easy = ctx.isEasy(best)
			m.reactAt = now + rand(D.react[1], D.react[2]) * m.persona.react * (if easy then EASY.react else 1)
			m.aimHead = not easy and rng:NextNumber() < D.headChance
			m.burstUntil, m.pauseUntil, m.frozenUntil, m.wasFrozen = 0, 0, 0, false
			local p, v = perceive(best, D.perceive)
			m.lastPos, m.lastVel = p or Vector3.zero, v
		end
	end
	m.visible = best ~= nil
	if best then
		m.lastSeen, m.lastSeenAt = perceive(best, D.perceive), now
		m.path = nil
	end
end

-- ---------------------------------------------------------------- hand: springy aim
local function aimSpring(m, wantYaw: number, wantPitch: number, dt: number)
	local w = D.aimFreq
	local z = math.clamp(D.aimDamp / m.persona.overshoot, 0.35, 0.95)
	local max = D.aimMaxSpeed
	local steps = math.max(1, math.ceil(dt * 120))
	local h = dt / steps
	for _ = 1, steps do
		local ey, ep = wrap(wantYaw - m.yaw), wantPitch - m.pitch
		m.yawVel += (w * w * ey - 2 * z * w * m.yawVel) * h
		m.pitchVel += (w * w * ep - 2 * z * w * m.pitchVel) * h
		local s = math.sqrt(m.yawVel ^ 2 + m.pitchVel ^ 2)
		if s > max then
			m.yawVel *= max / s
			m.pitchVel *= max / s
		end
		m.yaw = wrap(m.yaw + m.yawVel * h)
		m.pitch = math.clamp(m.pitch + m.pitchVel * h, -1.4, 1.4)
	end
end

-- ---------------------------------------------------------------- shooting
-- Pulls the trigger if the gun in hand suits the distance to the target.
local function shoot(u, m, eye: Vector3, dist: number, targetFeet: Vector3)
	local now = os.clock()
	local def, w = ctx.held(u)
	if now < m.nextShot then
		return
	end
	if w.mag <= 0 then
		ctx.reload(u)
		return
	end
	local aim = aimDir(m)
	if def.kind == "blade" then
		if dist <= def.lungeRange then
			ctx.slash(u, eye, aim)
		end
		return
	elseif def.kind == "core" then
		if dist <= Party.melee().lungeRange then
			ctx.melee(u)
		end
		return
	elseif def.projectile == "comet" then
		if dist < 4 * S then
			return -- nobody fires a Comet at their own feet
		end
		-- at the floor under them, as people do, unless the aim is well off
		local low = (targetFeet + Vector3.new(0, 0.3 * S, 0) - eye).Unit
		aim = if low:Dot(aim) > 0.97 then low else aim
	elseif def.projectile == "orb" then
		aim = (aim + Vector3.new(0, math.clamp(dist / S * 0.008, 0.02, 0.2), 0)).Unit
	end
	if ctx.fire(u, eye, aim, D.spread) and (def.power or def.mode == "semi" or def.kind == "projectile") then
		local pause = def.botPause or { 0, D.semiDelay } -- a human pause between single shots
		m.nextShot = now + def.cooldown + rand(pause[1], pause[2])
	end
end

-- People swap late, and only when the gun in hand is clearly wrong.
local function chooseGun(u, m, dist: number)
	local now = os.clock()
	local st = ctx.state[u]
	local def, w = ctx.held(u)
	if def.kind == "core" then
		return
	end
	local slot = 3 - st.slot
	local other = T.Weapons[st.carry[slot]]
	local spare = st.weapons[st.carry[slot]]
	local loaded = spare.mag + spare.reserve > 0
	local empty = w.mag + w.reserve <= 0
	if not loaded or (now < m.nextSwap and not empty) then
		return
	end
	m.nextSwap = now + rand(D.swapDelay[1], D.swapDelay[2])
	local fits = dist >= other.botRange[1] and dist <= other.botRange[2]
	if empty or (fits and (dist < def.botRange[1] * 0.7 or dist > def.botRange[2] * 1.3)) then
		ctx.setSlot(u, slot)
		m.nextShot = now + 0.45
	end
end

-- Now and then, at someone a fair way off: lobbed higher the further away they are.
local function throwGrenade(u, m, eye: Vector3, dist: number)
	local now = os.clock()
	if now < m.nextGrenade or dist < 8 * S or dist > 24 * S then
		return
	end
	m.nextGrenade = now + rand(4, 8)
	if rng:NextNumber() > D.grenadeChance * (0.6 + m.persona.aggression * 0.8) then
		return
	end
	local st = ctx.state[u]
	local shielded = ctx.state[m.target].shield > 0
	local kind = if st.grenades.pulse > 0 and (shielded or st.grenades.frag == 0) then "pulse" else "frag"
	local up = math.clamp(dist / S * 0.012, 0.05, 0.35)
	ctx.throw(u, kind, eye, CFrame.fromEulerAnglesYXZ(m.pitch + up, m.yaw, 0).LookVector)
end

-- ---------------------------------------------------------------- moving
local function moveToward(hum: Humanoid, root: BasePart, dir: Vector3)
	local flat = Vector3.new(dir.X, 0, dir.Z)
	hum:Move(if flat.Magnitude > 0.01 then flat.Unit else Vector3.zero, false)
end

local function playAnim(m, hum: Humanoid)
	if not m.tracks then
		return
	end
	local state = hum:GetState()
	local want = if state == Enum.HumanoidStateType.Freefall then "fall"
		elseif state == Enum.HumanoidStateType.Jumping then "jump"
		elseif hum.MoveDirection.Magnitude > 0.1 then "walk"
		else "idle"
	if want ~= m.anim then
		if m.anim and m.tracks[m.anim] then
			m.tracks[m.anim]:Stop(0.15)
		end
		if m.tracks[want] then
			m.tracks[want]:Play(0.15)
		end
		m.anim = want
	end
end

local function pickGoal(u): Vector3
	-- the places people fight over: pickups, spawns as a fallback
	local spots = {}
	for _, mk in ctx.mapRoot.Markers:GetChildren() do
		local k = mk:GetAttribute("Kind")
		if k == "Pickup" or k == "Spawn" then
			table.insert(spots, mk.Position)
		end
	end
	return spots[rng:NextInteger(1, #spots)]
end

-- Somewhere inside the hill, or at the core or whoever has it, or nil for a bot that would rather roam this time.
local function pickObjective(u, m): Vector3?
	local at, r = ctx.goal(u)
	if not at or rng:NextNumber() > 0.6 + m.persona.aggression * 0.3 then
		return nil
	end
	if m.pathFailed then
		m.pathFailed = false
		if r == 0 then
			return nil -- there is no way to someone in mid jump: do something else for a moment
		end
		m.objective = at
		return at -- the last try was for a spot that can't be reached; the middle of a hill always can
	end
	m.objective = at
	return at + Vector3.new(rand(-r, r), 0, rand(-r, r))
end

local FAR = 9 * S -- further than any step of a path, link or hop
local GAIN, GAIN_TIME = 0.5 * S, 1.5 -- a bot this slow to get nearer its next waypoint (studs, seconds) is stuck
local CHASE = 4 * S -- how far the objective may move before a bot thinks again about the way there

local function computePath(m, from: Vector3, to: Vector3)
	if m.pathBusy then
		return
	end
	m.pathBusy = true
	m.gates = Shutters.version + Goo.version
	local costs = table.clone(Water.COSTS) :: { [string]: number }
	for label, cost in Shutters.costs do
		costs[label] = cost
	end
	for label, cost in Goo.costs do
		costs[label] = cost
	end
	task.spawn(function()
		local path = PathfindingService:CreatePath({ AgentRadius = 0.5 * S, AgentHeight = 1.9 * S, AgentCanJump = true, WaypointSpacing = 4 * S, Costs = costs })
		local ok = pcall(function()
			path:ComputeAsync(from, to)
		end)
		if ok and path.Status == Enum.PathStatus.Success then
			m.path, m.wp, m.pathFailed, m.fails = path:GetWaypoints(), 2, false, 0
		else
			m.path, m.goal, m.pathFailed = nil, nil, true
			m.fails += 1
			m.pathWait = os.clock() + 0.3
		end
		m.pathBusy = false
	end)
end

-- The way with the most room round a bot, up to a few steps.
local function roomiest(pos: Vector3): Vector3
	local p = RaycastParams.new()
	p.FilterType = Enum.RaycastFilterType.Include
	p.FilterDescendantsInstances = { ctx.mapRoot.Collision }
	local first = rand(0, 2 * math.pi) -- so that a bot with room all round goes any way
	local best, bestRoom = Vector3.zero, -1
	for i = 0, 7 do
		local a = first + i * math.pi / 4
		local dir = Vector3.new(math.cos(a), 0, math.sin(a))
		local hit = workspace:Raycast(pos, dir * 2.5 * S, p)
		local room = if hit then (hit.Position - pos).Magnitude else 2.5 * S
		if room > bestRoom + 0.01 then
			best, bestRoom = dir, room
		end
	end
	return best
end

local function stepOut(m, pos: Vector3, now: number)
	m.fails, m.freeDir, m.freeUntil = 0, roomiest(pos), now + 0.6
end

-- Nowhere in the vat is worth going to while it floods.
local function dry(goal: Vector3?): Vector3?
	return if goal and Goo.danger() and Goo.holds(goal) then nil else goal
end

local function roam(u, m, hum: Humanoid, root: BasePart, dt: number)
	local now = os.clock()
	local pos = root.Position
	local out = Goo.wayOut(hum)
	if out then
		m.goal, m.path, m.objective, m.holdUntil = nil, nil, nil, 0
		moveToward(hum, root, out)
		aimSpring(m, math.atan2(-out.X, -out.Z), 0, dt)
		return
	end
	if m.objective and not m.pathBusy then
		local at, r = ctx.goal(u)
		local moved = if at then (at - m.objective).Magnitude else math.huge
		if moved > CHASE then
			-- someone walking off with the core: stay after them; a hill that hopped: think again
			local follow = moved < T.Hill.minHop
			m.objective = if follow then at else nil
			m.goal = if follow then at + Vector3.new(rand(-r, r), 0, rand(-r, r)) else nil
			m.path, m.holdUntil = nil, 0
		end
	end
	if now < m.holdUntil then
		-- holding the hill, or by the teammate with the core: stand and look around for a moment
		moveToward(hum, root, Vector3.zero)
		aimSpring(m, m.holdYaw + m.tremYaw * 3, 0, dt)
		return
	end
	if m.fails >= 2 then
		-- no way to anywhere, twice running: most likely up against a wall, where a way can't start. Step into the open first
		stepOut(m, pos, now)
	end
	if now < m.freeUntil then
		moveToward(hum, root, m.freeDir)
		aimSpring(m, math.atan2(-m.freeDir.X, -m.freeDir.Z), 0, dt)
		return
	end
	if not m.goal and now >= m.pathWait then
		-- the hill or the core first; or chase the last place an enemy was seen for a few seconds; or fetch something useful; or
		-- wander to a hot spot
		m.objective = nil
		local prize = if rng:NextNumber() < 0.65 then ctx.pickup(u) else nil
		m.goal = dry(pickObjective(u, m)) or dry(if m.lastSeen and now - m.lastSeenAt < 4 then m.lastSeen else prize) or dry(pickGoal(u))
		m.path = nil
	end
	if m.path and m.gates ~= Shutters.version + Goo.version then
		m.goal = dry(m.goal) -- Whirligig's vat is about to flood, or has drained
		m.path = nil -- Palmside's shop grates are about to swap, or have: the way may be shut now, or a shorter one open
	end
	local ahead = m.path and m.path[m.wp]
	if ahead and Vector2.new(ahead.Position.X - pos.X, ahead.Position.Z - pos.Z).Magnitude > FAR and now - m.farAt > 2 then
		m.farAt = now
		m.path = nil -- it starts where the bot no longer is (thrown, or put elsewhere): find the way from here
	end
	if m.goal and not m.path and not m.pathBusy then
		computePath(m, pos, m.goal)
	end
	local dir = Vector3.zero
	if m.path and m.path[m.wp] then
		local wpt = m.path[m.wp]
		local off = wpt.Position - pos
		if Vector2.new(off.X, off.Z).Magnitude < 2 then
			m.wp += 1
			if wpt.Action == Enum.PathWaypointAction.Jump or wpt.Label == "Hop" then
				hum.Jump = true
			end
		end
		dir = off
		if not m.path[m.wp] then
			m.goal, m.path = nil, nil -- arrived
			if m.objective and ctx.atGoal(u) then
				m.holdUntil, m.holdYaw = now + rand(1, 3), rand(-math.pi, math.pi)
			end
		end
	elseif m.goal and not m.pathBusy then
		m.goal = nil
	end
	moveToward(hum, root, dir)
	-- look where we're going, with a little wander
	if dir.Magnitude > 0.1 then
		aimSpring(m, math.atan2(-dir.X, -dir.Z) + m.tremYaw * 3, 0, dt)
	end
	-- unstick: if the next waypoint isn't getting nearer, jump, step into the open and pick a new goal. Bots that slide along
	-- what holds them do move, so how far they moved says little.
	local way = m.path and m.path[m.wp]
	if way then
		local left = Vector2.new(way.Position.X - pos.X, way.Position.Z - pos.Z).Magnitude
		if way ~= m.way or left < m.wayLeft - GAIN then
			m.way, m.wayLeft, m.wayAt = way, left, now
		elseif now - m.wayAt > GAIN_TIME then
			hum.Jump = true
			m.goal, m.path, m.way = nil, nil, nil
			stepOut(m, pos, now)
		end
	end
end

local function fight(u, m, hum: Humanoid, root: BasePart, eye: Vector3, dt: number)
	local now = os.clock()
	local t = m.target
	local p, v = perceive(t, D.perceive)
	if not p then
		return
	end
	local P = m.persona
	-- surprise: when the target reverses, starts, stops or jumps, keep aiming along the old line for a moment
	if now >= m.frozenUntil then
		if m.wasFrozen then -- caught up: start again from what they see now, or the old line would surprise them forever
			m.wasFrozen = false
			m.lastVel, m.lastPos = v, p
		end
		local sp, lsp = Vector2.new(v.X, v.Z).Magnitude, Vector2.new(m.lastVel.X, m.lastVel.Z).Magnitude
		local reversed = sp > 2 * S and lsp > 2 * S and (v.X * m.lastVel.X + v.Z * m.lastVel.Z) / (sp * lsp) < 0.2
		local startStop = (sp > 3 * S and lsp < 0.8 * S) or (sp < 0.8 * S and lsp > 3 * S)
		local hopped = v.Y - m.lastVel.Y > 3.5 * S
		if reversed or startStop or hopped then
			m.frozenUntil, m.wasFrozen = now + D.surprise * P.react * rand(0.8, 1.2), true
			m.freezePos, m.freezeVel, m.freezeT = m.lastPos, m.lastVel, now
		else
			m.lastVel, m.lastPos = v, p
		end
	end
	local aim
	if now < m.frozenUntil then
		local k = now - m.freezeT
		aim = Vector3.new(m.freezePos.X + m.freezeVel.X * k, m.freezePos.Y, m.freezePos.Z + m.freezeVel.Z * k)
	else
		local lead = D.lead * D.perceive
		local gun = ctx.held(u)
		if gun.projectile == "disc" then -- slow enough that people aim ahead of them, more or less
			lead += D.lead * (p - eye).Magnitude / T.Projectiles.disc.speed
		end
		aim = Vector3.new(p.X + v.X * lead, p.Y, p.Z + v.Z * lead)
	end
	local tst = ctx.state[t]
	-- aim at the chest, or the head once the shield is down (for the bots that go for it)
	local feet = Hitbox.rootHeight(t.Character) -- positions are the root part's, and its height varies between avatars
	aim += Vector3.new(0, (if m.aimHead and tst and tst.shield <= 0 then Hitbox.headHeight() else Hitbox.CHEST) - feet, 0)
	local off = aim - eye
	local hd = Vector2.new(off.X, off.Z).Magnitude
	local dist = off.Magnitude
	local trueYaw, truePitch = math.atan2(-off.X, -off.Z), math.atan2(off.Y, hd)
	local easy = ctx.isEasy(t)
	local tremor = if easy then EASY.tremor else 1
	aimSpring(m, trueYaw + m.tremYaw * tremor, truePitch + m.tremPitch * tremor, dt)
	local err = math.sqrt(wrap(trueYaw - m.yaw) ^ 2 + (truePitch - m.pitch) ^ 2)

	-- movement: strafe runs, standing shots, pushing in or backing off
	if now > m.planUntil then
		local r = rng:NextNumber()
		m.plan = if r < D.strafe * P.strafe then "strafe" elseif r < 0.85 then "stand" else "push"
		m.planUntil = now + rand(0.4, 1.4)
		m.planDir = if rng:NextNumber() < 0.5 then 1 else -1
		m.planStart = now
		if m.plan == "strafe" and rng:NextNumber() < D.jumpChance * 3 then
			hum.Jump = true
		end
	end
	local toT = Vector3.new(off.X, 0, off.Z)
	toT = if toT.Magnitude > 0.01 then toT.Unit else Vector3.zero
	local side = Vector3.new(-toT.Z, 0, toT.X)
	local move = Vector3.zero
	chooseGun(u, m, dist)
	local def = ctx.held(u)
	local lo, hi = def.botRange[1] * P.range, def.botRange[2] * math.min(1, P.range)
	if m.plan == "strafe" then
		move += side * m.planDir
	elseif m.plan == "push" and dist > math.max(lo, 4 * S) * 1.3 then
		move += toT * 0.8
	end
	if dist > hi then
		move += toT
	elseif dist < lo * 0.6 then
		move -= toT
	end
	if m.plan == "strafe" and root.AssemblyLinearVelocity.Magnitude < 0.5 * S and now - m.planStart > 0.25 then
		m.planDir = -m.planDir -- ran into a wall
	end
	-- keep fighting, but work your way onto the hill, or a core nobody has, while you do (if it is on this level)
	local claim = ctx.claim(u)
	if claim and P.aggression > 0.2 then
		local way = claim - root.Position
		local flat = Vector3.new(way.X, 0, way.Z)
		if flat.Magnitude < 22 * S and flat.Magnitude > 0.1 and math.abs(way.Y + Hitbox.rootHeight(u.Character)) < 1.5 * S then
			move = move * 0.4 + flat.Unit
		end
	end
	-- caught wading: keep fighting, but make for the edge and hop out, unless the hill is in there
	local out = if P.aggression < 0.9 and not ctx.atGoal(u) then Water.wayOut(hum) else nil
	if out then
		move = move * 0.3 + out
		if rng:NextNumber() < WADE_HOPS * dt then
			hum.Jump = true
		end
	end
	local dryWay = Goo.wayOut(hum)
	if dryWay then -- the vat is flooding: keep shooting, but get out
		move = dryWay
	end
	local danger = ctx.threat(u, root.Position)
	if danger then -- a grenade at your feet: get away from it
		local away = root.Position - danger
		move = Vector3.new(away.X, 0, away.Z)
	end
	moveToward(hum, root, move)

	-- shooting: start once the aim is close, not perfect, so the opening shots often miss
	if err < D.fireCone and dist < math.min(80 * S, def.botRange[2] * 1.4, def.range) and now >= m.pauseUntil then
		local targetFeet = Vector3.new(p.X, p.Y - feet, p.Z)
		if dist > 10 * S and not def.power then -- tap-fire at range instead of holding the trigger
			if m.burstUntil == 0 then
				m.burstUntil = now + rand(0.35, 0.8)
			end
			if now < m.burstUntil then
				shoot(u, m, eye, dist, targetFeet)
			else
				m.burstUntil, m.pauseUntil = 0, now + rand(0.15, 0.35)
			end
		else
			shoot(u, m, eye, dist, targetFeet)
		end
	end
	if not easy then
		throwGrenade(u, m, eye, dist)
	end
	if dist < Party.melee().hitRange + 0.5 * S and def.kind ~= "blade" then
		ctx.melee(u)
	end
end

local function step(u, m, dt: number)
	local st = ctx.state[u]
	local char = u.Character
	if not st or not st.alive or not char or not char.Parent then
		return
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local root = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local eye = eyeOf(u)
	if not hum or not root or not eye then
		return
	end
	if ctx.isPaused() then
		hum:Move(Vector3.zero, false) -- the match is over: stand and wait
		playAnim(m, hum)
		return
	end
	-- slower with frost on them, wading or in goo, as players are on their own machines (client Movement.luau)
	local speed = T.walkSpeed * (1 - T.Chill.slow * (char:GetAttribute("Chill") or 0)) * Water.pace(hum) * Goo.pace(hum)
	if math.abs(hum.WalkSpeed - speed) > 0.01 then
		hum.WalkSpeed = speed
	end
	m.think -= dt
	if m.think <= 0 then
		m.think = rand(0.12, 0.2)
		scan(u, m, eye)
	end
	m.tremT -= dt
	if m.tremT <= 0 then
		m.tremT = rand(0.25, 0.6)
		m.tremYawT = rand(-1, 1) * D.tremor * m.persona.aim
		m.tremPitchT = rand(-1, 1) * D.tremor * m.persona.aim * 0.6
	end
	local tk = math.min(1, dt * 5)
	m.tremYaw += (m.tremYawT - m.tremYaw) * tk
	m.tremPitch += (m.tremPitchT - m.tremPitch) * tk

	local engaged = m.target and ctx.state[m.target] and ctx.state[m.target].alive and m.visible and os.clock() >= m.reactAt
	if engaged then
		fight(u, m, hum, root, eye, dt)
	else
		roam(u, m, hum, root, dt)
	end
	m.pads = m.pads or Pads.rider(Pads.list(ctx.mapRoot), true)
	Orrery.shove(ctx.mapRoot, hum, root)
	Pads.steady(hum, root)
	Float.lift(hum, root, dt)
	m.pads.step(hum, root)
	-- face the aim direction: the body turns with the yaw, and clients tilt the gun and head by Pitch
	if math.abs((char:GetAttribute("Pitch") or 0) - m.pitch) > 0.04 then
		char:SetAttribute("Pitch", m.pitch)
	end
	root.CFrame = CFrame.new(root.Position) * CFrame.fromEulerAnglesYXZ(0, m.yaw, 0)
	playAnim(m, hum)
end

local acc = 0
RunService.Heartbeat:Connect(function(dt)
	if not ctx then
		return
	end
	acc += dt
	if acc >= 0.05 then
		acc = 0
		record(os.clock())
	end
	for u, m in bots do
		if m.yaw ~= nil then
			step(u, m, dt)
		end
	end
end)

return Bots
