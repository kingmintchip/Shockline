-- Shields, health, damage and deaths, for players and bots alike.
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Bots = require(script.Parent.Bots)
local Match = require(script.Parent.Match)
local Remotes = require(script.Parent.Remotes)
local Spawns = require(script.Parent.Spawns)
local Units = require(script.Parent.Units)
local S = T.S
local state = Units.state

local Combat = {}

function Combat.kill(victim, killer, how: string)
	local st = state[victim]
	if not st or not st.alive then
		return
	end
	st.alive = false
	local char = victim.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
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
	st.deaths += 1
	if killer and killer ~= victim and state[killer] then
		Match.addKill(killer)
	end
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

-- Shields soak damage first; an unshielded head hit from a precision weapon multiplies it (the "finisher").
function Combat.damage(victim, attacker, amount: number, head: boolean, headMult: number?, how: string, bleed: boolean?)
	local st = state[victim]
	if Match.over or not st or not st.alive then
		return
	end
	local wasShielded = st.shield > 0
	local dealt = amount
	if bleed then
		-- melee: bleeds through shields
		st.health -= amount
		st.shield = math.max(0, st.shield - amount)
	elseif st.shield > 0 then
		if head and headMult then
			dealt = amount * T.headShieldMult
		end
		local left = st.shield - dealt
		st.shield = math.max(0, left)
		if left < 0 then
			st.health += left -- spill over, without the head multiplier
		end
	else
		if head and headMult then
			dealt = amount * headMult
		end
		st.health -= dealt
	end
	st.lastHit = os.clock()
	st.lastAttacker = attacker
	Units.setVitals(victim)
	Units.hud(attacker, "hit", st.health <= 0, head)
	Units.hud(victim, "hurt")
	if not Units.isPlayer(victim) then
		Bots.hurt(victim, attacker)
	end
	if st.health <= 0 then
		Combat.kill(victim, attacker, if head and not wasShielded and headMult then how .. " (headshot)" else how)
	end
end

-- Every frame: shields recharge once a unit has gone a while without being hit.
function Combat.step(now: number, dt: number)
	for u, st in state do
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
