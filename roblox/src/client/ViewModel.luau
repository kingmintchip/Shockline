-- The gun you see in your hands: the real one with gloves (ReplicatedStorage.ShocklineModels.<id>, built by
-- shared/Weapons/Guns.luau), or a plain block gun if the guns weren't imported.
-- Recoil only moves this model, never your aim (a standing Shockline rule).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Cosmetics = require(Shared.Cosmetics)
local Party = require(Shared.Party)
local Guns = require(Shared.Weapons.Guns)
local CoreLook = require(script.Parent.CoreLook)
local Effects = require(script.Parent.Effects)
local GunAnim = require(script.Parent.GunAnim)
local Patterns = require(script.Parent.Patterns)
local S = T.S

-- The block gun is placed by its middle and the real guns by their grip (their View attribute).
local BLOCK_VIEW = Vector3.new(0.26, -0.27, -0.8) * S
local BLOCK_MUZZLE = Vector3.new(0, 0.05, -0.3) * S

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local ViewModel = {}

local gun: Model? = nil
local gunId = ""
local parts: { BasePart } = {} -- every part of the gun, where it rests on the gun, and the piece it belongs to
local rests: { CFrame } = {}
local pieces: { string } = {}
local place = CFrame.new(BLOCK_VIEW) -- the gun from the camera, this frame
local kick = 0 -- decays every frame
local raise = 0 -- 1 just after a swap, 0 once the gun is up
local reloadStart, reloadTime = 0, 0
local meleeStart = -math.huge
local meleeUntil, stopUntil = 0, 0 -- the gun is held back during a lunge, and stops for a moment as it hits
local throwStart = -math.huge
local fireStart = -math.huge
local slashStart, slashSide = -math.huge, -1
local lungeUntil = 0 -- the blade stays cocked while you fly at someone
local spin = 0 -- how hard the Arc Repeater is shaking
local loaded = true -- is there a round in the gun to show?
local shownColor: Color3? = nil -- what the sleeve bands are painted
local shownHidden: boolean? = nil
local shownSkin: string?, shownTrim: string? = nil, nil

-- The core over an open right hand (the Carbine's), for Live Wire.
local function makeCore(models: Instance?): Model
	local m = CoreLook.make(0.17, Vector3.new(0, 0.07, -0.2) * S, false)
	local src = models and models:FindFirstChild("carbine") :: Model?
	local from = src and src.PrimaryPart
	if src and from then
		for _, d in src:GetChildren() do
			if d:GetAttribute("Piece") == "HandR" then
				local c = d:Clone() :: BasePart
				c:ClearAllChildren() -- its weld to the gun
				c.CFrame = from.CFrame:ToObjectSpace((d :: BasePart).CFrame)
				c.Parent = m
			end
		end
		m:SetAttribute("View", src:GetAttribute("View"))
	end
	return m
end

-- Big Hands: grows each glove about its own middle.
local function growHands(m: Model)
	local by = Party.handScale() * 0.6 -- less than on the body, or they would hide the arena
	if by <= 1 then
		return
	end
	for _, name in { "HandL", "HandR" } do
		local glove, middle = {}, Vector3.zero
		for _, d in m:GetDescendants() do
			if d:IsA("BasePart") and d:GetAttribute("Piece") == name then
				table.insert(glove, d)
				middle += d.Position
			end
		end
		for _, p in glove do
			local at = middle / #glove
			p.Size *= by
			p.CFrame = p.CFrame.Rotation + at + (p.Position - at) * by
		end
	end
end

local function makeGun(id: string): Model
	local models = ReplicatedStorage:FindFirstChild("ShocklineModels")
	local src = models and models:FindFirstChild(id)
	local m: Model
	if id == "core" then
		m = makeCore(models)
	elseif src and src:IsA("Model") then
		m = src:Clone()
	else
		m = Instance.new("Model")
		local body = Instance.new("Part")
		body.Size = if id == "pistol" then Vector3.new(0.05, 0.11, 0.24) * S else Vector3.new(0.07, 0.11, 0.6) * S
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
	growHands(m)
	m.Parent = camera
	return m
end

function ViewModel.equip(id: string)
	if gun then
		gun:Destroy()
	end
	local new = makeGun(id)
	gun, gunId = new, id
	parts, rests, pieces = {}, {}, {}
	local root = (new.PrimaryPart :: BasePart).CFrame
	for _, p in new:GetDescendants() do
		if p:IsA("BasePart") then
			table.insert(parts, p)
			table.insert(rests, root:ToObjectSpace(p.CFrame))
			table.insert(pieces, p:GetAttribute("Piece") or "")
		end
	end
	raise = 1
	reloadTime = 0
	fireStart, throwStart, slashStart, lungeUntil = -math.huge, -math.huge, -math.huge, 0
	loaded = true
	shownColor, shownHidden, shownSkin, shownTrim = nil, nil, nil, nil
end

-- Puts the skin on. Its pattern's parts move with the gun like any other, in place of the last skin's.
local function dress(m: Model, skin: string?, trim: string?)
	local added = Patterns.wear(m, skin, Cosmetics.paints(trim))
	for i = #parts, 1, -1 do
		if parts[i].Parent == nil then
			table.remove(parts, i)
			table.remove(rests, i)
			table.remove(pieces, i)
		end
	end
	for _, a in added do
		a.part.LocalTransparencyModifier = if shownHidden then 1 else 0
		table.insert(parts, a.part)
		table.insert(rests, a.at)
		table.insert(pieces, a.part:GetAttribute("Piece") or "")
	end
end

-- Where shots leave the barrel, in the world.
function ViewModel.muzzle(): Vector3
	local root = gun and gun.PrimaryPart
	local at = root and root:FindFirstChild("Muzzle")
	return camera.CFrame * place * (if at and at:IsA("Attachment") then at.Position else BLOCK_MUZZLE)
end

-- Kick from a shot. Shots in a row add up, to a limit.
function ViewModel.recoil(amount: number)
	kick = math.min(kick + amount * 0.04, 0.25)
	fireStart = os.clock()
end

-- Swings the Ion Cleaver, from the other side each time. `lunge`: seconds you may be flying at someone first.
function ViewModel.slash(lunge: number)
	slashStart, slashSide = os.clock(), -slashSide
	lungeUntil = slashStart + lunge
end

-- The lunge has ended, in a hit or not: cut now.
function ViewModel.cut()
	lungeUntil = 0
end

function ViewModel.throw()
	throwStart = os.clock()
end

-- Whether a round shows in the gun (the Comet in its bell, the Orb in its chamber).
function ViewModel.setLoaded(on: boolean)
	loaded = on
end

-- How far the Arc Repeater has spun up, 0 to 1.
function ViewModel.setSpin(to: number)
	spin = to
end

-- Strikes with the gun. `lunge`: seconds you may be flying at someone first, with the gun drawn back.
function ViewModel.melee(lunge: number)
	meleeStart = os.clock()
	meleeUntil = meleeStart + lunge
end

-- The lunge has ended, in a hit or not: strike now.
function ViewModel.strike()
	meleeUntil = 0
end

-- The strike connected: hold it there for a moment, so the blow has weight (hitStop in src/game.js, but only your gun).
function ViewModel.contact(seconds: number)
	stopUntil = os.clock() + seconds
end

-- Swaps the magazine by hand for as long as the reload takes. A swap cancels it.
function ViewModel.reload(seconds: number)
	reloadStart, reloadTime = os.clock(), seconds
end

-- Every frame: sits low right, kicks back on each shot, plays reloads and melee, comes up after a swap, sways a little
-- when walking. Hidden while zoomed, as in the browser game, so it never covers the target.
function ViewModel.step(dt: number, now: number, hum: Humanoid?, alive: boolean, zoomed: boolean)
	if not gun then
		return
	end
	kick = math.max(0, kick - dt * 1.2)
	raise = math.max(0, raise - dt * 4)
	local bob = if hum and hum.MoveDirection.Magnitude > 0.1 then math.sin(now * 9) * 0.012 else 0
	local view = gun:GetAttribute("View") or BLOCK_VIEW
	place = CFrame.new(view + Vector3.new(0, bob - raise * 0.3, kick) * S) * CFrame.Angles(kick * 0.6, 0, 0)

	local moved: GunAnim.Pose = {} -- how far each piece is from its rest
	local function play(pose: GunAnim.Pose)
		for name, cf in pose do
			if name == "Gun" then
				place *= cf
			else
				moved[name] = cf * (moved[name] or CFrame.identity)
			end
		end
	end
	if now < stopUntil then
		meleeStart += dt
	elseif now < meleeUntil then
		meleeStart = math.max(meleeStart, now - GunAnim.meleeCock * GunAnim.meleeTime)
	end
	local strike = (now - meleeStart) / GunAnim.meleeTime
	if strike < 1 then
		play(GunAnim.melee(gunId, strike))
	end
	local throwing = (now - throwStart) / GunAnim.throwTime
	if throwing < 1 then
		play(GunAnim.throw(throwing))
	end
	local working = (now - fireStart) / GunAnim.fireTime
	local work = if working < 1 then GunAnim.fire(gunId, working) else nil
	if work then
		play(work)
	end
	local slashing = now - slashStart
	if now < lungeUntil and slashing > GunAnim.cock then
		slashStart = now - GunAnim.cock
		slashing = GunAnim.cock
	end
	if slashing < GunAnim.slashTime then
		place *= GunAnim.slash(slashing, slashSide)
	end
	local reloaded = 0
	if reloadTime > 0 then
		local t = (now - reloadStart) / reloadTime
		reloaded = t
		if t < 1 then
			play(GunAnim.reload(gunId, t))
		else
			reloadTime = 0
		end
	end
	place *= Effects.jolt()
	if spin > 0 then
		place *= GunAnim.shiver(spin)
	end
	place *= gun:GetAttribute("Turn") or CFrame.identity
	local root = camera.CFrame * place
	local to = table.create(#parts)
	for i, rest in rests do
		local off = moved[pieces[i]]
		to[i] = root * (if off then off * rest else rest)
	end
	for i, p in parts do
		local from = GunAnim.loads[pieces[i]]
		if from then
			Guns.hide(p, not loaded and reloaded < from)
		end
	end
	workspace:BulkMoveTo(parts, to, Enum.BulkMoveMode.FireCFrameChanged)

	local hidden = zoomed or not alive
	if hidden ~= shownHidden then
		shownHidden = hidden
		for _, p in parts do
			p.LocalTransparencyModifier = if hidden then 1 else 0
		end
	end
	local char = player.Character
	local color = char and char:GetAttribute("Color")
	if color and color ~= shownColor then
		shownColor = color
		Guns.paintTeam(gun, color)
	end
	local skin, trim = Cosmetics.worn(player, gunId), Cosmetics.worn(player, "trim")
	if skin ~= shownSkin or trim ~= shownTrim then
		shownSkin, shownTrim = skin, trim
		dress(gun, skin, trim)
	end
end

return ViewModel
