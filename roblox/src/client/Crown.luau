-- Draws the crown over whoever wears it (server Crown.luau): a small gold ring with points, floating over the head. Walls hide it
-- like the rest of them, and in first person you don't see your own.
local CollectionService = game:GetService("CollectionService")

local Crown = {}

local GOLD = Color3.fromRGB(255, 205, 60)
local OVER_HEAD = 1.9 -- studs from the middle of the head, clear of the tallest helmet
local POINTS = 6
local RADIUS = 0.62

local function piece(name: string, size: Vector3, at: CFrame, head: BasePart, parent: Instance)
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = GOLD
	p.Material = Enum.Material.Neon
	p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = false, false, false, false
	p.Massless = true
	p.CFrame = head.CFrame * at
	local weld = Instance.new("WeldConstraint")
	weld.Part0, weld.Part1 = head, p
	weld.Parent = p
	p.Parent = parent
end

local function draw(char: Model)
	local old = char:FindFirstChild("CrownLook")
	if old then
		old:Destroy()
	end
	local head = char:FindFirstChild("Head") :: BasePart?
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not char:GetAttribute("Crown") or not head or not hum or hum.Health <= 0 then
		return
	end
	local look = Instance.new("Model")
	look.Name = "CrownLook"
	local side = 2 * RADIUS * math.tan(math.pi / POINTS)
	for i = 1, POINTS do
		local out = CFrame.new(0, OVER_HEAD, 0) * CFrame.Angles(0, i * 2 * math.pi / POINTS, 0) * CFrame.new(0, 0, -RADIUS)
		piece("Band", Vector3.new(side, 0.24, 0.1), out, head, look)
		piece("Point", Vector3.new(0.2, 0.2, 0.1), out * CFrame.new(0, 0.2, 0) * CFrame.Angles(0, 0, math.pi / 4), head, look)
	end
	look.Parent = char
end

local function watch(char: Model)
	local hum = char:WaitForChild("Humanoid", 10) :: Humanoid?
	if not hum or not char:WaitForChild("Head", 10) then
		return
	end
	hum.Died:Connect(function()
		draw(char) -- takes it off
	end)
	char:GetAttributeChangedSignal("Crown"):Connect(function()
		draw(char)
	end)
	draw(char)
end

function Crown.start()
	CollectionService:GetInstanceAddedSignal("ShocklineUnit"):Connect(watch)
	for _, char in CollectionService:GetTagged("ShocklineUnit") do
		task.spawn(watch, char)
	end
end

return Crown
