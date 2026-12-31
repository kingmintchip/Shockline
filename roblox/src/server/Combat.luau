-- Shields, health, damage and deaths, for players and bots alike.
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Goo = require(Shared.Goo)
local Cosmetics = require(Shared.Cosmetics)
local Party = require(Shared.Party)
local Bots = require(script.Parent.Bots)
local Events = require(script.Parent.Events)
local Match = require(script.Parent.Match)
local Newcomers = require(script.Parent.Newcomers)
local Pickups = require(script.Parent.Pickups)
local Remotes = require(script.Parent.Remotes)
local Spawns = require(script.Parent.Spawns)
local Units = require(script.Parent.Units)
local S = T.S
local state = Units.state

local Combat = {}

-- Tells everyone how the body falls: away from `from`, or in one of the special deaths (rollDeathFx in src/game.js). It is
-- rolled here so that everyone sees the same.
local function sendDeath(victim, killer, how: string, from: Vector3?)
	local D = T.Deaths
	local kc = killer and killer ~= victim and killer.Character
	local weapon = string.gsub(how, " %(headshot%)$", "")
	local special = if Party.has("confetti") then "confetti" -- in place of all the others
		elseif math.random() < (D.melt[weapon] or 0) then "melt"
		elseif math.random() < (D.explode[weapon] or 0) then "explode"
		else nil
	Remotes.Death:FireAllClients(victim.Character, from or (kc and kc:GetPivot().Position), D.kick[weapon] or D.otherKick, special,
		if kc and Units.isPlayer(killer) then Cosmetics.worn(killer, "kill") else nil)
end

-- `from`: where the blow came from, if not from the killer (a blast).
function Combat.kill(victim, killer, how: string, from: Vector3?)
	local st = state[victim]
	if not st or not st.alive then
		return
	end
	st.alive = false
	local char = victim.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
		sendDeath(victim, killer, how, from) -- first, while the body still stands as it did
		hum.Health = 0
	end
	if not Units.isPlayer(victim) then
		Bots.died(victim)
		if char then
			Units.byChar[char] = nil
			Debris:AddItem(char, T.respawnTime - 0.1)
		end
	end
	if Match.over then
		return -- fell or reset after the final whistle: no score, and no respawn until the lobby
	end
	Pickups.drop(victim)
	st.deaths += 1
	if killer and killer ~= victim and state[killer] then
		Match.addKill(killer)
		Newcomers.scored(killer)
	end
	Events.tell("killed", victim, killer, how)
	Units.syncStats(victim)
	Remotes.Hud:FireAllClients("feed", killer and killer.DisplayName or "", victim.DisplayName, how, killer and Units.teamIndex(killer), Units.teamIndex(victim))
	if killer and state[killer] then
		Match.checkWin(killer)
	end
	task.delay(T.respawnTime, function()
		if state[victim] and not state[victim].alive then
			Spawns.spawn(victim)
		end
	end)
end

export type Hit = {
	bleed: boolean?, -- what is left when the shield breaks goes on to health; otherwise it is lost
	kill: boolean?, -- kills outright, shield or not
	shieldOnly: boolean?, -- never touches health
	at: Vector3?, -- where it landed, for the sparks; the chest if left out
	from: Vector3?, -- where a blast went off, for the way the body falls
	heavy: string?, -- a "melee" strike, one from "behind" or a "blade": a bigger show, and each has its sound
	shieldMult: number?, -- harder or softer on shields than on health
	healthMult: number?,
}

-- Shields soak damage first; an unshielded head hit from a precision weapon multiplies it (the "finisher").
-- The same sums as applyDamage in src/game.js. You can hurt yourself, but not your team.
function Combat.damage(victim, attacker, amount: number, head: boolean, headMult: number?, how: string, hit: Hit?)
	local st = state[victim]
	if Match.over or not st or not st.alive or (attacker ~= victim and not Units.isFoe(attacker, victim)) then
		return
	end
	local rules: Hit = hit or {}
	local wasShielded = st.shield > 0
	local left = amount
	if rules.kill then
		st.shield, left = 0, 999
	elseif wasShielded then
		local mult = (rules.shieldMult or 1) * (if head and headMult then T.headShieldMult else 1)
		local over = amount * mult - st.shield
		st.shield = math.max(0, -over)
		left = if over > 0 and rules.bleed then over / mult else 0
	elseif head and headMult then
		left = amount * headMult
	end
	if not rules.shieldOnly then
		st.health -= left * (rules.healthMult or 1)
	end
	st.lastHit = os.clock()
	st.lastAttacker = attacker
	Units.setVitals(victim)
	local kind = if not wasShielded then "body" elseif st.shield > 0 then "shield" else "pop"
	if wasShielded or not rules.shieldOnly then
		Remotes.HitFx:FireAllClients(victim.Character, attacker and attacker.Character, kind, rules.at, rules.heavy)
		Events.tell("hurt", victim, attacker, how, kind)
	end
	if attacker ~= victim then
		Units.hud(attacker, "hit", st.health <= 0, head)
	end
	Units.hud(victim, "hurt", kind)
	if not Units.isPlayer(victim) then
		Bots.hurt(victim, attacker)
	end
	if st.health <= 0 then
		Combat.kill(victim, attacker, if head and (rules.kill or not wasShielded and headMult) then how .. " (headshot)" else how, rules.from)
	end
end

-- The Chill Ray has caught someone: `amount` more frost, up to 1.
function Combat.chill(victim, attacker, amount: number)
	local st = state[victim]
	if Match.over or not st or not st.alive or not Units.isFoe(attacker, victim) then
		return
	end
	st.chill, st.chillAt = math.min(1, st.chill + amount), os.clock()
	Units.showChill(victim)
end

-- Whirligig Works' goo burns whoever stands in it: shield first, then health. It is nobody's kill.
local function burn(u, amount: number)
	local st = state[u]
	local shield = st.shield
	st.shield = math.max(0, shield - amount)
	st.health -= math.max(0, amount - shield)
	st.lastHit = os.clock()
	Units.setVitals(u)
	local kind = if shield <= 0 then "body" elseif st.shield > 0 then "shield" else "pop"
	Remotes.HitFx:FireAllClients(u.Character, nil, kind)
	Units.hud(u, "hurt", kind)
	if st.health <= 0 then
		Combat.kill(u, nil, "Goo")
	end
end

local BURN_EVERY = 0.25 -- seconds between burns, so that each isn't a message every frame
local burnAt = 0

local function stepGoo(now: number)
	if now < burnAt or Match.over or not Goo.vat() then
		return
	end
	burnAt = now + BURN_EVERY
	for u, st in state do
		local hum = st.alive and u.Character and u.Character:FindFirstChildOfClass("Humanoid")
		local dps = if hum then Goo.burn(hum) else 0
		if dps > 0 then
			burn(u, dps * BURN_EVERY)
		end
	end
end

-- Every frame: the goo burns, shields recharge once a unit has gone a while without being hit, and frost thaws.
function Combat.step(now: number, dt: number)
	stepGoo(now)
	for u, st in state do
		if st.alive and st.chill > 0 and now - st.chillAt > T.Chill.hold then
			st.chill = math.max(0, st.chill - T.Chill.thaw * dt)
			Units.showChill(u)
		end
		if st.alive and st.shield < T.maxShield and now - st.lastHit > T.shieldDelay then
			st.shield = math.min(T.maxShield, st.shield + T.shieldRate * dt)
			Units.setVitals(u)
		end
	end
end

-- Anyone who drops below the map dies. Loops forever, so run it in its own thread.
function Combat.watchFalls()
	while true do
		task.wait(0.5)
		for u, st in state do
			local c = u.Character
			if st.alive and c and c.Parent and c:GetPivot().Position.Y < -20 * S then
				Combat.kill(u, st.lastAttacker, "Fell")
			end
		end
	end
end

return Combat
