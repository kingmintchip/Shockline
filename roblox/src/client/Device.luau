-- Tells the server what you play on, for its statistics (server Analytics.luau).
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Remotes = ReplicatedStorage:WaitForChild("Shockline"):WaitForChild("Remotes")

local Device = {}

local TABLET = 600 -- the short side of the screen, in Roblox's pixels; phones are well below it

function Device.kind(): string
	if GuiService:IsTenFootInterface() then
		return "console"
	elseif UserInputService.TouchEnabled and not UserInputService.MouseEnabled then
		local view = workspace.CurrentCamera.ViewportSize
		return if math.min(view.X, view.Y) < TABLET then "phone" else "tablet"
	end
	return "computer"
end

function Device.start()
	task.spawn(function()
		while workspace.CurrentCamera.ViewportSize.X < 2 do -- not known in the first moments
			task.wait(0.1)
		end
		Remotes.Device:FireServer(Device.kind())
	end)
end

return Device
