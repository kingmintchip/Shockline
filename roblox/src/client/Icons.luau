-- The little pictures beside messages, and the colour that goes with each. Recap.luau and Progress.luau draw them.
local Icons = {}

Icons.GOLD = Color3.fromRGB(255, 205, 60)

local list: { [string]: { text: string, color: Color3 } } = {
	bolts = { text = "🔩", color = Icons.GOLD },
	xp = { text = "⭐", color = Color3.fromRGB(120, 240, 255) },
	crown = { text = "👑", color = Icons.GOLD },
	rival = { text = "⚔️", color = Color3.fromRGB(196, 150, 255) },
	challenge = { text = "🎯", color = Color3.fromRGB(120, 255, 160) },
	streak = { text = "🔥", color = Color3.fromRGB(255, 176, 96) },
	hat = { text = "🎩", color = Color3.fromRGB(245, 150, 205) },
	close = { text = "🥈", color = Color3.fromRGB(206, 214, 232) },
	new = { text = "🎁", color = Icons.GOLD },
	info = { text = "💬", color = Color3.fromRGB(170, 176, 200) },
}

function Icons.get(id: string?): { text: string, color: Color3 }
	return list[id or "info"] or list.info
end

return Icons
