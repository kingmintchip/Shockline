-- The guns in everyone else's hands: other players and bots hold, aim, reload and strike with the gun they really have,
-- and their shots start at its barrel. Everything here is drawn on this client only. The server says what to show:
--   attributes on the character   Gun (weapon id), Pitch (how far up they look), Color
--   Remotes.Act                   someone started a reload, a melee strike, a slash or a throw
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Cosmetics = require(Shared.Cosmetics)
local GunPose = require(Shared.Characters.GunPose)
local Guns = require(Shared.Weapons.Guns)
local CoreLook = require(script.Parent.CoreLook)
local Patterns = require(script.Parent.Patterns)
local Quality = require(script.Parent.Quality)
local S = T.S

local HeldGuns = {}

local MELEE_TIME = 0.45
local MAG = { Mag = true, RingMag = true, Cell = true, Round = true, Core = true, Drum = true }
local GUN_SCALE = 1.2 -- a little bigger than life, to be recognised across the arena
local MAX_DISTANCE = 120 * S -- too far away to see how someone holds a gun

local BEHIND = 2 * S -- this far behind you, nobody sees it either: slow devices skip it

type Held = {
	id: string?,
	owner: Player?, -- nil for bots
	skin: string?, -- what the gun is painted
	rig: any,
	gun: Model?,
	muzzle: Attachment?,
	support: Vector3?,
	magWell: Vector3?,
	mags: { BasePart },
	pitch: number,
	kick: number,
	flinch: number,
	side: number, -- which side the next slash comes from
	act: string?,
	actStart: number,
	actTime: number,
}
local held: { [Model]: Held } = {}

-- A plain gun for when the real ones weren't imported.
local function blockGun(id: string): Model
	local m = Instance.new("Model")
	local p = Instance.new("Part")
	p.Name = "Grip"
	local len = if id == "pistol" then 0.24 else 0.6
	p.Size = Vector3.new(0.05, 0.11, len) * S
	p.Color = Color3.fromRGB(235, 232, 225)
	p.Material = Enum.Material.SmoothPlastic
	p.CanCollide, p.CanQuery, p.CanTouch, p.Massless = false, false, false, true
	p.Parent = m
	local a = Instance.new("Attachment")
	a.Name = "Muzzle"
	a.CFrame = CFrame.new(0, 0, -len * S / 2)
	a.Parent = p
	m.PrimaryPart = p
	return m
end

local function pointOn(grip: Instance, name: string): Vector3?
	local a = grip:FindFirstChild(name)
	return if a then (a :: Attachment).CFrame.Position else nil
end

local function drop(h: Held)
	if h.gun then
		h.gun:Destroy()
	end
	h.gun, h.muzzle, h.id, h.act, h.skin = nil, nil, nil, nil, nil
	h.mags = {}
end

local function take(char: Model, h: Held, id: string)
	drop(h)
	local hand = char:FindFirstChild("RightHand") :: BasePart?
	if not hand then
		return
	end
	local models = ReplicatedStorage:FindFirstChild("ShocklineModels")
	local src = models and models:FindFirstChild(id)
	local gun = if id == "core" then CoreLook.make(0.55, Vector3.new(0, 0.08, -0.2) * S, true)
		elseif src then Guns.withoutHands(src :: Model) else blockGun(id)
	gun.Name = "HeldGun"
	gun:ScaleTo(GUN_SCALE)
	local grip = gun.PrimaryPart :: BasePart
	for _, d in gun:GetChildren() do
		if MAG[d:GetAttribute("Piece")] then
			table.insert(h.mags, d :: BasePart)
		end
	end
	local at = GunPose.gunInHand(h.rig)
	gun:PivotTo(hand.CFrame * at)
	local w = Instance.new("Weld")
	w.Part0, w.Part1 = hand, grip
	w.C0 = at
	w.Parent = grip
	gun.Parent = char
	h.id, h.gun = id, gun
	h.muzzle = grip:FindFirstChild("Muzzle") :: Attachment?
	h.magWell = pointOn(grip, "MagWell")
	-- hold a long gun nearer the middle than in first person: most avatars' arms are too short for the foregrip
	local support = pointOn(grip, "SupportHand")
	h.support = if support and support.Z < -0.27 * S then Vector3.new(support.X, support.Y, -0.27 * S) else support
end

local function showMag(h: Held, on: boolean)
	for _, p in h.mags do
		Guns.hide(p, not on)
	end
end

-- Every frame, after Roblox's own animations (RunService.PreSimulation).
function HeldGuns.step(dt: number, now: number)
	local mine = Players.LocalPlayer.Character
	local view = workspace.CurrentCamera.CFrame
	local eye = view.Position
	local slow = Quality.level() < 1
	for char, h in held do
		if not char:IsDescendantOf(workspace) then
			drop(h)
			held[char] = nil
		end
	end
	for _, d in CollectionService:GetTagged("ShocklineUnit") do
		local char = d :: Model
		local hum = char:FindFirstChildOfClass("Humanoid")
		local root = char:FindFirstChild("HumanoidRootPart") :: BasePart?
		if char == mine or not hum or not root or not char:IsDescendantOf(workspace) then
			continue
		end
		local h = held[char]
		if hum.Health <= 0 then
			if h then
				drop(h)
			end
			continue
		end
		if not h then
			local rig = GunPose.rig(char)
			if not rig then
				continue -- still loading
			end
			h = { rig = rig, owner = Players:GetPlayerFromCharacter(char), mags = {}, pitch = 0, kick = 0, flinch = 0, side = 1, actStart = 0, actTime = 1 } :: any
			held[char] = h
		end
		local id = char:GetAttribute("Gun")
		if not id then
			continue -- unarmed, in the lobby: leave the arms to Roblox's animations
		end
		if id ~= h.id then
			take(char, h, id)
		end
		local skin = Cosmetics.worn(h.owner, id)
		if skin ~= h.skin and h.gun then
			h.skin = skin
			Patterns.wear(h.gun, skin)
		end
		local off = root.CFrame.Position - eye
		if off.Magnitude > MAX_DISTANCE or slow and off:Dot(view.LookVector) < -BEHIND then
			continue
		end
		-- Pitch arrives about ten times a second, so glide between values
		h.pitch += ((char:GetAttribute("Pitch") or 0) - h.pitch) * math.min(1, dt * 15)
		h.kick = math.max(0, h.kick - dt * 8)
		h.flinch = math.max(0, h.flinch - dt * 5)
		local t = if h.act then (now - h.actStart) / h.actTime else 1
		if t >= 1 then
			h.act = nil
		end
		local reload = if h.act == "reload" then t else nil
		local slash = if h.act == "slash" then t else nil
		showMag(h, not (reload and reload > 0.15 and reload < 0.65))
		GunPose.apply(h.rig, {
			pitch = h.pitch, kick = h.kick, flinch = h.flinch, reload = reload, melee = if h.act == "melee" then t else nil,
			slash = slash, side = h.side, throw = if h.act == "throw" then t else nil,
			support = h.support, magWell = h.magWell, oneHanded = h.id == "blade" or h.id == "core",
		})
	end
end

-- Someone started a reload, a melee strike, a slash or a throw.
function HeldGuns.act(char: Model?, what: string, seconds: number?)
	local h = char and held[char]
	if h then
		h.act, h.actStart, h.actTime = what, os.clock(), seconds or MELEE_TIME
		if what == "slash" then
			h.side = -h.side
		end
	end
end

-- Someone was hit: rocks their body back, up to 1.
function HeldGuns.flinch(char: Model, amount: number)
	local h = held[char]
	if h then
		h.flinch = math.max(h.flinch, amount)
	end
end

-- Where someone's barrel ends, or nil if we can't see their gun.
function HeldGuns.muzzle(char: Model?): Vector3?
	local h = char and held[char]
	if not h or not h.muzzle then
		return nil
	end
	return ((h.muzzle.Parent :: BasePart).CFrame * h.muzzle.CFrame).Position
end

-- Their left hand, which throws the grenades.
function HeldGuns.hand(char: Model?): Vector3?
	local hand = char and char:FindFirstChild("LeftHand") :: BasePart?
	return hand and hand.CFrame.Position
end

-- Someone fired: kicks their gun and returns where their barrel ends.
function HeldGuns.fire(char: Model?): Vector3?
	local at = HeldGuns.muzzle(char)
	if at then
		held[char :: Model].kick = 1
	end
	return at
end

return HeldGuns
