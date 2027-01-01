-- Hits you can see, on this client: sparks where a shot lands, a flash over the whole body it hit, and a flinch.
--   shield   cyan sparks, and the body lights up cyan
--   pop      the shield breaks: a big burst and a brighter, longer flash
--   body     orange sparks and a short red flash (never red sparks: Roblox counts those as blood)
--   burst    a body bursts (Ragdolls.luau): a big orange shower, and no flash
--   a wall   a few yellow sparks
-- Your own hits show at once, without waiting for the server (Impacts.shot, Impacts.strike). Everyone else's, and the ones
-- on you, come from the server (Impacts.hit).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Flight = require(Shared.Projectiles)
local Hitbox = require(Shared.Characters.Hitbox)
local Audio = require(script.Parent.Audio)
local Effects = require(script.Parent.Effects)
local HeldGuns = require(script.Parent.HeldGuns)
local Hud = require(script.Parent.Hud)
local Quality = require(script.Parent.Quality)
local Rumble = require(script.Parent.Rumble)
local ViewModel = require(script.Parent.ViewModel)
local S = T.S

local player = Players.LocalPlayer

local Impacts = {}

Impacts.onMine = function(_char: Model) end -- your shot or strike landed on someone (Main sets this)

type Look = { color: Color3, spark: Color3?, count: number, speed: number, size: number, fill: number?, time: number?, flinch: number? }
local LOOKS: { [string]: Look } = {
	wall = { color = Color3.fromRGB(255, 208, 144), count = 5, speed = 3, size = 0.07 },
	shield = { color = Color3.fromRGB(143, 248, 255), count = 9, speed = 4, size = 0.12, fill = 0.35, time = 0.3, flinch = 0.4 },
	pop = { color = Color3.fromRGB(143, 248, 255), count = 40, speed = 7, size = 0.16, fill = 0.05, time = 0.55, flinch = 1 },
	burst = { color = Color3.fromRGB(255, 160, 40), count = 40, speed = 7, size = 0.16 },
	body = { color = Color3.fromRGB(255, 70, 60), spark = Color3.fromRGB(255, 160, 40), count = 10, speed = 4, size = 0.12, fill = 0.45, time = 0.2, flinch = 0.7 },
}

-- ---------------------------------------------------------------- sparks
-- A handful of emitters per look, used in turn: each may still be busy with the last burst when the next one comes.
local POOL = 8
local pools: { [string]: { at: number, emitters: { ParticleEmitter } } } = {}

local function makeEmitter(look: Look): ParticleEmitter
	local spot = Instance.new("Attachment")
	spot.Name = "ShocklineSparks"
	local e = Instance.new("ParticleEmitter")
	e.Rate = 0
	e.Color = ColorSequence.new(Color3.new(1, 1, 1), look.spark or look.color)
	e.LightEmission = 1
	e.LightInfluence = 0
	e.Size = NumberSequence.new(look.size * S, 0)
	e.Lifetime = NumberRange.new(0.2, 0.45)
	e.Speed = NumberRange.new(look.speed * 0.4 * S, look.speed * 1.4 * S)
	e.SpreadAngle = Vector2.new(180, 180)
	e.Acceleration = Vector3.new(0, -9 * S, 0)
	e.Parent = spot
	spot.Parent = workspace.Terrain
	return e
end

local function sparks(kind: string, at: Vector3, more: number?)
	local look = LOOKS[kind]
	local pool = pools[kind]
	if not pool then
		pool = { at = 0, emitters = {} }
		pools[kind] = pool
	end
	pool.at = pool.at % POOL + 1
	local e = pool.emitters[pool.at]
	if not e then
		e = makeEmitter(look)
		pool.emitters[pool.at] = e
	end
	(e.Parent :: Attachment).WorldPosition = at
	e:Emit(math.max(2, math.ceil(look.count * (more or 1) * Quality.level())))
end

-- ---------------------------------------------------------------- flashes
-- Two Highlights on one body don't mix, so in team modes the flash fills in the team outline (TeamMarks.luau).
type Flash = { look: Look, start: number }
local flashes: { [Model]: Flash } = {}

local function endFlash(char: Model)
	flashes[char] = nil
	local own, line = char:FindFirstChild("HitFlash"), char:FindFirstChild("TeamOutline")
	if own then
		own:Destroy()
	end
	if line then
		(line :: Highlight).FillTransparency = 1
	end
end

local function drawFlash(char: Model, f: Flash, now: number)
	local t = (now - f.start) / (f.look.time :: number)
	local hum = char:FindFirstChildOfClass("Humanoid")
	if t >= 1 or not char:IsDescendantOf(workspace) or not hum or hum.Health <= 0 then
		endFlash(char)
		return
	end
	local line = char:FindFirstChild("TeamOutline") :: Highlight?
	local own = char:FindFirstChild("HitFlash") :: Highlight?
	if line and own then
		own:Destroy()
	elseif not line and not own then
		local h = Instance.new("Highlight")
		h.Name = "HitFlash"
		h.DepthMode = Enum.HighlightDepthMode.Occluded
		h.OutlineTransparency = 1
		h.Parent = char
		own = h
	end
	local h = (line or own) :: Highlight
	h.FillColor = f.look.color
	h.FillTransparency = (f.look.fill :: number) + (1 - (f.look.fill :: number)) * t * t
end

local function flash(char: Model, look: Look)
	local f = flashes[char]
	-- a shield breaking outshines the shots around it
	if not f or f.look ~= LOOKS.pop or look == LOOKS.pop then
		flashes[char] = { look = look, start = os.clock() }
	end
end

-- ---------------------------------------------------------------- what happened
local predicted: { [Model]: number } = {} -- when you last hit them on your own screen

local function chestOf(char: Model): Vector3
	return char:GetPivot().Position + Vector3.new(0, 0.2 * S, 0)
end

-- `heavy`: a melee strike or a slash.
local function show(char: Model, kind: string, at: Vector3?, heavy: boolean?)
	local look = LOOKS[kind]
	if char == player.Character then
		return -- you can't see your own body, and the HUD tells you
	end
	sparks(kind, at or chestOf(char), if heavy then 2 else 1)
	flash(char, look)
	HeldGuns.flinch(char, if heavy then 1 else look.flinch :: number)
end

local function kindFor(char: Model): string
	return if (char:GetAttribute("Shield") or 0) > 0 then "shield" else "body"
end

-- `strike`: "melee", or "behind" for one from behind.
local function mine(char: Model, kind: string, at: Vector3?, strike: string?, head: boolean?)
	predicted[char] = os.clock()
	Audio.landed(kind, head, strike)
	show(char, kind, at, strike ~= nil)
	Hud.hit(kind)
	Impacts.onMine(char)
end

-- Your own shot has just landed on `res`. `precise`: the gun rewards a hit on the head.
function Impacts.shot(res: RaycastResult?, precise: boolean?)
	if not res then
		return
	end
	local char = Hitbox.ownerOf(res.Instance)
	if not char then
		sparks("wall", res.Position + res.Normal * 0.05)
	elseif Hitbox.areFoes(player.Character, char) then
		mine(char, kindFor(char), res.Position, nil, precise and res.Instance.Name == "Head")
	end
end

-- A body bursts.
function Impacts.burst(at: Vector3)
	sparks("burst", at)
end

-- A disc has glanced off a wall.
function Impacts.ricochet(at: Vector3)
	sparks("wall", at)
end

local function weigh(seconds: number)
	ViewModel.contact(seconds)
	Effects.knock(0.35)
end

-- Your melee strike has just connected.
function Impacts.strike(char: Model)
	local me = player.Character
	local behind = me and char:GetPivot().LookVector:Dot(me:GetPivot().LookVector) > 0.5 -- as on the server (Weapons.land)
	mine(char, kindFor(char), nil, if behind then "behind" else "melee")
	weigh(0.07)
	Rumble.play("strike")
end

local walls: RaycastParams? = nil -- only the map; made once, because eight fighters can fire over a hundred shots a second
local wallsOf: Instance? = nil

-- Someone else's shot ended at `to`. If that was a wall, it sparks; bodies are left to Impacts.hit.
function Impacts.landed(from: Vector3, to: Vector3)
	local map = workspace:FindFirstChild("ShocklineMap")
	local way = to - from
	if not map or way.Magnitude < 1 or Quality.level() < 0.5 then
		return
	end
	if wallsOf ~= map then
		walls, wallsOf = Flight.mapParams(map), map
	end
	local res = workspace:Raycast(to - way.Unit * 0.5, way.Unit, walls)
	if res then
		sparks("wall", res.Position + res.Normal * 0.05)
	end
end

-- From the server: someone was hurt. `heavy`: by a "melee" strike, one from "behind" or a "blade".
function Impacts.hit(victim: Model?, attacker: Model?, kind: string, at: Vector3?, heavy: string?)
	if not victim or not victim.Parent then
		return -- out of this client's sight
	end
	local me = player.Character
	local byMe = attacker ~= nil and attacker == me and victim ~= me
	local known = byMe and os.clock() - (predicted[victim] or -1) < 0.4
	Audio.hurt(victim, byMe, known, kind, heavy)
	if known and kind ~= "pop" then
		return -- already shown
	end
	show(victim, kind, at, heavy ~= nil)
	if byMe then
		Hud.hit(kind)
		if kind == "pop" then
			Rumble.play("pop")
		end
	end
	if heavy and victim == me then
		weigh(0)
	end
end

-- Every frame.
function Impacts.step(now: number)
	for char, f in flashes do
		drawFlash(char, f, now)
	end
	for char, at in predicted do
		if now - at > 1 then
			predicted[char] = nil
		end
	end
end

return Impacts
