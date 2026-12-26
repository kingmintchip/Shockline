-- Follows the match (server Match.luau): fighting, final scores, or waiting in the lobby, and what changes on your side.
local Players = game:GetService("Players")

local Hud = require(script.Parent.Hud)
local Scoreboard = require(script.Parent.Scoreboard)
local Touch = require(script.Parent.Touch)
local Weapons = require(script.Parent.Weapons)

local player = Players.LocalPlayer

local Round = {}

local LOBBY_ZOOM = 12 -- studs behind your character in the lobby

local function inLobby(): boolean
	return player:GetAttribute("InLobby") == true
end
Round.inLobby = inLobby

local function phase(): string
	return workspace:GetAttribute("Phase") or "Playing"
end

local function refresh()
	local lobby = inLobby()
	-- First person to fight, third person to hang around.
	if lobby then
		player.CameraMode = Enum.CameraMode.Classic
		player.CameraMinZoomDistance = LOBBY_ZOOM
	else
		player.CameraMinZoomDistance = 0.5
		player.CameraMode = Enum.CameraMode.LockFirstPerson
	end
	local fighting = phase() == "Playing" and not lobby
	Weapons.setEnabled(fighting)
	Hud.setFighting(fighting)
	Touch.setFighting(fighting)
	Scoreboard.setPinned(phase() == "Results")
end

local function onPhase()
	refresh()
	if phase() == "Playing" then
		Hud.center(`{workspace:GetAttribute("Mode") or ""}\nFirst to {workspace:GetAttribute("ScoreLimit") or 0}`, 4)
	else
		Hud.center("", 0)
	end
end

function Round.start()
	workspace:GetAttributeChangedSignal("Phase"):Connect(onPhase)
	player:GetAttributeChangedSignal("InLobby"):Connect(refresh)
	onPhase()
end

return Round
