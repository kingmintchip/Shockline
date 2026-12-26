-- Shockline Roblox test: the player's side. Aiming, shooting, swapping, melee, crouch, jump pads and the HUD.
-- Shots are raycast here, so hits feel instant; the server re-checks every hit before it counts (see the server Main).
-- Recoil only moves the gun model, never your aim (a standing Shockline rule).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Debris = game:GetService("Debris")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Remotes = Shared:WaitForChild("Remotes")
local S = T.S

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

-- ---------------------------------------------------------------- state
local slot = 1
local ammo = {} -- [id] = { mag, reserve }, predicted here, corrected by the server
for _, id in T.Loadout do
	local d = T.Weapons[id]
	ammo[id] = { mag = d.mag, reserve = d.reserve }
end
local firing = false
local triggerFresh = false
local nextShot = 0
local burstLeft = 0
local reloadingUntil = 0
local zoomed = false
local crouched = false
local kick = 0 -- gun model kick, decays every frame

local function weapon()
	return T.Weapons[T.Loadout[slot]]
end

-- ---------------------------------------------------------------- HUD
local gui = Instance.new("ScreenGui")
gui.Name = "ShocklineHud"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.Parent = player:WaitForChild("PlayerGui")

local function label(parent: Instance, props): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.GothamBold
	l.TextColor3 = Color3.new(1, 1, 1)
	l.TextStrokeTransparency = 0.5
	for k, v in props do
		(l :: any)[k] = v
	end
	l.Parent = parent
	return l
end

local function bar(y: number, color: Color3): (Frame, Frame)
	local back = Instance.new("Frame")
	back.AnchorPoint = Vector2.new(0.5, 0)
	back.Position = UDim2.new(0.5, 0, 0, y)
	back.Size = UDim2.fromOffset(320, 12)
	back.BackgroundColor3 = Color3.fromRGB(20, 24, 40)
	back.BackgroundTransparency = 0.3
	back.BorderSizePixel = 0
	back.Parent = gui
	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = color
	fill.BorderSizePixel = 0
	fill.Parent = back
	return back, fill
end
local _, shieldFill = bar(18, Color3.fromRGB(80, 230, 255))
local _, healthFill = bar(34, Color3.fromRGB(255, 120, 90))

local ammoText = label(gui, { AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -24, 1, -20), Size = UDim2.fromOffset(300, 40), TextSize = 34, TextXAlignment = Enum.TextXAlignment.Right })
local weaponText = label(gui, { AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -24, 1, -60), Size = UDim2.fromOffset(300, 20), TextSize = 16, TextXAlignment = Enum.TextXAlignment.Right })
local scoreText = label(gui, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -24, 0, 16), Size = UDim2.fromOffset(300, 44), TextSize = 18, TextXAlignment = Enum.TextXAlignment.Right, TextYAlignment = Enum.TextYAlignment.Top })
local centerText = label(gui, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.35), Size = UDim2.fromOffset(600, 80), TextSize = 30, Text = "" })
local feed = Instance.new("Frame")
feed.BackgroundTransparency = 1
feed.Position = UDim2.fromOffset(20, 60)
feed.Size = UDim2.fromOffset(420, 200)
feed.Parent = gui
local list = Instance.new("UIListLayout")
list.SortOrder = Enum.SortOrder.LayoutOrder
list.Parent = feed

-- Crosshair: a small ring with a dot, Shockline cyan.
local cross = Instance.new("Frame")
cross.AnchorPoint = Vector2.new(0.5, 0.5)
cross.Position = UDim2.fromScale(0.5, 0.5)
cross.Size = UDim2.fromOffset(26, 26)
cross.BackgroundTransparency = 1
cross.Parent = gui
local ring = Instance.new("UIStroke")
ring.Color = Color3.fromRGB(120, 240, 255)
ring.Thickness = 2
ring.Parent = cross
local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(1, 0)
corner.Parent = cross
local dot = Instance.new("Frame")
dot.AnchorPoint = Vector2.new(0.5, 0.5)
dot.Position = UDim2.fromScale(0.5, 0.5)
dot.Size = UDim2.fromOffset(4, 4)
dot.BackgroundColor3 = Color3.fromRGB(120, 240, 255)
dot.BorderSizePixel = 0
dot.Parent = cross
local hitMark = label(gui, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(40, 40), TextSize = 36, Text = "×", TextTransparency = 1, TextStrokeTransparency = 1 })
local hurt = Instance.new("Frame")
hurt.Size = UDim2.fromScale(1, 1)
hurt.BackgroundColor3 = Color3.fromRGB(255, 40, 40)
hurt.BackgroundTransparency = 1
hurt.BorderSizePixel = 0
hurt.ZIndex = 0
hurt.Parent = gui
local hitFade, hurtFade, centerUntil = 0, 0, 0

local function centerMsg(text: string, seconds: number)
	centerText.Text = text
	centerUntil = os.clock() + seconds
end

local function addFeed(killer: string, victim: string, how: string)
	local l = label(feed, { Size = UDim2.fromOffset(420, 22), TextSize = 16, TextXAlignment = Enum.TextXAlignment.Left,
		Text = if killer ~= "" and killer ~= victim then `{killer}  [{how}]  {victim}` else `{victim} died` })
	l.LayoutOrder = math.floor(os.clock() * 100)
	Debris:AddItem(l, 6)
end

local function refreshAmmo()
	local d = weapon()
	local a = ammo[d.id]
	ammoText.Text = if os.clock() < reloadingUntil then "RELOADING" else `{a.mag}  /  {a.reserve}`
	weaponText.Text = d.name
end

-- ---------------------------------------------------------------- gun model (placeholder block gun, or an imported one)
local gun: Model? = nil
local function makeGun(id: string): Model
	local models = ReplicatedStorage:FindFirstChild("ShocklineModels")
	local src = models and models:FindFirstChild(id)
	local m: Model
	if src and src:IsA("Model") then
		m = src:Clone()
	else
		m = Instance.new("Model")
		local body = Instance.new("Part")
		body.Size = if id == "carbine" then Vector3.new(0.07, 0.11, 0.6) * S else Vector3.new(0.05, 0.11, 0.24) * S
		body.Color = Color3.fromRGB(235, 232, 225)
		body.Material = Enum.Material.SmoothPlastic
		body.Parent = m
		local stripe = Instance.new("Part")
		stripe.Size = body.Size * Vector3.new(1.05, 0.25, 0.6)
		stripe.Color = Color3.fromRGB(255, 106, 31)
		stripe.Material = Enum.Material.Neon
		stripe.CFrame = body.CFrame * CFrame.new(0, body.Size.Y * 0.2, 0)
		stripe.Parent = m
		local w = Instance.new("WeldConstraint")
		w.Part0, w.Part1 = body, stripe
		w.Parent = body
		m.PrimaryPart = body
	end
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.CastShadow = false
		end
	end
	m.Parent = camera
	return m
end
local function equip()
	if gun then
		gun:Destroy()
	end
	gun = makeGun(T.Loadout[slot])
	refreshAmmo()
end

local function muzzle(): Vector3
	return (camera.CFrame * CFrame.new(0.26 * S, -0.22 * S, -1.1 * S)).Position
end

-- ---------------------------------------------------------------- tracers
local function tracer(from: Vector3, to: Vector3, color: Color3)
	local len = (to - from).Magnitude
	if len < 0.5 then
		return
	end
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Size = Vector3.new(0.05, 0.05, len)
	p.CFrame = CFrame.lookAt((from + to) / 2, to)
	p.Parent = workspace
	task.spawn(function()
		for i = 1, 6 do
			p.Transparency = i / 6
			task.wait(1 / 60)
		end
		p:Destroy()
	end)
end

-- ---------------------------------------------------------------- shooting
local function shoot()
	local d = weapon()
	local a = ammo[d.id]
	local char = player.Character
	if not char or a.mag <= 0 or os.clock() < reloadingUntil then
		return false
	end
	a.mag -= 1
	local cf = camera.CFrame
	-- random spread inside a cone of d.spread radians
	local ang = math.random() * math.pi * 2
	local r = math.sqrt(math.random()) * d.spread
	local dir = (cf * CFrame.Angles(math.sin(ang) * r, math.cos(ang) * r, 0)).LookVector
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { char, camera }
	local res = workspace:Raycast(cf.Position, dir * d.range, params)
	local hitPos = if res then res.Position else cf.Position + dir * d.range
	Remotes.Fire:FireServer(cf.Position, dir, res and res.Instance, hitPos)
	tracer(muzzle(), hitPos, d.tracer)
	kick = math.min(kick + d.kick * 0.04, 0.25)
	refreshAmmo()
	return true
end

local function reload()
	local d = weapon()
	local a = ammo[d.id]
	if a.mag >= d.mag or a.reserve <= 0 or os.clock() < reloadingUntil then
		return
	end
	reloadingUntil = os.clock() + d.reload
	burstLeft = 0
	Remotes.Reload:FireServer()
	refreshAmmo()
	task.delay(d.reload, refreshAmmo)
end

local function swap(to: number?)
	slot = to or (slot % #T.Loadout) + 1
	burstLeft = 0
	reloadingUntil = 0
	nextShot = os.clock() + 0.25
	Remotes.Swap:FireServer(slot)
	equip()
end

-- ---------------------------------------------------------------- input
local function setZoom(on: boolean)
	zoomed = on
	camera.FieldOfView = if on then T.fov / weapon().zoom else T.fov
end

local function setCrouch(on: boolean)
	crouched = on
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.CameraOffset = if on then Vector3.new(0, -T.crouchDrop, 0) else Vector3.zero
		hum.WalkSpeed = if on then T.walkSpeed * T.crouchSpeedMult else T.walkSpeed
	end
end

local KEY_ACTIONS = {
	[Enum.KeyCode.R] = "reload", [Enum.KeyCode.ButtonX] = "reload",
	[Enum.KeyCode.Q] = "swap", [Enum.KeyCode.ButtonY] = "swap",
	[Enum.KeyCode.F] = "melee", [Enum.KeyCode.ButtonB] = "melee",
	[Enum.KeyCode.C] = "crouch", [Enum.KeyCode.LeftShift] = "crouch", [Enum.KeyCode.ButtonL3] = "crouch",
	[Enum.KeyCode.ButtonR3] = "zoom", [Enum.KeyCode.One] = "slot1", [Enum.KeyCode.Two] = "slot2",
}

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	local t = input.UserInputType
	if t == Enum.UserInputType.MouseButton1 or input.KeyCode == Enum.KeyCode.ButtonR2 then
		firing = true
		triggerFresh = true
	elseif t == Enum.UserInputType.MouseButton2 then
		setZoom(true)
	end
	local act = KEY_ACTIONS[input.KeyCode]
	if act == "reload" then
		reload()
	elseif act == "swap" then
		swap()
	elseif act == "slot1" then
		swap(1)
	elseif act == "slot2" then
		swap(2)
	elseif act == "melee" then
		Remotes.Melee:FireServer()
		kick = 0.3
	elseif act == "crouch" then
		setCrouch(true)
	elseif act == "zoom" then
		setZoom(not zoomed)
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.KeyCode == Enum.KeyCode.ButtonR2 then
		firing = false
	elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
		setZoom(false)
	end
	if KEY_ACTIONS[input.KeyCode] == "crouch" then
		setCrouch(false)
	end
end)

UserInputService.InputChanged:Connect(function(input, processed)
	if not processed and input.UserInputType == Enum.UserInputType.MouseWheel then
		swap()
	end
end)

-- ---------------------------------------------------------------- jump pads
-- Straight up, then a drift onto the catwalk once clear of its edge. Step off and on again to ride again.
local pads = {}
local function loadPads()
	local root = workspace:WaitForChild("ShocklineMap", 30)
	local markers = root and root:WaitForChild("Markers", 10)
	if not markers then
		return
	end
	for _, m in markers:GetChildren() do
		if m:GetAttribute("Kind") == "JumpPad" or m:GetAttribute("Kind") == "Lift" then
			table.insert(pads, { pos = m.Position, push = m:GetAttribute("Push"), lift = m:GetAttribute("Kind") == "Lift" })
		end
	end
end
task.spawn(loadPads)
local lastPad, padPush = nil, nil

local function padStep(hum: Humanoid, hrp: BasePart)
	local onGround = hum.FloorMaterial ~= Enum.Material.Air
	local feet = hrp.Position - Vector3.new(0, hum.HipHeight + hrp.Size.Y / 2, 0)
	if onGround then
		local here = nil
		for _, p in pads do
			local off = feet - p.pos
			if Vector2.new(off.X, off.Z).Magnitude < T.padRadius and math.abs(off.Y) < 1.5 then
				here = p
				break
			end
		end
		if here and here ~= lastPad then
			local up = if here.lift then T.padUp * 12.2 / 11.2 else T.padUp
			hrp.AssemblyLinearVelocity = Vector3.new(0, up, 0)
			hum:ChangeState(Enum.HumanoidStateType.Freefall)
			padPush = if here.push then { push = here.push, y = here.pos.Y + T.padRise } else nil
		end
		lastPad = here
	elseif padPush and feet.Y > padPush.y then
		local v = hrp.AssemblyLinearVelocity
		hrp.AssemblyLinearVelocity = Vector3.new(padPush.push.X * T.padDrift, v.Y, padPush.push.Z * T.padDrift)
		padPush = nil
	end
end

-- ---------------------------------------------------------------- every frame
RunService.RenderStepped:Connect(function(dt)
	local now = os.clock()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local alive = hum and hum.Health > 0

	-- fire: bursts for the Carbine, one shot per pull for the Pistol
	if alive then
		local d = weapon()
		if burstLeft > 0 and now >= nextShot then
			if shoot() then
				burstLeft -= 1
				nextShot = now + (if burstLeft > 0 then d.burstGap else d.cooldown)
			else
				burstLeft = 0
			end
		elseif firing and burstLeft == 0 and now >= nextShot and (d.mode ~= "semi" or triggerFresh) then
			triggerFresh = false
			if ammo[d.id].mag <= 0 then
				reload()
			elseif shoot() then
				burstLeft = d.burst - 1
				nextShot = now + (if burstLeft > 0 then d.burstGap else d.cooldown)
			end
		end
		if hrp then
			padStep(hum :: Humanoid, hrp)
		end
	end

	-- gun model: sits low right, kicks back on each shot, sways a little when walking
	if gun and gun.PrimaryPart then
		kick = math.max(0, kick - dt * 1.2)
		local bob = if hum and hum.MoveDirection.Magnitude > 0.1 then math.sin(now * 9) * 0.012 * S else 0
		local place = CFrame.new(0.26 * S, -0.27 * S + bob, -0.8 * S + kick * S) * CFrame.Angles(kick * 0.6, 0, 0)
		if zoomed then
			place = CFrame.new(0, -0.16 * S, -0.75 * S + kick * S)
		end
		gun:PivotTo(camera.CFrame * place)
		for _, p in gun:GetDescendants() do
			if p:IsA("BasePart") then
				p.LocalTransparencyModifier = if alive then 0 else 1
			end
		end
	end

	-- shields and health from the server
	if char then
		local sh = (char:GetAttribute("Shield") or T.maxShield) / T.maxShield
		local hp = (char:GetAttribute("Health") or T.maxHealth) / T.maxHealth
		shieldFill.Size = UDim2.fromScale(math.clamp(sh, 0, 1), 1)
		healthFill.Size = UDim2.fromScale(math.clamp(hp, 0, 1), 1)
		shieldFill.BackgroundColor3 = if sh <= 0 then Color3.fromRGB(255, 60, 60) else Color3.fromRGB(80, 230, 255)
	end

	local ls = player:FindFirstChild("leaderstats")
	local left = workspace:GetAttribute("TimeLeft") or 0
	local mode = workspace:GetAttribute("Mode") or ""
	local ts = workspace:GetAttribute("TeamScore")
	scoreText.Text = `{mode}  {string.format("%d:%02d", left // 60, left % 60)}\n`
		.. (if ts then `Ember {ts} Tide` elseif ls then `Kills {ls.Kills.Value} / {workspace:GetAttribute("ScoreLimit") or 15}` else "")

	hitFade = math.max(0, hitFade - dt * 4)
	hitMark.TextTransparency = 1 - hitFade
	hurtFade = math.max(0, hurtFade - dt * 2)
	hurt.BackgroundTransparency = 1 - hurtFade * 0.35
	if now > centerUntil then
		centerText.Text = ""
	end
	UserInputService.MouseIconEnabled = false
end)

-- ---------------------------------------------------------------- messages from the server
Remotes.Hud.OnClientEvent:Connect(function(kind: string, a, b, c)
	if kind == "ammo" then
		ammo[a] = { mag = b, reserve = c }
		refreshAmmo()
	elseif kind == "hit" then
		hitFade = 1
		hitMark.TextColor3 = if a then Color3.fromRGB(255, 80, 80) else Color3.new(1, 1, 1)
	elseif kind == "hurt" then
		hurtFade = 1
	elseif kind == "feed" then
		addFeed(a, b, c)
	elseif kind == "center" then
		centerMsg(a, b)
	end
end)

Remotes.ShotFx.OnClientEvent:Connect(function(shooter: Player, from: Vector3, to: Vector3, id: string)
	if shooter ~= player then
		local d = T.Weapons[id]
		tracer(from, to, if d then d.tracer else Color3.new(1, 1, 1))
	end
end)

-- ---------------------------------------------------------------- spawn
local function onCharacter(char: Model)
	slot = 1
	for _, id in T.Loadout do
		local d = T.Weapons[id]
		ammo[id] = { mag = d.mag, reserve = d.reserve }
	end
	burstLeft, reloadingUntil, nextShot = 0, 0, 0
	lastPad, padPush = nil, nil
	setZoom(false)
	camera.FieldOfView = T.fov
	char:WaitForChild("Humanoid")
	setCrouch(false)
	equip()
end
player.CharacterAdded:Connect(onCharacter)
if player.Character then
	task.spawn(onCharacter, player.Character)
end
