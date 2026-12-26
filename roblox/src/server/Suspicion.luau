-- Keeps count of what looks like cheating, and reports it. Guard (movement) and Weapons (shots) call Suspicion.strike when
-- a client does something the game's own client can't do. One strike proves little, since a bad connection can cause a few,
-- so strikes add up to a score that fades with time (T.FairPlay). A high score is logged:
--   in the server log, as a line starting "[Fair play]"
--   in Roblox's analytics, as the custom event "FairPlay" (published games only)
-- Nobody is removed from a match unless the CheatKicks attribute is on (Config.luau).
local AnalyticsService = game:GetService("AnalyticsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Config = require(script.Parent.Config)
local F = T.FairPlay

local Suspicion = {}

type Record = {
	score: number,
	at: number, -- when the score was last brought up to date
	counts: { [string]: number }, -- strikes of each kind, since they joined
	last: { [string]: number }, -- when each kind last counted
	level: number, -- 0 nothing yet, 1 reported, 2 reported as far too high
	tokens: number, -- messages they may still send (see listen)
	tokensAt: number,
}
local records: { [Player]: Record } = {}

local function recordOf(p: Player): Record
	local r = records[p]
	if not r then
		r = { score = 0, at = os.clock(), counts = {}, last = {}, level = 0, tokens = F.messageBurst, tokensAt = os.clock() }
		records[p] = r
	end
	return r
end

local function report(p: Player, r: Record, kind: string, detail: string?)
	local parts = {}
	for k, n in r.counts do
		table.insert(parts, `{k} {n}`)
	end
	table.sort(parts)
	local ping = math.floor(p:GetNetworkPing() * 1000)
	warn(`[Fair play] {p.Name} ({p.UserId}) level {r.level}, score {math.floor(r.score)}, ping {ping} ms: {table.concat(parts, ", ")}. Last: {kind} {detail or ""}`)
	if not RunService:IsStudio() then
		pcall(function()
			AnalyticsService:LogCustomEvent(p, "FairPlay", r.level, {
				[Enum.AnalyticsCustomFieldKeys.CustomField01.Name] = kind,
				[Enum.AnalyticsCustomFieldKeys.CustomField02.Name] = `level {r.level}`,
				[Enum.AnalyticsCustomFieldKeys.CustomField03.Name] = if ping > 250 then "slow connection" else "good connection",
			})
		end)
	end
end

-- Counts one strike of a kind in F.weights. A burst of the same kind counts once, since a connection that catches up
-- delivers everything in one go.
function Suspicion.strike(p: Player, kind: string, detail: string?)
	if Config.cheatChecks == "off" or not p.Parent then
		return
	end
	local r, now = recordOf(p), os.clock()
	if now - (r.last[kind] or -math.huge) < F.strikeGap then
		return
	end
	r.last[kind] = now
	r.score = math.max(0, r.score - (now - r.at) * F.fade)
	r.at = now
	if r.score < F.reportAt / 2 then
		r.level = 0 -- it has died down, so another run is worth another report
	end
	r.score = math.min(F.scoreMax, r.score + F.weights[kind])
	r.counts[kind] = (r.counts[kind] or 0) + 1
	local level = if r.score >= F.kickAt then 2 elseif r.score >= F.reportAt then 1 else 0
	if level > r.level then
		r.level = level
		report(p, r, kind, detail)
		if level == 2 and Config.cheatKicks then
			p:Kick("Shockline's fair play check disconnected you. If your connection is bad, please rejoin.")
		end
	end
end

function Suspicion.score(p: Player): number
	local r = records[p]
	return if r then math.max(0, r.score - (os.clock() - r.at) * F.fade) else 0
end

-- Connects a remote, and drops messages from anyone who sends far more than a game needs. Use it for every remote that
-- clients fire.
function Suspicion.listen(remote: any, fn: (Player, ...any) -> ())
	remote.OnServerEvent:Connect(function(p: Player, ...)
		if Config.cheatChecks ~= "off" then
			local r, now = recordOf(p), os.clock()
			r.tokens = math.min(F.messageBurst, r.tokens + (now - r.tokensAt) * F.messageRate)
			r.tokensAt = now
			if r.tokens < 1 then
				Suspicion.strike(p, "flood", remote.Name)
				return
			end
			r.tokens -= 1
		end
		fn(p, ...)
	end)
end

Players.PlayerRemoving:Connect(function(p)
	records[p] = nil
end)

return Suspicion
