-- Studio only, never in the game: sets up the shots in ReplicatedStorage.Shockline.CaptureShots, one after another.
-- Set the attribute Capture on workspace (server side) to a shot ("S1"), a list ("S1,S4"), "stills" or "reel".
-- CaptureState says how far it is: "ready S1" (take the picture now), "playing V1 (3/25)", "done".
-- Stills wait at "ready" until workspace.CaptureNext is set to true. With the attribute CaptureHold true, clips also wait,
-- at "armed V1": start recording, then set CaptureNext. V4, V6 and V8 follow a timer on the map, so they say "armed" about
-- ten seconds ahead and don't wait.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Armor = require(Shared.Characters.Armor)
local Hitbox = require(Shared.Characters.Hitbox)
local Shots = require(Shared.CaptureShots)
local Bots = require(script.Parent.Bots)
local Combat = require(script.Parent.Combat)
local Match = require(script.Parent.Match)
local Modes = require(script.Parent.Modes)
local Pickups = require(script.Parent.Pickups)
local Spawns = require(script.Parent.Spawns)
local Units = require(script.Parent.Units)
local World = require(script.Parent.World)
local S = T.S

local SLATE = 0.5 -- seconds of plain magenta before every clip, to find the cuts by (client half)

local remote = Instance.new("RemoteEvent")
remote.Name = "Capture"
remote.Parent = Shared
local figures = Instance.new("Folder")
figures.Name = "CaptureFigures"
figures.Parent = workspace

local function v3(t): Vector3
	return Vector3.new(t[1], t[2], t[3]) * S
end

local function say(state: string)
	workspace:SetAttribute("CaptureState", state)
	print("[Capture] " .. state)
end

local function until_(what: string, seconds: number, test: () -> any)
	local ends = os.clock() + seconds
	while not test() do
		if os.clock() > ends then
			error(`gave up waiting for {what}`, 0)
		end
		task.wait()
	end
end

-- ---------------------------------------------------------------- the arena
local touched = true -- the match under way has been tampered with, or was never started by us

local function me(): Player
	return Players:GetPlayers()[1]
end

-- Starts a match on this map. `fresh`: even if one is on.
local function goTo(map: string, mode: string, fresh: boolean?)
	if not fresh and not touched and World.map.name == map and Modes.id == mode and Match.phase == "Playing" then
		return
	end
	until_("the match to be playing", 60, function()
		return Match.phase == "Playing"
	end)
	Match.skip() -- to the lobby, where bots leave the map
	World.load(map)
	Match.nextMode = mode
	until_("the next match", 60, function()
		return Match.phase == "Playing"
	end)
	until_("everyone to land", 20, function()
		for _, st in Units.state do
			if not st.alive then
				return false
			end
		end
		return true
	end)
	touched = false
end

-- The player's own body goes out of the way, where no bot minds it. The client doesn't draw it.
local function park()
	local p = me()
	local st, char = Units.state[p], p.Character
	st.alive = false
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if char and root then
		root.Anchored = true
		char:PivotTo(CFrame.new(Vector3.new(14, 30, 14) * S))
	end
end

local function clearBots(keep: { any }?)
	for u, st in Units.state do
		if not Units.isPlayer(u) and not (keep and table.find(keep, u)) then
			st.alive = false
			Units.removeCharacter(u)
			touched = true
		end
	end
end

local function standAt(char: Model, pos: Vector3, look: Vector3)
	local up = Vector3.new(0, Hitbox.rootHeight(char), 0)
	char:PivotTo(CFrame.lookAt(pos + up, Vector3.new(look.X, pos.Y, look.Z) + up))
end

local ANIMS = { idle = "rbxassetid://507766388", walk = "rbxassetid://507777826" } -- as in Bots.luau

local function play(char: Model, name: string)
	local animator = (char:FindFirstChildOfClass("Humanoid") :: Humanoid):FindFirstChildOfClass("Animator") :: Animator
	for _, t in animator:GetPlayingAnimationTracks() do
		t:Stop(0.15)
	end
	local a = Instance.new("Animation")
	a.AnimationId = ANIMS[name]
	animator:LoadAnimation(a):Play(0.15)
end

local actors: { [any]: boolean } = {}

-- Bots that do as they are told: they stand where they are put, and walk when `walk` says so. They can be hurt as usual.
local function cast(shot): { any }
	local list = {}
	if not shot.foes then
		return list
	end
	local mine = Units.teamIndex(me())
	for i, f in shot.foes do
		-- enemies of the player; with two, one from each side
		local team = if #shot.foes > 1 and shot.first ~= "fight" then i else 3 - (mine or 1)
		for u in Units.state do
			if not Units.isPlayer(u) and Units.teamIndex(u) == team and not table.find(list, u) then
				list[i] = u
				break
			end
		end
		local u = list[i] or error("not enough bots", 0)
		local char = u.Character
		Bots.remove(u) -- no brain
		actors[u] = true
		touched = true
		local from, to = v3(f[1]), if f[2] then v3(f[2]) else nil
		local face = to or (if shot.at then v3(shot.at) else if shot.fall then from + (from - v3(shot.fall.from)) else Vector3.zero)
		char:FindFirstChild("HumanoidRootPart").AssemblyLinearVelocity = Vector3.zero
		standAt(char, from, if shot.at then v3(shot.at) else face)
		-- a Humanoid keeps going the way its last Move said, so stop it, and hold it still until the clip starts
		local hum = char:FindFirstChildOfClass("Humanoid")
		hum:Move(Vector3.zero, false)
		char:FindFirstChild("HumanoidRootPart").Anchored = true
		play(char, "idle")
		u.captureTo = to
	end
	clearBots(list)
	return list
end

local function letGo(u)
	local root = u.Character and u.Character:FindFirstChild("HumanoidRootPart")
	if root then
		root.Anchored = false
		root:SetNetworkOwner(nil)
	end
end

local function walk(u)
	local char = u.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum and u.captureTo and Units.state[u].alive then
		play(char, "walk")
		hum.AutoRotate = true
		hum:MoveTo(u.captureTo)
		hum.MoveToFinished:Once(function()
			if char.Parent and hum.Health > 0 then
				hum:Move(Vector3.zero, false)
				play(char, "idle")
			end
		end)
	end
end

-- Gives an actor its brain back, off the map: Spawns.spawn needs it for the next life.
local function release(u)
	if not actors[u] then
		return
	end
	actors[u] = nil
	local st = Units.state[u]
	if st then
		if st.alive then
			st.alive = false
			Units.removeCharacter(u)
		end
		Bots.add(u, u.Name)
	end
end

local function releaseAll()
	for u in table.clone(actors) do
		release(u)
	end
end

-- An actor who dies comes back by itself as a normal bot.
game:GetService("RunService").Heartbeat:Connect(function()
	for u in table.clone(actors) do
		local st = Units.state[u]
		if not st or not st.alive then
			release(u)
		end
	end
end)

-- From here on this foe thinks for itself, and is a normal bot.
local function wake(u)
	actors[u] = nil
	Bots.add(u, u.Name)
	Bots.spawned(u)
end

-- Nothing hurts the player while they film.
local safe = false
game:GetService("RunService").Heartbeat:Connect(function()
	local p = safe and me()
	local st = p and Units.state[p]
	if st and st.alive then
		st.shield, st.health = T.maxShield, T.maxHealth
	end
end)

local function give(p: Player, id: string)
	local st = Units.state[p]
	local other = if id == "pistol" then "carbine" else "pistol"
	st.carry, st.slot, st.weapons = { id, other }, 1, {}
	for _, w in st.carry do
		st.weapons[w] = Units.newWeapon(T.Weapons[w].mag, T.Weapons[w].reserve)
	end
	Units.showGun(p)
	Units.sendCarry(p)
end

-- Puts the player on their mark with a full life.
local function mark(shot)
	local p = me()
	touched = true
	Spawns.spawn(p)
	until_("the player to land", 15, function()
		local char = p.Character
		return Units.state[p].alive and char and char:FindFirstChild("HumanoidRootPart")
	end)
	task.wait(0.4) -- their machine is ready for the new body
	give(p, shot.gun)
	standAt(p.Character :: Model, v3(shot.at), v3(shot.look))
end

-- ---------------------------------------------------------------- posed figures
local SHAPES = {
	classic = { HeightScale = 1, WidthScale = 1, DepthScale = 1, BodyTypeScale = 0, ProportionScale = 0, HeadScale = 1, top = { 45, 72, 160 }, legs = { 52, 122, 52 }, skin = { 234, 184, 146 } },
	tall = { HeightScale = 1.05, WidthScale = 0.85, DepthScale = 0.9, BodyTypeScale = 0.6, ProportionScale = 0.3, HeadScale = 0.95, top = { 140, 34, 48 }, legs = { 38, 40, 52 }, skin = { 124, 80, 56 } },
	slender = { HeightScale = 1.05, WidthScale = 0.7, DepthScale = 0.8, BodyTypeScale = 1, ProportionScale = 1, HeadScale = 0.95, top = { 92, 48, 140 }, legs = { 36, 40, 58 }, skin = { 204, 142, 105 } },
	heavy = { HeightScale = 0.95, WidthScale = 1, DepthScale = 1, BodyTypeScale = 0.3, ProportionScale = 0, HeadScale = 1, top = { 230, 190, 60 }, legs = { 60, 60, 66 }, skin = { 160, 110, 80 } },
	tiny = { HeightScale = 0.9, WidthScale = 0.8, DepthScale = 0.85, BodyTypeScale = 0, ProportionScale = 0, HeadScale = 1, top = { 214, 120, 40 }, legs = { 44, 78, 134 }, skin = { 234, 184, 146 } },
}

local function describe(shape: string): HumanoidDescription
	if shape == "me" then
		local ok, d = pcall(function()
			return Players:GetHumanoidDescriptionFromUserId(me().UserId)
		end)
		if ok then
			return d
		end
		shape = "classic"
	end
	local d, s = Instance.new("HumanoidDescription"), SHAPES[shape]
	local function rgb(c): Color3
		return Color3.fromRGB(c[1], c[2], c[3])
	end
	d.HeightScale, d.WidthScale, d.DepthScale, d.HeadScale = s.HeightScale, s.WidthScale, s.DepthScale, s.HeadScale
	d.BodyTypeScale, d.ProportionScale = s.BodyTypeScale, s.ProportionScale
	d.HeadColor, d.LeftArmColor, d.RightArmColor = rgb(s.skin), rgb(s.top), rgb(s.top)
	d.TorsoColor, d.LeftLegColor, d.RightLegColor = rgb(s.top), rgb(s.legs), rgb(s.legs)
	return d
end

local function floorUnder(pos: Vector3): Vector3
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { World.root.Collision }
	local hit = workspace:Raycast(pos + Vector3.new(0, 1 * S, 0), Vector3.new(0, -4 * S, 0), params)
	return if hit then hit.Position else pos
end

local function pose(shot)
	for _, f in shot.figures or {} do
		local char = Players:CreateHumanoidModelFromDescription(describe(f.shape), Enum.HumanoidRigType.R15)
		char.Name = "Figure"
		local color = T.Teams[f.team].color
		if not Armor.dress(char, color) then
			error("no armor: is shockline_armor imported?", 0)
		end
		Armor.showShield(char, 1)
		local hum = char:FindFirstChildOfClass("Humanoid") :: Humanoid
		hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None;
		(char:FindFirstChild("HumanoidRootPart") :: BasePart).Anchored = true
		char:SetAttribute("CaptureGun", f.gun)
		char:SetAttribute("CapturePitch", f.pitch or -0.9)
		char:SetAttribute("Color", color)
		local pos = Vector3.new(f[1], f[2], f[3]) * S
		pos = if shot.stage then pos else floorUnder(pos)
		standAt(char, pos, Vector3.new(f.look[1], 0, f.look[2]) * S)
		char.Parent = figures
	end
end

-- ---------------------------------------------------------------- what happens in a shot, besides the camera
local function countPad(shot): number
	-- take what is on the pad, so that it counts down to the Comet
	local p, at = me(), v3(shot.pad)
	local pad
	for _, d in World.root.Pickups:GetChildren() do
		if d:GetAttribute("Kind") == "weapon" and (d.Position - at).Magnitude < 1.5 * S then
			pad = d
		end
	end
	if not pad then
		error("no pad there", 0)
	end
	if pad:GetAttribute("Item") == "rocket" and pad:GetAttribute("Ready") then
		-- the Orb's turn comes first, and ours is the turn after it
		Pickups.reset()
	end
	if pad:GetAttribute("Ready") then
		Spawns.spawn(p)
		task.wait(0.5)
		standAt(p.Character :: Model, pad.Position, Vector3.zero)
		task.wait(0.2)
		Pickups.take(p, pad)
		until_("the pad to be empty", 5, function()
			return not pad:GetAttribute("Ready")
		end)
		park()
	end
	return pad:GetAttribute("ReadyAt")
end

local function waitForNext()
	until_("CaptureNext", 1200, function()
		return workspace:GetAttribute("CaptureNext")
	end)
end

local function film(id: string, shot)
	remote:FireAllClients("black")
	goTo(shot.map, shot.mode or "slayer", shot.fresh)
	local foes = cast(shot)
	if shot.still or shot.figures then
		clearBots()
	end
	safe = shot.first == "fight"
	if shot.first then
		mark(shot)
	else
		park()
	end
	pose(shot)
	if shot.pad then
		local readyAt = countPad(shot)
		until_("the last seconds", 90, function()
			return readyAt - workspace:GetServerTimeNow() < 15
		end)
		say("armed " .. id)
		until_("the countdown", 90, function()
			return readyAt - workspace:GetServerTimeNow() < 4.5 + SLATE
		end)
	elseif shot.hill then
		local function movesWithin(seconds: number)
			until_("the hill to be about to move", 90, function()
				local hill = workspace:FindFirstChild("ShocklineHill")
				local left = hill and hill:GetAttribute("MovesIn")
				return left and left <= seconds and left > 0
			end)
		end
		movesWithin(14)
		say("armed " .. id)
		movesWithin(4)
	elseif shot.first == "lane" then
		-- just after the lanes come on, so that they carry us all the way
		local function on(): boolean
			local lane = World.root.Lanes:FindFirstChild("Lane") :: BasePart
			return lane.AssemblyLinearVelocity.Magnitude > 1
		end
		until_("the lanes to stop", 45, function()
			return not on()
		end)
		task.wait(8)
		say("armed " .. id)
		until_("the lanes to start", 45, on)
		standAt(me().Character :: Model, v3(shot.at), v3(shot.look))
	elseif not shot.fresh then
		task.wait(shot.live or 1.5) -- everything has loaded and settled
		if not shot.still and workspace:GetAttribute("CaptureHold") then
			workspace:SetAttribute("CaptureNext", false)
			say("armed " .. id)
			waitForNext()
		end
	end
	local targets = {}
	for i, u in foes do
		targets[i] = u.Character
	end
	if shot.still then
		remote:FireAllClients("play", id, targets)
		task.wait(1.5)
		workspace:SetAttribute("CaptureNext", false)
		say("ready " .. id)
		waitForNext()
	else
		remote:FireAllClients("play", id, targets)
		task.wait(SLATE)
		if shot.first == "pad" then -- the pad throws them as the clip starts
			standAt(me().Character :: Model, v3(shot.at), v3(shot.look))
		end
		local start = os.clock()
		for _, u in foes do
			letGo(u)
		end
		if shot.pad then
			task.delay(3.4, function()
				for _, u in foes do
					walk(u)
				end
			end)
		elseif shot.first == "fight" and not shot.rush then
			for _, u in foes do
				wake(u)
			end
		elseif not shot.fall then
			for _, u in foes do
				walk(u)
			end
		end
		if shot.fall then
			task.delay(shot.fall.after, function()
				Combat.kill(foes[1], nil, "Fell", v3(shot.fall.from)) -- "Fell": never one of the special deaths
			end)
		end
		task.wait(math.max(0, shot.length - (os.clock() - start)))
	end
	remote:FireAllClients("black")
	safe = false
	releaseAll()
	figures:ClearAllChildren()
end

local busy = false
local function run(list: string)
	if busy or list == "" then
		return
	end
	busy = true
	local ids = Shots.order[list] or string.split(list, ",")
	local failed = {}
	for i, id in ids do
		local shot = Shots[id]
		if not shot then
			table.insert(failed, id .. ": no such shot")
			continue
		end
		say(`playing {id} ({i}/{#ids})`)
		local ok, err = pcall(film, id, shot)
		if not ok then
			warn(`[Capture] {id}: {err}`)
			table.insert(failed, `{id}: {err}`)
			safe = false
			releaseAll()
			figures:ClearAllChildren()
			touched = true
		end
	end
	local p = me()
	if p and not Units.state[p].alive then
		Spawns.spawn(p) -- back in the game
	end
	remote:FireAllClients("off")
	workspace:SetAttribute("Capture", "")
	say(if #failed == 0 then "done" else "done, except " .. table.concat(failed, "; "))
	busy = false
end

workspace:GetAttributeChangedSignal("Capture"):Connect(function()
	task.spawn(run, workspace:GetAttribute("Capture") or "")
end)
say("waiting")
