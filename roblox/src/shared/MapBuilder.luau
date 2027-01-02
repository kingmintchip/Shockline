-- Builds a Shockline map in Roblox from the generated map data (shared/Maps/*.luau).
--   * Invisible collision parts from the level's slabs, the same boxes the browser game collides with.
--     Solid slabs block bodies and shots; railings block bodies only; an invisible fence keeps everyone inside.
--   * Fits the imported look (File > Import 3D of roblox/assets/<map>_visual.glb) onto that collision.
--   * Lighting and gravity for the map.
-- Safe to run more than once: it replaces what it built before.
local Lighting = game:GetService("Lighting")
local ServerStorage = game:GetService("ServerStorage")

local T = require(script.Parent.Tuning)
local Float = require(script.Parent.Float)
local Goo = require(script.Parent.Goo)
local Lanes = require(script.Parent.Lanes)
local Orrery = require(script.Parent.Orrery)
local Pads = require(script.Parent.Pads)
local Party = require(script.Parent.Party)
local Shutters = require(script.Parent.Shutters)
local Smoke = require(script.Parent.Smoke)
local Water = require(script.Parent.Water)
local S = T.S

local MapBuilder = {}

local TRIM_PROUD = 0.12 -- studs, half of it on each side

local function v3(t: { number }): Vector3
	return Vector3.new(t[1], t[2], t[3]) * S
end

local function hex(n: number): Color3
	return Color3.fromRGB(bit32.band(bit32.rshift(n, 16), 255), bit32.band(bit32.rshift(n, 8), 255), bit32.band(n, 255))
end

local function collider(parent: Instance, kind: string, size: Vector3, cf: CFrame, role: string): BasePart
	local p: BasePart = if kind == "wedge" then Instance.new("WedgePart") else Instance.new("Part")
	p.Name = if role == "rail" then "Rail" else "Solid"
	p.Anchored = true
	p.Size = size
	p.CFrame = cf
	p.Transparency = 1
	p.CanCollide = true
	p.CanQuery = role ~= "rail" -- shots fly through railings and the fence
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.SmoothPlastic
	p.Color = if role == "rail" then Color3.fromRGB(255, 80, 80) else Color3.fromRGB(80, 200, 255)
	p.Parent = parent
	return p
end

-- One slab: {x0, z0, x1, z1, bottom, t0, t1, t2, t3, role}; corners (x0,z0) (x1,z0) (x1,z1) (x0,z1).
local function addSlab(parent: Instance, c)
	local x0, z0, x1, z1, b = c[1], c[2], c[3], c[4], c[5]
	local t0, t1, t3 = c[6], c[7], c[9]
	local role = c[10]
	local hi = math.max(c[6], c[7], c[8], c[9])
	local lo = math.min(c[6], c[7], c[8], c[9])
	if hi - b < 0.01 then
		return
	end
	if hi - lo < 0.01 then
		local size = Vector3.new(x1 - x0, hi - b, z1 - z0) * S
		local center = Vector3.new((x0 + x1) / 2, (b + hi) / 2, (z0 + z1) / 2) * S
		collider(parent, "box", size, CFrame.new(center), role)
		return
	end
	-- A ramp: a box up to its low edge, and a wedge from there to its high edge.
	local alongX = math.abs(t1 - t0) > 0.01
	local h0 = t0
	local h1 = if alongX then t1 else t3
	local width = if alongX then (z1 - z0) else (x1 - x0)
	local length = if alongX then (x1 - x0) else (z1 - z0)
	local cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
	if lo - b > 0.01 then
		collider(parent, "box", Vector3.new(x1 - x0, lo - b, z1 - z0) * S, CFrame.new(Vector3.new(cx, (b + lo) / 2, cz) * S), role)
	end
	-- A WedgePart is tall at its back (+Z) and slopes down to its front (-Z), so face its front toward the low end.
	local center = Vector3.new(cx, (lo + hi) / 2, cz) * S
	local lowDir
	if alongX then
		lowDir = if h0 < h1 then Vector3.new(-1, 0, 0) else Vector3.new(1, 0, 0)
	else
		lowDir = if h0 < h1 then Vector3.new(0, 0, -1) else Vector3.new(0, 0, 1)
	end
	local cf = CFrame.lookAt(center, center + lowDir)
	collider(parent, "wedge", Vector3.new(width, hi - lo, length) * S, cf, role)
end

local function addFence(parent: Instance, map)
	local hw, hd = map.size[1] / 2, map.size[2] / 2
	local y0, y1, t = -3, 60, 3
	for _, r in { { -hw - t, -hd - t, hw + t, -hd }, { -hw - t, hd, hw + t, hd + t }, { -hw - t, -hd, -hw, hd }, { hw, -hd, hw + t, hd } } do
		local size = Vector3.new(r[3] - r[1], y1 - y0, r[4] - r[2]) * S
		local center = Vector3.new((r[1] + r[3]) / 2, (y0 + y1) / 2, (r[2] + r[4]) / 2) * S
		local p = collider(parent, "box", size, CFrame.new(center), "rail")
		p.Name = "Fence"
	end
end

-- Finds the model File > Import 3D made from <map>_visual.glb, anywhere in Workspace.
function MapBuilder.findVisual(map): Model?
	local want = map.name .. "_visual"
	for _, d in workspace:GetDescendants() do
		if d:IsA("Model") and string.lower(d.Name) == want then
			return d
		end
	end
	return nil
end

-- Whether this map's look has been imported, in use or put away.
function MapBuilder.hasVisual(map): boolean
	local store = ServerStorage:FindFirstChild("ShocklineVisuals")
	for _, d in if store then store:GetChildren() else {} do
		if string.lower(d.Name) == map.name .. "_visual" then
			return true
		end
	end
	return MapBuilder.findVisual(map) ~= nil
end

-- Keeps the looks of the maps not being played out of the world, so one place file can hold them all, and players only
-- load the one they see. Brings this map's look back if it was put away before.
function MapBuilder.stowOthers(map)
	local want = map.name .. "_visual"
	local store = ServerStorage:FindFirstChild("ShocklineVisuals") or Instance.new("Folder")
	store.Name = "ShocklineVisuals"
	store.Parent = ServerStorage
	for _, d in workspace:GetDescendants() do
		local name = string.lower(d.Name)
		if d:IsA("Model") and string.sub(name, -7) == "_visual" and name ~= want then
			d.Parent = store
		end
	end
	for _, d in store:GetChildren() do
		if string.lower(d.Name) == want then
			d.Parent = workspace
		end
	end
end

-- File > Import 3D sometimes turns a model around the vertical axis (Confetti came in turned 180 degrees). Probes say
-- where a few off-centre pieces belong (metres, relative to the same origin as `origin`); this tries the four quarter
-- turns about `pivot` and keeps the one that puts them there.
function MapBuilder.orient(model: Model, probes, origin: Vector3, pivot: Vector3)
	if not probes or #probes == 0 then
		return
	end
	local function err(): number
		local e, found = 0, 0
		for _, pr in probes do
			for _, d in model:GetDescendants() do
				if d:IsA("BasePart") and d.Name == pr.name then
					e += (d.Position - (origin + v3(pr.center))).Magnitude
					found += 1
					break
				end
			end
		end
		return if found > 0 then e else 0
	end
	local turn = CFrame.new(pivot) * CFrame.Angles(0, math.pi / 2, 0) * CFrame.new(-pivot)
	local best, bestErr = 0, err()
	for i = 1, 3 do
		model:PivotTo(turn * model:GetPivot())
		local e = err()
		if e < bestErr - 0.01 then
			best, bestErr = i, e
		end
	end
	model:PivotTo(turn * model:GetPivot()) -- back where it started (four quarter turns)
	for _ = 1, best do
		model:PivotTo(turn * model:GetPivot())
	end
end

-- Scales and moves the imported model so its bounding box lands where the collision expects it.
function MapBuilder.fitVisual(map, model: Model)
	local wantMin, wantMax = v3(map.visualMin), v3(map.visualMax)
	local wantSize = wantMax - wantMin
	local _, size = model:GetBoundingBox()
	local factor = wantSize.X / math.max(size.X, 0.001)
	if math.abs(factor - 1) > 0.002 then
		model:ScaleTo(model:GetScale() * factor)
	end
	local cf = model:GetBoundingBox()
	local delta = (wantMin + wantMax) / 2 - cf.Position
	model:PivotTo(model:GetPivot() + delta)
	local mid = (wantMin + wantMax) / 2
	MapBuilder.orient(model, map.probes, Vector3.zero, Vector3.new(mid.X, 0, mid.Z))
	local cf2 = model:GetBoundingBox()
	model:PivotTo(model:GetPivot() + (mid - cf2.Position))
	local paints, textures, glows, shadeless = map.paints or {}, map.textures or {}, map.glows or {}, map.shadeless or {}
	local nudges = map.nudges or {}
	local packed = 0
	local turning = {} -- cogs and the like: a shadow that moves has to be drawn again every frame
	for _, spin in map.spins or {} do
		for i = 1, spin.pieces do
			turning[spin.piece .. (if i > 1 then tostring(i) else "")] = true
		end
	end
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			local paint = paints[d.Name]
			if paint then
				d.Color = Color3.fromRGB(paint.color[1], paint.color[2], paint.color[3])
				d.Transparency = if paint.alpha then 1 - paint.alpha else 0
				d.Material = if paint.neon then Enum.Material.Neon elseif paint.metal then Enum.Material.Metal else Enum.Material.SmoothPlastic
			end
			-- A SurfaceAppearance sometimes turns plain grey (see "Plain grey pieces" in roblox/README.md), so only glowing pieces
			-- may have one. A game script can't read which pictures it holds, so the swap is done in Studio after an import.
			local surface = d:FindFirstChildOfClass("SurfaceAppearance")
			if surface and not (surface :: any).EmissiveMaskContent.Uri then
				if textures[d.Name] then
					surface:Destroy()
				else
					packed += 1
				end
			end
			if textures[d.Name] then
				(d :: MeshPart).TextureID = textures[d.Name]
			end
			local glow = glows[d.Name]
			local lit = glow and d:FindFirstChildOfClass("SurfaceAppearance")
			if lit then
				(lit :: any).EmissiveStrength = glow -- does nothing if the importer left the glow picture out
			end
			-- The glowing trim lies exactly on the faces of the deck it edges, so the two flickered through each other as you
			-- moved. A touch bigger, it always wins. (The browser game nudges it forward in depth instead.)
			if string.sub(d.Name, 1, 8) == "TeamTrim" and not d:GetAttribute("Proud") then
				d:SetAttribute("Proud", true) -- once: the look is put away and brought back between matches
				d.Size += Vector3.one * TRIM_PROUD
			end
			-- Other pieces that share a face with something (NUDGES in export_map.py), for the same reason.
			local nudge = nudges[d.Name]
			if nudge and not d:GetAttribute("Proud") then
				d:SetAttribute("Proud", true)
				if nudge.grow then
					d.Size += Vector3.new(nudge.grow[1], nudge.grow[2], nudge.grow[3])
				end
				if nudge.move then
					d.Position += Vector3.new(nudge.move[1], nudge.move[2], nudge.move[3])
				end
				if nudge.turn then
					d.CFrame = CFrame.Angles(0, nudge.turn, 0) * d.CFrame -- the map's middle is the world's
				end
			end
			d.Anchored = true
			d.CanCollide = false -- the invisible slabs do the colliding
			d.CanQuery = false
			d.CanTouch = false
			d.CastShadow = not (shadeless[d.Name] or turning[d.Name] or paint and (paint.neon or paint.alpha)) -- glowing pieces and glass throw no shadow
		end
	end
	if packed > 0 then
		warn(`[Shockline] {packed} pieces of {map.name}_visual could turn grey. Run tools/roblox/plain_textures.luau in Studio.`)
	end
end

-- Lays a map's own values over an instance's properties. {r, g, b} is a colour.
local function override(inst: Instance, props)
	for k, v in props or {} do
		(inst :: any)[k] = if type(v) == "table" then Color3.fromRGB(v[1], v[2], v[3]) else v
	end
end

function MapBuilder.applyLighting(map)
	-- The defaults here are Confetti's; a map changes them with its `lighting` table (LIGHTING in export_map.py).
	-- Tuned by eye in Studio against the browser build: Roblox's defaults wash Confetti's whites out.
	local look = map.look or {}
	workspace.Gravity = Party.gravity()
	Lighting.ClockTime = 13
	Lighting.Brightness = 2
	Lighting.ExposureCompensation = -0.4
	Lighting.EnvironmentDiffuseScale = 0.5
	Lighting.EnvironmentSpecularScale = 0.4
	Lighting.GlobalShadows = true
	Lighting.ShadowSoftness = 0.3
	Lighting.Ambient = Color3.fromRGB(70, 62, 78)
	Lighting.OutdoorAmbient = Color3.fromRGB(150, 138, 156)
	Lighting.ColorShift_Top = Color3.new(0, 0, 0)
	local atmo = Lighting:FindFirstChildOfClass("Atmosphere") or Instance.new("Atmosphere")
	atmo.Density = 0.18
	atmo.Haze = 0.2
	atmo.Glare = 0
	atmo.Color = if look.fog then hex(look.fog[1]) else Color3.fromRGB(242, 236, 250)
	atmo.Decay = Color3.fromRGB(190, 200, 235)
	atmo.Parent = Lighting
	local cc = Lighting:FindFirstChild("ShocklineGrade") or Instance.new("ColorCorrectionEffect")
	cc.Name = "ShocklineGrade"
	cc.Saturation = 0.15
	cc.Contrast = 0.1
	cc.Brightness = -0.02
	cc.TintColor = Color3.new(1, 1, 1)
	cc.Parent = Lighting
	local bloom = Lighting:FindFirstChild("ShocklineBloom") or Instance.new("BloomEffect")
	bloom.Name = "ShocklineBloom"
	bloom.Intensity = 0.25
	bloom.Size = 18
	bloom.Threshold = 2.2
	bloom.Parent = Lighting
	local own = map.lighting or {}
	override(Lighting, own.lighting)
	override(atmo, own.atmosphere)
	override(cc, own.grade)
	override(bloom, own.bloom)
	if own.sky and Lighting:GetSunDirection().X < 0 then
		Lighting.ClockTime = 24 - Lighting.ClockTime -- shine from the side the painted sun is on
	end
end

-- An unlit box round the whole map in one colour, for maps with no sky. Neon ignores the lighting.
local function addBackdrop(parent: Instance, color: { number })
	local half, t = 160, 4 -- studs from the middle; far enough that fog and walls hide the corners
	for _, side in { Vector3.xAxis, -Vector3.xAxis, Vector3.yAxis, -Vector3.yAxis, Vector3.zAxis, -Vector3.zAxis } do
		local p = Instance.new("Part")
		p.Name = "Backdrop"
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Material = Enum.Material.Neon
		p.Color = Color3.fromRGB(color[1], color[2], color[3])
		p.Size = Vector3.one * 2 * half - side:Abs() * (2 * half - t)
		p.Position = side * half
		p.Parent = parent
	end
end

-- A painted sky, for maps Roblox's own doesn't suit: a drum round the map with a gradient on the inside, a lid, and a big
-- striped sun low on the +X side. It is drawn with SurfaceGuis, so nothing has to be uploaded. `sky` holds the colours: top, middle,
-- low (behind the walls, round the sun), away (the same height, on the other sides), ground, sun (its top and bottom).
local SKY = { sides = 12, radius = 240, top = 240, bottom = -80 } -- studs; a body thrown up to the fence's top stays under the lid
local function addSky(parent: Instance, sky)
	local function rgb(c: { number }): Color3
		return Color3.fromRGB(c[1], c[2], c[3])
	end
	local function panel(name: string, size: Vector3, cf: CFrame, color: Color3): BasePart
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false -- or the map would have no sunlight
		p.Material = Enum.Material.SmoothPlastic -- seen only until its painting is drawn; Neon flashed bright blue
		p.Color = color
		p.Size = size
		p.CFrame = cf
		p.Parent = parent
		return p
	end
	local height = SKY.top - SKY.bottom
	local width = 2 * SKY.radius * math.tan(math.pi / SKY.sides) + 1 -- a little overlap, so no seam shows
	local function down(y: number): number -- how far down the drum a height is, 0 to 1
		return (SKY.top - y) / height
	end
	-- Two layers: the colour behind the walls, blended sideways so that no edge shows between panels, and over it the sky
	-- above and the ground below, which fade out toward it.
	local over = ColorSequence.new({
		ColorSequenceKeypoint.new(0, rgb(sky.top)), ColorSequenceKeypoint.new(down(150), rgb(sky.middle)),
		ColorSequenceKeypoint.new(down(40), rgb(sky.middle)), ColorSequenceKeypoint.new(down(20), rgb(sky.ground)), ColorSequenceKeypoint.new(1, rgb(sky.ground)),
	})
	local clear = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(down(150), 0), NumberSequenceKeypoint.new(down(50), 1),
		NumberSequenceKeypoint.new(down(10), 1), NumberSequenceKeypoint.new(down(-10), 0), NumberSequenceKeypoint.new(1, 0),
	})
	local function low(a: number): Color3 -- the glow round the sun, which is at 0
		return rgb(sky.away):Lerp(rgb(sky.low), math.max(0, math.cos(a)) ^ 3)
	end
	local function layer(gui: SurfaceGui, turn: number, colors: ColorSequence, see: NumberSequence?)
		local paint = Instance.new("Frame")
		paint.Size = UDim2.fromScale(1, 1)
		paint.BorderSizePixel = 0
		paint.BackgroundColor3 = Color3.new(1, 1, 1)
		local fade = Instance.new("UIGradient")
		fade.Rotation = turn
		fade.Color = colors
		if see then
			fade.Transparency = see
		end
		fade.Parent = paint
		paint.Parent = gui
	end
	local function canvas(face: Enum.NormalId, detail: number): SurfaceGui
		local gui = Instance.new("SurfaceGui")
		gui.Face = face
		gui.Active = false
		gui.LightInfluence = 0
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = detail
		return gui
	end
	local mid = (SKY.top + SKY.bottom) / 2
	for i = 0, SKY.sides - 1 do
		local a = i / SKY.sides * 2 * math.pi
		local at = Vector3.new(math.cos(a) * SKY.radius, mid, math.sin(a) * SKY.radius)
		local p = panel("Sky", Vector3.new(width, height, 1), CFrame.lookAt(at, Vector3.new(0, mid, 0)), rgb(sky.middle))
		local gui = canvas(Enum.NormalId.Front, 4)
		local half = math.pi / SKY.sides
		-- seen from inside, the angle grows toward the right
		layer(gui, 0, ColorSequence.new({
			ColorSequenceKeypoint.new(0, low(a - half)), ColorSequenceKeypoint.new(0.5, low(a)), ColorSequenceKeypoint.new(1, low(a + half)),
		}))
		layer(gui, 90, over, clear)
		if i == 0 and sky.sun then
			-- a disc cut into bands that get thinner toward the bottom, as in the browser game's sky
			local size, y = 76, 74 -- studs across, and how high its middle is
			local bands = 9
			for b = 0, bands - 1 do
				local slot = size / bands
				local band = Instance.new("Frame") -- cuts the disc to one band
				band.ClipsDescendants = true
				band.BackgroundTransparency = 1
				band.Size = UDim2.fromOffset(size * 4, slot * 4 * (if b < 3 then 1.02 else 1 - 0.09 * (b - 2)))
				band.Position = UDim2.new(0.5, -size * 2, 0, (SKY.top - y - size / 2 + b * slot) * 4)
				local disc = Instance.new("Frame")
				disc.Size = UDim2.fromOffset(size * 4, size * 4)
				disc.Position = UDim2.fromOffset(0, -b * slot * 4)
				disc.BorderSizePixel = 0
				disc.BackgroundColor3 = rgb(sky.sun[1]):Lerp(rgb(sky.sun[2]), b / (bands - 1))
				local round = Instance.new("UICorner")
				round.CornerRadius = UDim.new(0.5, 0)
				round.Parent = disc
				disc.Parent = band
				band.Parent = gui
			end
		end
		gui.Parent = p
	end
	local lid = panel("Sky", Vector3.new(2 * SKY.radius + 80, 1, 2 * SKY.radius + 80), CFrame.new(0, SKY.top, 0), rgb(sky.top))
	local gui = canvas(Enum.NormalId.Bottom, 1)
	layer(gui, 0, ColorSequence.new(rgb(sky.top)))
	gui.Parent = lid
end

-- A ball of light that hangs in the air: the sun in Lumen's orrery.
local function addOrb(parent: Instance, orb)
	local p = Instance.new("Part")
	p.Name = "Orb"
	p.Shape = Enum.PartType.Ball
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Color = Color3.fromRGB(orb.color[1], orb.color[2], orb.color[3])
	p.Size = Vector3.one * 2 * orb.radius * S
	p.Position = v3(orb.pos)
	p.Parent = parent
end

local function addLights(parent: Instance, lights)
	for _, l in lights do
		local p = Instance.new("Part")
		p.Name = "Lamp"
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Transparency = 1
		p.Size = Vector3.one
		p.Position = v3(l.pos)
		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(l.color[1], l.color[2], l.color[3])
		light.Brightness = l.brightness
		light.Range = math.min(l.range * S, 60) -- Roblox's limit
		light.Shadows = false -- too slow for phones
		light.Parent = p
		p.Parent = parent
	end
end

-- Says which pieces of the look turn, round what and how fast (radians a second), for client Factory.luau.
local function addSpins(parent: Instance, spins)
	if not spins then
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = "Spins"
	for _, s in spins do
		local c = Instance.new("Configuration")
		c.Name = s.piece
		c:SetAttribute("Pieces", s.pieces)
		c:SetAttribute("At", v3(s.at))
		c:SetAttribute("Axis", if s.axis == "x" then Vector3.xAxis else Vector3.zAxis)
		c:SetAttribute("Speed", s.speed)
		c:SetAttribute("Alarm", s.alarm)
		c.Parent = folder
	end
	folder.Parent = parent
end

-- Builds everything. Returns the Map folder: Map/Collision, Map/Spawns (Ember, Tide, Any), Map/Pads, Map/Health.
function MapBuilder.build(map): Folder
	local old = workspace:FindFirstChild("ShocklineMap")
	if old then
		old:Destroy()
	end
	local root = Instance.new("Folder")
	root.Name = "ShocklineMap"
	root:SetAttribute("MapName", map.name)
	if map.snow then
		root:SetAttribute("Snow", Vector3.new(map.size[1], 0, map.size[2]) * S) -- where it falls (client Weather.luau)
	end
	local col = Instance.new("Folder")
	col.Name = "Collision"
	col.Parent = root
	for _, c in map.cols do
		addSlab(col, c)
	end
	addFence(col, map)

	local markers = Instance.new("Folder")
	markers.Name = "Markers"
	markers.Parent = root
	for i, m in map.markers do
		local a = Instance.new("Part")
		a.Name = m.kind .. (if m.sub ~= "" then "_" .. m.sub else "") .. "_" .. i
		a.Anchored = true
		a.CanCollide = false
		a.CanQuery = false
		a.CanTouch = false
		a.Transparency = 1
		a.Size = Vector3.new(1, 1, 1)
		a.Position = v3(m.pos)
		a:SetAttribute("Kind", m.kind)
		a:SetAttribute("Sub", m.sub)
		if m.push then
			a:SetAttribute("Push", Vector3.new(m.push[1], 0, m.push[2]))
		end
		if m.rise then
			a:SetAttribute("Rise", m.rise * S)
		end
		a.Parent = markers
	end
	local dressing = Instance.new("Folder")
	dressing.Name = "Dressing"
	dressing.Parent = root
	local own = map.lighting or {}
	if own.backdrop then
		addBackdrop(dressing, own.backdrop)
	end
	if own.sky then
		addSky(dressing, own.sky)
	end
	if own.orb then
		addOrb(dressing, own.orb)
	end
	addLights(dressing, own.lights or {})
	root.Parent = workspace
	Lanes.build(map, root)
	Shutters.build(map, root)
	Smoke.build(map, root)
	Water.build(map, root)
	Goo.build(map, root)
	Float.build(map, root)
	addSpins(root, map.spins)
	Pads.addLinks(map, root)
	Orrery.build(map, root) -- after the pads, which look for the floor they land on

	MapBuilder.stowOthers(map)
	local visual = MapBuilder.findVisual(map)
	if visual then
		MapBuilder.fitVisual(map, visual)
	else
		warn(`[Shockline] No "{map.name}_visual" model found. Import roblox/assets/{map.name}_visual.glb with File > Import 3D. Showing the collision boxes instead.`)
		MapBuilder.showCollision(true)
	end
	MapBuilder.applyLighting(map)
	return root
end

-- Makes the invisible collision visible (blue = solid, red = body-only), to check the fit.
function MapBuilder.showCollision(on: boolean)
	local root = workspace:FindFirstChild("ShocklineMap")
	if not root then
		return
	end
	for _, p in root.Collision:GetChildren() do
		if p:IsA("BasePart") then
			p.Transparency = if on then (if p.Name == "Fence" then 1 else 0.55) else 1
		end
	end
end

return MapBuilder
