-- Big heads and big hands (Funhouse): grows the helmet and the gloves from the neck and the wrists. Works on the armor over
-- an avatar and on the Mk2 robot. Only looks: the hitbox grows by itself (Hitbox.attach).
local BigParts = {}

local MITT = 1.9 -- studs. No side of a glove grows past this: an avatar's hands can be long, and would end up as barrels

-- The joint a piece grows from, on the body part that wears it.
local function pivotOn(body: BasePart): Vector3
	local head = body.Name == "Head"
	local joint = body:FindFirstChild(if head then "NeckRigAttachment" else string.gsub(body.Name, "Hand", "WristRigAttachment"))
	if joint and joint:IsA("Attachment") then
		return joint.CFrame.Position
	end
	return Vector3.new(0, if head then -body.Size.Y / 2 else body.Size.Y / 2, 0)
end

local function box(turn: CFrame, size: Vector3): Vector3
	local x, y, z = turn.XVector * size.X, turn.YVector * size.Y, turn.ZVector * size.Z
	return Vector3.new(math.abs(x.X) + math.abs(y.X) + math.abs(z.X), math.abs(x.Y) + math.abs(y.Y) + math.abs(z.Y), math.abs(x.Z) + math.abs(y.Z) + math.abs(z.Z))
end

local function grow(piece: BasePart, weld: any, by: number, limit: number)
	local body = weld.Part0 :: BasePart
	local at: CFrame = if weld:IsA("Weld") then weld.C0 else body.CFrame:ToObjectSpace(piece.CFrame)
	local pivot = pivotOn(body)
	local was = piece.Size
	local size = Vector3.new(
		math.max(was.X, math.min(was.X * by, limit)),
		math.max(was.Y, math.min(was.Y * by, limit)),
		math.max(was.Z, math.min(was.Z * by, limit))
	)
	at = at.Rotation + pivot + (at.Position - pivot) * (box(at, size) / box(at, was))
	weld:Destroy()
	piece.Size = size
	piece.CFrame = body.CFrame * at
	local w = Instance.new("Weld")
	w.Part0, w.Part1 = body, piece
	w.C0 = at
	w.Parent = piece
end

-- Once for each new character, after it is dressed.
function BigParts.scale(char: Model, head: number, hands: number)
	for _, name in { "Armor", "Skin" } do
		local folder = char:FindFirstChild(name)
		if folder and head ~= 1 then
			folder:SetAttribute("HeadScale", head) -- for a hat that is put on later (Hats.luau)
		end
		for _, d in if folder and (head ~= 1 or hands ~= 1) then folder:GetChildren() else {} do
			local weld = d:FindFirstChildWhichIsA("Weld") or d:FindFirstChildWhichIsA("WeldConstraint")
			local on = weld and (weld :: any).Part0
			if on then
				local by = if on.Name == "Head" then head elseif on.Name == "LeftHand" or on.Name == "RightHand" then hands else 1
				if by ~= 1 then
					grow(d :: BasePart, weld, by, if on.Name == "Head" then math.huge else MITT)
				end
			end
		end
	end
end

return BigParts
