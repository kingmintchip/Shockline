-- Rivals: after a match, each player's rival is whoever has got the better of them. Kill them more often than they kill you in
-- one of the next matches and it is settled, for Bolts and XP. Until then they stay your rival, for as long as you both stay.
--   * It takes 2 deaths to someone, at least as many as you have paid back. Players come before bots.
--   * It is one-sided: your rival may well have another, or none.
--   * Beating a bot gives half. Each win counts towards an item (T.Rivals).
-- Saved as `stats.rivals`, the number settled. Clients see the attribute Rival on the player: that unit's id, for the scoreboard.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local T = require(ReplicatedStorage:WaitForChild("Shockline").Tuning)
local Cosmetics = require(script.Parent.Cosmetics)
local Events = require(script.Parent.Events)
local Profile = require(script.Parent.Profile)
local Progress = require(script.Parent.Progress)
local Units = require(script.Parent.Units)

local Rivals = {}

type Tally = { mine: number, theirs: number } -- kills on each other
type Record = {
	all: { [any]: Tally }, -- by opponent, since they met or last settled it
	rival: any, -- nil for none
	now: Tally, -- with the rival, in this match
	told: boolean, -- reminded of the rival in this match
}
local records: { [Player]: Record } = {}

local function recordOf(p: Player): Record
	local r = records[p]
	if not r then
		r = { all = {}, rival = nil, now = { mine = 0, theirs = 0 }, told = false }
		records[p] = r
	end
	return r
end

local function setRival(p: Player, r: Record, u)
	r.rival = u
	p:SetAttribute("Rival", if u then u.UserId else nil)
end

local function boltsFor(u): number
	return if Units.isPlayer(u) then T.Rivals.bolts else T.Rivals.botBolts
end

-- One kill between player `p` and `other`.
local function count(p: Player, other, side: string)
	local r = recordOf(p)
	local t: any = r.all[other]
	if not t then
		t = { mine = 0, theirs = 0 }
		r.all[other] = t
	end
	t[side] += 1
	if other == r.rival then
		(r.now :: any)[side] += 1
		Units.hud(p, "say", `You {r.now.mine}, {other.DisplayName} {r.now.theirs}`, "rival")
	end
end

local function onKilled(victim, killer)
	if not killer or killer == victim or not Units.state[killer] then
		return
	end
	if Units.isPlayer(killer) then
		count(killer, victim, "mine")
	end
	if Units.isPlayer(victim) then
		count(victim, killer, "theirs")
	end
end

local function onLanded(u)
	local r = if Units.isPlayer(u) then recordOf(u) else nil
	if r and r.rival and not r.told and Units.state[r.rival] and Units.isFoe(u, r.rival) then
		r.told = true
		Units.hud(u, "say", `Your rival: {r.rival.DisplayName}. Win the duel for +{boltsFor(r.rival)} Bolts`, "rival")
	end
end

local function pick(r: Record): any
	local best, bestScore = nil, -1
	for u, t in r.all do
		if t.theirs >= T.Rivals.deaths and t.theirs >= t.mine then
			local score = t.theirs + (if Units.isPlayer(u) then 1000 else 0)
			if score > bestScore or (score == bestScore and u.UserId > best.UserId) then
				best, bestScore = u, score
			end
		end
	end
	return best
end

local function reward(p: Player)
	local data = Profile.get(p)
	if data and data.stats.rivals >= T.Rivals.goal then
		Cosmetics.grant(p, T.Rivals.item)
	end
end

local function settle(p: Player, r: Record)
	local u, now = r.rival, r.now
	local bolts = boltsFor(u)
	Profile.addStat(p, "rivals", 1)
	Progress.earn(p, if Units.isPlayer(u) then T.Rivals.xp else T.Rivals.botXp, bolts)
	Events.tell("note", p, { icon = "rival", text = `Settled! You beat {u.DisplayName} {now.mine} to {now.theirs}`, bolts = bolts })
	reward(p)
	Events.tell("rival", p, Units.isPlayer(u))
	r.all[u] = nil
	setRival(p, r, nil)
end

local function finish(p: Player)
	local r = recordOf(p)
	for u in table.clone(r.all) do
		if not Units.state[u] then -- left, or a bot that made room
			r.all[u] = nil
		end
	end
	if r.rival and not Units.state[r.rival] then
		setRival(p, r, nil)
	end
	local u, now = r.rival, r.now
	if u and now.mine > now.theirs then
		settle(p, r)
	elseif u and now.theirs > 0 then
		Events.tell("note", p, { icon = "rival", text = if now.theirs == now.mine then `You and {u.DisplayName} are level at {now.mine}. Next match decides it`
			else `{u.DisplayName} beat you {now.theirs} to {now.mine}. Get them next match` })
	end
	if not u then
		local new = pick(r)
		if new then
			local t = r.all[new]
			setRival(p, r, new)
			Events.tell("note", p, { icon = "rival", text = `New rival: {new.DisplayName} got you {t.theirs} times, you got them {t.mine}` })
		end
	end
	r.now, r.told = { mine = 0, theirs = 0 }, false
end

function Rivals.start()
	Profile.onLoaded(reward)
	Events.on("killed", onKilled)
	Events.on("landed", onLanded)
	Events.on("finished", function()
		for u in Units.state do
			if Units.isPlayer(u) then
				finish(u)
			end
		end
	end)
	Events.on("skipped", function()
		for _, r in records do
			r.now, r.told = { mine = 0, theirs = 0 }, false
		end
	end)
	Players.PlayerRemoving:Connect(function(p)
		task.defer(function() -- after Roster has taken them out
			records[p] = nil
		end)
	end)
end

return Rivals
