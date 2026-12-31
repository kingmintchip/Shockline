-- Small movement in the lobby (server LobbyRooms): the TVs and arcade cabinets change picture and lava lamps bubble.
-- Only you see it, and it rests while you are in a match.
local LobbyLife = {}

local PICTURES = { Color3.fromHex("6fe3ff"), Color3.fromHex("ffb04a"), Color3.fromHex("a6ff7a"), Color3.fromHex("ff7ab0"), Color3.fromHex("8a7aff") }
local PICTURE_TIME = 1.6 -- seconds each
local RISE = 0.3 -- studs that the lava goes up and down

local rest: { [BasePart]: CFrame } = {} -- where each blob of lava belongs
local shown = -1

-- Every frame. `on`: you are in the lobby.
function LobbyLife.step(now: number, on: boolean)
	local room = on and workspace:FindFirstChild("ShocklineLobby")
	local alive = room and room:FindFirstChild("Alive")
	if not alive then
		if next(rest) then
			table.clear(rest) -- with streaming on, the parts can be gone when you come back
		end
		return
	end
	local picture = math.floor(now / PICTURE_TIME)
	for i, p in alive:GetChildren() do
		if not p:IsA("BasePart") then
			continue
		end
		if p.Name == "Lava" then
			local home = rest[p] or p:GetAttribute("Home") or p.CFrame
			if not rest[p] then
				rest[p] = home
				p:SetAttribute("Home", home) -- it may be caught mid-way next time
			end
			p.CFrame = home + Vector3.new(0, math.sin(now * 0.9 + i * 2.1) * RISE, 0)
		elseif picture ~= shown then
			p.Color = PICTURES[(picture + i * 3) % #PICTURES + 1]
		end
	end
	shown = picture
end

return LobbyLife
