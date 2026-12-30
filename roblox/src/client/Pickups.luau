-- What lies on the map, drawn on this client from the attributes the server keeps on each pickup (server Pickups.luau):
-- the gun or grenades floating over a pad, a ring on the floor, and while a pad is empty, a countdown over the ghost of
-- what comes next. Also the held button that swaps your gun for one at your feet.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Hitbox = require(Shared.Characters.Hitbox)
local Guns = require(Shared.Weapons.Guns)
local Remotes = Shared:WaitForChild("Remotes")
local Hud = require(script.Parent.Hud)
local Quality = require(script.Parent.Quality)
local Weapons = require(script.Parent.Weapons)
local UserInputService = game:GetService("UserInputService")
local S = T.S

local Pickups = {}

local HEALTH = Color3.fromRGB(120, 255, 160)
local GHOST = 0.8 -- how see-through the next item is while you wait for it
local FAR = 90 * S -- pads further off than this don't move
local FAR_SLOW = 30 * S -- the same on a device that struggles
local BEHIND = 2 * S -- nor do those this far behind you

type Shown = {
	part: BasePart, -- the server's marker
	kind: string,
	item: string?,
	ready: boolean?,
	model: Model?,
	parts: { BasePart }, -- of the model
	rests: { CFrame }, -- where each sits in it
	fresh: boolean?, -- not yet lifted off the floor
	at: Vector3?, -- where a dropped gun was last laid down
	ring: BasePart?,
	clock: TextLabel?,
}
local shown: { [Instance]: Shown } = {}
local offer: Shown? = nil -- the gun you could swap for right now
local held, heldFor, spent = false, 0, false -- the button; `spent` until it is let go after a swap

local function still(p: BasePart)
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
end

local function colorOf(s: Shown): Color3
	if s.kind == "health" then
		return HEALTH
	end
	return if s.kind == "grenade" then T.Projectiles[s.item :: string].color else T.Weapons[s.item :: string].tracer
end

local function healthModel(): Model
	local m = Instance.new("Model")
	for _, size in { Vector3.new(0.5, 0.17, 0.17), Vector3.new(0.17, 0.5, 0.17) } do
		local p = Instance.new("Part")
		p.Size = size * S
		p.Material = Enum.Material.Neon
		p.Color = HEALTH
		p.Parent = m
		m.PrimaryPart = p
	end
	return m
end

local function itemModel(s: Shown): Model
	if s.kind == "health" then
		return healthModel()
	end
	local models = ReplicatedStorage:FindFirstChild("ShocklineModels")
	local src = models and models:FindFirstChild(s.item :: string)
	if src then
		local m = Guns.withoutHands(src :: Model)
		m:ScaleTo(if s.kind == "grenade" then 2.6 else 1.25)
		return m
	end
	local m = Instance.new("Model")
	local p = Instance.new("Part")
	p.Size = (if s.kind == "grenade" then Vector3.one * 0.25 else Vector3.new(0.08, 0.14, 0.7)) * S
	p.Material = Enum.Material.Neon
	p.Color = colorOf(s)
	p.Parent = m
	m.PrimaryPart = p
	return m
end

local function refresh(s: Shown)
	local item, ready = s.part:GetAttribute("Item"), s.part:GetAttribute("Ready") == true
	if s.model and item == s.item and ready == s.ready then
		return
	end
	if not s.model or item ~= s.item then
		if s.model then
			s.model:Destroy()
		end
		s.item = item
		local m = itemModel(s)
		for _, d in m:GetDescendants() do
			if d:IsA("BasePart") then
				still(d)
				d:SetAttribute("Rest", d.Transparency)
			end
		end
		m:PivotTo(CFrame.new(s.part.Position))
		local pivot = m:GetPivot()
		s.parts, s.rests, s.at, s.fresh = {}, {}, nil, true
		for _, d in m:GetDescendants() do
			if d:IsA("BasePart") then
				table.insert(s.parts, d)
				table.insert(s.rests, pivot:ToObjectSpace(d.CFrame))
			end
		end
		m.Parent = workspace
		s.model = m
	end
	s.ready = ready
	local color = colorOf(s)
	for _, d in (s.model :: Model):GetDescendants() do
		if d:IsA("BasePart") then
			d.Transparency = if ready then d:GetAttribute("Rest") else math.max(d:GetAttribute("Rest"), GHOST)
		end
	end
	if s.ring then
		s.ring.Color = color
		s.ring.Transparency = if ready then 0.25 else 0.8
	end
	if s.clock then
		s.clock.TextColor3 = color
		s.clock.Text = ""
	end
end

local function add(part: Instance)
	if not part:IsA("BasePart") or shown[part] then
		return
	end
	local s: Shown = { part = part, kind = part:GetAttribute("Kind"), parts = {}, rests = {} }
	if not part:GetAttribute("Dropped") then
		local ring = Instance.new("Part")
		ring.Shape = Enum.PartType.Cylinder
		ring.Size = Vector3.new(0.03, 1.2, 1.2) * S
		ring.CFrame = CFrame.new(part.Position + Vector3.new(0, 0.02 * S, 0)) * CFrame.Angles(0, 0, math.pi / 2)
		ring.Material = Enum.Material.Neon
		still(ring)
		ring.Parent = workspace
		s.ring = ring
		local board = Instance.new("BillboardGui")
		board.Size = UDim2.fromScale(1.6 * S, 0.7 * S) -- scale is studs here, so it shrinks with distance
		board.StudsOffsetWorldSpace = Vector3.new(0, 1.25 * S, 0)
		board.MaxDistance = 60 * S
		board.LightInfluence = 0
		board.Adornee = part
		local text = Instance.new("TextLabel")
		text.Size = UDim2.fromScale(1, 1)
		text.BackgroundTransparency = 1
		text.Font = Enum.Font.GothamBold
		text.TextScaled = true
		text.TextStrokeTransparency = 0.4
		text.Text = ""
		text.Parent = board
		board.Parent = part
		s.clock = text
	end
	shown[part] = s
	refresh(s)
end

local function drop(part: Instance)
	local s = shown[part]
	if s then
		if s.model then
			s.model:Destroy()
		end
		if s.ring then
			s.ring:Destroy()
		end
		shown[part] = nil
	end
end

-- Shows what lies on `map`, in place of what lay on the last one.
local function watch(map: Instance)
	local folder = map:WaitForChild("Pickups", 30)
	if not folder or map.Parent ~= workspace then
		return
	end
	for part in table.clone(shown) do
		drop(part)
	end
	folder.ChildAdded:Connect(add)
	folder.ChildRemoved:Connect(drop)
	for _, part in folder:GetChildren() do
		add(part)
	end
end

function Pickups.start()
	workspace.ChildAdded:Connect(function(c: Instance)
		if c.Name == "ShocklineMap" then
			watch(c)
		end
	end)
	local map = workspace:FindFirstChild("ShocklineMap")
	if map then
		task.spawn(watch, map)
	end
	Hud.promptButton.InputBegan:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.Touch then
			Pickups.setHeld(true)
		end
	end)
	Hud.promptButton.InputEnded:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.Touch then
			Pickups.setHeld(false)
		end
	end)
end

-- The nearest pad with something ready on it: "health", "grenade" or "weapon". Guns you have, and dropped ones, don't count.
function Pickups.nearest(kind: string, to: Vector3): BasePart?
	local best, bestD = nil, math.huge
	for _, s in shown do
		if s.kind == kind and s.ready and s.ring and not (kind == "weapon" and Weapons.has(s.item :: string)) then
			local d = (s.part.Position - to).Magnitude
			if d < bestD then
				best, bestD = s.part, d
			end
		end
	end
	return best
end

function Pickups.offered(): boolean
	return offer ~= nil
end

function Pickups.setHeld(on: boolean)
	held, heldFor = on, 0
	if not on then
		spent = false
	end
end

-- The nearest gun in reach that you don't have.
local function findOffer(char: Model): Shown?
	local root = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root or not char:FindFirstChildOfClass("Humanoid") then
		return nil
	end
	local feet = root.Position - Vector3.new(0, Hitbox.rootHeight(char), 0)
	local best: Shown?, bestD = nil, T.pickupReach
	for _, s in if Weapons.isCore() then {} else shown do
		if s.kind == "weapon" and s.ready and not Weapons.has(s.item :: string) then
			local off = s.part.Position - feet
			local d = Vector2.new(off.X, off.Z).Magnitude
			if d <= bestD and off.Y <= 1.4 * S and off.Y >= -0.9 * S then
				best, bestD = s, d
			end
		end
	end
	return best
end

local function buttonName(): string
	local last = UserInputService:GetLastInputType()
	if last == Enum.UserInputType.Touch then
		return ""
	end
	return if string.find(last.Name, "Gamepad") then "X" else "E"
end

-- Every frame. `char` is your character while you are alive and in the match.
function Pickups.step(dt: number, now: number, char: Model?)
	local view = workspace.CurrentCamera.CFrame
	local eye, look = view.Position, view.LookVector
	local far = if Quality.level() < 1 then FAR_SLOW else FAR
	local moved, places = {}, {} -- everything that floats, moved in one go: far cheaper than model by model
	for _, s in shown do
		refresh(s)
		local at = s.part.Position
		local off = at - eye
		if not s.ring then
			if s.at ~= at then -- dropped: on its side, and it stays there
				s.at = at
				;(s.model :: Model):PivotTo(CFrame.new(at + Vector3.new(0, 0.1 * S, 0)) * CFrame.Angles(0, at.X, math.pi / 2))
			end
		elseif s.fresh or off.Magnitude < far and off:Dot(look) > -BEHIND then
			s.fresh = false
			local lift = 0.55 + math.sin(now * 2 + at.X) * 0.08
			local place = CFrame.new(at + Vector3.new(0, lift * S, 0)) * CFrame.Angles(0, now * 1.2, 0)
			for i, rest in s.rests do
				table.insert(moved, s.parts[i])
				table.insert(places, place * rest)
			end
		end
		local back = if s.clock and not s.ready and off.Magnitude < FAR then s.part:GetAttribute("ReadyAt") else nil
		if back then
			local text = tostring(math.max(1, math.ceil(back - workspace:GetServerTimeNow())))
			if (s.clock :: TextLabel).Text ~= text then
				(s.clock :: TextLabel).Text = text
			end
		end
	end

	if #moved > 0 then
		workspace:BulkMoveTo(moved, places, Enum.BulkMoveMode.FireCFrameChanged)
	end

	offer = if char then findOffer(char) else nil
	if not held or not offer or spent then
		heldFor = 0
	else
		heldFor += dt
		if heldFor >= T.swapHold then
			heldFor, spent = 0, true -- let go before swapping again, or you'd swap straight back
			Remotes.Take:FireServer(offer.part)
		end
	end
	Hud.swapPrompt(if offer and not spent then T.Weapons[offer.item :: string].name else nil, buttonName(), heldFor / T.swapHold)
end

return Pickups
