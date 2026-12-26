-- Everything you hear. Sounds.luau says what each sound is; the other modules say when.
--   Audio.own    you did it, or it happened to you: no direction
--   Audio.at     it happened somewhere: it comes from there, and fades and dulls with distance
-- Built on Roblox's audio objects, wired like the mixer in src/audio.js:
--   sounds in the world -> what your camera hears -\
--   your own sounds ------------------------------> the map's echo -> limiter -> your speakers
--   cues and the map's ambience ---------------------------------------^
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local T = require(ReplicatedStorage:WaitForChild("Shockline").Tuning)
local Quality = require(script.Parent.Quality)
local SoundIds = require(script.Parent.SoundIds) :: { [string]: number }
local Sounds = require(script.Parent.Sounds)
local S = T.S

local player = Players.LocalPlayer

local Audio = {}

local GROUP = "Shockline" -- keeps our microphone to our own sounds, so it never doubles voice chat
local MOST = 3 -- of one recording at once, near and far each
local RANGE = 12 -- metres to half as loud
local FAINT = 0.03 -- quieter than this isn't worth playing
local LATE = 0.25 -- seconds a sound may wait for its file before it is skipped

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
local limiter = stage("AudioLimiter", "Limiter", output) -- big moments stay big without crackling
local dry = stage("AudioFader", "Dry", limiter)
local echo = stage("AudioReverb", "Echo", limiter)
echo.DryLevel = 0
local wet = stage("AudioFader", "Wet", echo)
local ears = Instance.new("AudioListener")
ears.AudioInteractionGroup = GROUP
ears.Parent = workspace.CurrentCamera
wire(ears, wet)

-- ---------------------------------------------------------------- voices: a recording being played
type Voice = { player: AudioPlayer, spot: Attachment?, filter: AudioFilter?, emitter: AudioEmitter?, range: number?, started: number, turn: number }
local near: { [string]: { Voice } } = {}
local far: { [string]: { Voice } } = {}

local function newVoice(file: string, world: boolean, bus: Instance): Voice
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
		wire(p, bus)
		p.Parent = folder
	end
	return v
end

-- A free voice for this recording, or the one that has played the longest.
local function voiceFor(pool: { [string]: { Voice } }, file: string, bus: Instance): Voice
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
	if oldest and #list >= MOST then
		return oldest
	end
	local v = newVoice(file, pool == far, bus)
	table.insert(list, v)
	return v
end

local function play(v: Voice, volume: number, speed: number)
	local p = v.player
	v.started = os.clock()
	v.turn += 1
	p.Volume = math.min(volume, 3)
	p.PlaybackSpeed = speed
	if p.IsReady then
		p:Stop()
		p.TimePosition = 0
		p:Play()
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
			p:Play()
		end
	end)
end

-- How loud a sound still is this many studs away, 0 to 1. Gone altogether at 130 m.
local REACH = 130 * S
local function fade(studs: number, range: number): number
	return if studs >= REACH then 0 else (1 - (studs / REACH) ^ 4) / (1 + studs / (range * S))
end

local curves: { [number]: { [number]: number } } = {}
local function curveFor(range: number): { [number]: number }
	local curve = curves[range]
	if not curve then
		curve = {}
		for _, k in { 0, 0.01, 0.02, 0.04, 0.07, 0.11, 0.17, 0.25, 0.36, 0.5, 0.7, 0.85, 1 } do
			curve[k * REACH] = fade(k * REACH, range)
		end
		curves[range] = curve
	end
	return curve
end

local lastFile: { [string]: string } = {}
local function pick(name: string): (string?, Sounds.Sound)
	local sound = Sounds.list[name]
	assert(sound, `no sound called {name}`)
	local files = sound.files or { name }
	local at = math.random(#files)
	if #files > 1 and files[at] == lastFile[name] then
		at = at % #files + 1 -- never the same recording twice running
	end
	lastFile[name] = files[at]
	return if SoundIds[files[at]] then files[at] else nil, sound
end

local function speedOf(sound: Sounds.Sound, speed: number?): number
	return (speed or 1) * (1 + (math.random() * 2 - 1) * (sound.vary or 0.03))
end

-- ---------------------------------------------------------------- playing them
local lastOwn: { [string]: number } = {}

-- Your own. `volume` is on top of the sound's own; `speed` 0.8 is lower and slower.
function Audio.own(name: string, volume: number?, speed: number?)
	local now = os.clock()
	if now - (lastOwn[name] or 0) < 0.03 then
		return -- pellets that land together are one hit
	end
	lastOwn[name] = now
	local file, sound = pick(name)
	if file then
		play(voiceFor(near, file, if sound.dry then dry else wet), sound.volume * (volume or 1), speedOf(sound, speed))
	end
end

-- At a place in the world.
function Audio.at(name: string, at: Vector3, volume: number?, speed: number?)
	local file, sound = pick(name)
	local range = sound.range or RANGE
	local loud = sound.volume * (volume or 1)
	local left = fade((at - workspace.CurrentCamera.CFrame.Position).Magnitude, range)
	if not file or loud * left < FAINT / Quality.level() then
		return
	end
	local v = voiceFor(far, file, wet)
	;(v.spot :: Attachment).WorldPosition = at
	;(v.filter :: AudioFilter).Frequency = 1200 + 18800 * left ^ 1.6 -- distance dulls it
	if v.range ~= range then
		v.range = range
		;(v.emitter :: AudioEmitter):SetDistanceAttenuation(curveFor(range))
	end
	play(v, loud, speedOf(sound, speed))
end

-- From a character: your own if it is you.
function Audio.from(name: string, char: Model?, volume: number?, speed: number?)
	if char and char == player.Character then
		Audio.own(name, volume, speed)
	elseif char and char:IsDescendantOf(workspace) then
		Audio.at(name, char:GetPivot().Position, volume, speed)
	end
end

-- ---------------------------------------------------------------- guns
local shotAt: { [any]: number } = {} -- when each character last fired, for what follows

-- A shot. `barrel` is where, or nil for your own.
function Audio.shot(id: string, char: Model?, barrel: Vector3?)
	local function sound(name: string)
		if barrel then
			Audio.at(name, barrel)
		else
			Audio.own(name)
		end
	end
	if not Sounds.list[id] then
		return
	end
	sound(id)
	local after = Sounds.after[id]
	if after and char then
		local now = os.clock()
		shotAt[char] = now
		task.delay(after.wait, function()
			if shotAt[char] == now then
				shotAt[char] = nil
				sound(after.sound)
			end
		end)
	end
end

local reloads: { [Model]: number } = {}

-- Someone's reload, in step with their hands. It stops if they change guns, die, or Audio.stopReload is called.
function Audio.reload(char: Model?, id: string, seconds: number)
	if not char then
		return
	end
	local turn = (reloads[char] or 0) + 1
	reloads[char] = turn
	for _, part in Sounds.reload[id] or Sounds.reload.carbine do
		task.delay(part[1] * seconds, function()
			local hum = char:FindFirstChildOfClass("Humanoid")
			local theirs = char ~= player.Character
			if reloads[char] == turn and hum and hum.Health > 0 and not (theirs and char:GetAttribute("Gun") ~= id) then
				Audio.from(part[2], char)
			end
		end)
	end
end

-- You put the gun away in the middle of it.
function Audio.stopReload()
	local char = player.Character
	if char and reloads[char] then
		reloads[char] += 1
	end
end

-- ---------------------------------------------------------------- what others do, and what happens to everyone
-- From Remotes.Act: someone started a reload, a melee strike, a slash or a throw. Your own played when you pressed.
function Audio.act(char: Model?, what: string, seconds: number?)
	if not char or char == player.Character then
		return
	end
	if what == "reload" then
		Audio.reload(char, char:GetAttribute("Gun") or "carbine", seconds or 2)
	elseif what == "melee" then
		Audio.from("whoosh", char)
	elseif what == "throw" then
		Audio.from("throw", char)
	elseif what == "slash" then
		Audio.from("bladeWind", char)
		task.delay(T.Weapons.blade.cock, Audio.from, "bladeStrike", char)
	end
end

-- Your slash or strike, and the lunge if it has further to go. The cut itself comes when the lunge ends (Audio.cut).
function Audio.swing(blade: boolean, far_: boolean)
	Audio.own(if blade then "bladeWind" else "whoosh")
	if far_ then
		Audio.own("lunge")
		if blade then
			Audio.own("bladeCharge")
		end
	elseif blade then
		task.delay(T.Weapons.blade.cock, Audio.cut)
	end
end

function Audio.cut()
	Audio.own("bladeStrike")
end

local function hitName(kind: string): string
	return if kind == "body" then "hitBody" else "hitShield"
end

-- Your shot or strike has landed, as far as your own screen knows. `head`: on the head, with a gun that rewards it.
function Audio.landed(kind: string, head: boolean?, strike: boolean?)
	if strike then
		Audio.own("melee")
	else
		Audio.own(if head then "head" else hitName(kind))
	end
end

-- From the server: someone was hurt. `known`: you heard it already (Audio.landed). `heavy` is "melee", "behind" or "blade".
function Audio.hurt(victim: Model, byMe: boolean, known: boolean, kind: string, heavy: string?)
	local me = victim == player.Character
	if heavy == "behind" then
		Audio.from("meleeKill", victim)
	elseif heavy == "melee" and not known then
		Audio.from("melee", victim)
	elseif me then
		Audio.own(if kind == "body" then "hurt" else "hitShield", 1, 0.8)
	elseif not heavy and not known then
		if byMe then
			Audio.own(hitName(kind))
		else
			Audio.from(hitName(kind), victim, 0.7)
		end
	end
	if kind == "pop" then
		Audio.from("shieldPop", victim)
	end
end

-- From the server: someone died. `special` is "explode", "melt" or nil.
function Audio.died(char: Model?, special: string?)
	Audio.from(if special == "explode" then "gib" elseif special == "melt" then "melt" else "death", char)
end

function Audio.boom(kind: string, at: Vector3)
	for _, name in Sounds.boom[kind] or {} do
		Audio.at(name, at)
	end
end

-- Something in the air has touched a wall or the floor. `change`: how much its velocity turned, in studs a second.
function Audio.bounce(kind: string, at: Vector3, change: number)
	local name = Sounds.bounce[kind]
	if name and change > 3 * S then
		Audio.at(name, at, math.clamp(change / (12 * S), 0.3, 1))
	end
end

-- ---------------------------------------------------------------- the map
local ambience: AudioPlayer? = nil

local function enter(map: Instance)
	local name = map:GetAttribute("MapName") or "confetti"
	local space = Sounds.spaces[name] or Sounds.spaces.confetti
	echo.DecayTime, echo.WetLevel, echo.HighCutFrequency = space.decay, space.wet, space.high
	if ambience then
		ambience:Destroy()
		ambience = nil
	end
	local id = SoundIds[`amb_{name}`]
	if id then
		local a = Instance.new("AudioPlayer")
		a.Name = `amb_{name}`
		a.Asset = `rbxassetid://{id}`
		a.Looping = true
		a.Volume = Sounds.ambience
		wire(a, dry)
		a.Parent = folder
		ambience = a
		task.spawn(function()
			while a.Parent and not a.IsReady do
				task.wait(0.1)
			end
			if a.Parent then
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
		for name, sound in Sounds.list do
			for _, file in sound.files or { name } do
				if SoundIds[file] then
					near[file] = near[file] or { newVoice(file, false, if sound.dry then dry else wet) }
					if not sound.dry then
						far[file] = far[file] or { newVoice(file, true, wet) }
					end
					task.wait()
				end
			end
		end
	end)
end

-- ---------------------------------------------------------------- your own body
local shield = T.maxShield
local charging, nextAlarm = false, 0
local fall = 0 -- how fast you were last falling

function Audio.reset()
	shield, charging, fall = T.maxShield, false, 0
end

-- Every frame. `char` is your character while you are alive and fighting.
function Audio.step(now: number, char: Model?, hum: Humanoid?, root: BasePart?)
	echo.Bypass = Quality.level() < 0.5 -- weak phones do without the echo
	if ears.Parent ~= workspace.CurrentCamera then
		ears.Parent = workspace.CurrentCamera
	end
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
	if shield <= 0 and now >= nextAlarm then
		nextAlarm = now + 0.5
		Audio.own("alarm")
	end
	if hum and root then
		if hum.FloorMaterial == Enum.Material.Air then
			fall = -root.AssemblyLinearVelocity.Y
		else
			if fall > 6 * S then
				Audio.own("land", math.clamp(fall / (10 * S), 0.6, 1.3))
			end
			fall = 0
		end
	end
end

return Audio
