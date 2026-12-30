-- Turns the imported gun file into ready-to-use models: ReplicatedStorage.ShocklineModels.<id>, one for each weapon
-- in Tuning and for the frag, pulse and comet that fly.
-- Needs roblox/assets/shockline_guns.glb brought in with File > Import 3D (a model named "shockline_guns"). The raised patterns
-- of the skins come from shockline_skins.glb, a second import, and end up in ReplicatedStorage.ShocklineSkins.
-- World.luau calls Guns.install() at server start; the client's ViewModel.luau shows the result.
--
-- Each finished model has its pivot at the grip and points down -Z:
--   * PrimaryPart "Grip": a tiny invisible part that every piece is welded to.
--   * Attachments on Grip: Muzzle, Sight, SupportHand, MagWell, EjectPort.
--   * Pieces named "<piece>__<material>" with attributes Piece and Mat. The first-person hands are HandR and HandL.
--   * Attribute View: where the grip sits from the camera in first person. Attribute Turn: how it is tilted there.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local T = require(script.Parent.Parent.Tuning)
local RIG = require(script.Parent.GunRig)
local SKINS = require(script.Parent.SkinRig)
local S = T.S

local Guns = {}

local function v3(t): Vector3
	return Vector3.new(t[1], t[2], t[3]) * S
end

local function findModel(name: string): Instance?
	for _, place in { workspace :: Instance, ServerStorage } do
		for _, d in place:GetDescendants() do
			if d:IsA("Model") and string.lower(d.Name) == name then
				return d
			end
		end
	end
	return nil
end

function Guns.findImport(): Instance?
	return findModel("shockline_guns")
end

export type Match = { part: BasePart, want: Vector3 }

-- The importer picks its own scale and may turn the model about the vertical axis. Compares where the pieces are with
-- where they belong, and returns the scale and quarter turn that undo it, and how far off the pieces still are.
-- Characters/Armor.luau uses it too.
function Guns.solveImport(matches: { Match }): (number, CFrame, number)
	local midHave, midWant = Vector3.zero, Vector3.zero
	for _, m in matches do
		midHave += m.part.CFrame.Position / #matches
		midWant += m.want / #matches
	end
	local spreadHave, spreadWant = 0, 0
	for _, m in matches do
		spreadHave += (m.part.CFrame.Position - midHave).Magnitude
		spreadWant += (m.want - midWant).Magnitude
	end
	local scale = spreadWant / math.max(spreadHave, 1e-6)
	local best, bestErr = CFrame.identity, math.huge
	for quarter = 0, 3 do
		local turn = CFrame.Angles(0, quarter * math.pi / 2, 0)
		local err = 0
		for _, m in matches do
			err += (turn * ((m.part.CFrame.Position - midHave) * scale) - (m.want - midWant)).Magnitude / #matches
		end
		if err < bestErr then
			best, bestErr = turn, err
		end
	end
	return scale, best, bestErr
end

-- Colour and shine, from a line of GunRig.paints, ArmorRig.paints or Cosmetics.luau.
function Guns.coat(p: BasePart, c)
	p.Color = Color3.fromRGB(c.color[1], c.color[2], c.color[3])
	p.Material = if c.neon then Enum.Material.Neon elseif c.metal then Enum.Material.Metal else Enum.Material.SmoothPlastic
end

local function paint(p: BasePart, mat: string)
	local c = RIG.paints[mat]
	Guns.coat(p, c)
	p.Transparency = if c.alpha then 1 - c.alpha else 0
end

-- Builds every gun that the import has. An older import without the newer guns still gives the ones it has.
-- Returns nil if nothing can be built or the pieces don't line up.
function Guns.build(import: Instance): { [string]: Model }?
	local byName: { [string]: BasePart } = {}
	for _, d in import:GetDescendants() do
		if d:IsA("BasePart") then
			byName[d.Name] = d
		end
	end
	local matches: { Match } = {}
	local whole = {} -- the guns with every piece there
	for id, g in RIG.guns do
		local found: { Match } = {}
		local missing = nil
		for _, pc in g.pieces do
			local part = byName[pc.name]
			if part then
				table.insert(found, { part = part, want = v3(pc.center) + Vector3.new(g.layout * S, 0, 0) })
			else
				missing = missing or pc.name
			end
		end
		if missing then
			warn(`[Shockline] shockline_guns has no piece "{missing}", so "{id}" is a plain block. Import roblox/assets/shockline_guns.glb again.`)
		else
			whole[id] = g
			table.move(found, 1, #found, #matches + 1, matches)
		end
	end
	if #matches == 0 then
		return nil
	end
	local scale, turn, err = Guns.solveImport(matches)
	if err > 0.01 * S then
		warn(`[Shockline] shockline_guns doesn't match GunRig.luau (off by {err / S} m). Run export_guns.py and import again.`)
		return nil
	end

	local out = {}
	for id, g in whole do
		local model = Instance.new("Model")
		model.Name = id
		local grip = Instance.new("Part")
		grip.Name = "Grip"
		grip.Size = Vector3.new(0.05, 0.05, 0.05)
		grip.CFrame = CFrame.identity
		grip.Transparency = 1
		grip.CanCollide = false
		grip.CanQuery = false
		grip.CanTouch = false
		grip.Massless = true
		grip.Parent = model
		model.PrimaryPart = grip
		model:SetAttribute("View", v3(g.view))
		if g.turn then
			model:SetAttribute("Turn", CFrame.Angles(math.rad(g.turn[1]), math.rad(g.turn[2]), math.rad(g.turn[3])))
		end
		for name, at in g.points do
			local a = Instance.new("Attachment")
			a.Name = name
			a.CFrame = CFrame.new(v3(at))
			a.Parent = grip
		end
		for _, pc in g.pieces do
			local src = byName[pc.name]
			local p = src:Clone()
			p:ClearAllChildren() -- drops any SurfaceAppearance or weld the importer added
			p.Name = `{pc.piece}__{pc.mat}`
			p.Size = src.Size * scale
			p.CFrame = CFrame.new(v3(pc.center)) * turn * src.CFrame.Rotation
			p.Anchored = false
			p.CanCollide = false
			p.CanQuery = false
			p.CanTouch = false
			p.Massless = true
			p.CastShadow = false
			paint(p, pc.mat)
			p:SetAttribute("Piece", pc.piece)
			p:SetAttribute("Mat", pc.mat)
			p.Parent = model
			local w = Instance.new("WeldConstraint")
			w.Part0 = grip
			w.Part1 = p
			w.Parent = p
		end
		out[id] = model
	end
	return out
end

-- Builds each skin's pattern: a model of loose, anchored parts in the gun's own space, with attributes Piece and Group.
-- Client Patterns.luau puts copies on guns. A skin that the import lacks is only painted.
function Guns.buildSkins(import: Instance): { [string]: Model }?
	local byName: { [string]: BasePart } = {}
	for _, d in import:GetDescendants() do
		if d:IsA("BasePart") then
			byName[d.Name] = d
		end
	end
	local matches: { Match } = {}
	for _, skin in SKINS do
		for _, pc in skin.pieces do
			local part = byName[pc.name]
			if part then
				table.insert(matches, { part = part, want = v3(pc.center) + Vector3.new(skin.layout * S, 0, 0) })
			end
		end
	end
	if #matches == 0 then
		return nil
	end
	local scale, turn, err = Guns.solveImport(matches)
	if err > 0.01 * S then
		warn(`[Shockline] shockline_skins doesn't match SkinRig.luau (off by {err / S} m). Run export_skins.py and import again.`)
		return nil
	end
	local out = {}
	for id, skin in SKINS do
		local model = Instance.new("Model")
		model.Name = id
		for _, pc in skin.pieces do
			local src = byName[pc.name]
			if not src then
				warn(`[Shockline] shockline_skins has no piece "{pc.name}". Import roblox/assets/shockline_skins.glb again.`)
				continue
			end
			local p = src:Clone()
			p:ClearAllChildren()
			p.Name = pc.name
			p.Size = src.Size * scale
			p.CFrame = CFrame.new(v3(pc.center)) * turn * src.CFrame.Rotation
			p.Anchored = true
			p.CanCollide = false
			p.CanQuery = false
			p.CanTouch = false
			p.Massless = true
			p.CastShadow = false
			p.Transparency = 0
			p:SetAttribute("Piece", pc.piece)
			p:SetAttribute("Group", pc.group)
			p.Parent = model
		end
		out[id] = model
	end
	return out
end

local function installSkins()
	local import = findModel("shockline_skins")
	if not import then
		warn("[Shockline] No \"shockline_skins\" model found, so skins have no patterns. Import roblox/assets/shockline_skins.glb with File > Import 3D.")
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = "ShocklineSkins"
	local built = Guns.buildSkins(import)
	if built then
		for _, model in built do
			model.Parent = folder
		end
	end
	local old = ReplicatedStorage:FindFirstChild("ShocklineSkins")
	if old then
		old:Destroy()
	end
	folder.Parent = ReplicatedStorage
	if import:IsDescendantOf(workspace) then
		import.Parent = ServerStorage
	end
end

-- Builds the guns into ReplicatedStorage.ShocklineModels and moves the import out of the arena. Call once on the server.
function Guns.install(): boolean
	installSkins()
	local import = Guns.findImport()
	if not import then
		warn("[Shockline] No \"shockline_guns\" model found. Import roblox/assets/shockline_guns.glb with File > Import 3D. Block guns are used instead.")
		return false
	end
	local built = Guns.build(import)
	if not built then
		return false
	end
	local folder = ReplicatedStorage:FindFirstChild("ShocklineModels")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "ShocklineModels"
		folder.Parent = ReplicatedStorage
	end
	for id, model in built do
		local old = folder:FindFirstChild(id)
		if old then
			old:Destroy()
		end
		model.Parent = folder
	end
	if import:IsDescendantOf(workspace) then
		import.Parent = ServerStorage
	end
	return true
end

-- Hides or shows a piece without losing how see-through it is meant to be.
function Guns.hide(p: BasePart, hidden: boolean)
	local rest = p:GetAttribute("Rest")
	if not rest then
		rest = p.Transparency
		p:SetAttribute("Rest", rest)
	end
	p.Transparency = if hidden then 1 else rest
end

-- The sleeve bands take the player's colour.
function Guns.paintTeam(model: Model, color: Color3)
	for _, d in model:GetChildren() do
		if d:GetAttribute("Mat") == RIG.team then
			(d :: BasePart).Color = color
		end
	end
end

-- Paints a gun and its sleeves in the given colours, by material (Cosmetics.luau). Every other piece goes back to its
-- standard look, except the team bands. Block guns have no materials and stay as they are.
function Guns.wear(model: Model, skin, trim)
	for _, d in model:GetChildren() do
		local mat = d:GetAttribute("Mat")
		if mat and mat ~= RIG.team then
			Guns.coat(d :: BasePart, (skin and skin[mat]) or (trim and trim[mat]) or RIG.paints[mat])
		end
	end
end

-- A copy without the first-person hands, for a gun carried by a character or lying on a pad.
function Guns.withoutHands(model: Model): Model
	local copy = model:Clone()
	for _, d in copy:GetChildren() do
		local piece = d:GetAttribute("Piece")
		if piece == "HandR" or piece == "HandL" then
			d:Destroy()
		end
	end
	return copy
end

return Guns
