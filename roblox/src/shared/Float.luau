-- Rooms where everything falls slower (Spindle's atrium), as in the browser game (gravityScale in src/world.js). A map with
-- `float` in its data gets an unseen part, ShocklineMap.Float, that fills the room; its Weight attribute is the share of normal
-- gravity in there. workspace.Gravity is one number for the whole map, so whoever moves a body holds it up by the rest: players on
-- their own machines (client Movement.luau), the server its bots, and each client the fallen bodies it draws.
-- Low Orbit (shared/Party.luau) lightens everything; in the room the lower of the two counts, not both.
local Party = require(script.Parent.Party)
local T = require(script.Parent.Tuning)
local S = T.S

local Float = {}

local LOW = 0.2 * S -- feet a little below its floor still count

function Float.build(map, root: Instance)
	local data = map.float
	if not data then
		return
	end
	local lo = Vector3.new(data.min[1], data.min[2], data.min[3]) * S - Vector3.new(0, LOW, 0)
	local hi = Vector3.new(data.max[1], data.max[2], data.max[3]) * S
	local p = Instance.new("Part")
	p.Name = "Float"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Transparency = 1
	p.Size = hi - lo
	p.Position = (lo + hi) / 2
	p:SetAttribute("Weight", data.weight)
	p.Parent = root
end

-- How heavy things are at a place, 1 for normal. For someone's own place, that is where their feet are.
-- `room`: how far outside the walls still counts.
function Float.weight(at: Vector3, room: number?): number
	local all = Party.weight()
	local root = workspace:FindFirstChild("ShocklineMap")
	local p = root and root:FindFirstChild("Float") :: BasePart?
	if not p then
		return all
	end
	local off, half, more = at - p.Position, p.Size / 2, room or 0
	if math.abs(off.X) < half.X + more and math.abs(off.Y) < half.Y + more and math.abs(off.Z) < half.Z + more then
		return math.min(all, p:GetAttribute("Weight") or 1)
	end
	return all
end

-- Jump pads throw slower where things are light, so they land you in the same places.
function Float.padScale(at: Vector3): number
	return math.sqrt(Float.weight(at))
end

-- Before every physics step: holds up someone who is in the air in such a room.
function Float.lift(hum: Humanoid, hrp: BasePart, dt: number)
	local state = hum:GetState()
	if state ~= Enum.HumanoidStateType.Freefall and state ~= Enum.HumanoidStateType.Jumping then
		return
	end
	local spare = Party.weight() - Float.weight(hrp.Position - Vector3.new(0, hum.HipHeight + hrp.Size.Y / 2, 0))
	if spare > 0 then
		hrp.AssemblyLinearVelocity += Vector3.new(0, spare * T.gravity * dt, 0)
	end
end

-- Holds up a loose piece that starts to fall in such a room, for as long as it exists. Parent the piece first.
function Float.hold(piece: BasePart)
	local spare = Party.weight() - Float.weight(piece.Position)
	if spare <= 0 then
		return
	end
	local middle = Instance.new("Attachment")
	middle.Parent = piece
	local up = Instance.new("VectorForce")
	up.Attachment0 = middle
	up.ApplyAtCenterOfMass = true
	up.RelativeTo = Enum.ActuatorRelativeTo.World
	up.Force = Vector3.new(0, piece:GetMass() * spare * T.gravity, 0)
	up.Parent = piece
end

return Float
