-- The arena: builds the map and sets how characters move and spawn. Requiring this builds it.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterPlayer = game:GetService("StarterPlayer")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local MapBuilder = require(Shared.MapBuilder)
local Spaceman = require(Shared.Spaceman)
local Guns = require(Shared.Weapons.Guns)
local Armor = require(Shared.Characters.Armor)
local MAP = require(Shared.Maps.Confetti)

local World = {}

World.map = MAP
World.root = MapBuilder.build(MAP)

Armor.install() -- what players wear over their own avatar (if shockline_armor was imported)
Spaceman.install() -- bots are Mk2 robots (if spaceman_robot was imported)
Guns.install() -- the real guns for ViewModel to show (if shockline_guns was imported)
StarterPlayer.CharacterWalkSpeed = T.walkSpeed
StarterPlayer.CharacterUseJumpPower = true
StarterPlayer.CharacterJumpPower = T.jumpVel
StarterPlayer.CameraMode = Enum.CameraMode.LockFirstPerson
StarterPlayer.AutoJumpEnabled = false
Players.CharacterAutoLoads = false
Players.RespawnTime = T.respawnTime

return World
