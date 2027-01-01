-- Palmside's shop grates (shared Shutters.luau says when they swap): the slats that roll up and down, the mall's chime before
-- a swap, and the rattle of it. Looks and sounds only.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Shutters = require(Shared.Shutters)
local Audio = require(script.Parent.Audio)
local Hud = require(script.Parent.Hud)
local S = T.S

local Grates = {}

local PITCH = 0.25 * S -- from one slat to the next: you see, and shoot, through the gaps
local SLAT = Vector3.new(0, 0.15, 0.06) * S
local COLOR = Color3.fromRGB(158, 146, 182)

type Grate = { set: number, foot: CFrame, height: number, slats: { BasePart } }
local folder: Instance? = nil -- the map's own, that says when
local drawn: Folder? = nil
local grates: { Grate } = {}
local up, warned = 0, false
local open = 1 -- how far up set 0 is, 0 to 1; the other set is the rest

local function draw(g: Grate)
	local lift = (if g.set == 0 then open else 1 - open) * g.height
	for i, slat in g.slats do
		local y = (i - 0.5) * PITCH + lift
		local shown = y + SLAT.Y / 2 <= g.height
		slat.Transparency = if shown then 0 else 1
		if shown then
			slat.CFrame = g.foot * CFrame.new(0, y, 0)
		end
	end
end

local function build(from: Instance?)
	if drawn then
		drawn:Destroy()
		drawn = nil
	end
	folder, grates = from, {}
	if not from then
		return
	end
	up, warned = from:GetAttribute("Up") or 0, true -- no chime for one that began before you came
	open = if up == 0 then 1 else 0
	local home = Instance.new("Folder")
	home.Name = "ShocklineGrates"
	for _, gate in from:GetChildren() do
		local set = gate:GetAttribute("Set")
		if not set then
			continue
		end
		local size, height = gate.Size, gate.Size.Y - Shutters.BAND
		local g: Grate = { set = set, foot = gate.CFrame * CFrame.new(0, -size.Y / 2, 0), height = height, slats = {} }
		for _ = 1, math.floor(height / PITCH) do
			local p = Instance.new("Part")
			p.Name = "Slat"
			p.Anchored = true
			p.CanCollide = false
			p.CanQuery = false
			p.CanTouch = false
			p.CastShadow = false
			p.Material = Enum.Material.SmoothPlastic
			p.Color = COLOR
			p.Size = Vector3.new(size.X, SLAT.Y, SLAT.Z)
			p.Parent = home
			table.insert(g.slats, p)
		end
		draw(g)
		table.insert(grates, g)
	end
	home.Parent = workspace
	drawn = home
end

-- Every frame.
function Grates.step(dt: number)
	local map = workspace:FindFirstChild("ShocklineMap")
	local now = map and map:FindFirstChild("Shutters")
	if now ~= folder or (now and #grates == 0) then -- a new map, or its grates hadn't arrived yet
		build(now)
	end
	if not now then
		return
	end
	local warn = now:GetAttribute("Warn") == true
	if warn ~= warned then
		if warn then
			Hud.center("Closing time: shop grates swapping", 3)
			Audio.own("mallChime")
		end
		warned = warn
	end
	if now:GetAttribute("Up") ~= up then
		up = now:GetAttribute("Up") or 0
		Audio.own("shutterRoll")
	end
	local to = if up == 0 then 1 else 0
	if open ~= to then
		local step = dt / (now:GetAttribute("Roll") or 3)
		open = if to > open then math.min(1, open + step) else math.max(0, open - step)
		for _, g in grates do
			draw(g)
		end
	end
end

return Grates
