-- The fun part of Funhouse (rules in T.Party), drawn on this client only, from src/funhouse.js: heads that wobble on their
-- necks (Bobblehead), helmets that pop off and bounce (Bobblehead and Big Head), and bursts of confetti in place of a body
-- (Confetti Kills). In the browser the whole head comes off; here it stays on, for the content rating (Ragdolls.luau). The mess stays until the next match. How big heads and hands are is up to the server (BigParts.luau).
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local GunPose = require(Shared.Characters.GunPose)
local Party = require(Shared.Party)
local Flight = require(Shared.Projectiles)
local Float = require(Shared.Float)
local Audio = require(script.Parent.Audio)
local Quality = require(script.Parent.Quality)
local S = T.S
local B = T.Party.bobble
local C = T.Party.confetti

local Funhouse = {}

local function between(a: number, b: number): number
	return a + math.random() * (b - a)
end

-- ---------------------------------------------------------------- Bobblehead: heads on springs
type Bob = {
	neck: any, root: BasePart,
	x: number, z: number, vx: number, vz: number, -- how far it leans back and sideways, and how fast that changes
	pos: Vector3, vel: Vector3, acc: Vector3, yaw: number, walked: number, foot: number,
}
local bobs: { [Model]: Bob } = {}

local function lean(v: number): number
	return math.clamp(v, -0.6, 0.6)
end

-- poseFun in src/funhouse.js, in metres.
local function wobble(b: Bob, dt: number)
	local cf = b.root.CFrame
	local pos = cf.Position / S
	local _, yaw = cf:ToEulerAnglesYXZ()
	local vel = (pos - b.pos) / dt
	local acc = if vel.Magnitude > 60 then Vector3.zero else (vel - b.vel) / dt -- a leap that fast is a new place, not a push
	b.pos, b.vel = pos, vel
	b.acc = b.acc:Lerp(acc, math.min(1, dt * 14)) -- others' positions arrive in steps
	local fwd = b.acc:Dot(Vector3.new(-math.sin(yaw), 0, -math.cos(yaw)))
	local side = b.acc:Dot(Vector3.new(math.cos(yaw), 0, -math.sin(yaw)))
	local turn = (yaw - b.yaw + math.pi) % (2 * math.pi) - math.pi
	b.yaw = yaw
	-- the head lags behind: speed up and it tips back, stop and it nods, strafe and it leans out
	local wantX, wantZ = lean(-fwd * B.drive + b.acc.Y * B.drive * 0.5), lean(side * B.drive)
	b.vz += lean(turn * 3) * 3
	local speed = Vector2.new(vel.X, vel.Z).Magnitude
	b.walked += dt * math.min(speed, 20) * 1.7
	local foot = b.walked // math.pi
	if foot ~= b.foot and speed > 1.5 then -- a kick every footfall
		b.vz += if foot % 2 == 1 then 1.6 else -1.6
		b.vx += 0.9
	end
	b.foot = foot
	local n = math.ceil(dt * 120) -- the spring is stiff: small steps
	local h = dt / n
	for _ = 1, n do
		b.vx += (B.spring * (wantX - b.x) - B.damp * b.vx) * h
		b.x += b.vx * h
		b.vz += (B.spring * (wantZ - b.z) - B.damp * b.vz) * h
		b.z += b.vz * h
	end
	b.x, b.z = math.clamp(b.x, -0.9, 0.9), math.clamp(b.z, -0.9, 0.9)
	b.neck.inst.Transform *= CFrame.Angles(b.x, 0, b.z)
end

-- Every frame, after HeldGuns has posed everyone (RunService.PreSimulation).
function Funhouse.pose(dt: number)
	if not Party.has("bobble") or dt <= 0 then
		table.clear(bobs)
		return
	end
	for char in bobs do
		if not char:IsDescendantOf(workspace) then
			bobs[char] = nil
		end
	end
	local mine = Players.LocalPlayer.Character
	for _, d in CollectionService:GetTagged("ShocklineUnit") do
		local char = d :: Model
		local hum = char:FindFirstChildOfClass("Humanoid")
		if char == mine or not hum or hum.Health <= 0 or not char:IsDescendantOf(workspace) then
			continue
		end
		local b = bobs[char]
		if not b then
			local root = char:FindFirstChild("HumanoidRootPart") :: BasePart?
			local neck = GunPose.joint(char, "Neck", "Head")
			if not root or not neck then
				continue -- still loading
			end
			local _, yaw = root.CFrame:ToEulerAnglesYXZ()
			b = {
				neck = neck, root = root, x = 0, z = 0, vx = 0, vz = 0, pos = root.Position / S, vel = Vector3.zero, acc = Vector3.zero,
				yaw = yaw, walked = 0, foot = 0,
			}
			bobs[char] = b
		end
		wobble(b, dt)
	end
end

-- ---------------------------------------------------------------- helmets that pop off
local MOST_HELMETS = 40
type Loose = { model: Model, ball: BasePart?, still: number, fall: number, bounces: number }
local helmets: { Loose } = {}

-- The helmet over an avatar's head. The robots' helmets are their heads, so they have none to lose.
local function helmetPieces(body: Model, head: BasePart): { BasePart }
	local list = {}
	local armor = body:FindFirstChild("Armor")
	for _, d in if armor then armor:GetChildren() else {} do
		local w = d:FindFirstChildWhichIsA("Weld") or d:FindFirstChildWhichIsA("WeldConstraint")
		if w and (w :: any).Part0 == head then
			table.insert(list, d :: BasePart)
		end
	end
	return list
end

-- Knocks the helmet off `body` (the copy that Ragdolls.luau drops) in a puff of confetti. The head under it, which
-- Armor.luau hides, shows again and stays where it is. `away`: the way the blow went.
function Funhouse.popHelmet(body: Model, vel: Vector3, away: Vector3)
	local head = body:FindFirstChild("Head") :: BasePart?
	if not head then
		return
	end
	Funhouse.burst(head.CFrame.Position, vel, away, C.puff)
	local pieces = helmetPieces(body, head)
	if #pieces == 0 then
		return
	end
	head.Transparency = 0
	for _, d in head:GetChildren() do
		if d:IsA("Decal") then
			d.Transparency = 0
		end
	end
	local middle = Vector3.zero
	for _, p in pieces do
		middle += p.CFrame.Position / #pieces
	end
	local model = Instance.new("Model")
	model.Name = "LooseHelmet"
	local ball = Instance.new("Part")
	ball.Name = "Ball"
	ball.Shape = Enum.PartType.Ball
	ball.Size = Vector3.one * 2 * 0.21 * S * (Party.head())
	ball.CFrame = CFrame.new(middle)
	ball.Transparency = 1
	ball.CanQuery = false
	ball.CanTouch = false
	ball.CollisionGroup = "Ragdolls"
	ball.CustomPhysicalProperties = PhysicalProperties.new(0.7, 0.5, 0.75, 1, 100) -- rubbery
	ball.Parent = model
	model.PrimaryPart = ball
	for _, p in pieces do
		local c = p:Clone()
		for _, d in c:GetChildren() do
			if d:IsA("JointInstance") or d:IsA("Constraint") or d:IsA("WeldConstraint") or d:IsA("Attachment") then
				d:Destroy()
			end
		end
		c.Anchored = false
		c.CanCollide = false
		c.CanQuery = false
		c.CanTouch = false
		c.Massless = true
		c.CollisionGroup = "Ragdolls"
		c.CFrame = p.CFrame
		c.Parent = model
		local w = Instance.new("Weld")
		w.Part0, w.Part1 = ball, c
		w.C0 = ball.CFrame:ToObjectSpace(p.CFrame)
		w.Parent = c
		p.Transparency = 1
		for _, d in p:GetDescendants() do
			if d:IsA("Decal") then
				d.Transparency = 1
			end
		end
	end
	model.Parent = workspace
	Float.hold(ball)
	ball.AssemblyLinearVelocity = vel * 0.4 + away * 2.5 * S
		+ Vector3.new(between(-1.2, 1.2) * S, B.pop * between(0.85, 1.15), between(-1.2, 1.2) * S)
	ball.AssemblyAngularVelocity = Vector3.new(between(-1, 1), between(-0.3, 0.3), between(-1, 1)) * 12
	table.insert(helmets, { model = model, ball = ball, still = 0, fall = 0, bounces = 0 })
	Audio.at("boing", middle)
	while #helmets > math.max(4, MOST_HELMETS * Quality.level()) do
		(table.remove(helmets, 1) :: Loose).model:Destroy()
	end
end

-- One that has come to rest is only scenery: no more physics.
local function settle(h: Loose)
	for _, d in h.model:GetChildren() do
		if d:IsA("BasePart") then
			d.Anchored = true
		end
	end
	(h.ball :: BasePart).CanCollide = false
	h.ball = nil
end

local function stepHelmets(dt: number)
	for i = #helmets, 1, -1 do
		local h = helmets[i]
		if not h.ball then
			continue
		elseif not h.ball:IsDescendantOf(workspace) then -- fell out of the world
			h.model:Destroy()
			table.remove(helmets, i)
			continue
		end
		local up = h.ball.AssemblyLinearVelocity.Y
		if up < 0 then
			h.fall = math.min(h.fall, up)
		else
			if h.fall < -2.5 * S and h.bounces < 6 then -- it has just come off the floor
				h.bounces += 1
				Audio.at("boing", h.ball.Position, 0.8)
			end
			h.fall = 0
		end
		h.still = if h.ball.AssemblyLinearVelocity.Magnitude < 0.45 * S then h.still + dt else 0
		if h.still > 0.5 then
			settle(h)
		end
	end
end

-- ---------------------------------------------------------------- confetti
local SIZE = Vector3.new(0.5, 0.3, 0.04)
local AWAY = CFrame.new(0, -500, 0)
type Scrap = { part: BasePart, pos: Vector3, vel: Vector3, turn: CFrame, axis: Vector3, spin: number, phase: number, age: number }
local scraps: { BasePart } = {} -- every one there is, used in turn: the oldest on the floor makes way for the newest
local nextScrap = 1
local flying: { [BasePart]: Scrap } = {}
local mess = Instance.new("Folder")
mess.Name = "Confetti"

local function takeScrap(): BasePart
	local most = math.max(C.pieces, math.floor(C.most * Quality.level()))
	if nextScrap > most then
		nextScrap = 1
	end
	local p = scraps[nextScrap]
	if not p then
		p = Instance.new("Part")
		p.Size = SIZE
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Material = Enum.Material.Neon
		p.Color = C.colors[nextScrap % #C.colors + 1]
		p.Parent = mess
		scraps[nextScrap] = p
	end
	nextScrap += 1
	return p
end

-- A body bursts. `away`: the way the blow went, or zero. `pieces`: how many scraps, if not the full C.pieces.
function Funhouse.burst(middle: Vector3, vel: Vector3, away: Vector3, pieces: number?)
	mess.Parent = workspace
	for _ = 1, math.max(8, math.floor((pieces or C.pieces) * Quality.level())) do
		local out = Vector3.new(between(-1, 1), between(-0.2, 1), between(-1, 1))
		out = if out.Magnitude > 0.01 then out.Unit else Vector3.yAxis
		local p = takeScrap()
		flying[p] = {
			part = p,
			pos = middle + Vector3.new(between(-0.3, 0.3), between(-0.7, 0.5), between(-0.3, 0.3)) * S,
			vel = out * C.speed * between(0.35, 1) + Vector3.new(0, between(1.5, 4.5) * S, 0) + away * between(0.5, 2.5) * S + vel * 0.3,
			turn = CFrame.Angles(between(0, 6.3), between(0, 6.3), between(0, 6.3)),
			axis = Vector3.new(between(-1, 1), between(-1, 1), between(-1, 1) + 1e-3).Unit, spin = between(6, 18), phase = between(0, 6.3), age = 0,
		}
	end
end

-- Paper: a sharp pop, then it flutters down and lies flat where it lands.
local function stepScraps(dt: number)
	if not next(flying) then
		return
	end
	local map = workspace:FindFirstChild("ShocklineMap")
	local params = if map then Flight.mapParams(map) else nil
	local h = math.min(dt, 1 / 30)
	local parts, places = {}, {}
	for p, s in flying do
		s.age += h
		local v = s.vel - Vector3.new(0, T.gravity * Float.weight(s.pos) * 0.55 * h, 0)
		v *= math.exp(-(if s.age < 0.25 then 1.2 else 3.2) * h)
		s.vel = Vector3.new(v.X, math.max(v.Y, -1.6 * S), v.Z)
		local move = s.vel * h + Vector3.new(math.sin(s.age * 6 + s.phase), 0, math.cos(s.age * 5 + s.phase)) * 0.35 * S * h
		local hit = if params then workspace:Raycast(s.pos, move, params) else nil
		s.turn = CFrame.fromAxisAngle(s.axis, s.spin * h) * s.turn
		local at: CFrame
		if hit and hit.Normal.Y > 0.5 then
			local up = hit.Normal
			local across = up:Cross(Vector3.new(math.cos(s.phase), 0, math.sin(s.phase))).Unit
			at = CFrame.fromMatrix(hit.Position + up * (0.03 + 0.02 * math.random()), across, across:Cross(up), up) -- its thin side is Z
			flying[p] = nil
		elseif hit then
			s.vel *= 0.3 -- a wall: slide down it
			s.pos += Vector3.new(0, math.min(0, move.Y), 0)
			at = s.turn + s.pos
		else
			s.pos += move
			at = s.turn + s.pos
		end
		if s.age > C.maxAir or s.pos.Y < -40 * S then
			flying[p] = nil
		end
		table.insert(parts, p)
		table.insert(places, at)
	end
	workspace:BulkMoveTo(parts, places, Enum.BulkMoveMode.FireCFrameChanged)
end

-- ----------------------------------------------------------------
-- Every frame.
function Funhouse.step(dt: number)
	stepHelmets(dt)
	stepScraps(dt)
end

-- Sweeps up, for a new match or a new map.
function Funhouse.clear()
	for _, h in helmets do
		h.model:Destroy()
	end
	table.clear(helmets)
	table.clear(flying)
	for _, p in scraps do
		p.CFrame = AWAY
	end
	nextScrap = 1
end

function Funhouse.start()
	workspace:GetAttributeChangedSignal("Phase"):Connect(function()
		if workspace:GetAttribute("Phase") == "Playing" then
			Funhouse.clear()
		end
	end)
	workspace.ChildRemoved:Connect(function(d: Instance)
		if d.Name == "ShocklineMap" then
			Funhouse.clear() -- the floor it all lay on has gone
		end
	end)
end

return Funhouse
