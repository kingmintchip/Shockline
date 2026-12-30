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
	Melee = remote("Melee"), -- client -> server: and who you went for, if anyone
	Pellets = remote("Pellets"), -- client -> server: a Scatter Cannon shot, with every pellet's hit
	Launch = remote("Launch"), -- client -> server: fired something that flies
	Throw = remote("Throw"), -- client -> server: a grenade
	Slash = remote("Slash"), -- client -> server: the Ion Cleaver, and who it locked on to
	Take = remote("Take"), -- client -> server: swap for this gun
	Vote = remote("Vote"), -- client -> server: which of the choices for the next match
	JoinFriend = remote("JoinFriend"), -- client -> server: take me to this friend's match
	Host = remote("Host"), -- client -> server: the owner of a private server picks the map or mode, or starts the next match
	Device = remote("Device"), -- client -> server: what you play on: "phone", "tablet", "computer" or "console"
	Frames = remote("Frames"), -- client -> server: how smoothly the match ran: frames a second, on average and at worst
	Equip = remote("Equip"), -- client -> server: wear this in that slot
	Emote = remote("Emote"), -- client -> server: play this emote of mine, or the one I wear; server -> everyone: who plays which
	Shop = remote("Shop"), -- client -> server: opened it, looked at an offer, or wants to buy one; server -> one client: what came of it
	Rewards = remote("Rewards"), -- client -> server: claim "daily" or "group", or use a "code"; server -> one client: what came of it
	Settings = remote("Settings"), -- client -> server: this player's settings, to save
	Look = remote("Look", true), -- client -> server: how far up you look, for the body others see
	Act = remote("Act"), -- server -> everyone: a character started a "reload", "melee", "slash" or "throw"
	Projectile = remote("Projectile"), -- server -> everyone: something started flying
	Boom = remote("Boom"), -- server -> everyone: something burst
	Push = remote("Push"), -- server -> one client: a blast throws you
	ShotFx = remote("ShotFx", true), -- server -> everyone: a character's shot
	HitFx = remote("HitFx"), -- server -> everyone: someone was hurt, and whether shield or body took it
	Death = remote("Death"), -- server -> everyone: someone died, what threw the body, and the killer's kill effect
	Hud = remote("Hud"), -- server -> one client: hit marker, kill feed, messages, ammo
}
folder.Parent = Shared

return Remotes
