-- Everything you hear. Sounds.luau says what plays, and Recordings.luau how loud; the other modules say when.
--   Audio.own    you did it, or it happened to you: no direction
--   Audio.at     it happened somewhere: it comes from there, and fades and dulls with distance
-- Most sounds are stretches of one long file, the bank (Bank.luau, tools/audio/build_roblox_bank.py). So are the newer maps' background
-- loops and their own sounds, in a second one (MapSounds.luau, tools/audio/build_roblox_maps.mjs). The rest have a file each,
-- recorded from the browser game's own mixer (src/audio.js). Both have their echo in them, so nothing is added here: your own sounds, and what your camera hears, go through a limiter and
-- the volume setting to your speakers.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Water = require(Shared.Water)
local Bank = require(script.Parent.Bank)
local MapSounds = require(script.Parent.MapSounds)
local Quality = require(script.Parent.Quality)
local Recordings = table.clone(require(script.Parent.Recordings))
local SoundIds = require(script.Parent.SoundIds) :: { [string]: number }
local Settings = require(script.Parent.Settings)
local Sounds = require(script.Parent.Sounds)
local S = T.S

local player = Players.LocalPlayer

local Audio = {}

local GROUP = "Shockline" -- keeps our microphone to our own sounds, so it never doubles voice chat
local MOST = 3 -- of one recording at once, near and far each
local BANK, MAPS, BANK_MOST, BANK_READY = "bank", "maps", 20, 8 -- its players take any sound in it: at most this many each, and this many made at the start
local RANGE = 12 -- metres to half as loud, as in the browser game
local FAINT = 0.02 -- quieter than this next to your own isn't worth playing
local FAR = 0.45 -- quieter than this next to your own, and it is the recording from far off
local LATE = 0.25 -- seconds a sound may wait for its file before it is skipped
local PATIENCE = 30 -- seconds after which a file that still hasn't come is reported

-- Once the bank is uploaded, what is in it replaces the browser game's recordings. The maps' file adds to them.
local banked: { [string]: { number } } = {} -- where a sound is in its file, and which file that is
local home: { [string]: string } = {}
for file, contents in { [BANK] = Bank, [MAPS] = MapSounds } :: { [string]: any } do
	if SoundIds[file] then
		for name, at in contents.at do
			banked[name], home[name] = at, file
		end
		for name, r in contents.levels do
			local old = Recordings[name]
			r.own, r.carry = r.own or (if old then old.own else 1), r.carry or (if old then old.carry else 1.25)
			Recordings[name] = r
		end
	end
end

-- ---------------------------------------------------------------- the mixer
local folder = Instance.new("Folder")
folder.Name = "ShocklineAudio"
folder.Parent = SoundService

local function wire(from: Instance, to: Instance)
	local w = Instance.new("Wire")
	w.SourceInstance, w.TargetInstance = from, to
	w.Parent = to
end

local function stage(class: string, name: string, to: Instance?): any
	local i = Instance.new(class)
	i.Name = name
	i.Parent = folder
	if to then
		wire(i, to)
	end
	return i
end

local output = stage("AudioDeviceOutput", "Output")
output.Player = player
local loudness = stage("AudioFader", "Volume", output) -- the player's own setting
local muffle = stage("AudioFilter", "Muffle", loudness) -- wading in water that dulls what you hear
muffle.FilterType = Enum.AudioFilterType.Lowpass12dB
muffle.Bypass = true
local limiter = stage("AudioLimiter", "Limiter", muffle) -- big moments stay big without crackling
limiter.MaxLevel = -1 -- dB: a little room for the peaks between samples
local ears = Instance.new("AudioListener")
ears.AudioInteractionGroup = GROUP
ears.Parent = workspace.CurrentCamera
wire(ears, limiter)

local function setVolume()
	loudness.Volume = Settings.get("volume")
end
Settings.onChange(setVolume)
setVolume()

-- ---------------------------------------------------------------- voices: a recording being played
type Voice = { player: AudioPlayer, spot: Attachment?, filter: AudioFilter?, emitter: AudioEmitter?, started: number, turn: number }
local near: { [string]: { Voice } } = {}
local far: { [string]: { Voice } } = {}

local function newVoice(file: string, world: boolean): Voice
	local p = Instance.new("AudioPlayer")
	p.Name = file
	p.Asset = `rbxassetid://{SoundIds[file]}`
	local v: Voice = { player = p, started = 0, turn = 0 }
	if world then
		local spot = Instance.new("Attachment")
		spot.Name = "ShocklineSound"
		local filter, emitter = Instance.new("AudioFilter"), Instance.new("AudioEmitter")
		filter.FilterType = Enum.AudioFilterType.Lowpass12dB
		emitter.AudioInteractionGroup = GROUP
		wire(p, filter)
		wire(filter, emitter)
		p.Parent, filter.Parent, emitter.Parent = spot, spot, spot
		spot.Parent = workspace.Terrain
		v.spot, v.filter, v.emitter = spot, filter, emitter
	else
		wire(p, limiter)
		p.Parent = folder
	end
	return v
end

-- A free voice for this recording, or the one that has played the longest.
local function voiceFor(pool: { [string]: { Voice } }, sound: string): Voice
	local file = home[sound] or sound
	local list = pool[file]
	if not list then
		list = {}
		pool[file] = list
	end
	local oldest: Voice? = nil
	for _, v in list do
		if not v.player.IsPlaying and os.clock() - v.started > LATE then
			return v
		end
		if not oldest or v.started < oldest.started then
			oldest = v
		end
	end
	if oldest and #list >= (if file == BANK or file == MAPS then BANK_MOST else MOST) then
		return oldest
	end
	local v = newVoice(file, pool == far)
	table.insert(list, v)
	return v
end

local function play(v: Voice, file: string, volume: number, speed: number)
	local p = v.player
	local part = banked[file]
	local from = if part then part[1] else 0
	v.started = os.clock()
	v.turn += 1
	p.Volume = math.min(volume, 3)
	p.PlaybackSpeed = speed
	local function begin()
		p:Stop()
		if part then
			p.PlaybackRegion = NumberRange.new(from, part[2])
		end
		p.TimePosition = from
		p:Play()
	end
	if p.IsReady then
		begin()
		return
	end
	-- the file is still loading: play it if it comes in time, or it would be out of step with what you see
	local turn = v.turn
	task.spawn(function()
		while not p.IsReady do
			if os.clock() - v.started > LATE then
				return
			end
			task.wait()
		end
		if v.turn == turn then
			begin()
		end
	end)
end

-- How loud something this many studs away is next to your own, as in the browser game but gone altogether at 130 m.
local REACH = 130 * S
local function left(name: string, studs: number): number
	if studs >= REACH then
		return 0
	end
	local r = Recordings[name]
	local volume = (Sounds.others[name] or 1) / r.own * (1 - (studs / REACH) ^ 4) / (1 + studs / (RANGE * S))
	return r.carry * volume / (1 + (r.carry ^ 3 - 1) * volume ^ 3) ^ (1 / 3) -- held down up close, as by the compressor
end

-- The same as a curve that starts at 1, for the emitters.
local curves: { [string]: { [number]: number } } = {}
local function curveFor(name: string): { [number]: number }
	local curve = curves[name]
	if not curve then
		curve = {}
		for _, k in { 0, 0.01, 0.02, 0.04, 0.07, 0.11, 0.17, 0.25, 0.36, 0.5, 0.7, 0.85, 1 } do
			curve[k * REACH] = left(name, k * REACH) / left(name, 0)
		end
		curves[name] = curve
	end
	return curve
end

local lastTake: { [string]: number } = {}
local function pick(name: string, takes: number): string?
	local take = math.random(takes)
	if takes > 1 and take == lastTake[name] then
		take = take % takes + 1 -- never the same recording twice running
	end
	lastTake[name] = take
	local file = `{name}_{take}`
	return if banked[file] or SoundIds[file] then file else nil
end

local function speedOf(name: string, speed: number?): number
	return (speed or 1) * (if Recordings[name].sampled then 0.97 + math.random() * 0.06 else 1)
end

-- ---------------------------------------------------------------- playing them
local lastOwn: { [string]: number } = {}

-- Your own. `volume` is on top of the recording's own; `speed` 0.8 is lower and slower.
function Audio.own(name: string, volume: number?, speed: number?)
	local now = os.clock()
	if now - (lastOwn[name] or 0) < 0.03 then
		return -- pellets that land together are one hit
	end
	lastOwn[name] = now
	local r = Recordings[name]
	local file = r and pick(name, r.takes)
	if file then
		local louder = if banked[file] then 1 else Sounds.louder[name] or 1
		play(voiceFor(near, file), file, r.level * louder * (volume or 1), speedOf(name, speed))
	end
end

-- At a place in the world.
function Audio.at(name: string, at: Vector3, volume: number?, speed: number?)
	local r = Recordings[name]
	if not r then
		return
	end
	local loud = volume or 1
	local now = left(name, (at - workspace.CurrentCamera.CFrame.Position).Magnitude) * loud
	if now < FAINT / Quality.level() then
		return
	end
	local distant = if now < FAR then r.far else nil
	local file = if distant then pick(name .. "_far", distant.takes) else pick(name, r.takes)
	if not file then
		return
	end
	local v = voiceFor(far, file)
	;(v.spot :: Attachment).WorldPosition = at
	-- distance dulls the sampled sounds; the recordings from far off already are, up to a point
	local dull = r.sampled and (not distant or now < 0.2)
	;(v.filter :: AudioFilter).Frequency = if dull then 1200 + 18800 * math.min(now, 1) ^ 1.6 else 20000
	;(v.emitter :: AudioEmitter):SetDistanceAttenuation(curveFor(name))
	play(v, file, (if distant then distant.level else r.level) * left(name, 0) * loud, speedOf(name, speed))
end

-- From a character: your own if it is you.
function Audio.from(name: string, char: Model?)
	if char and char == player.Character then
		Audio.own(name)
	elseif char and char:IsDescendantOf(workspace) then
		Audio.at(name, char:GetPivot().Position)
	end
end

-- ---------------------------------------------------------------- your kills
local spree, lastKill = 0, 0

-- You killed someone. Another soon after plays higher, and so on up the scale.
function Audio.kill()
	local now = os.clock()
	spree = if now - lastKill < Sounds.SPREE then spree + 1 else 0
	lastKill = now
	Audio.own("kill")
	if spree > 0 then
		Audio.own("spree", 1, 2 ^ (Sounds.climb[math.min(spree, #Sounds.climb)] / 12))
	end
end

-- ---------------------------------------------------------------- guns
local shots: { [any]: { last: number, count: number } } = {} -- the Carbine bursts being fired
local lastArc = 0
local SPUN = 1.22 -- how much faster the Arc Repeater sounds at full spin, and the Live Wire always

-- A shot. `barrel` is where, or nil for your own. `spin`: how far your Arc Repeater has spun up, which raises its pitch.
function Audio.shot(id: string, char: Model?, barrel: Vector3?, spin: number?)
	local function sound(name: string, speed: number?)
		if barrel then
			Audio.at(name, barrel, 1, speed)
		else
			Audio.own(name, 1, speed)
		end
	end
	if not Recordings[id] then
		return
	end
	if barrel and char and char:GetAttribute("Gun") == "core" then -- the Live Wire has hit someone
		Audio.at("arc", barrel, 1, SPUN)
		Audio.at("arcEnd", barrel, 0.7)
		return
	end
	local now = os.clock()
	if id == "chill" then
		sound(id, 0.9 + math.random() * 0.2) -- its shimmer is never quite the same note
	elseif id == "arc" then
		sound(id, 1 + (spin or 0) * (SPUN - 1))
	else
		sound(id)
	end
	if id == "carbine" and char then
		local burst = shots[char]
		if not burst or now - burst.last > 0.2 then
			burst = { last = now, count = 0 }
			shots[char] = burst
		end
		burst.last = now
		burst.count += 1
		if burst.count == T.Weapons.carbine.burst then
			shots[char] = nil
			sound("carbineTail") -- the room rings on after the last round
		end
	elseif id == "arc" and not barrel then
		lastArc = now
		task.delay(0.1, function()
			if lastArc == now then
				Audio.own("arcEnd") -- you let go, and it sizzles out
			end
		end)
	end
end

-- ---------------------------------------------------------------- what others do, and what happens to everyone
-- From Remotes.Act: someone threw or slashed. Your own played when you pressed. As in the browser game, you don't hear
-- anyone else reload or swing.
function Audio.act(char: Model?, what: string)
	if not char or char == player.Character then
		return
	end
	if what == "melee" and char:GetAttribute("Gun") == "core" then
		Audio.at("arc", char:GetPivot().Position, 0.5, SPUN)
	elseif what == "throw" then
		Audio.from("throw", char)
	elseif what == "slash" then
		Audio.from("bladeWind", char)
		task.delay(T.Weapons.blade.cock, Audio.from, "bladeStrike", char)
	end
end

-- Your slash or strike, with the Live Wire (`core`) or without, and the lunge if it has further to go. The cut itself comes when the lunge ends (Audio.cut).
function Audio.swing(blade: boolean, far_: boolean, core: boolean?)
	Audio.own(if blade then "bladeWind" else "whoosh")
	if core then
		Audio.own("arc", 0.67, SPUN)
	end
	if far_ then
		Audio.own("lunge")
		if blade then
			Audio.own("bladeCharge")
		end
	elseif blade then
		task.delay(T.Weapons.blade.cock, Audio.cut)
	end
end

-- Your Live Wire has hit someone.
function Audio.zap()
	Audio.own("arc", 1.1, SPUN)
	Audio.own("arcEnd")
end

function Audio.cut()
	Audio.own("bladeStrike")
end

-- Your shot or strike has landed, as far as your own screen knows. `head`: on the head, with a gun that rewards it.
function Audio.landed(kind: string, head: boolean?, strike: string?)
	if strike then
		Audio.own(if strike == "behind" then "meleeKill" else "melee")
	end
	Audio.own(if head and kind == "body" then "head" else "hit") -- a shield takes the head's extra
end

-- From the server: someone was hurt. `known`: you heard it already (Audio.landed). `heavy` is "melee", "behind" or "blade".
function Audio.hurt(victim: Model, byMe: boolean, known: boolean, kind: string, heavy: string?)
	if not known then
		if heavy == "behind" or heavy == "melee" then
			local name = if heavy == "behind" then "meleeKill" else "melee"
			if byMe then
				Audio.own(name)
			else
				Audio.from(name, victim)
			end
		end
		if byMe then
			Audio.own("hit")
		end
	end
	if kind == "pop" then
		Audio.from("shieldPop", victim)
	end
end

-- From the server: someone died. `special` is "explode", "melt", "confetti" or nil.
function Audio.died(char: Model?, special: string?)
	Audio.from("death", char)
	if special then
		Audio.from(if special == "explode" then "gib" elseif special == "confetti" then "partyHorn" else "melt", char)
	end
end

function Audio.boom(kind: string, at: Vector3)
	for name, volume in Sounds.boom[kind] or {} do
		Audio.at(name, at, volume)
	end
end

-- Something in the air has touched a wall or the floor. `change`: how much its velocity turned, in studs a second.
function Audio.bounce(kind: string, at: Vector3, change: number)
	local name = Sounds.bounce[kind]
	if name and change > 3.5 * S then -- or it is only rolling
		Audio.at(name, at)
	end
end

-- ---------------------------------------------------------------- the map
local ambience: AudioPlayer? = nil

local function enter(map: Instance)
	local name = map:GetAttribute("MapName") or "confetti"
	if ambience then
		ambience:Destroy()
		ambience = nil
	end
	local loop = `amb_{name}`
	if SoundIds[loop .. "2"] then
		loop ..= "2" -- a newer one
	end
	local id, part = SoundIds[home[loop] or loop], banked[loop]
	if id then
		local a = Instance.new("AudioPlayer")
		a.Name = loop
		a.Asset = `rbxassetid://{id}`
		if part then
			a.PlaybackRegion = NumberRange.new(part[1], part[2])
		end
		a.Looping = true
		a.Volume = Recordings[loop].level
		wire(a, limiter)
		a.Parent = folder
		ambience = a
		task.spawn(function()
			while a.Parent and not a.IsReady do
				task.wait(0.1)
			end
			if a.Parent then
				if part then
					a.TimePosition = part[1]
				end
				a:Play()
			end
		end)
	end
	-- Gunmetal's speed lanes switch on and off
	local lanes = map:WaitForChild("Lanes", 5)
	if lanes then
		lanes:GetAttributeChangedSignal("On"):Connect(function()
			Audio.own(if lanes:GetAttribute("On") then "lanesOn" else "lanesOff")
		end)
	end
end

-- Roblox plays its own sounds for landing and dying. Ours replace them; its footsteps stay.
local mute = Instance.new("SoundGroup")
mute.Name = "ShocklineMuted"
mute.Volume = 0
mute.Parent = SoundService
local function quieten(char: Instance)
	local function check(d: Instance)
		if d:IsA("Sound") and (d.Name == "Died" or d.Name == "Landing") then
			d.SoundGroup = mute
		end
	end
	char.DescendantAdded:Connect(check)
	for _, d in char:GetDescendants() do
		check(d)
	end
end

-- ---------------------------------------------------------------- the lobby's music
-- A song for each room (server Lobby.luau names the room), from Roblox's licensed music. It goes on where it left off, as a visit is
-- much shorter than a song, and the map's ambience makes way for it.
local MUSIC = 0.5 -- as loud as this next to the file itself
local MUSIC_IN, MUSIC_OUT = 1.5, 0.8 -- seconds to fade

local songs: { [string]: AudioPlayer } = {}
local song: AudioPlayer? = nil
local faded = 0 -- 0 to 1: how far the music has come in
local lastMusic: number? = nil

-- The song of the room that is there now, fetched as soon as the room is, so that it is ready when the match ends.
local function songNow(): AudioPlayer?
	local lobby = workspace:FindFirstChild("ShocklineLobby")
	local room = lobby and lobby:GetAttribute("Room")
	local name = `music_{room}`
	local id = SoundIds[name]
	if not id then
		return nil
	end
	local p = songs[name]
	if not p then
		p = Instance.new("AudioPlayer")
		p.Name = name
		p.Asset = `rbxassetid://{id}`
		p.Looping = true
		p.Volume = 0
		wire(p, limiter)
		p.Parent = folder
		songs[name] = p
		task.delay(PATIENCE, function()
			if not p.IsReady then
				warn(`Shockline: {name} has not loaded`) -- Roblox can take a licensed song away
			end
		end)
	end
	return p
end

-- Every frame. `on`: you are in the lobby.
function Audio.music(now: number, on: boolean)
	local dt = math.min(now - (lastMusic or now), 0.1)
	lastMusic = now
	if faded == 0 then
		song = songNow()
	end
	local p = song
	if not p then
		return
	end
	local loud = Settings.get("music")
	local before = faded
	if on and loud > 0 and p.IsReady then
		faded = math.min(1, faded + dt / MUSIC_IN)
	else
		faded = math.max(0, faded - dt / MUSIC_OUT)
	end
	p.Volume = MUSIC * loud * faded
	if faded > 0 and not p.IsPlaying then
		p:Play()
	elseif faded == 0 and p.IsPlaying then
		p:Stop() -- keeps its place
	end
	if ambience and (faded ~= before or faded > 0) then
		ambience.Volume = Recordings[ambience.Name].level * (1 - faded)
	end
end

function Audio.start()
	workspace.ChildAdded:Connect(function(c: Instance)
		if c.Name == "ShocklineMap" then
			enter(c)
		end
	end)
	local map = workspace:FindFirstChild("ShocklineMap")
	if map then
		task.spawn(enter, map)
	end
	CollectionService:GetInstanceAddedSignal("ShocklineUnit"):Connect(quieten)
	for _, char in CollectionService:GetTagged("ShocklineUnit") do
		quieten(char)
	end
	-- fetch every file now, a few at a time, so the first shot isn't silent
	task.spawn(function()
		local function ready(pool: { [string]: { Voice } }, file: string, count: number)
			local list = pool[file] or {}
			pool[file] = list
			while #list < count do
				table.insert(list, newVoice(file, pool == far))
			end
		end
		for _, pool in { near, far } do
			if SoundIds[BANK] then
				ready(pool, BANK, BANK_READY)
			end
		end
		if SoundIds[MAPS] then
			ready(near, MAPS, 2) -- or a map's first chime would be skipped
		end
		for name, r in Recordings do
			if Bank.levels[name] and SoundIds[BANK] then
				continue
			end
			local count = if r.sampled then 2 else 1 -- a gun comes round to the same recording while it still rings
			for i = 1, r.takes do
				local file = `{name}_{i}`
				if SoundIds[file] then
					ready(near, file, count)
					ready(far, file, count)
					task.wait()
				end
			end
			for i = 1, if r.far then r.far.takes else 0 do
				local file = `{name}_far_{i}`
				if SoundIds[file] then
					ready(far, file, count)
					task.wait()
				end
			end
		end
		-- a file this game may not use never loads and says nothing, so name it in the log (F9)
		task.wait(PATIENCE)
		local silent = {}
		for _, pool in { near, far } do
			for file, voices in pool do
				if not voices[1].player.IsReady and not table.find(silent, file) then
					table.insert(silent, file)
				end
			end
		end
		if #silent > 0 then
			table.sort(silent)
			warn(`Shockline: {#silent} sounds have not loaded: {table.concat(silent, ", ")}`)
		end
	end)
end

-- ---------------------------------------------------------------- your own body
local shield = T.maxShield
local charging, nextBeep = false, 0
local fall = 0 -- how fast you were last falling

function Audio.reset()
	shield, charging, fall, spree, lastKill = T.maxShield, false, 0, 0, 0
end

local OPEN, DULL = 20000, 650 -- Hz, as in the browser game
local dull = 0 -- 0 to 1
local lastMuffle: number? = nil

local function stepMuffle(on: boolean, now: number)
	local dt = math.min(now - (lastMuffle or now), 0.1)
	lastMuffle = now
	local to = if on then 1 else 0
	if dull == to then
		return
	end
	-- quick, but not at once, or it clicks
	dull = if on then math.min(1, dull + dt / 0.1) else math.max(0, dull - dt / 0.25)
	muffle.Bypass = dull == 0
	muffle.Frequency = OPEN * (DULL / OPEN) ^ dull
end

-- Every frame. `char` is your character while you are alive and fighting.
function Audio.step(now: number, char: Model?)
	if ears.Parent ~= workspace.CurrentCamera then
		ears.Parent = workspace.CurrentCamera
	end
	local body = char and char:FindFirstChildOfClass("Humanoid")
	stepMuffle(body ~= nil and Water.muffles(body), now)
	if not char then
		return
	end
	local new = char:GetAttribute("Shield") or T.maxShield
	if new > shield and new < T.maxShield then
		if not charging then
			charging = true
			Audio.own("shieldCharge")
		end
	elseif new ~= shield then
		charging = false
	end
	shield = new
	if shield <= 0 and now >= nextBeep then
		nextBeep = now + 0.5
		Audio.own("beep")
	end
	local hum, root = char:FindFirstChildOfClass("Humanoid"), char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if hum and root then
		if hum.FloorMaterial == Enum.Material.Air then
			fall = -root.AssemblyLinearVelocity.Y
		else
			if fall > 6 * S then
				Audio.own("land")
			end
			fall = 0
		end
	end
end

return Audio
