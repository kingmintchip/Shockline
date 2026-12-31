"""Check a Roblox map without Studio: python3 tools/roblox/check_map.py starlite [path to lune]

Runs the real MapBuilder.luau in lune (https://github.com/lune-org/lune) on the generated map data and checks:
  * import   what File > Import 3D does to the look (1 m = 1 stud, any quarter turn, colours lost) is undone
  * spawns   every spawn stands on the floor with room for a body
  * traps    nowhere a player can get into from a spawn is a place they can't get out of
  * grates   the same with either set of shop grates down, on a map that has them
  * pads     every jump pad throws you onto something higher, without hitting your head on the way (a lift in the open may just throw you)
  * look     scenery at body height that you would walk straight through (a warning, not a failure)
  * budget   pieces, triangles and textures, against what a phone can draw
Bodies are tried at two sizes: 0.28 m (a Roblox character's root part, which fits through gaps the browser game's 0.4 m
body can't) and 0.4 m. Jumps across gaps count only if the map lists them as hops, so a "trap" may have a way out by
jumping a gap: look before fixing. Exits 1 if anything but a warning turns up. Needs numpy.
"""
import json, math, os, struct, subprocess, sys, tempfile
from collections import deque
from concurrent.futures import ProcessPoolExecutor

import numpy as np

from export_map import ROOT, read_glb, tris

CELL = 0.1           # metres between the points a body is tried at
BODY = 1.6           # metres of headroom a standing character needs
JUMP = 1.85          # metres a jump gains (apex is 1.93)
GRAVITY, PAD_UP, PAD_DRIFT, PAD_RISE, PAD_RADIUS = 15.0, 11.2, 3.6, 3.0, 1.2   # Tuning.luau, in metres
MAX_PIECES, MAX_TRIS, MAX_TEXTURES = 150, 60000, 40    # GUESS: well inside what a mid-range phone draws

LUAU = r'''
local roblox, fs, serde = require("@lune/roblox"), require("@lune/fs"), require("@lune/serde")
local luau, process = require("@lune/luau"), require("@lune/process")
local root, name = process.args[1], process.args[2]
local pieces = serde.decode("json", fs.readFile(process.args[3]))
local Vector3, CFrame, Instance = roblox.Vector3, roblox.CFrame, roblox.Instance
local S = 1 / 0.28

-- The few Model methods MapBuilder needs and lune leaves out. Boxes are measured along the model's pivot, as in Roblox.
local pivots, scales = {}, {}
local function parts(m)
	local out = {}
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then table.insert(out, d) end
	end
	return out
end
local function key(m) return m:GetAttribute("Key") end
-- lune doesn't tie Position to CFrame, so set both.
local function place(p, cf)
	p.CFrame, p.Position = cf, cf.Position
end
roblox.implementMethod("Model", "GetPivot", function(m) return pivots[key(m)] end)
roblox.implementMethod("Model", "PivotTo", function(m, cf)
	local move = cf * pivots[key(m)]:Inverse()
	for _, p in parts(m) do place(p, move * p.CFrame) end
	pivots[key(m)] = cf
end)
roblox.implementMethod("Model", "GetScale", function(m) return scales[key(m)] end)
roblox.implementMethod("Model", "ScaleTo", function(m, s)
	local f, pivot = s / scales[key(m)], pivots[key(m)]
	for _, p in parts(m) do
		local rel = pivot:Inverse() * p.CFrame
		p.Size = p.Size * f
		place(p, pivot * (rel - rel.Position + rel.Position * f))
	end
	scales[key(m)] = s
end)
roblox.implementMethod("Model", "GetBoundingBox", function(m)
	local rot = pivots[key(m)] - pivots[key(m)].Position
	local lo, hi = Vector3.new(1, 1, 1) * math.huge, Vector3.new(1, 1, 1) * -math.huge
	for _, p in parts(m) do
		local cf = rot:Inverse() * p.CFrame
		for i = 0, 7 do
			local c = cf * (p.Size * 0.5 * Vector3.new(if i % 2 == 0 then 1 else -1, if i // 2 % 2 == 0 then 1 else -1, if i // 4 == 0 then 1 else -1))
			lo, hi = lo:Min(c), hi:Max(c)
		end
	end
	return rot * CFrame.new((lo + hi) * 0.5), hi - lo
end)
roblox.implementMethod("Lighting", "GetSunDirection", function() return Vector3.new(-0.8, 0.6, 0) end)
roblox.implementMethod("Workspace", "GetServerTimeNow", function() return 0 end)
roblox.implementMethod("Instance", "WaitForChild", function(i, name) return i:FindFirstChild(name) end)
-- Good enough for what the shared modules use it for: straight down onto the collision parts (a wedge counts as its box).
roblox.implementMethod("Workspace", "Raycast", function(ws, from, dir)
	local best
	for _, p in ws:FindFirstChild("ShocklineMap", true):FindFirstChild("Collision"):GetChildren() do
		local at, half = p.CFrame.Position, (p.CFrame - p.CFrame.Position):VectorToWorldSpace(p.Size * 0.5)
		local top = at.Y + math.abs(half.Y)
		if math.abs(from.X - at.X) <= math.abs(half.X) and math.abs(from.Z - at.Z) <= math.abs(half.Z)
			and top <= from.Y and top >= from.Y + dir.Y and (not best or top > best) then
			best = top
		end
	end
	return best and { Position = Vector3.new(from.X, best, from.Z) }
end)

-- lune 0.10.4's CFrame.lookAt faces the wrong way along Z, which would turn those ramps round. The builder only looks level.
local LevelCFrame = setmetatable({ lookAt = function(from, to)
	return CFrame.new(from) * CFrame.Angles(0, math.atan2(from.X - to.X, from.Z - to.Z), 0)
end }, { __index = CFrame })

local function luauFile(path, env)
	return luau.load(fs.readFile(path), { debugName = path, environment = env or {} })()
end
local MAP
for _, f in fs.readDir(root .. "/roblox/src/shared/Maps") do
	local m = luauFile(root .. "/roblox/src/shared/Maps/" .. f)
	if m.name == name then MAP = m end
end
assert(MAP, "no map called " .. name)

local function build(quarter)
	local game = Instance.new("DataModel")
	local workspace = game:GetService("Workspace")
	local env = {
		game = game, workspace = workspace, warn = function(m) error(m) end,
		Vector3 = setmetatable({ zero = Vector3.new(), one = Vector3.new(1, 1, 1), xAxis = Vector3.new(1, 0, 0),
			yAxis = Vector3.new(0, 1, 0), zAxis = Vector3.new(0, 0, 1) }, { __index = Vector3 }),
		CFrame = LevelCFrame, Instance = Instance, Enum = roblox.Enum, Color3 = roblox.Color3,
		UDim = roblox.UDim, UDim2 = roblox.UDim2, ColorSequence = roblox.ColorSequence, ColorSequenceKeypoint = roblox.ColorSequenceKeypoint,
		NumberSequence = roblox.NumberSequence, NumberSequenceKeypoint = roblox.NumberSequenceKeypoint,
		RaycastParams = { new = function() return {} end }, task = { spawn = function() end },
	}
	-- MapBuilder's neighbours in shared/ load the same way it does
	local loaded = {}
	env.script = { Parent = setmetatable({}, { __index = function(_, k) return k end }) }
	env.require = function(k)
		if not loaded[k] then loaded[k] = luauFile(root .. "/roblox/src/shared/" .. k .. ".luau", env) end
		return loaded[k]
	end
	local model = Instance.new("Model")
	model.Name = name .. "_visual"
	model:SetAttribute("Key", quarter)
	model.Parent = workspace
	pivots[quarter], scales[quarter] = CFrame.new(12, 5, -30) * CFrame.Angles(0, quarter * math.pi / 2, 0), 1
	for _, p in pieces do
		local part = Instance.new("MeshPart")
		part.Name = p.name
		part.Size = Vector3.new(p.size[1], p.size[2], p.size[3])
		place(part, pivots[quarter] * CFrame.new(p.center[1], p.center[2], p.center[3]))
		part.Parent = model
	end
	env.require("MapBuilder").build(MAP)

	local worst = 0
	for i, p in parts(model) do
		local want = pieces[i]
		assert(p.Name == want.name)
		worst = math.max(worst, (p.Position * (1 / S) - Vector3.new(want.center[1], want.center[2], want.center[3])).Magnitude)
		assert(p.CanCollide == false and p.Anchored, p.Name .. " is not set up as scenery")
		local paint = MAP.paints[p.Name]
		assert(want.textured or paint, p.Name .. " has no texture and no paint")
		if paint then
			local c = p.Color
			local off = math.abs(c.R * 255 - paint.color[1]) + math.abs(c.G * 255 - paint.color[2]) + math.abs(c.B * 255 - paint.color[3])
			assert(off < 3, p.Name .. " has the wrong colour")
		end
	end
	return workspace, worst
end

local out = { errors = {}, cols = {} }
local ws
for quarter = 0, 3 do
	local worst
	ws, worst = build(quarter)
	table.insert(out.errors, worst)
end
for _, p in ws:FindFirstChild("ShocklineMap"):FindFirstChild("Collision"):GetChildren() do
	if p:IsA("BasePart") and p.Name ~= "Fence" then -- a folder holds what moves (Lumen's planets), which is never in the way for long
		local half = (p.CFrame - p.CFrame.Position):VectorToWorldSpace(p.Size * 0.5)
		local low = p.CFrame.LookVector -- a wedge slopes down toward its front
		local at = p.CFrame.Position * (1 / S)
		half = Vector3.new(math.abs(half.X), math.abs(half.Y), math.abs(half.Z)) * (1 / S)
		table.insert(out.cols, { wedge = p:IsA("WedgePart"), rail = p.Name == "Rail", low = { low.X, low.Z },
			min = { at.X - half.X, at.Y - half.Y, at.Z - half.Z }, max = { at.X + half.X, at.Y + half.Y, at.Z + half.Z } })
	end
end
out.markers, out.size, out.hops, out.float = MAP.markers, MAP.size, MAP.hops or {}, MAP.float
out.shutters = MAP.shutters and MAP.shutters.list or {}
print("RESULT" .. serde.encode("json", out))
'''


def load_look(name):
    """The pieces Studio makes from <map>_visual.glb, and every triangle as three points (metres)."""
    j, b = read_glb(os.path.join(ROOT, "roblox/assets", f"{name}_visual.glb"))

    def arr(i):
        a = j["accessors"][i]
        v = j["bufferViews"][a["bufferView"]]
        kind = {5126: "<f4", 5125: "<u4", 5123: "<u2", 5121: "u1"}[a["componentType"]]
        n = {"VEC3": 3, "SCALAR": 1}[a["type"]]
        return np.frombuffer(b, kind, a["count"] * n, v.get("byteOffset", 0) + a.get("byteOffset", 0)).reshape(-1, n)

    pieces, tri = [], []
    for m in j["meshes"]:
        for k, p in enumerate(m["primitives"]):
            a = j["accessors"][p["attributes"]["POSITION"]]
            mat = j["materials"][p["material"]] if "material" in p else {}
            pieces.append({"name": m["name"] + (str(k + 1) if k else ""),
                           "center": [(x + y) / 2 for x, y in zip(a["min"], a["max"])],
                           "size": [max(y - x, 0.05) for x, y in zip(a["min"], a["max"])],
                           "textured": "baseColorTexture" in mat.get("pbrMetallicRoughness", {})})
            pos = arr(p["attributes"]["POSITION"])
            idx = arr(p["indices"])[:, 0] if "indices" in p else np.arange(len(pos))
            tri.append((m["name"], pos[idx].reshape(-1, 3, 3)))
    used = {mat["pbrMetallicRoughness"][k]["index"] for mat in j["materials"] for k in ("baseColorTexture",)
            if k in mat.get("pbrMetallicRoughness", {})} | {mat["normalTexture"]["index"] for mat in j["materials"] if "normalTexture" in mat}
    return pieces, tri, sum(tris(j, m) for m in j["meshes"]), len(used)


class Space:
    """Where a body of radius r can stand: for each grid point, the free gaps (floor, ceiling) tall enough for it."""

    def __init__(self, cols, size, r, light=None):
        self.light = light  # the room with light gravity, if any
        self.nx, self.nz = int(round(size[0] / CELL)) + 1, int(round(size[1] / CELL)) + 1
        self.x0, self.z0 = -size[0] / 2, -size[1] / 2
        solid = [[[] for _ in range(self.nz)] for _ in range(self.nx)]
        for c in cols:
            (ax, ay, az), (bx, by, bz) = c["min"], c["max"]
            for i in range(max(0, math.ceil((ax - r - self.x0) / CELL + 1e-6)), min(self.nx - 1, math.floor((bx + r - self.x0) / CELL - 1e-6)) + 1):
                for k in range(max(0, math.ceil((az - r - self.z0) / CELL + 1e-6)), min(self.nz - 1, math.floor((bz + r - self.z0) / CELL - 1e-6)) + 1):
                    top = by
                    if c["wedge"]:
                        if abs(c["low"][0]) > 0.5:
                            f = (min(max(self.x0 + i * CELL, ax), bx) - ax) / (bx - ax)
                            f = f if c["low"][0] < 0 else 1 - f
                        else:
                            f = (min(max(self.z0 + k * CELL, az), bz) - az) / (bz - az)
                            f = f if c["low"][1] < 0 else 1 - f
                        top = ay + (by - ay) * f
                    solid[i][k].append((ay, top))
        self.gaps = {}
        for i in range(self.nx):
            # the fence keeps a body's edge inside the map
            if not r <= i * CELL <= size[0] - r:
                continue
            for k in range(self.nz):
                if not r <= k * CELL <= size[1] - r:
                    continue
                gaps, floor = [], None
                for lo, hi in sorted(solid[i][k]):
                    if floor is not None and lo - floor >= BODY:
                        gaps.append((floor, lo))
                    floor = hi if floor is None else max(floor, hi)
                if floor is not None:
                    gaps.append((floor, 99.0))
                self.gaps[i, k] = gaps

    def cell(self, x, z):
        return round((x - self.x0) / CELL), round((z - self.z0) / CELL)

    def at(self, x, y, z, slack=0.05):
        """The gap a body with its feet at (x, y, z) is in, as a node, or None if it is inside something."""
        c = self.cell(x, z)
        for n, (floor, ceil) in enumerate(self.gaps.get(c, [])):
            if floor - slack <= y and y + BODY <= ceil + slack:
                return (*c, n)
        return None

    def weight(self, x, y, z):
        """The share of normal gravity for feet at (x, y, z)."""
        f = self.light
        inside = f and f["min"][0] < x < f["max"][0] and f["min"][1] - 0.2 < y < f["max"][1] and f["min"][2] < z < f["max"][2]
        return f["weight"] if inside else 1.0

    def moves(self, node):
        i, k, n = node
        floor, ceil = self.gaps[i, k][n]
        jump = JUMP / self.weight(self.x0 + i * CELL, floor, self.z0 + k * CELL)
        for c in ((i + 1, k), (i - 1, k), (i, k + 1), (i, k - 1)):
            for m, (f2, c2) in enumerate(self.gaps.get(c, [])):
                if f2 - floor <= jump and min(ceil, c2) - max(floor, f2) >= BODY:
                    yield (*c, m)

    def where(self, node):
        i, k, n = node
        return (round(self.x0 + i * CELL, 1), round(self.gaps[i, k][n][0], 2), round(self.z0 + k * CELL, 1))


def ride(space, pad, x, z):
    """Fly a body off a pad from (x, z). Returns where it lands (a node) and whether something stopped it on the way."""
    y, vy, vx, vz, dt = pad["pos"][1] + 0.05, PAD_UP, 0.0, 0.0, 1 / 120
    rise, pushed, bumped = pad.get("rise") or PAD_RISE, False, False
    if pad.get("rise"):
        vy = math.sqrt(2 * GRAVITY * (rise + 1.2))
    elif pad["kind"] == "Lift":
        vy = 12.2
    slower = math.sqrt(space.weight(*pad["pos"]))  # as in Pads.luau, where gravity is light
    vy, drift = vy * slower, PAD_DRIFT * slower
    for _ in range(1200):
        vy -= GRAVITY * space.weight(x, y, z) * dt
        if not pushed and pad.get("push") and pad.get("rise") and vy > 0:
            # a pad with a rise holds you over its middle on the way up (Pads.rider)
            cx, cz = x + (pad["pos"][0] - x) * 8 * dt, z + (pad["pos"][2] - z) * 8 * dt
            if space.at(cx, y, cz):
                x, z = cx, cz
        if not pushed and pad.get("push") and y > pad["pos"][1] + rise:
            vx, vz, pushed = pad["push"][0] * drift, pad["push"][1] * drift, True
        if space.at(x + vx * dt, y, z + vz * dt):
            x, z = x + vx * dt, z + vz * dt
        elif vx or vz:
            vx = vz = 0.0
        here = space.at(x, y, z)
        if here is None:
            return None, True
        floor, ceil = space.gaps[here[:2]][here[2]]
        y += vy * dt
        if y + BODY > ceil:
            y, vy, bumped = ceil - BODY, min(vy, 0), True
        if y <= floor and vy < 0:
            return here, bumped
    return None, True


def flood(starts, edges):
    seen, todo = set(starts), deque(starts)
    while todo:
        for m in edges(todo.popleft()):
            if m not in seen:
                seen.add(m)
                todo.append(m)
    return seen


def clusters(nodes, space):
    left, out = set(nodes), []
    while left:
        i, k, _ = left.pop()
        group, todo = [(i, k, _)], [(i, k, _)]
        while todo:
            i, k, _ = todo.pop()
            for near in [n for n in left if abs(n[0] - i) <= 1 and abs(n[1] - k) <= 1]:
                left.discard(near); group.append(near); todo.append(near)
        out.append(group)
    return sorted(out, key=len, reverse=True)


def check_body(level, r):
    problems, notes = [], []
    space = Space(level["cols"], level["size"], r, level.get("float"))
    starts = []
    for m in level["markers"]:
        if m["kind"] == "Spawn":
            n = space.at(*m["pos"])
            if n is None or abs(space.where(n)[1] - m["pos"][1]) > 0.1:
                problems.append(f"spawn {m['sub']} at {m['pos']} has no room or no floor")
            else:
                starts.append(n)
    boost = {}
    for m in level["markers"]:
        if m["kind"] not in ("JumpPad", "Lift"):
            continue
        x, y, z = m["pos"]
        end, bumped = ride(space, m, x, z)
        if m["kind"] == "Lift" and not m.get("push") and end and not bumped and abs(space.where(end)[1] - y) < 0.1:
            notes.append(f"Lift at {m['pos']} has nothing over it: a high leap, to steer yourself")
            continue
        if end is None or space.where(end)[1] < y + 1:
            problems.append(f"{m['kind']} at {m['pos']} doesn't lift you onto anything (lands {end and space.where(end)})")
        elif bumped:
            problems.append(f"{m['kind']} at {m['pos']} bumps your head")
        # Players trigger a pad at its edge, walking in from any side.
        misses = 0
        for a in range(16):
            ex, ez = x + math.cos(a * math.pi / 8) * PAD_RADIUS * 0.95, z + math.sin(a * math.pi / 8) * PAD_RADIUS * 0.95
            n = space.at(ex, y, ez)
            if n is None or abs(space.where(n)[1] - y) > 0.1:
                continue
            land, _ = ride(space, m, ex, ez)
            misses += land is None or space.where(land)[1] < y + 1
        if misses:
            notes.append(f"{m['kind']} at {m['pos']}: {misses} of 16 ways of stepping on fall short")
        if end:
            for i in range(-int(PAD_RADIUS / CELL), int(PAD_RADIUS / CELL) + 1):
                for k in range(-int(PAD_RADIUS / CELL), int(PAD_RADIUS / CELL) + 1):
                    if math.hypot(i, k) * CELL < PAD_RADIUS:
                        n = space.at(x + i * CELL, y, z + k * CELL)
                        if n and abs(space.where(n)[1] - y) < 0.1:
                            boost.setdefault(n, []).append(end)

    # gaps the map says can be jumped (this check doesn't work out jumps across gaps by itself)
    for h in level["hops"]:
        a, b = space.at(*h[:3]), space.at(*h[3:])
        if a is None or b is None:
            problems.append(f"hop {h} starts or ends inside something")
            continue
        boost.setdefault(a, []).append(b)
        boost.setdefault(b, []).append(a)

    edges = lambda n: list(space.moves(n)) + boost.get(n, [])
    reach = flood(starts, edges)
    back = {}
    for n in reach:
        for m in edges(n):
            back.setdefault(m, []).append(n)
    home = flood(starts[:1], lambda n: back.get(n, ()))
    for group in clusters(reach - home, space):
        problems.append(f"trap: {len(group) * CELL * CELL:.2f} m2 around {space.where(group[len(group) // 2])} that you can enter but not leave")
    for m in level["markers"]:
        if m["kind"] == "Pickup":
            n = space.at(*m["pos"])
            near = n in reach or any((*c, k) in reach for c in [space.cell(m["pos"][0] + dx, m["pos"][2] + dz) for dx in (-1, 0, 1) for dz in (-1, 0, 1)]
                                     for k, g in enumerate(space.gaps.get(c, [])) if abs(g[0] - m["pos"][1]) < 0.6)
            if not near:
                problems.append(f"pickup {m['sub']} at {m['pos']} can't be reached")
    tops = sorted({space.where(n)[1] for n in reach})
    return problems, notes, space, reach, f"{len(reach) * CELL * CELL:.0f} m2 to stand on, from {tops[0]} to {tops[-1]} m"


def check_size(level, tri, r):
    problems, notes, space, reach, summary = check_body(level, r)
    return r, problems, notes, summary, walk_through(level, tri, space, reach) if r == 0.28 else {}


def walk_through(level, tri, space, reach):
    """Scenery triangles in the space a standing body sweeps, but in no collision box."""
    boxes = [(np.array(c["min"]) - 0.12, np.array(c["max"]) + 0.12) for c in level["cols"]]
    hits = {}
    for name, t in tri:
        steps = [(a / 6, b / 6) for a in range(7) for b in range(7 - a)]
        pts = np.concatenate([t[:, 0] + (t[:, 1] - t[:, 0]) * a + (t[:, 2] - t[:, 0]) * b for a, b in steps])
        free = np.ones(len(pts), bool)
        for lo, hi in boxes:
            free &= ~np.all((pts >= lo) & (pts <= hi), axis=1)
        for x, y, z in np.unique(np.round(pts[free], 1), axis=0):
            c = space.cell(x, z)
            for n, (floor, _) in enumerate(space.gaps.get(c, [])):
                if (*c, n) in reach and floor + 0.45 < y < floor + 1.5:
                    hits.setdefault(name, []).append((float(x), float(y), float(z)))
    return hits


def main(name, lune):
    pieces, tri, total, textures = load_look(name)
    with tempfile.TemporaryDirectory() as d:
        script, data = os.path.join(d, "check.luau"), os.path.join(d, "pieces.json")
        open(script, "w").write(LUAU)
        json.dump(pieces, open(data, "w"))
        run = subprocess.run([lune, "run", script, ROOT, name, data], capture_output=True, text=True)
    line = next((l for l in run.stdout.splitlines() if l.startswith("RESULT")), None)
    if run.returncode or not line:
        sys.exit(f"MapBuilder failed:\n{run.stdout}\n{run.stderr}")
    level = json.loads(line[6:])

    bad = []
    worst = max(level["errors"])
    print(f"import: pieces land within {worst * 100:.1f} cm at every quarter turn")
    if worst > 0.02:
        bad.append(f"imported pieces end up as far as {worst:.2f} m from where they belong")
    print(f"budget: {len(pieces)} pieces, {total} triangles, {textures} textures, {len(level['cols'])} collision parts")
    for what, n, cap in (("pieces", len(pieces), MAX_PIECES), ("triangles", total, MAX_TRIS), ("textures", textures, MAX_TEXTURES)):
        if n > cap:
            bad.append(f"{n} {what}, over the budget of {cap}")
    with ProcessPoolExecutor(2) as pool:
        for job in [pool.submit(check_size, level, tri, r) for r in (0.28, 0.4)]:
            r, problems, notes, summary, through = job.result()
            print(f"body {r} m: {summary}")
            for n in notes:
                print("  note:", n)
            for mesh, at in through.items():
                print(f"  warning: you can walk through {mesh}, {len(at)} spots, such as {at[len(at) // 2]}")
            bad += [f"body {r} m: {p}" for p in problems]
        for k in sorted({g[5] for g in level["shutters"]}):
            down = [{"wedge": False, "rail": True, "low": [0, 0], "min": [x0, 0, z0], "max": [x1, h, z1]}
                    for x0, z0, x1, z1, h, s in level["shutters"] if s == k]
            problems, _, _, _, summary = check_body({**level, "cols": level["cols"] + down}, 0.4)
            print(f"grates of set {k} down: {summary}")
            bad += [f"with set {k} down: {p}" for p in problems]
    for b in bad:
        print("FAIL", b)
    print("ok" if not bad else f"{len(bad)} problem(s)")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else "confetti", sys.argv[2] if len(sys.argv) > 2 else "lune"))
