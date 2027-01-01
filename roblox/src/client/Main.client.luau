-- Shockline Roblox test: starts the player's side. The work is in the modules beside this script:
--   Input      keys, mouse, controller and on-screen buttons
--   Touch      the on-screen buttons themselves
--   Aim        aim help for sticks and thumbs, and the red crosshair
--   Weapons    ammo, firing, reload, swap, melee, grenades, zoom
--   Projectiles  Comets, Bounce Orbs, Saucer discs and grenades in the air
--   Pickups    guns and grenades on their pads, the countdown to the next, and swapping
--   Movement   crouch, jump pads, blasts that throw you, the Cleaver's lunge
--   ViewModel  the gun in your hands
--   GunAnim    its reload and melee moves
--   HeldGuns   the guns in everyone else's hands: aiming, reloading, striking
--   Tracers    shot lines, lightning and beams
--   Frost      the Chill Ray's frost, on you and on others
--   Effects    blasts
--   TeamMarks  outlines in team colours, and your teammates' names
--   Crown      the crown, over whoever wears it
--   Weather    snow, and the smoke of Kosmograd's engine test
--   Grates     Palmside's shop grates rolling up and down
--   Factory    Whirligig Works' goo, conveyor, cogs and spiral wheel
--   SeaLight   Coralline's rippling light, and the bubbles in its tubes
--   Planets    the planets you can ride in Lumen Academy
--   Hill       the zone in Hill Hop
--   Wire       the core in Live Wire, and the way to it; CoreLook is what it looks like
--   Funhouse   wobbling heads, popped helmets and confetti
--   Menus      the menu buttons and the panel they open
--   Settings   sensitivity, field of view, volume and button places, and saving them
--   SettingsMenu  the menu to change them
--   TouchEditor  moving and resizing the on-screen buttons
--   Progress   your level and challenges: a menu, and messages when you complete one
--   Recap      the card after a match: XP, Bolts, what you unlocked and what is next
--   Icons      the little pictures on that card and on messages
--   Rewards    the daily reward, playtime, codes and the community's reward, in that menu
--   Boards     the leaderboards, on the lobby's walls and in a menu
--   Social     the friends menu: inviting, joining, and a private server's settings
--   Locker     the menu for skins, helmets and trims
--   Patterns   skins on guns: their colours and raised patterns, and the ones that move
--   Emotes     showing off in the lobby and after a win
--   EmoteWheel  picking one of your emotes
--   KillFx     what your kills look like, if you have chosen an effect
--   Shop       the shop menu
--   Preview    the pictures of them, for it and the shop
--   LobbyLife  the lobby's TVs and lava lamps
--   Range      targets to shoot if you first join between two matches
--   Onboarding tips for a new player's first minutes
--   Audio      everything you hear; Sounds says what plays, Bank and Recordings how loud, and SoundIds has the uploaded files
--   Vote       choosing the next map and mode in the lobby
--   Device     tells the server what you play on
--   Quality    how many effects this device can take
--   Frames     tells the server how smoothly each match ran
--   Hud        everything drawn on screen, except:
--   Scoreboard everyone's kills and deaths
--   Round      match, final scores or lobby: camera, weapons and HUD to suit
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local Levels = require(Shared.Levels)
local T = require(Shared.Tuning)
local Remotes = Shared:WaitForChild("Remotes")
local Aim = require(script.Parent.Aim)
local Audio = require(script.Parent.Audio)
local Boards = require(script.Parent.Boards)
local Crown = require(script.Parent.Crown)
local Device = require(script.Parent.Device)
local Effects = require(script.Parent.Effects)
local Emotes = require(script.Parent.Emotes)
local EmoteWheel = require(script.Parent.EmoteWheel)
local Factory = require(script.Parent.Factory)
local Frames = require(script.Parent.Frames)
local Frost = require(script.Parent.Frost)
local Grates = require(script.Parent.Grates)
local HeldGuns = require(script.Parent.HeldGuns)
local Funhouse = require(script.Parent.Funhouse)
local Hill = require(script.Parent.Hill)
local Hud = require(script.Parent.Hud)
local Impacts = require(script.Parent.Impacts)
local Input = require(script.Parent.Input)
local KillFx = require(script.Parent.KillFx)
local LobbyLife = require(script.Parent.LobbyLife)
local Locker = require(script.Parent.Locker)
local Menus = require(script.Parent.Menus)
local Movement = require(script.Parent.Movement)
local Onboarding = require(script.Parent.Onboarding)
local Patterns = require(script.Parent.Patterns)
local Pickups = require(script.Parent.Pickups)
local Projectiles = require(script.Parent.Projectiles)
local Planets = require(script.Parent.Planets)
local Progress = require(script.Parent.Progress)
local Quality = require(script.Parent.Quality)
local Ragdolls = require(script.Parent.Ragdolls)
local Range = require(script.Parent.Range)
local Recap = require(script.Parent.Recap)
local Round = require(script.Parent.Round)
local Rumble = require(script.Parent.Rumble)
local Scoreboard = require(script.Parent.Scoreboard)
local Settings = require(script.Parent.Settings)
local SettingsMenu = require(script.Parent.SettingsMenu)
local Shop = require(script.Parent.Shop)
local Social = require(script.Parent.Social)
local TeamMarks = require(script.Parent.TeamMarks)
local Tracers = require(script.Parent.Tracers)
local ViewModel = require(script.Parent.ViewModel)
local Vote = require(script.Parent.Vote)
local Weapons = require(script.Parent.Weapons)
local Weather = require(script.Parent.Weather)
local SeaLight = require(script.Parent.SeaLight)
local Wire = require(script.Parent.Wire)

local player = Players.LocalPlayer

Settings.start()
Audio.start()
Input.start()
Aim.start()
Pickups.start()
Scoreboard.start()
Round.start()
TeamMarks.start()
Crown.start()
Vote.start()
Menus.start()
Social.start()
SettingsMenu.start()
Progress.start()
Boards.start()
Device.start()
Quality.start(Device.kind())
Locker.start()
Emotes.start()
EmoteWheel.start()
Shop.start()
Range.start()
Funhouse.start()
Onboarding.start()

RunService.RenderStepped:Connect(function(dt)
	local now = os.clock()
	Planets.step()
	Quality.step(dt)
	Frames.step(dt, workspace:GetAttribute("Phase") == "Playing" and not Round.inLobby())
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local alive = hum ~= nil and hum.Health > 0
	local armed = alive and Round.isArmed()
	if alive then
		Weapons.step(now)
	end
	Pickups.step(dt, now, if alive and not Round.inLobby() then char else nil)
	Projectiles.step(dt)
	Effects.step(dt, now)
	Impacts.step(now)
	Tracers.step(now)
	Frost.step(dt)
	Ragdolls.step(now)
	Funhouse.step(dt)
	KillFx.step(dt, now)
	Patterns.step(now)
	ViewModel.step(dt, now, hum, armed, Weapons.isZoomed())
	Audio.step(now, if armed then char else nil)
	Weather.step(now)
	Grates.step(dt)
	SeaLight.step()
	Factory.step(now, dt)
	TeamMarks.step()
	Hill.step(now, char)
	Wire.step(now)
	Hud.step(dt, now, char)
	Recap.step(dt, now)
	Hud.onTarget(armed and Aim.onTarget())
	Range.step(now)
	LobbyLife.step(now, Round.inLobby())
	Audio.music(now, Round.inLobby())
	Onboarding.step(now, if armed then char else nil, Range.isOpen())
	EmoteWheel.step()
	Input.step(not Round.isArmed() or Menus.isOpen() or EmoteWheel.isOpen())
end)

RunService.PreSimulation:Connect(function(dt)
	-- movement sets speeds, so it runs right before the physics, which goes on even while nothing is drawn
	Planets.move()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if hum and hrp and hum.Health > 0 then
		Movement.step(hum, hrp, dt)
	end
	HeldGuns.step(dt, os.clock())
	Emotes.step(os.clock())
	Funhouse.pose(dt)
end)

-- Tell the others how far up or down we look, ten times a second when it changes.
task.spawn(function()
	local sent = 0
	while true do
		task.wait(0.1)
		local pitch = math.asin(math.clamp(workspace.CurrentCamera.CFrame.LookVector.Y, -1, 1))
		if math.abs(pitch - sent) > 0.02 then
			sent = pitch
			Remotes.Look:FireServer(pitch)
		end
	end
end)

-- ---------------------------------------------------------------- messages from the server
Remotes.Hud.OnClientEvent:Connect(function(kind: string, a, b, c, d, e)
	if kind == "ammo" then
		Weapons.setAmmo(a, b, c)
	elseif kind == "carry" then
		Weapons.setCarry(a, b, c)
	elseif kind == "grenades" then
		Weapons.setGrenades(a)
	elseif kind == "got" then
		Hud.center(a, 1.5)
		Audio.own("pickup")
		if a == "Health restored" then
			Onboarding.healed()
		end
	elseif kind == "hit" then
		if a then
			Hud.hit("kill") -- lesser hits come with HitFx
			Hud.gain(Levels.XP.kill)
			Rumble.play("kill")
			Audio.kill()
		end
	elseif kind == "hurt" then
		Hud.hurt(a)
		Rumble.hurt(a)
	elseif kind == "feed" then
		Hud.feed(a, b, c, d, e)
	elseif kind == "say" then
		Progress.say(a, b, c)
	elseif kind == "recap" then
		Recap.show(a)
	elseif kind == "center" then
		Hud.center(a, b)
	end
end)

-- `to` is where the shot ended, a list of ends for pellets, or nil for something that flies (it has its own message).
Remotes.ShotFx.OnClientEvent:Connect(function(shooter: Model?, from: Vector3, to: any, id: string)
	if shooter == nil or shooter ~= player.Character then
		local barrel = HeldGuns.fire(shooter) or from
		Audio.shot(id, shooter, barrel)
		for _, at in if typeof(to) == "table" then to else { to } do
			Tracers.shot(T.Weapons[id], barrel, at)
			Impacts.landed(barrel, at)
		end
	end
end)

Remotes.Projectile.OnClientEvent:Connect(function(id: number, kind: string, shooter: Model?, token: number?, pos: Vector3, vel: Vector3)
	local from = if T.Grenades.max[kind] then HeldGuns.hand(shooter) else HeldGuns.muzzle(shooter)
	Projectiles.started(id, kind, shooter, token, pos, vel, from)
end)
Remotes.Boom.OnClientEvent:Connect(function(id: number, kind: string?, at: Vector3)
	Projectiles.burst(id, kind, at)
	if kind then
		Rumble.blast(kind, at)
	end
end)
Remotes.Push.OnClientEvent:Connect(Movement.push)

Remotes.Act.OnClientEvent:Connect(function(char: Model?, what: string, seconds: number?)
	HeldGuns.act(char, what, seconds)
	Audio.act(char, what)
end)
Remotes.HitFx.OnClientEvent:Connect(function(victim: Model?, attacker: Model?, kind: string, at: Vector3?, heavy: string?)
	Impacts.hit(victim, attacker, kind, at, heavy)
	if kind == "pop" and attacker and attacker == player.Character and victim ~= attacker then
		Onboarding.broke()
	end
end)
Impacts.onMine = function(char: Model)
	Range.struck(char)
	Onboarding.landed()
end
Remotes.Death.OnClientEvent:Connect(function(char: Model?, from: Vector3?, kick: number, special: string?, effect: string?)
	Audio.died(char, special)
	if char and char == player.Character then
		Rumble.play("died")
	end
	KillFx.play(effect, if char and char:FindFirstChild("HumanoidRootPart") then char:GetPivot().Position else nil)
	Ragdolls.fall(char, from, kick, special)
end)
workspace.ChildRemoved:Connect(function(d)
	if d.Name == "ShocklineMap" then
		Ragdolls.clear() -- the floor they lay on has gone
	end
end)

-- ---------------------------------------------------------------- each new life
local function onCharacter(char: Model)
	Weapons.reset()
	Audio.reset()
	local hum = char:WaitForChild("Humanoid") :: Humanoid
	hum:SetStateEnabled(Enum.HumanoidStateType.Climbing, false) -- your own machine moves you, so the server can't turn this off
	Movement.setCrouch(false)
	Weapons.equip()
	Movement.reset()
end
player.CharacterAdded:Connect(onCharacter)
if player.Character then
	task.spawn(onCharacter, player.Character)
end
