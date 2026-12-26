-- Shockline Roblox test: starts the player's side. The work is in the modules beside this script:
--   Input      keys, mouse, controller and on-screen buttons
--   Touch      the on-screen buttons themselves
--   Aim        aim help for sticks and thumbs
--   Weapons    ammo, firing, reload, swap, melee, zoom
--   Movement   crouch and jump pads
--   ViewModel  the gun in your hands
--   GunAnim    its reload and melee moves
--   HeldGuns   the guns in everyone else's hands: aiming, reloading, striking
--   Tracers    shot lines
--   TeamMarks  outlines in team colours, and your teammates' names
--   Hill       the zone in Hill Hop
--   Vote       choosing the next map and mode in the lobby
--   Hud        everything drawn on screen, except:
--   Scoreboard everyone's kills and deaths
--   Round      match, final scores or lobby: camera, weapons and HUD to suit
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Remotes = Shared:WaitForChild("Remotes")
local Aim = require(script.Parent.Aim)
local HeldGuns = require(script.Parent.HeldGuns)
local Hill = require(script.Parent.Hill)
local Hud = require(script.Parent.Hud)
local Input = require(script.Parent.Input)
local Movement = require(script.Parent.Movement)
local Round = require(script.Parent.Round)
local Scoreboard = require(script.Parent.Scoreboard)
local TeamMarks = require(script.Parent.TeamMarks)
local Tracers = require(script.Parent.Tracers)
local ViewModel = require(script.Parent.ViewModel)
local Vote = require(script.Parent.Vote)
local Weapons = require(script.Parent.Weapons)

local player = Players.LocalPlayer

Input.start()
Aim.start()
Scoreboard.start()
Round.start()
TeamMarks.start()
Vote.start()

RunService.RenderStepped:Connect(function(dt)
	local now = os.clock()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local alive = hum ~= nil and hum.Health > 0
	if alive then
		Weapons.step(now)
		if hrp then
			Movement.step(hum :: Humanoid, hrp)
		end
	end
	ViewModel.step(dt, now, hum, alive and not Round.inLobby(), Weapons.isZoomed())
	Hill.step(now, char)
	Hud.step(dt, now, char)
	Hud.onTarget(alive and not Round.inLobby() and Aim.onTarget())
	Input.step(Round.inLobby())
end)

RunService.PreSimulation:Connect(function(dt)
	HeldGuns.step(dt, os.clock())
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
	elseif kind == "hit" then
		Hud.hit(a)
	elseif kind == "hurt" then
		Hud.hurt()
	elseif kind == "feed" then
		Hud.feed(a, b, c, d, e)
	elseif kind == "center" then
		Hud.center(a, b)
	end
end)

Remotes.ShotFx.OnClientEvent:Connect(function(shooter: Model?, from: Vector3, to: Vector3, id: string)
	if shooter == nil or shooter ~= player.Character then
		local d = T.Weapons[id]
		Tracers.show(HeldGuns.fire(shooter) or from, to, if d then d.tracer else Color3.new(1, 1, 1))
	end
end)

Remotes.Act.OnClientEvent:Connect(HeldGuns.act)

-- ---------------------------------------------------------------- each new life
local function onCharacter(char: Model)
	Weapons.reset()
	char:WaitForChild("Humanoid")
	Movement.setCrouch(false)
	Weapons.equip()
	Movement.reset()
end
player.CharacterAdded:Connect(onCharacter)
if player.Character then
	task.spawn(onCharacter, player.Character)
end
