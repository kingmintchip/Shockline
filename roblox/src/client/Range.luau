-- The practice range: someone who joins between two matches shoots targets in the lobby room instead of waiting. Only you
-- see them, and nothing here reaches the server. It runs while the server says so (your Practice attribute, set by server
-- Lobby.luau), which is only before your first match.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Hitbox = require(Shared.Characters.Hitbox)
local Hud = require(script.Parent.Hud)
local S = T.S

local player = Players.LocalPlayer

local Range = {}

local HITS = 3 -- to knock one down: one burst of the Carbine
local BACK_AFTER = 1.2 -- seconds until it is back
-- From the middle of the room, in metres; the scores are on the wall at -8. They slide `swing` metres each way.
local SPOTS = {
	{ at = Vector3.new(-6, 1.5, -6), swing = 0 },
	{ at = Vector3.new(-3, 2.6, -7), swing = 1.5 },
	{ at = Vector3.new(0, 1.5, -5.5), swing = 0 },
	{ at = Vector3.new(3, 2.6, -7), swing = 1.5 },
	{ at = Vector3.new(6, 1.5, -6), swing = 0 },
}

type Target = { model: Model, part: BasePart, at: Vector3, swing: number, hits: number, backAt: number }
local targets: { [Model]: Target } = {}
local folder: Folder? = nil

-- Shots, the red crosshair and aim help all look for a part in a folder called Hitbox, as on a real body.
local function makeTarget(at: Vector3, swing: number, color: Color3, parent: Instance)
	local model = Instance.new("Model")
	model.Name = "Target"
	local box = Instance.new("Folder")
	box.Name = "Hitbox"
	box.Parent = model
	local part = Instance.new("Part")
	part.Name = "Arms"
	part.Shape = Enum.PartType.Ball
	part.Size = Vector3.one * 0.9 * S
	part.CFrame = CFrame.new(at)
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.Material = Enum.Material.Neon
	part.Color = color
	part.Parent = box
	model.Parent = parent
	CollectionService:AddTag(box, Hitbox.TAG)
	targets[model] = { model = model, part = part, at = at, swing = swing, hits = 0, backAt = 0 }
end

local function open()
	local room = workspace:FindFirstChild("ShocklineLobby")
	local center = room and room:GetAttribute("Center")
	if folder or not center then
		return
	end
	folder = Instance.new("Folder")
	folder.Name = "ShocklineRange"
	folder.Parent = workspace
	for i, spot in SPOTS do
		makeTarget(center + spot.at * S, spot.swing * S, T.Teams[i % 2 + 1].color, folder)
	end
end

local function close()
	if folder then
		folder:Destroy()
		folder = nil
		table.clear(targets)
	end
end

function Range.isOpen(): boolean
	return player:GetAttribute("Practice") == true and player:GetAttribute("InLobby") == true
end

local function refresh()
	if Range.isOpen() then
		open()
	else
		close()
	end
end

-- One of your shots landed on `model`, which may be a target.
function Range.struck(model: Model)
	local t = targets[model]
	if not t or t.backAt > 0 then
		return
	end
	t.hits += 1
	if t.hits >= HITS then
		Hud.hit("kill")
		t.backAt = os.clock() + BACK_AFTER
		t.part.Transparency = 1
		t.part.CanQuery = false
	end
end

-- Every frame.
function Range.step(now: number)
	for _, t in targets do
		if t.backAt > 0 and now >= t.backAt then
			t.hits, t.backAt = 0, 0
			t.part.Transparency = 0
			t.part.CanQuery = true
		end
		if t.swing > 0 then
			t.part.CFrame = CFrame.new(t.at + Vector3.new(math.sin(now * 1.2 + t.at.X) * t.swing, 0, 0))
		end
	end
end

function Range.start()
	player:GetAttributeChangedSignal("Practice"):Connect(refresh)
	player:GetAttributeChangedSignal("InLobby"):Connect(refresh)
	refresh()
end

return Range
