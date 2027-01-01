-- Whirligig Works at work: the goo that floods its vat (shared Goo.luau says when) with the klaxon and the glug that go with it,
-- the arrows that ride its conveyor, the cogs on the walls and the spiral wheel over the vat. Looks and sounds only.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Goo = require(Shared.Goo)
local Audio = require(script.Parent.Audio)
local Hud = require(script.Parent.Hud)
local Quality = require(script.Parent.Quality)
local S = T.S

local Factory = {}

-- The goo's stripes, loud on purpose so nobody takes it for water: red, yellow, sky, cream, black, orange, navy, amber
local BANDS = {
	Color3.fromRGB(235, 31, 26), Color3.fromRGB(255, 209, 26), Color3.fromRGB(115, 204, 250), Color3.fromRGB(255, 242, 217),
	Color3.fromRGB(10, 8, 15), Color3.fromRGB(242, 77, 38), Color3.fromRGB(26, 51, 140), Color3.fromRGB(255, 179, 13),
}
local COLUMNS = 56 -- strips across the vat, each sliding on its own, that together make waves
local REPEAT = 2.6 * S -- from one red band to the next
local DETAIL = 10 -- pixels a stud
local GLOW = Color3.fromRGB(255, 122, 200)
local SETTLE = 1 -- seconds after a map comes before its turning pieces are taken as they stand

-- ---------------------------------------------------------------- the goo
-- For its sides. The top is made of plain frames instead, which Roblox draws all at once: a gradient is a draw call each,
-- and the top had 280 of them, more than the rest of the map.
local stripes: ColorSequence
do
	local keys = {}
	for i, c in BANDS do
		table.insert(keys, ColorSequenceKeypoint.new((i - 1) / #BANDS + (if i > 1 then 0.002 else 0), c))
		table.insert(keys, ColorSequenceKeypoint.new(i / #BANDS, c))
	end
	stripes = ColorSequence.new(keys)
end

local function frame(parent: Instance, size: UDim2, at: UDim2): Frame
	local f = Instance.new("Frame")
	f.Size, f.Position = size, at
	f.BorderSizePixel = 0
	f.BackgroundColor3 = Color3.new(1, 1, 1)
	f.Parent = parent
	return f
end

local function band(f: Frame)
	local g = Instance.new("UIGradient")
	g.Rotation = 90
	g.Color = stripes
	g.Parent = f
end

local function canvas(part: BasePart, face: Enum.NormalId): SurfaceGui
	local gui = Instance.new("SurfaceGui")
	gui.Face = face
	gui.Active = false
	gui.LightInfluence = 0 -- it glows
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = DETAIL
	gui.ClipsDescendants = true
	gui.Enabled = false
	gui.Parent = part
	return gui
end

type Pool = {
	vat: BasePart, part: BasePart, guis: { SurfaceGui }, strips: { Frame }, period: number, -- how much of the canvas one repeat takes
	light: PointLight, bubbles: ParticleEmitter, drawnAt: number,
}
local pool: Pool? = nil

local function fill(vat: BasePart): Pool
	local p = Instance.new("Part")
	p.Name = "ShocklineGoo"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.SmoothPlastic
	p.Color = BANDS[8]
	p.Transparency = 1
	p.Size = Vector3.new(vat.Size.X - 0.1, 0.2, vat.Size.Z - 0.1)
	p.Position = vat.Position - Vector3.new(0, vat.Size.Y / 2, 0)

	local top = canvas(p, Enum.NormalId.Top)
	local period, strips = REPEAT / p.Size.Z, {}
	local rows = math.ceil(1 / period) + 1
	for i = 1, COLUMNS do
		-- one repeat longer than the vat, so it can slide by up to a repeat
		local strip = frame(top, UDim2.new(1 / COLUMNS, 1, 1, 0), UDim2.fromScale((i - 1) / COLUMNS, 0))
		strip.BackgroundTransparency = 1
		for b = 0, rows * #BANDS - 1 do
			frame(strip, UDim2.new(1, 0, period / #BANDS, 1), UDim2.fromScale(0, b * period / #BANDS)).BackgroundColor3 = BANDS[b % #BANDS + 1]
		end
		strips[i] = strip
	end
	local guis = { top }
	for _, face in { Enum.NormalId.Left, Enum.NormalId.Right } do -- seen from the ramps
		local side = canvas(p, face)
		band(frame(side, UDim2.fromScale(1, 1), UDim2.new()))
		table.insert(guis, side)
	end

	local light = Instance.new("PointLight")
	light.Color = GLOW
	light.Range = 14 * S
	light.Brightness = 1.5
	light.Shadows = false
	light.Enabled = false
	light.Parent = p

	local e = Instance.new("ParticleEmitter")
	e.Texture = "rbxasset://textures/particles/smoke_main.dds" -- a soft dot at this size
	e.Shape = Enum.ParticleEmitterShape.Box
	e.ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface
	e.EmissionDirection = Enum.NormalId.Top
	e.Color = ColorSequence.new(Color3.new(1, 1, 1))
	e.LightEmission = 0.5
	e.LightInfluence = 0
	e.Size = NumberSequence.new(0.16 * S, 0.32 * S)
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(0.8, 0.3), NumberSequenceKeypoint.new(1, 1) })
	e.Lifetime = NumberRange.new(0.4, 0.8)
	e.Speed = NumberRange.new(0.3 * S, 0.9 * S)
	e.Rate = 0
	e.Parent = p
	p.Parent = workspace
	return { vat = vat, part = p, guis = guis, strips = strips, period = period, light = light, bubbles = e, drawnAt = 0 }
end

-- How far strip `i` has slid at `now`, in repeats: mirrored lobes that drift, stirred by a few slow waves.
local function slide(i: number, now: number): number
	local x = (i - 0.5) / COLUMNS * 14 -- metres
	local lobe = math.abs((x * 0.19 + 0.5 * math.sin(now * 0.15)) % 1 - 0.5) * 1.3
	return lobe + math.sin(x * 0.7 + now * 0.6) * 0.22 + math.sin(x * 1.6 - now * 0.9) * 0.06 - now * 0.25
end

-- Your eyes are under the surface: a wash of colour over the screen.
local screen = Instance.new("ScreenGui")
screen.Name = "ShocklineGooView"
screen.IgnoreGuiInset = true
screen.ResetOnSpawn = false
screen.DisplayOrder = -2 -- under the rest of the HUD
screen.Enabled = false
local wash = frame(screen, UDim2.fromScale(1, 1), UDim2.new())
wash.BackgroundColor3 = BANDS[8]
wash.BackgroundTransparency = 0.45
screen.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

local state = "dry"

local function stepGoo(vat: BasePart?, now: number)
	if vat ~= (pool and pool.vat) then
		if pool then
			pool.part:Destroy()
		end
		pool = if vat then fill(vat) else nil
		state = Goo.now(vat) -- no klaxon for one that began before you came
		screen.Enabled = false
	end
	local p = pool
	if not vat or not p then
		return
	end
	local new, full = Goo.now(vat)
	if new ~= state then
		if new == "klaxon" then
			Hud.center("Goo fill: get out of the vat", 3)
			Audio.own("klaxon")
		elseif new == "goo" then
			Audio.own("gooFill")
		end
		state = new
	end
	local shown = full > 0
	if p.light.Enabled ~= shown then
		p.light.Enabled = shown
		p.part.Transparency = if shown then 0 else 1
		for _, gui in p.guis do
			gui.Enabled = shown
		end
	end
	p.bubbles.Rate = if shown then 50 * Quality.level() else 0
	if not shown then
		screen.Enabled = false
		return
	end
	local floor = vat.Position.Y - vat.Size.Y / 2
	local height = math.max(0.1, vat.Size.Y * full)
	p.part.Size = Vector3.new(p.part.Size.X, height, p.part.Size.Z)
	p.part.Position = Vector3.new(vat.Position.X, floor + height / 2, vat.Position.Z)
	local off = workspace.CurrentCamera.CFrame.Position - p.part.Position
	screen.Enabled = math.abs(off.X) < p.part.Size.X / 2 and math.abs(off.Z) < p.part.Size.Z / 2 and math.abs(off.Y) < height / 2
	if now - p.drawnAt >= (if Quality.level() < 1 then 1 / 15 else 1 / 60) - 0.002 then -- every change draws the whole canvas again
		p.drawnAt = now
		for i, strip in p.strips do
			strip.Position = UDim2.fromScale((i - 1) / COLUMNS, (slide(i, now) % 1 - 1) * p.period)
		end
	end
end

-- ---------------------------------------------------------------- the conveyor
type Belt = { start: CFrame, length: number, speed: number, parts: { BasePart }, at: { number }, turn: { CFrame } }
local belts: { Belt } = {}

-- The arrows of belts that never stop (shared Lanes.luau).
local function findBelts(root: Instance)
	table.clear(belts)
	local folder = root:FindFirstChild("Lanes")
	if not folder or not folder:GetAttribute("Rolls") then
		return
	end
	for _, belt in folder:GetChildren() do
		if belt.Name ~= "Lane" then
			continue
		end
		local length = belt.Size.Z
		local b: Belt = { start = belt.CFrame * CFrame.new(0, 0, length / 2), length = length, speed = belt:GetAttribute("Speed") or 0, parts = {}, at = {}, turn = {} }
		for _, mark in folder:GetChildren() do
			if mark.Name == "LaneArrow" and mark:GetAttribute("Belt") == belt:GetAttribute("Belt") then
				local rel = b.start:ToObjectSpace(mark.CFrame)
				table.insert(b.parts, mark)
				table.insert(b.at, -rel.Z)
				table.insert(b.turn, rel * CFrame.new(rel:VectorToObjectSpace(Vector3.new(0, 0, -rel.Z)))) -- where it would be at the start
			end
		end
		table.insert(belts, b)
	end
end

local function stepBelts(now: number)
	if Quality.level() <= 0.25 then
		return -- they still point the way
	end
	local parts, cfs = {}, {}
	for _, b in belts do
		for i, part in b.parts do
			table.insert(parts, part)
			table.insert(cfs, b.start * CFrame.new(0, 0, -((b.at[i] + now * b.speed) % b.length)) * b.turn[i])
		end
	end
	if #parts > 0 then
		workspace:BulkMoveTo(parts, cfs, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

-- ---------------------------------------------------------------- cogs and the wheel
type Spin = { at: CFrame, axis: Vector3, speed: number, alarm: number, angle: number, parts: { BasePart }, rest: { CFrame } }
local spins: { Spin } = {}

local function findSpins(root: Instance): boolean
	table.clear(spins)
	local folder = root:FindFirstChild("Spins")
	local look = workspace:FindFirstChild(`{root:GetAttribute("MapName")}_visual`, true)
	if not folder or not look then
		return folder == nil -- a map with nothing that turns; or its look is still on its way
	end
	for _, c in folder:GetChildren() do
		local at = CFrame.new(c:GetAttribute("At"))
		local s: Spin = { at = at, axis = c:GetAttribute("Axis"), speed = c:GetAttribute("Speed"), alarm = c:GetAttribute("Alarm"), angle = 0, parts = {}, rest = {} }
		for i = 1, c:GetAttribute("Pieces") do
			local part = look:FindFirstChild(c.Name .. (if i > 1 then tostring(i) else ""), true) :: BasePart?
			if part then
				table.insert(s.parts, part)
				table.insert(s.rest, at:ToObjectSpace(part.CFrame))
			end
		end
		table.insert(spins, s)
	end
	return true
end

local function stepSpins(dt: number)
	if Quality.level() <= 0.25 then
		return -- they are only for show
	end
	local parts, cfs = {}, {}
	for _, s in spins do
		s.angle = (s.angle + dt * (if state == "dry" then s.speed else s.alarm)) % (2 * math.pi)
		local cf = s.at * CFrame.fromAxisAngle(s.axis, s.angle)
		for i, part in s.parts do
			table.insert(parts, part)
			table.insert(cfs, cf * s.rest[i])
		end
	end
	if #parts > 0 then
		workspace:BulkMoveTo(parts, cfs, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

local shown: Instance? = nil -- the map they are for
local since, found = 0, true

-- Every frame.
function Factory.step(now: number, dt: number)
	local root = workspace:FindFirstChild("ShocklineMap")
	if root ~= shown then
		shown, since, found = root, now, root == nil
		table.clear(belts)
		table.clear(spins)
	end
	if not found and now - since > SETTLE then
		since = now -- if the look isn't here yet, look again in a while
		found = findSpins(root :: Instance)
		if found then
			findBelts(root :: Instance)
		end
	end
	stepGoo(root and root:FindFirstChild("Goo") :: BasePart?, now)
	stepBelts(now)
	stepSpins(dt)
end

return Factory
