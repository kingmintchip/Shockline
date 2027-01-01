-- Studio only, never in the game: the camera, the player's hands and the posed figures for CaptureServer.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local GunPose = require(Shared.Characters.GunPose)
local Hitbox = require(Shared.Characters.Hitbox)
local Guns = require(Shared.Weapons.Guns)
local Shots = require(Shared:WaitForChild("CaptureShots"))
local Weapons = require(script.Parent.Weapons)
local S = T.S

local SLATE = 0.5
local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local shot: any = nil
local start = 0 -- when its first frame is shown, by os.clock
local targets: { Model } = {}
local lookDir: Vector3? = nil
local struck = false

-- ---------------------------------------------------------------- the screen
local cover = Instance.new("ScreenGui")
cover.Name = "CaptureCover"
cover.IgnoreGuiInset = true
cover.DisplayOrder = 10000
cover.ResetOnSpawn = false
cover.Enabled = false
local sheet = Instance.new("Frame")
sheet.Size = UDim2.fromScale(1, 1)
sheet.BorderSizePixel = 0
sheet.Parent = cover
cover.Parent = player:WaitForChild("PlayerGui")

local hidden: { [Instance]: boolean } = {} -- what we switched off, to switch it back on

local function hideAll()
	for _, d in player.PlayerGui:GetChildren() do
		if d:IsA("ScreenGui") and d ~= cover and d.Enabled then
			d.Enabled = false
			hidden[d] = true
		end
	end
	for _, d in workspace:GetDescendants() do
		if d:IsA("BillboardGui") then
			local sign = shot and shot.signs and d.Parent and d.Parent:GetAttribute("Kind") == "weapon"
			if sign and hidden[d] then
				d.Enabled = true -- the countdown over a weapon pad
				hidden[d] = nil
			elseif d.Enabled and not sign then
				d.Enabled = false -- names and markers over heads
				hidden[d] = true
			end
		end
	end
end

local function chrome(on: boolean)
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, on)
	end)
	pcall(function()
		StarterGui:SetCore("TopbarEnabled", on)
	end)
end

-- ---------------------------------------------------------------- the camera
local function v3(t): Vector3
	return Vector3.new(t[1], t[2], t[3]) * S
end

-- A smooth curve through four values, at `u` between the middle two.
local function curve(a: any, b: any, c: any, d: any, u: number): any
	return b * 1 + (c - a) * (0.5 * u) + (a * 2 - b * 5 + c * 4 - d) * (0.5 * u * u) + (b * 3 - a - c * 3 + d) * (0.5 * u * u * u)
end

local function onPath(keys, t: number): (CFrame, number)
	local i = 1
	while i < #keys - 1 and t >= keys[i + 1][1] do
		i += 1
	end
	local k = { keys[math.max(1, i - 1)], keys[i], keys[math.min(#keys, i + 1)], keys[math.min(#keys, i + 2)] }
	local span = k[3][1] - k[2][1]
	local u = if span > 0 then math.clamp((t - k[2][1]) / span, 0, 1) else 0
	local eye = curve(v3(k[1][2]), v3(k[2][2]), v3(k[3][2]), v3(k[4][2]), u)
	local at = curve(v3(k[1][3]), v3(k[2][3]), v3(k[3][3]), v3(k[4][3]), u)
	return CFrame.lookAt(eye, at), k[2][4] + (k[3][4] - k[2][4]) * u
end

local function aliveHum(char: Model?): Humanoid?
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	return if hum and hum.Health > 0 then hum else nil
end

-- Turns the player's view towards `at`, a little late and never quite still, like a hand on a mouse.
local function aimAt(at: Vector3, t: number, dt: number, quick: number): number
	local eye = camera.CFrame.Position
	local want = (at - eye).Unit
	local dir = (lookDir or want):Lerp(want, 1 - math.exp(-quick * dt)).Unit
	lookDir = dir
	local sway = CFrame.Angles(0.0025 * math.sin(t * 2.3), 0.003 * math.sin(t * 1.7 + 1), 0)
	camera.CFrame = CFrame.lookAt(eye, eye + dir) * sway
	return math.acos(math.clamp(dir:Dot(want), -1, 1))
end

-- Is there nothing between the camera and `at`?
local function clear(at: Vector3): boolean
	local map = workspace:FindFirstChild("ShocklineMap")
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { map and map:FindFirstChild("Collision") :: any }
	local eye = camera.CFrame.Position
	local low = eye - Vector3.new(0, 0.3 * S, 0) -- the comet leaves the launcher below the eye
	return workspace:Raycast(eye, (at - eye) * 0.97, params) == nil and workspace:Raycast(low, (at - low) * 0.97, params) == nil
end

-- ---------------------------------------------------------------- playing by itself
local quarry: Model? = nil
local side, turnAt, hopAt = 1, 0, 0
local seen: { [Model]: { pos: Vector3, vel: Vector3 } } = {}

local function resetFight()
	quarry, side, turnAt, hopAt = nil, 1, 0.9, 1.4
	table.clear(seen)
end

-- Can we step this way: no wall, and floor no more than a low step down?
local function open(from: Vector3, dir: Vector3): boolean
	local map = workspace:FindFirstChild("ShocklineMap")
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { map and map:FindFirstChild("Collision") :: any }
	return workspace:Raycast(from, dir * 1.6 * S, params) == nil
		and workspace:Raycast(from + dir * 1.2 * S, Vector3.new(0, -1.6 * S, 0), params) ~= nil
end

local function fight(t: number, dt: number)
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local hum = aliveHum(player.Character)
	if not root or not hum then
		return
	end
	local eye, gun = camera.CFrame.Position, T.Weapons[shot.gun]
	-- how everyone moves, smoothed, to shoot ahead of them
	for _, m in targets do
		if aliveHum(m) then
			local pos, was = m:GetPivot().Position, seen[m]
			if was then
				local vel = (pos - was.pos) / math.max(dt, 1 / 240)
				was.vel = was.vel:Lerp(vel, 1 - math.exp(-10 * dt))
				was.pos = pos
			else
				seen[m] = { pos = pos, vel = Vector3.zero }
			end
		end
	end
	if not aliveHum(quarry) then
		quarry = nil
		local best = math.huge
		for _, m in targets do
			local d = (m:GetPivot().Position - eye).Magnitude
			if aliveHum(m) and d < best and clear(m:GetPivot().Position) then
				quarry, best = m, d
			end
		end
	end
	local foe = quarry
	if not foe or not seen[foe] then
		Weapons.setTrigger(false)
		aimAt(if lookDir then eye + lookDir * 10 else v3(shot.look), t, dt, 6)
		player:Move(Vector3.zero, false)
		return
	end
	local feet = seen[foe].pos - Vector3.new(0, Hitbox.rootHeight(foe), 0)
	local away = (feet - root.Position) * Vector3.new(1, 0, 1)
	local gap = away.Magnitude
	local fly = gun.kind == "projectile" and T.Projectiles[gun.projectile]
	local vel = seen[foe].vel * Vector3.new(1, 0, 1)
	local lead = if fly then vel * (gap / fly.speed) else Vector3.zero
	local bare = (foe:GetAttribute("Shield") or 0) <= 0
	local up = if shot.gun == "rocket" then 0.15 * S
		elseif shot.gun == "orb" then 0.9 * S
		elseif shot.gun == "carbine" and bare then Hitbox.headHeight()
		else Hitbox.CHEST
	local at = feet + lead + Vector3.new(0, up, 0)
	local off = aimAt(at, t, dt, 11)
	-- strafe, close in or back off, and hop now and then
	local ahead = away.Unit
	local across = Vector3.new(-ahead.Z, 0, ahead.X)
	if t > turnAt or not open(root.Position, across * side) then
		side, turnAt = -side, t + 0.7 + 0.5 * math.abs(math.sin(t * 7))
	end
	local near = shot.near * S
	local push = if gap > near * 1.2 then 1 elseif gap < near * 0.7 then -0.7 else 0
	local go = ahead * push + (if open(root.Position, across * side) then across * side * 0.8 else Vector3.zero)
	if push ~= 0 and not open(root.Position, ahead * math.sign(push)) then
		go = across * side
	end
	player:Move(if go.Magnitude > 0.05 and t > 0 then go.Unit else Vector3.zero, false)
	if t > hopAt and shot.gun ~= "blade" then
		hopAt = t + 2.1
		hum.Jump = true
	end
	if shot.gun == "blade" then
		if t > 0.5 and (Weapons.isLocked() or gap < T.Weapons.blade.hitRange) then
			Weapons.melee()
		end
		return
	end
	local reach = if shot.gun == "scatter" then 5 * S elseif shot.gun == "arc" then 14 * S else 60 * S
	Weapons.setTrigger(t > (if shot.rush then 0.9 else 0.5) and gap < reach and off < (if fly then 0.05 else 0.07) and clear(at))
end

local function firstPerson(t: number, dt: number)
	if shot.first == "fight" then
		fight(t, dt)
		return
	end
	local foe = targets[1]
	local live = aliveHum(foe) ~= nil
	local ahead = v3(shot.look)
	if shot.first == "shoot" then
		local off = 0
		if live then
			local feet = foe:GetPivot().Position - Vector3.new(0, Hitbox.rootHeight(foe), 0)
			local bare = (foe:GetAttribute("Shield") or 0) <= 0 -- shield first, then the head
			ahead = feet + Vector3.new(0, if bare and shot.gun ~= "chill" then Hitbox.headHeight() else Hitbox.CHEST, 0)
			off = aimAt(ahead, t, dt, 9)
		else
			aimAt(camera.CFrame.Position + (lookDir or camera.CFrame.LookVector) * 10, t, dt, 9)
		end
		Weapons.setTrigger(live and t > 0.7 and off < 0.05 and (shot.gun ~= "chill" or t < 4))
	elseif shot.first == "pad" then
		-- beside the enemy's feet: the blast throws them instead of killing them
		local spot = v3(shot.look) + Vector3.new(-2.3, 0, -0.4) * S
		local off = aimAt(spot, t, dt, 8)
		if not struck and t > 0.5 and off < 0.05 and clear(spot + Vector3.new(0, 0.3 * S, 0)) then
			struck = true
			Weapons.setTrigger(true)
			task.delay(0.1, Weapons.setTrigger, false)
		end
	elseif shot.first == "lane" then
		aimAt(ahead, t, dt, 10)
		local hum, root = aliveHum(player.Character), player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if hum and root and foe then
			local gap = (foe:GetPivot().Position - root.Position).Magnitude
			player:Move(if gap > T.meleeLunge.hitRange * 0.8 and t > 0.3 then Vector3.new(0, 0, 1) else Vector3.zero, false)
			if live and t > 0.3 and gap < T.meleeLunge.lungeRange * 0.92 then
				Weapons.melee() -- has its own wait between strikes
			end
		end
	elseif shot.first == "hip" then
		local after = shot.sweep and t > 1.2
		aimAt(if after then v3(shot.sweep) else ahead, t, dt, if after then 2.5 else 10)
		Weapons.setTrigger(t > 0.8 and t < (if shot.gun == "orb" then 0.9 else 2.6))
	end
end

-- ---------------------------------------------------------------- posed figures
type Figure = { rig: any, gun: Model?, support: Vector3?, chest: BasePart, glow: { { part: BasePart, color: Color3, material: Enum.Material } } }
local figures: { [Model]: Figure } = {}

local function setUp(char: Model): Figure?
	local rig, hand = GunPose.rig(char), char:FindFirstChild("RightHand") :: BasePart?
	local armor = char:FindFirstChild("Armor")
	if not rig or not hand or not armor then
		return nil
	end
	local f: Figure = { rig = rig, chest = char:FindFirstChild("UpperTorso") :: BasePart, glow = {} }
	for _, d in armor:GetChildren() do
		local mat = d:GetAttribute("Mat")
		if mat == "Visor" or mat == "ShieldGlow" then
			table.insert(f.glow, { part = d :: BasePart, color = (d :: BasePart).Color, material = (d :: BasePart).Material })
		end
	end
	local id = char:GetAttribute("CaptureGun")
	local models = ReplicatedStorage:FindFirstChild("ShocklineModels")
	local src = models and models:FindFirstChild(id)
	if src then
		local gun = Guns.withoutHands(src :: Model)
		gun.Name = "CaptureGun"
		gun:ScaleTo(1.2) -- as in HeldGuns.luau
		local grip = gun.PrimaryPart :: BasePart
		local at = GunPose.gunInHand(rig)
		gun:PivotTo(hand.CFrame * at)
		local w = Instance.new("Weld")
		w.Part0, w.Part1, w.C0 = hand, grip, at
		w.Parent = grip
		gun.Parent = char
		f.gun = gun
		local support = grip:FindFirstChild("SupportHand") :: Attachment?
		local p = support and support.CFrame.Position
		f.support = if p and p.Z < -0.27 * S then Vector3.new(p.X, p.Y, -0.27 * S) else p
	end
	return f
end

-- Before the physics step: a gun held low, and the head up to look ahead.
local function poseFigures()
	local folder = workspace:FindFirstChild("CaptureFigures")
	for char in figures do
		if not char:IsDescendantOf(workspace) then
			figures[char] = nil
		end
	end
	for _, d in if folder then folder:GetChildren() else {} do
		local char = d :: Model
		local f = figures[char] or setUp(char)
		if not f then
			continue
		end
		figures[char] = f
		local rig, J = f.rig, f.rig.joints
		if f.gun then
			GunPose.apply(rig, { pitch = char:GetAttribute("CapturePitch"), support = f.support, oneHanded = char:GetAttribute("CaptureGun") == "blade" })
			local lower = rig.root.CFrame:ToObjectSpace(rig.lower.CFrame)
			local torso = lower * J.Waist.c0 * J.Waist.inst.Transform * J.Waist.c1:Inverse()
			local neckAt = (torso * J.Neck.c0).Position
			local head = CFrame.new(neckAt) * CFrame.Angles(-0.06, 0, 0) * CFrame.new(-J.Neck.c1.Position)
			J.Neck.inst.Transform = J.Neck.c0:Inverse() * (torso:Inverse() * head) * J.Neck.c1
		end
		if shot and shot.visor then
			local t = os.clock() - start - shot.visor
			-- off, two flickers, then on
			local lit = t > 0.35 or (t > 0 and t < 0.06) or (t > 0.14 and t < 0.2)
			for _, g in f.glow do
				g.part.Color = if lit then g.color else Color3.fromRGB(16, 24, 30)
				g.part.Material = if lit then g.material else Enum.Material.SmoothPlastic
			end
		end
	end
end
RunService.PreSimulation:Connect(function()
	if shot then
		poseFigures()
	end
end)

-- A plain wall behind the two icons that need one.
local wall: Part? = nil
local function setWall(color: { number }?)
	if wall then
		wall:Destroy()
		wall = nil
	end
	if color then
		local p = Instance.new("Part")
		p.Name = "CaptureWall"
		p.Anchored, p.CanCollide, p.CanQuery, p.CastShadow = true, false, false, false
		p.Material = Enum.Material.SmoothPlastic
		p.Color = Color3.fromRGB(color[1], color[2], color[3])
		p.Size = Vector3.new(40, 40, 0.1) * S
		p.Position = Vector3.new(0, 46, -4) * S
		p.Parent = workspace
		wall = p
	end
end

-- `dim`: turns down the lamps within 5 m of the first figure, which would burn out a body that stands right on them.
local dimmed: { [PointLight]: number } = {}
local function setDim(s: any)
	for light, was in dimmed do
		light.Brightness = was
	end
	table.clear(dimmed)
	if s and s.dim then
		for _, d in workspace:GetDescendants() do
			if d:IsA("PointLight") and d.Parent and d.Parent:IsA("BasePart") and (d.Parent.Position - v3(s.figures[1])).Magnitude < 5 * S then
				dimmed[d] = d.Brightness
				d.Brightness *= s.dim
			end
		end
	end
end

-- ---------------------------------------------------------------- every frame
-- Who should not be drawn: the player's body always, and the gun in their hands unless we look through their eyes.
local function hideSelf(gunToo: boolean)
	for _, d in if player.Character then player.Character:GetDescendants() else {} do
		if d:IsA("BasePart") then
			d.LocalTransparencyModifier = 1
		end
	end
	for _, d in camera:GetDescendants() do
		if d:IsA("BasePart") then
			d.LocalTransparencyModifier = if gunToo then 1 else 0
		end
	end
end

local lastSweep = 0
RunService:BindToRenderStep("ShocklineCapture", Enum.RenderPriority.Camera.Value + 5, function(dt)
	if not shot then
		return
	end
	local now = os.clock()
	local t = now - start
	cover.Enabled = t < 0
	sheet.BackgroundColor3 = Color3.fromRGB(255, 0, 255)
	if now - lastSweep > 0.1 then
		lastSweep = now
		hideAll()
	end
	hideSelf(shot.first == nil)
	if shot.first then
		firstPerson(math.max(0, t), dt)
	else
		camera.CameraType = Enum.CameraType.Scriptable
		local cf, fov = onPath(shot.cam, math.max(0, t))
		camera.CFrame, camera.FieldOfView = cf, fov
	end
end)

local function stop()
	shot = nil
	Weapons.setTrigger(false)
	setWall(nil)
	setDim(nil)
	camera.CameraType = Enum.CameraType.Custom
	camera.FieldOfView = 70
	Weapons.setZoom(false) -- puts the player's own field of view back
	for _, d in camera:GetDescendants() do
		if d:IsA("BasePart") then
			d.LocalTransparencyModifier = 0
		end
	end
end

local function onMessage(what: string, id: string?, who: { Model }?)
	stop()
	if what == "black" then
		chrome(false)
		hideAll()
		sheet.BackgroundColor3 = Color3.new(0, 0, 0)
		cover.Enabled = true
	elseif what == "play" then
		local s = Shots[id :: string]
		targets, lookDir, struck = who or {}, nil, false
		resetFight()
		setWall(s.stage)
		setDim(s)
		start = os.clock() + (if s.still then 0 else SLATE)
		shot = s
	else
		cover.Enabled = false
		chrome(true)
		for d in hidden do
			if d.Parent then
				(d :: any).Enabled = true
			end
		end
		table.clear(hidden)
	end
end
(Shared:WaitForChild("Capture") :: RemoteEvent).OnClientEvent:Connect(onMessage)
