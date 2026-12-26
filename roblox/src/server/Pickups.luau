-- Things to pick up on the map. Health packs for now: the only way to get health back.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shockline")
local T = require(Shared.Tuning)
local Units = require(script.Parent.Units)
local World = require(script.Parent.World)
local S = T.S

local Pickups = {}

local packs = {}

-- Puts a health pack on every Health marker. The old map took its packs with it.
local function place()
	packs = {}
	for _, m in World.root.Markers:GetChildren() do
		if m:GetAttribute("Kind") == "Pickup" and m:GetAttribute("Sub") == "Health" then
			local pack = Instance.new("Part")
			pack.Name = "HealthPack"
			pack.Shape = Enum.PartType.Cylinder
			pack.Size = Vector3.new(0.3, 1.2, 1.2) * S
			pack.CFrame = CFrame.new(m.Position + Vector3.new(0, 0.35 * S, 0)) * CFrame.Angles(0, 0, math.rad(90))
			pack.Anchored = true
			pack.CanCollide = false
			pack.CanQuery = false
			pack.Material = Enum.Material.Neon
			pack.Color = Color3.fromRGB(120, 255, 160)
			pack.Parent = World.root
			table.insert(packs, { part = pack, ready = 0 })
		end
	end
	workspace:SetAttribute("HealthPacks", #packs)
end

function Pickups.start()
	World.onLoad(place)
end

-- Every pack back in place, for a new match.
function Pickups.reset()
	for _, pk in packs do
		pk.ready = 0
	end
end

-- Every frame: hurt units standing on a ready pack take it, and used packs fade until they are back.
function Pickups.step(now: number)
	for u, st in Units.state do
		if st.alive and st.health < T.maxHealth then
			local c = u.Character
			for _, pk in packs do
				if now >= pk.ready and c and (c:GetPivot().Position - pk.part.Position).Magnitude < T.pickupReach + 2 then
					st.health = T.maxHealth
					pk.ready = now + T.healthPackRespawn
					Units.setVitals(u)
					break
				end
			end
		end
	end
	for _, pk in packs do
		pk.part.Transparency = if now >= pk.ready then 0 else 0.85
	end
end

return Pickups
