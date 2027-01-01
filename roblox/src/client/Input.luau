-- Input: turns keys, mouse, controller and on-screen buttons into actions. What the actions do lives in Weapons and
-- Movement. Walking, jumping and looking are Roblox's own controls, so they work the way players expect.
-- Built on Roblox's Input Action System: one action, several bindings. (Server Authority needs that too, if we ever use it.)
--
-- The controller layout is what most shooters use: RT fire, LT zoom while held, LB throw a grenade, left on the D-pad change
-- its kind, X reload (hold it to swap for a gun at your feet), Y swap, B melee, A jump, click the left stick to crouch and the
-- right stick to zoom (each press flips it), View for the scoreboard, down on the D-pad for the menus.
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")

local T = require(game:GetService("ReplicatedStorage"):WaitForChild("Shockline").Tuning)
local EmoteWheel = require(script.Parent.EmoteWheel)
local Hud = require(script.Parent.Hud)
local Menus = require(script.Parent.Menus)
local Movement = require(script.Parent.Movement)
local Pickups = require(script.Parent.Pickups)
local Scoreboard = require(script.Parent.Scoreboard)
local Touch = require(script.Parent.Touch)
local Weapons = require(script.Parent.Weapons)

local Input = {}

local K = Enum.KeyCode

type Action = { keys: { Enum.KeyCode }, button: string?, press: () -> (), release: (() -> ())? }

local ACTIONS: { [string]: Action } = {
	Fire = {
		keys = { K.MouseLeftButton, K.ButtonR2 }, -- on touch, Touch.luau pulls the trigger itself
		press = function() Weapons.setTrigger(true) end,
		release = function() Weapons.setTrigger(false) end,
	},
	Reload = { keys = { K.R }, button = "Reload", press = Weapons.reload },
	Take = {
		keys = { K.E },
		press = function() Pickups.setHeld(true) end,
		release = function() Pickups.setHeld(false) end,
	},
	ReloadOrTake = { -- X reloads, unless there is a gun at your feet to swap for
		keys = { K.ButtonX },
		press = function()
			if Pickups.offered() then
				Pickups.setHeld(true)
			else
				Weapons.reload()
			end
		end,
		release = function() Pickups.setHeld(false) end,
	},
	Throw = { keys = { K.G, K.ButtonL1 }, button = "Throw", press = Weapons.throw },
	NextGrenade = { keys = { K.H, K.DPadLeft }, button = "Kind", press = Weapons.nextGrenade },
	Swap = { keys = { K.Q, K.ButtonY }, button = "Swap", press = function() Weapons.swap() end },
	Slot1 = { keys = { K.One }, press = function() Weapons.swap(1) end },
	Slot2 = { keys = { K.Two }, press = function() Weapons.swap(2) end },
	Melee = { keys = { K.F, K.ButtonB }, button = "Melee", press = Weapons.melee },
	Menu = { keys = { K.DPadDown }, press = function() Menus.toggle() end }, -- and a key for each menu, added below
	Emote = { keys = { K.T, K.ButtonY }, press = EmoteWheel.toggle }, -- only in the lobby and after a match, when Y does nothing else
	Zoom = {
		keys = { K.MouseRightButton, K.ButtonL2 },
		press = function() Weapons.setZoom(true) end,
		release = function() Weapons.setZoom(false) end,
	},
	ZoomToggle = { keys = { K.ButtonR3 }, button = "Zoom", press = function() Weapons.setZoom(not Weapons.isZoomed()) end },
	Crouch = {
		keys = { K.C, K.LeftShift },
		press = function() Movement.setCrouch(true) end,
		release = function() Movement.setCrouch(false) end,
	},
	CrouchToggle = { keys = { K.ButtonL3 }, button = "Crouch", press = function() Movement.setCrouch(not Movement.isCrouched()) end },
}

local function makeContext(): InputContext
	local context = Instance.new("InputContext")
	context.Name = "ShocklineFight"
	for id, menu in Menus.all() do
		ACTIONS["Menu_" .. id] = {
			keys = { menu.key },
			press = function()
				Menus.toggle(id)
			end,
		}
	end
	for name, a in ACTIONS do
		local action = Instance.new("InputAction")
		action.Name = name
		action.Type = Enum.InputActionType.Bool
		for _, key in a.keys do
			local binding = Instance.new("InputBinding")
			binding.Name = key.Name
			binding.KeyCode = key
			if key == K.ButtonR2 or key == K.ButtonL2 then
				binding.PressedThreshold = 0.3 -- a light pull is enough, as in the browser game
			end
			binding.Parent = action
		end
		if a.button then
			local binding = Instance.new("InputBinding")
			binding.Name = "Touch"
			binding.UIButton = Touch.buttons[a.button]
			binding.Parent = action
		end
		action.Pressed:Connect(function()
			if not UserInputService:GetFocusedTextBox() then -- not while typing in chat
				a.press()
			end
		end)
		if a.release then
			action.Released:Connect(a.release)
		end
		action.Parent = context
	end
	return context
end

local function isScoreKey(input: InputObject): boolean
	return input.KeyCode == K.Tab or input.KeyCode == K.ButtonSelect
end

function Input.start()
	makeContext().Parent = script.Parent
	Touch.start(Weapons.setTrigger)
	Hud.ammoButton.Activated:Connect(Weapons.reload)
	GuiService.AutoSelectGuiEnabled = false -- View opens our scoreboard instead of picking buttons on screen

	-- The scoreboard's keys and the mouse wheel stay on UserInputService: Roblox may count Tab as its own.
	UserInputService.InputBegan:Connect(function(input)
		if isScoreKey(input) and not UserInputService:GetFocusedTextBox() then
			Scoreboard.setHeld(true)
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if isScoreKey(input) then
			Scoreboard.setHeld(false)
		end
	end)
	UserInputService.InputChanged:Connect(function(input, processed)
		if not processed and input.UserInputType == Enum.UserInputType.MouseWheel then
			Weapons.swap()
		end
	end)
end

-- Every frame: keep the mouse pointer hidden (Roblox brings it back), except in the lobby, and only show the on-screen
-- buttons that would do something.
function Input.step(showPointer: boolean)
	UserInputService.MouseIconEnabled = showPointer
	Touch.setLit("Zoom", Weapons.isZoomed())
	Touch.setLit("Crouch", Movement.isCrouched())
	local core = Weapons.isCore()
	local kind, n, other = Weapons.nextThrown()
	Touch.setUseful("Zoom", Weapons.canZoom())
	Touch.setUseful("Reload", Weapons.wantsReload())
	Touch.setUseful("Swap", Weapons.canSwap())
	Touch.setUseful("Throw", n > 0 and not core)
	Touch.setUseful("Kind", other ~= nil and not core)
	Touch.setGrenade(n, T.Projectiles[kind].color, T.Projectiles[other or kind].color)
end

return Input
