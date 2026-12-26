-- Input: turns keys, mouse and controller buttons into actions. What the actions do lives in Weapons and Movement.
local UserInputService = game:GetService("UserInputService")

local Movement = require(script.Parent.Movement)
local Pickups = require(script.Parent.Pickups)
local Scoreboard = require(script.Parent.Scoreboard)
local Weapons = require(script.Parent.Weapons)

local Input = {}

local KEY_ACTIONS = {
	[Enum.KeyCode.R] = "reload", [Enum.KeyCode.ButtonX] = "reload",
	[Enum.KeyCode.Q] = "swap", [Enum.KeyCode.ButtonY] = "swap",
	[Enum.KeyCode.F] = "melee", [Enum.KeyCode.ButtonB] = "melee",
	[Enum.KeyCode.C] = "crouch", [Enum.KeyCode.LeftShift] = "crouch", [Enum.KeyCode.ButtonL3] = "crouch",
	[Enum.KeyCode.G] = "throw", [Enum.KeyCode.ButtonL2] = "throw",
	[Enum.KeyCode.H] = "grenade", [Enum.KeyCode.ButtonL1] = "grenade",
	[Enum.KeyCode.E] = "take",
	[Enum.KeyCode.ButtonR3] = "zoom", [Enum.KeyCode.One] = "slot1", [Enum.KeyCode.Two] = "slot2",
}

local function isScoreKey(input: InputObject): boolean
	return input.KeyCode == Enum.KeyCode.Tab or input.KeyCode == Enum.KeyCode.ButtonSelect
end

local function onBegan(input: InputObject, processed: boolean)
	-- Roblox may count Tab as its own, so this doesn't look at `processed`.
	if isScoreKey(input) and not UserInputService:GetFocusedTextBox() then
		Scoreboard.setHeld(true)
		return
	end
	if processed then
		return
	end
	local t = input.UserInputType
	if t == Enum.UserInputType.MouseButton1 or input.KeyCode == Enum.KeyCode.ButtonR2 then
		Weapons.setTrigger(true)
	elseif t == Enum.UserInputType.MouseButton2 then
		Weapons.setZoom(true)
	end
	local act = KEY_ACTIONS[input.KeyCode]
	if act == "take" or input.KeyCode == Enum.KeyCode.ButtonX and Pickups.offered() then
		Pickups.setHeld(true) -- X reloads, unless there is a gun at your feet to swap for
	elseif act == "reload" then
		Weapons.reload()
	elseif act == "throw" then
		Weapons.throw()
	elseif act == "grenade" then
		Weapons.nextGrenade()
	elseif act == "swap" then
		Weapons.swap()
	elseif act == "slot1" then
		Weapons.swap(1)
	elseif act == "slot2" then
		Weapons.swap(2)
	elseif act == "melee" then
		Weapons.melee()
	elseif act == "crouch" then
		Movement.setCrouch(true)
	elseif act == "zoom" then
		Weapons.setZoom(not Weapons.isZoomed())
	end
end

local function onEnded(input: InputObject)
	if isScoreKey(input) then
		Scoreboard.setHeld(false)
	end
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.KeyCode == Enum.KeyCode.ButtonR2 then
		Weapons.setTrigger(false)
	elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
		Weapons.setZoom(false)
	end
	if input.KeyCode == Enum.KeyCode.E or input.KeyCode == Enum.KeyCode.ButtonX then
		Pickups.setHeld(false)
	end
	if KEY_ACTIONS[input.KeyCode] == "crouch" then
		Movement.setCrouch(false)
	end
end

local function onChanged(input: InputObject, processed: boolean)
	if not processed and input.UserInputType == Enum.UserInputType.MouseWheel then
		Weapons.swap()
	end
end

function Input.start()
	UserInputService.InputBegan:Connect(onBegan)
	UserInputService.InputEnded:Connect(onEnded)
	UserInputService.InputChanged:Connect(onChanged)
end

-- Every frame: keep the mouse pointer hidden (Roblox brings it back), except in the lobby.
function Input.step(showPointer: boolean)
	UserInputService.MouseIconEnabled = showPointer
end

return Input
