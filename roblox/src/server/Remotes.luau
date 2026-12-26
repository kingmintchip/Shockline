-- The remotes between the server and the clients. Requiring this creates them, in ReplicatedStorage.Shockline.Remotes.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")

local folder = Instance.new("Folder")
folder.Name = "Remotes"
local function remote(name: string, unreliable: boolean?): RemoteEvent
	local r = if unreliable then Instance.new("UnreliableRemoteEvent") else Instance.new("RemoteEvent")
	r.Name = name
	r.Parent = folder
	return r :: any
end

local Remotes = {
	Fire = remote("Fire"), -- client -> server: a shot (and its hit, if any)
	Reload = remote("Reload"), -- client -> server
	Swap = remote("Swap"), -- client -> server: weapon slot
	Melee = remote("Melee"), -- client -> server
	ShotFx = remote("ShotFx", true), -- server -> everyone: tracer from a muzzle
	Hud = remote("Hud"), -- server -> one client: hit marker, kill feed, messages, ammo
}
folder.Parent = Shared

return Remotes
