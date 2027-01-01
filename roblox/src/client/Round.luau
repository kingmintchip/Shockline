-- Follows the match (server Match.luau): fighting, final scores, or waiting in the lobby, and what changes on your side.
local Players = game:GetService("Players")

local T = require(game:GetService("ReplicatedStorage"):WaitForChild("Shockline").Tuning)
local Audio = require(script.Parent.Audio)
local Hud = require(script.Parent.Hud)
local Menus = require(script.Parent.Menus)
local Range = require(script.Parent.Range)
local Scoreboard = require(script.Parent.Scoreboard)
local Touch = require(script.Parent.Touch)
local Weapons = require(script.Parent.Weapons)

local player = Players.LocalPlayer

local Round = {}

local LOBBY_ZOOM = 12 -- studs behind your character in the lobby
local DEATH_ZOOM = 9 -- and behind your body when you die

local fallen = false -- watching your own body
local celebrating = false -- watching your own emote after a win

local function inLobby(): boolean
	return player:GetAttribute("InLobby") == true
end
Round.inLobby = inLobby

-- With a gun in hand: on the map, or on the practice range.
function Round.isArmed(): boolean
	return (not inLobby() and not celebrating) or Range.isOpen()
end

local function phase(): string
	return workspace:GetAttribute("Phase") or "Playing"
end

local function refresh()
	local practising = Range.isOpen()
	local lobby = inLobby() and not practising
	-- First person to fight, third person to hang around.
	if lobby or fallen or celebrating then
		player.CameraMode = Enum.CameraMode.Classic
		player.CameraMinZoomDistance = if lobby then LOBBY_ZOOM else DEATH_ZOOM
	else
		player.CameraMinZoomDistance = 0.5
		player.CameraMode = Enum.CameraMode.LockFirstPerson
	end
	local fighting = practising or (phase() == "Playing" and not lobby)
	Weapons.setPractice(practising)
	Weapons.setEnabled(fighting and not Menus.isOpen())
	Hud.setFighting(fighting, practising)
	Touch.setFighting(fighting and not Menus.isOpen())
	Scoreboard.setPinned(phase() == "Results" and not practising)
end

-- You died: the camera steps back and follows your body until you respawn.
function Round.watch(body: BasePart?)
	if body then
		fallen = true
		workspace.CurrentCamera.CameraSubject = body
		refresh()
	end
end

-- You play an emote after a match: the camera steps back to show it.
function Round.celebrate(on: boolean)
	on = on and not inLobby()
	if on ~= celebrating then
		celebrating = on
		refresh()
	end
end

-- The mode, how to win it and which side you're on, once you're on the map: the server marks your body with your team, then
-- last of all with your gun.
local announced = false
local function announce()
	local char = player.Character
	if announced or phase() ~= "Playing" or inLobby() or not char or char:GetAttribute("Gun") == nil then
		return
	end
	announced = true
	Audio.own("start")
	local team = T.Teams[char:GetAttribute("Team")]
	local with = player:GetAttribute("With")
	local side = if team then `You're {team.name}{if with then ` with {with}` else ""}\n` else ""
	Hud.center(`{side}{workspace:GetAttribute("Mode") or ""}\n{workspace:GetAttribute("Goal") or ""}`, 5, if team then team.color else nil)
end

-- Did you, or your team, win the match that just ended? Neither, for a draw.
local function won(): boolean?
	local char = player.Character
	local team = char and T.Teams[char:GetAttribute("Team")]
	local result = workspace:GetAttribute("Result")
	if result == "Draw" then
		return nil
	end
	return workspace:GetAttribute("WinnerId") == player.UserId or (team ~= nil and result == team.name .. " wins")
end

local last = "" -- the phase before this one
local function onPhase()
	celebrating = false
	local was = last
	last = phase()
	if was == "Playing" and last == "Results" and not inLobby() then
		local mine = won()
		Audio.own(if mine then "win" elseif mine == nil then "start" else "lose")
	end
	refresh()
	if phase() == "Playing" then
		announced = false
		announce()
	else
		Hud.center("", 0)
	end
end

function Round.start()
	workspace:GetAttributeChangedSignal("Phase"):Connect(onPhase)
	player:GetAttributeChangedSignal("InLobby"):Connect(refresh)
	player:GetAttributeChangedSignal("Practice"):Connect(refresh)
	Menus.onToggle = refresh
	local function onCharacter(char: Model)
		if fallen then
			fallen = false
			workspace.CurrentCamera.CameraSubject = char:WaitForChild("Humanoid") :: Humanoid
			refresh()
		end
		char:GetAttributeChangedSignal("Gun"):Once(announce)
		announce()
	end
	player.CharacterAdded:Connect(onCharacter)
	if player.Character then
		onCharacter(player.Character)
	end
	onPhase()
end

return Round
