-- Gives every piece of the imported maps a plain texture, unless it glows. Paste it into Studio's command bar in Edit mode
-- after importing a map, then save. Why: "Plain grey pieces" in roblox/README.md. Game scripts aren't allowed to do this.
for _, model in workspace:GetChildren() do
	if string.sub(model.Name, -7) == "_visual" then
		local n = 0
		for _, surface in model:GetDescendants() do
			if surface:IsA("SurfaceAppearance") and not surface.EmissiveMaskContent.Uri then
				local piece = surface.Parent
				piece.TextureID = surface.ColorMap
				piece.Color = Color3.new(1, 1, 1)
				surface:Destroy()
				n += 1
			end
		end
		print(model.Name, n, "pieces made plain")
	end
end
