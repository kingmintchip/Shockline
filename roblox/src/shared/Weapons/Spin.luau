-- Guns that fire faster the longer you hold the trigger (the Arc Repeater). Spin runs from 0 to 1. Your client and the
-- server each keep count, so both agree on how soon the next shot may come.
local Spin = {}

-- Spin after `dt` more seconds, with the trigger held or not.
function Spin.after(def: any, spin: number, dt: number, held: boolean): number
	if not def.spinCooldown then
		return 0
	end
	return math.clamp(if held then spin + dt / def.spinUp else spin - dt * def.spinDown, 0, 1)
end

-- Seconds between shots at this spin.
function Spin.cooldown(def: any, spin: number): number
	return if def.spinCooldown then def.cooldown + (def.spinCooldown - def.cooldown) * spin else def.cooldown
end

return Spin
