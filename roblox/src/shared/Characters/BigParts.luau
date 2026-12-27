-- Big heads and big hands (Funhouse): grows the helmet and the gloves from the neck and the wrists. Works on the armor over
-- an avatar and on the Mk2 robot. Only looks: the hitbox grows by itself (Hitbox.attach).
local BigParts = {}

-- The joint a piece grows from, on the body part that wears it.
local function pivotOn(body: BasePart): Vector3
	local head = body.Name == "Head"
	local joint = body:FindFirstChild(if head then "NeckRigAttachment" else string.gsub(body.Name, "Hand", "WristRigAttachment"))
	if joint and joint:IsA("Attachment") then
		return joint.CFrame.Position
	end
	return Vector3.new(0, if head then -body.Size.Y / 2 else body.Size.Y / 2, 0)
end

local function grow(piece: BasePart, weld: any, by: number)
	local body = weld.Part0 :: BasePart
	local at: CFrame = if weld:IsA("Weld") then weld.C0 else body.CFrame:ToObjectSpace(piece.CFrame)
	local pivot = pivotOn(body)
	at = at.Rotation + pivot + (at.Position - pivot) * by
	weld:Destroy()
	piece.Size *= by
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
		for _, d in if folder and (head ~= 1 or hands ~= 1) then folder:GetChildren() else {} do
			local weld = d:FindFirstChildWhichIsA("Weld") or d:FindFirstChildWhichIsA("WeldConstraint")
			local on = weld and (weld :: any).Part0
			if on then
				local by = if on.Name == "Head" then head elseif on.Name == "LeftHand" or on.Name == "RightHand" then hands else 1
				if by ~= 1 then
					grow(d :: BasePart, weld, by)
				end
			end
		end
	end
end

return BigParts
