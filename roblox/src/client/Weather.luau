-- What fills the air on a map: Kosmograd's snow, and the smoke of its engine test (shared Smoke.luau says when), with the
-- siren and the roar that go with it. Looks and sounds only.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local T = require(ReplicatedStorage:WaitForChild("Shockline").Tuning)
local Audio = require(script.Parent.Audio)
local Hud = require(script.Parent.Hud)
local Quality = require(script.Parent.Quality)
local S = T.S

local Weather = {}

local FLAKES = 60 -- a second, in a box that stays round your camera
local SNOW_BOX = Vector3.new(26, 12, 26) * S
local PUFFS = 80 -- a second
local PUFF_LIFE = NumberRange.new(2.2, 2.8)
local LEAST = 0.6 -- slow devices get no less smoke than this: thin smoke would be an advantage
local ROLL = 2.2 -- seconds the smoke takes to roll down the trench from the engine, at its north end
local STOP = 7.5 -- seconds after the engine fires, so that the last puffs fade as it clears

local function emitterPart(name: string): (Part, ParticleEmitter)
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Transparency = 1
	local e = Instance.new("ParticleEmitter")
	e.Shape = Enum.ParticleEmitterShape.Box
	e.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	e.Rate = 0
	e.Parent = p
	p.Parent = workspace
	return p, e
end

local snowPart, snow = emitterPart("ShocklineSnow")
snowPart.Size = SNOW_BOX
snow.Texture = "rbxasset://textures/particles/smoke_main.dds" -- a soft dot at this size
snow.Color = ColorSequence.new(Color3.fromRGB(244, 247, 250))
snow.LightInfluence = 0.5
snow.Size = NumberSequence.new(0.09 * S)
snow.Transparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.15, 0.1), NumberSequenceKeypoint.new(0.85, 0.1), NumberSequenceKeypoint.new(1, 1),
})
snow.Lifetime = NumberRange.new(4, 6)
snow.EmissionDirection = Enum.NormalId.Bottom
snow.Speed = NumberRange.new(0.6 * S, 1.2 * S)
snow.SpreadAngle = Vector2.new(25, 25)

local smokePart, smoke = emitterPart("ShocklineSmoke")
smoke.Texture = "rbxasset://textures/particles/smoke_main.dds"
smoke.Color = ColorSequence.new(Color3.fromRGB(196, 198, 206))
smoke.LightInfluence = 0.25 -- or the lamps turn it orange
smoke.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 2 * S), NumberSequenceKeypoint.new(0.3, 2.8 * S), NumberSequenceKeypoint.new(1, 2.8 * S) })
smoke.Transparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.15, 0.1), NumberSequenceKeypoint.new(0.6, 0.15), NumberSequenceKeypoint.new(1, 1),
})
smoke.Lifetime = PUFF_LIFE
smoke.Speed = NumberRange.new(0.2 * S, 0.6 * S)
smoke.SpreadAngle = Vector2.new(180, 180)
smoke.Rotation = NumberRange.new(0, 360)
smoke.RotSpeed = NumberRange.new(-20, 20)

local cloud: BasePart? = nil -- the map's own, that says when
local state = "clear"
local fired = 0 -- when the engine did, by os.clock

local function setState(new: string, now: number, joined: boolean)
	state = new
	if new == "smoke" then
		fired = if joined then now - ROLL else now -- it was already there when you came
	end
	if joined then
		return
	elseif new == "siren" then
		Hud.center("Engine test: clear the trench", 3)
		Audio.own("siren")
	elseif new == "smoke" then
		Audio.own("engineTest")
	end
end

-- Every frame.
function Weather.step(now: number)
	local map = workspace:FindFirstChild("ShocklineMap")
	local eye = workspace.CurrentCamera.CFrame.Position
	local size = map and map:GetAttribute("Snow") -- the map's own size, in studs
	if size and math.abs(eye.X) < size.X / 2 and math.abs(eye.Z) < size.Z / 2 then -- not in the lobby
		snowPart.Position = eye
		snow.Rate = FLAKES * Quality.level()
	else
		snow.Rate = 0
	end

	local at = map and map:FindFirstChild("Smoke") :: BasePart?
	local new = if at then at:GetAttribute("State") or "clear" else "clear"
	if at ~= cloud then
		cloud = at
		smoke:Clear()
		setState(new, now, true)
	elseif new ~= state then
		setState(new, now, false)
	end
	local age = now - fired
	if not at or state ~= "smoke" or age > STOP then
		smoke.Rate = 0
		return
	end
	local reach = math.clamp(age / ROLL, 0.1, 1)
	local full = at.Size - Vector3.one * S -- the puffs are wider than where they start
	smokePart.Size = Vector3.new(full.X, full.Y, full.Z * reach)
	smokePart.Position = at.Position - Vector3.new(0, 0, full.Z * (1 - reach) / 2)
	-- twice as many at first, so it looks thick as soon as it hides you from bots
	smoke.Rate = PUFFS * math.max(LEAST, Quality.level()) * (if age < ROLL then 2 else 1)
end

return Weather
