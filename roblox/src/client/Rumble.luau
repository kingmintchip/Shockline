-- Controller vibration: your shots, hits, what hits you, and blasts nearby. Only while you play with a controller, and as
-- strong as the Vibration setting says. How strong each gun is comes from the browser game (`rumble` in Tuning.luau).
local UserInputService = game:GetService("UserInputService")

local T = require(game:GetService("ReplicatedStorage"):WaitForChild("Shockline").Tuning)
local Settings = require(script.Parent.Settings)

local Rumble = {}

-- { how strong (0 to 1), milliseconds }
local FEELS: { [string]: { number } } = {
	pop = { 0.6, 110 }, -- you broke a shield
	kill = { 0.9, 200 },
	strike = { 1, 140 }, -- your melee or slash landed
	hurtShield = { 0.4, 90 },
	hurtPop = { 0.85, 200 }, -- your shield broke
	hurtBody = { 0.65, 130 },
	died = { 1, 350 },
	throw = { 0.25, 50 },
	try = { 0.7, 150 }, -- moving the slider
}
local BLAST = { 1, 300 } -- right beside you
local BLAST_REACH = 2.5 -- times the blast's radius

local effect = Instance.new("HapticEffect")
effect.Name = "ShocklineRumble"
effect.Type = Enum.HapticEffectType.Custom
effect.Parent = workspace
local strong, startedAt, endsAt = 0, 0, 0

local function play(feel: { number }, share: number?)
	if UserInputService.PreferredInput ~= Enum.PreferredInput.Gamepad then
		return
	end
	local amount = feel[1] * (share or 1) * Settings.get("rumble")
	if amount < 0.03 then
		return
	end
	local now = os.clock()
	if now < endsAt and amount < strong * (endsAt - now) / (endsAt - startedAt) then
		return -- a small one never cuts a big one short
	end
	strong, startedAt, endsAt = amount, now, now + feel[2] / 1000
	effect:Stop()
	effect:SetWaveformKeys({
		FloatCurveKey.new(0, amount, Enum.KeyInterpolationMode.Linear),
		FloatCurveKey.new(feel[2] * 0.4, amount, Enum.KeyInterpolationMode.Linear),
		FloatCurveKey.new(feel[2], 0, Enum.KeyInterpolationMode.Linear),
	})
	effect:Play()
end

function Rumble.play(name: string)
	play(FEELS[name])
end

-- Your own gun, as it fires.
function Rumble.shot(weapon: { rumble: { number }? })
	if weapon.rumble then
		play(weapon.rumble)
	end
end

-- Something hit you: "shield", "pop" or "body".
function Rumble.hurt(kind: string)
	play(FEELS[if kind == "shield" then "hurtShield" elseif kind == "pop" then "hurtPop" else "hurtBody"])
end

-- A grenade, rocket or orb went off.
function Rumble.blast(kind: string, at: Vector3)
	local d = T.Projectiles[kind]
	local camera = workspace.CurrentCamera
	if d and not d.direct and d.radius and camera then
		play(BLAST, 1 - (at - camera.CFrame.Position).Magnitude / (d.radius * BLAST_REACH))
	end
end

return Rumble
