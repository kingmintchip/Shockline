"""Map greyboxes generated from the plan SVGs in reference/ (Relay, Spindle, Cistern).

    blender -b -P blender/scripts/build_map.py -- relay
    blender -b -P blender/scripts/build_map.py -- spindle
    blender -b -P blender/scripts/build_map.py -- cistern      (add "norender" to skip renders)

Edit a plan SVG (or the MAPS table below) and re-run: the 3D blockout follows.
The play space is centred on the origin, north (top of the plan) is Blender +Y = Godot -Z.

Godot import notes
    meshes ending in "-col" get a static trimesh collider on import
    empties: Spawn_<Team>_NN (their -Z faces the map centre), Pickup_<Weapon>_NN, Lift_NN, JumpPad_NN,
             Zone_<Name> (an axis-aligned box: position = centre, scale = half extents in metres)
"""
import json
import math
import os
import re
import sys

import bpy
from mathutils import Matrix, Vector

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import shk_lib as L  # noqa: E402

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
NAME = next((a for a in ARGS if a in ("relay", "spindle", "cistern", "confetti", "halcyon", "starlite", "coralline")), "relay")

# heights in metres, from the plans' key. Every number here is a GUESS to tune in play.
BASE_H = {"pit": -2.0, "cover": 1.3, "catwalk": 2.75, "deck": 3.0, "tower": 3.0, "roof": 6.5,
          "wall": 9.0, "pillar": 4.5, "tall_crate": 2.2, "step": 1.0}
MAPS = {
    "relay": {"title": "Relay", "H": {}, "props": "canyon", "tall_crates": True, "kit": "relay"},
    # Docks are drawn as decks but no ramp reaches them, so they are a 1 m step (jumpable) instead of 3 m.
    "spindle": {"title": "Spindle", "H": {"deck": 1.0, "wall": 7.5}, "ceiling": 7.5, "kit": "spindle",
                "zones": {"pit": "LowGravity"}, "glass_over_pit": True},
    # Shallow coolant channel with flat bridges across it; the pump is a solid block (King of the Hill).
    "cistern": {"title": "Cistern", "H": {"pit": -1.2, "catwalk": 0.0}, "water": -0.6, "kit": "cistern",
                "zones": {"pit": "Water", "bunker": "Hill"}, "solid_bunker": 4.5},
    # Memphis fun-plex: 1.5 m sunken food court, 2 m ziggurats, 3 m balconies that ramps climb straight onto.
    "confetti": {"title": "Confetti", "H": {"pit": -1.5, "deck": 2.0, "catwalk": 3.0, "wall": 8.0, "pillar": 5.0},
                 "ramps_to_catwalks": True, "zones": {"pit": "Hill"}, "dress": "memphis"},
    # Y2K launch-night pavilion: 1.5 m sunken dome floor, 2 m display pods, 3 m base decks and S-catwalks that meet them.
    "halcyon": {"title": "Halcyon Expo", "H": {"pit": -1.5, "deck": 3.0, "catwalk": 3.0, "tower": 2.0, "wall": 9.0, "pillar": 4.5},
                "ramps_to_catwalks": True, "zones": {"pit": "Hill"}, "dress": "y2k"},
    # Googie motor court: 1.5 m lounge trench, 3 m motel decks, canopies and the rocket sign's star. Greybox only so far.
    # Jump pads go on the side of the star their plan mark is on, and pickups drawn on a canopy or the star sit on it.
    "starlite": {"title": "Starlite Motor Court", "H": {"pit": -1.5, "deck": 3.0, "catwalk": 3.0, "wall": 8.0, "pillar": 3.0},
                 "ramps_to_catwalks": True, "zones": {"pit": "Hill"}, "pad_side_by_mark": True, "catwalk_pickups": True},
    # Nouveau Organic undersea resort: a 1 m flooded pit (half speed, muffled sound), a 2.5 m tower top over it reached by
    # current tubes (jump pads) and spiral ramps, under a 7.5 m ceiling with a glass dome over the pit. Greybox only so far.
    "coralline": {"title": "Coralline", "H": {"pit": -1.0, "catwalk": 2.5, "wall": 7.5, "pillar": 4.0}, "ceiling": 7.5,
                  "glass_over_pit": True, "water": -0.2, "water_speed": 0.5, "underwater": True,
                  "ramps_to_catwalks": True, "zones": {"pit": "Water"}, "pad_side_by_mark": True, "catwalk_pickups": True},
}
CFG = MAPS[NAME]
H = dict(BASE_H, **CFG["H"])
SVG = os.path.join(ROOT, "reference", f"map-{NAME}.svg")

FILL = {"#3b3550": "ground", "#1d2a44": "pit", "#857aa0": "ramp", "#9b8fb8": "catwalk",
        "#d9cfb8": "deck", "#f2e6cc": "bunker", "#6c6488": "cover", "#160c24": "wall",
        "#e8642a": "trim_ember", "#2f7fd6": "trim_tide"}
PICKUPS = {"#ff4fd8": "Rail", "#ffb36b": "Scatter", "#3ff6ff": "Orb", "#c87a3a": "Marksman", "#7ff6ff": "Arc",
           "#ffd27a": "Carbine", "#ff3f5a": "Health", "#a0e060": "Grenades"}
POWER = ("Rail", "Scatter", "Orb")


# ------------------------------------------------------------------ plan parsing
class R:
    def __init__(self, kind, x0, y0, x1, y1):
        self.kind, self.x0, self.y0, self.x1, self.y1 = kind, x0, y0, x1, y1
        self.uphill = None

    def contains(self, x, y, pad=0.0):
        return self.x0 - pad <= x <= self.x1 + pad and self.y0 - pad <= y <= self.y1 + pad

    w = property(lambda s: s.x1 - s.x0)
    h = property(lambda s: s.y1 - s.y0)
    cx = property(lambda s: (s.x0 + s.x1) / 2)
    cy = property(lambda s: (s.y0 + s.y1) / 2)


def parse_plan():
    s = open(SVG, encoding="utf8").read()
    raw = []
    for a in re.finditer(r"<rect ([^>]*)/>", s):
        at = dict(re.findall(r'(\w[\w-]*)="([^"]*)"', a.group(1)))
        if "x" in at and at.get("fill") in FILL:
            raw.append((FILL[at["fill"]], *(float(at[k]) for k in ("x", "y", "width", "height"))))
    g = max((r for r in raw if r[0] == "ground"), key=lambda r: r[3] * r[4])
    lim = g[1] + g[3] + 1                                      # the legend lives to the right of the plan
    raw = [r for r in raw if r[1] < lim]
    bar = re.search(r'<line x1="([\d.]+)" y1="([\d.]+)" x2="([\d.]+)" y2="\2" stroke="#f2e6cc"', s)
    px = (float(bar.group(3)) - float(bar.group(1))) / 10.0   # the plan's 10 m scale bar
    ox, oy = g[1], g[2]
    mx = lambda v: (float(v) - ox) / px   # noqa: E731
    my = lambda v: (float(v) - oy) / px   # noqa: E731
    rects = [R(k, mx(x), my(y), mx(x + w), my(y + h)) for k, x, y, w, h in raw]
    arrows = []
    for a in re.finditer(r'<polyline points="([^"]*)"', s):
        p = [tuple(map(float, q.split(","))) for q in a.group(1).split()]
        if len(p) == 3:
            tip = Vector((mx(p[1][0]), my(p[1][1])))
            base = Vector(((mx(p[0][0]) + mx(p[2][0])) / 2, (my(p[0][1]) + my(p[2][1])) / 2))
            arrows.append((tip, tip - base))
    for r in rects:
        if r.kind == "ramp":
            for tip, d in arrows:
                if r.contains(tip.x, tip.y):
                    r.uphill = ((1 if d.x > 0 else -1), 0) if abs(d.x) > abs(d.y) else (0, (1 if d.y > 0 else -1))
                    break
    marks = []
    for a in re.finditer(r'<polygon points="[^"]*" fill="(#\w+)"[^>]*transform="rotate\(45 ([\d.]+) ([\d.]+)\)"', s):
        if a.group(1) in PICKUPS and float(a.group(2)) < lim:
            marks.append(("Pickup", PICKUPS[a.group(1)], mx(a.group(2)), my(a.group(3))))
    for a in re.finditer(r'<circle cx="([\d.]+)" cy="([\d.]+)" r="([\d.]+)" fill="(#\w+|none)"', s):
        cx, cy, fill = float(a.group(1)), float(a.group(2)), a.group(4)
        if cx > lim:
            continue
        if fill in PICKUPS:
            marks.append(("Pickup", PICKUPS[fill], mx(cx), my(cy)))
        elif fill == "none":
            marks.append(("Lift", "", mx(cx), my(cy)))
    for a in re.finditer(r'<path d="M([\d.]+),([\d.]+) L([\d.]+),([\d.]+) L([\d.]+),([\d.]+) Z" fill="(#\w+)"', s):
        xs = [float(a.group(i)) for i in (1, 3, 5)]
        ys = [float(a.group(i)) for i in (2, 4, 6)]
        team = {"#e8642a": "Ember", "#2f7fd6": "Tide"}.get(a.group(7))
        if team and xs[0] < lim:
            marks.append(("Spawn", team, mx(sum(xs) / 3), my(sum(ys) / 3)))
    return rects, marks, R("ground", 0, 0, g[3] / px, g[4] / px)


# ------------------------------------------------------------------ geometry
W = D = 0.0


def bl(mx, my, z=0.0):
    return Vector((mx - W / 2, -(my - D / 2), z))


def _slab(bm, x0, y0, x1, y1, b, tops):
    cs = [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
    lo = [bm.verts.new(bl(x, y, b)) for x, y in cs]
    hi = [bm.verts.new(bl(x, y, t)) for (x, y), t in zip(cs, tops)]
    bm.faces.new(lo[::-1]); bm.faces.new(hi)
    for i in range(4):
        j = (i + 1) % 4
        bm.faces.new((lo[i], lo[j], hi[j], hi[i]))


IDENT_INV = L.PROTO_TO_BL.inverted()

# ------------------------------------------------------------------ textures (art/textures, from make_textures.py)
TEX_DIR = os.path.join(ROOT, "textures")
# each map has its own retro-future theme; metres covered by one copy of each texture, as (u, v)
_tiles_json = os.path.join(TEX_DIR, "tiles.json")
_tiles = json.load(open(_tiles_json)) if os.path.exists(_tiles_json) else {"theme_of_map": {}, "tile": {}}
THEME = _tiles["theme_of_map"].get(NAME, "")
TILE = _tiles["tile"].get(THEME, {})
TEX_OF = {"M_Grey_Floor": "floor", "M_Grey_Pit": "pit", "M_Grey_Cover": "cover", "M_Grey_Wall": "wall",
          "M_Grey_Ramp": "ramp", "M_Grey_Catwalk": "catwalk", "M_Grey_Deck": "deck", "M_Grey_Bunker": "bunker",
          "M_Grey_Metal": "metal", "M_Grey_Ceiling": "ceiling"}


def texture(m, key):
    """Albedo + normal (+ emissive) maps on a Principled material. The glTF exporter embeds the JPEGs as they are."""
    alb = os.path.join(TEX_DIR, f"{THEME}_{key}_albedo.jpg")
    if not os.path.exists(alb):
        return m
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    ti = nt.nodes.new("ShaderNodeTexImage"); ti.image = bpy.data.images.load(alb, check_existing=True)
    nt.links.new(ti.outputs["Color"], b.inputs["Base Color"])
    b.inputs["Base Color"].default_value = (1, 1, 1, 1)
    tn = nt.nodes.new("ShaderNodeTexImage"); tn.image = bpy.data.images.load(alb.replace("_albedo", "_normal"), check_existing=True)
    tn.image.colorspace_settings.name = "Non-Color"
    nm = nt.nodes.new("ShaderNodeNormalMap"); nm.inputs["Strength"].default_value = 1.0
    nt.links.new(tn.outputs["Color"], nm.inputs["Color"]); nt.links.new(nm.outputs["Normal"], b.inputs["Normal"])
    em = alb.replace("_albedo", "_emissive")
    if os.path.exists(em):
        te = nt.nodes.new("ShaderNodeTexImage"); te.image = bpy.data.images.load(em, check_existing=True)
        nt.links.new(te.outputs["Color"], b.inputs["Emission Color"])
        b.inputs["Emission Strength"].default_value = 2.0
    return m


def box_uvs(ob):
    """World-space box projection in metres, scaled per material by TILE. Ramp tops turn so the treads cross the slope."""
    me = ob.data
    uv = me.uv_layers.new(name="UVMap")
    # grating only on walking surfaces: the thin side edges of catwalks get plain brushed metal
    metal = bpy.data.materials.get("M_Grey_Metal")
    for p in me.polygons:
        mat = me.materials[p.material_index] if me.materials else None
        if mat and mat.name == "M_Grey_Catwalk" and abs(p.normal.z) < 0.5 and metal:
            if metal.name not in me.materials:
                me.materials.append(metal)
            p.material_index = list(me.materials).index(metal)
    for p in me.polygons:
        mat = me.materials[p.material_index] if me.materials else None
        tu, tv = TILE.get(TEX_OF.get(mat.name if mat else "", ""), (2.0, 2.0))
        n = p.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for li in p.loop_indices:
            v = me.vertices[me.loops[li].vertex_index].co
            if az >= ax and az >= ay:
                u, w = (v.y, v.x) if ax > ay else (v.x, v.y)
            elif ax >= ay:        # sides: u runs to the viewer's right, so numbers and labels never read mirrored
                u, w = (v.y if n.x > 0 else -v.y), v.z
            else:
                u, w = (-v.x if n.y > 0 else v.x), v.z
            uv.data[li].uv = (u / tu, w / tv)


class Level:
    def __init__(self):
        self.parts = {}
        self.cols = []      # collision slabs for the web build, in three.js space (x east, y up, z south)


    def builder(self, name):
        if name not in self.parts:
            self.parts[name] = L.MeshBuilder(base=IDENT_INV)   # geometry is already in Blender space
        return self.parts[name]

    def slab(self, part, mat, x0, y0, x1, y1, b, t, tops=None, visual=True):
        """visual=False: collision only, for a box hidden inside a dressed prop (a cone, a drum, a column)."""
        if x1 - x0 < 1e-3 or y1 - y0 < 1e-3:
            return
        if part.endswith("-col"):
            self.cols.append({"part": part[:-4], "x0": round(x0 - W / 2, 3), "z0": round(y0 - D / 2, 3),
                              "x1": round(x1 - W / 2, 3), "z1": round(y1 - D / 2, 3), "b": round(b, 3),
                              "tops": [round(v, 3) for v in (tops or (t, t, t, t))]})
        if not visual:
            return
        self.builder(part).add(_slab, (x0, y0, x1, y1, b, tops or (t, t, t, t)), mat, Matrix.Identity(4),
                               sharp_angle=20)

    def lathe(self, part, mat, prof, at, n=24, rot=None):
        M = Matrix.Translation(at) @ (rot or Matrix.Identity(4)) @ L.PROTO_TO_BL
        self.builder(part).add(L._lathe, (prof, n), mat, M)

    def build(self, coll):
        return {k: b.build(k, coll) for k, b in self.parts.items()}


def cells_without(outer, holes):
    xs = sorted({outer.x0, outer.x1, *[c for h in holes for c in (h.x0, h.x1) if outer.x0 < c < outer.x1]})
    ys = sorted({outer.y0, outer.y1, *[c for h in holes for c in (h.y0, h.y1) if outer.y0 < c < outer.y1]})
    out = []
    for xa, xb in zip(xs, xs[1:]):
        for ya, yb in zip(ys, ys[1:]):
            if not any(h.contains((xa + xb) / 2, (ya + yb) / 2) for h in holes):
                out.append((xa, ya, xb, yb))
    return out


def surface_height(rects, x, y, kinds=("tower", "deck", "pit", "ground")):
    level = {"tower": H["tower"], "deck": H["deck"], "catwalk": H["catwalk"], "pit": H["pit"], "ground": 0.0}
    for k in kinds:
        for r in rects:
            if r.kind == k and r.contains(x, y, 0.01):
                return level[k]
    return None


WEB_ZONES = []


def add_zone(coll, name, x0, y0, x1, y1, z0, z1):
    WEB_ZONES.append({"name": name, "min": [x0 - W / 2, z0, y0 - D / 2], "max": [x1 - W / 2, z1, y1 - D / 2]})
    e = bpy.data.objects.new(f"Zone_{name}", None)
    e.empty_display_type = "CUBE"
    e.location = bl((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2)
    e.scale = ((x1 - x0) / 2, (y1 - y0) / 2, (z1 - z0) / 2)
    coll.objects.link(e)
    return e


# ------------------------------------------------------------------ Memphis dressing (Confetti)
# Synthesis on top of the greybox: the collision stays boxes, the look becomes Memphis-Milano solids.
DRESS = CFG.get("dress") == "memphis"
MEMPHIS = {"pink": 0xF7A8C8, "mint": 0x9EE6C8, "lemon": 0xFFE66B, "sky": 0x8FD3F4, "red": 0xE8402A,
           "cobalt": 0x2A4BD7, "ink": 0x151515}


def memphis_mat(name):
    return L.material(f"M_Memphis_{name.title()}", MEMPHIS[name], rough=0.32)


def zone_of(x, y):
    """Each quarter owns a pastel, so every spot has a callout (plan metres, y grows south)."""
    if y < D / 2:
        return "pink" if x < W / 2 else "mint"
    return "sky" if x < W / 2 else "lemon"


def sphere_prof(r, y0, n=12):
    return [(r * math.sin(math.pi * i / n), y0 + r - r * math.cos(math.pi * i / n)) for i in range(n + 1)]


def _beam(bm, p0, p1, r):
    """Square tube between two Blender-space points."""
    d = p1 - p0
    M = Matrix.Translation(p0) @ d.to_track_quat("Z", "Y").to_matrix().to_4x4()
    cs = [(-r, -r), (r, -r), (r, r), (-r, r)]
    lo = [bm.verts.new(M @ Vector((x, y, 0))) for x, y in cs]
    hi = [bm.verts.new(M @ Vector((x, y, d.length))) for x, y in cs]
    bm.faces.new(lo[::-1]); bm.faces.new(hi)
    for i in range(4):
        j = (i + 1) % 4
        bm.faces.new((lo[i], lo[j], hi[j], hi[i]))


def dress_memphis(lv, mat, landmark, columns, drums, catwalks):
    beam = lambda part, m, a, b, r: lv.builder(part).add(_beam, (a, b, r), m, Matrix.Identity(4), sharp_angle=20)  # noqa: E731
    # The Big Top: a red ball balanced on a cobalt cone, on a dotted drum. Collision is a stack of shrinking boxes.
    if landmark:
        cx, cy, z0 = landmark.cx, landmark.cy, H["pit"]
        lv.lathe("BigTop", mat["cover"], [(0, 0), (1.25, 0), (1.25, 0.9), (0, 0.9)], bl(cx, cy, z0), n=40)
        lv.lathe("BigTop", memphis_mat("cobalt"), [(0, 0), (1.05, 0), (0, 4.0)], bl(cx, cy, z0 + 0.9), n=40)
        lv.lathe("BigTop", memphis_mat("red"), sphere_prof(0.95, 0, 16), bl(cx, cy, z0 + 4.65), n=32)
        for half, b, t in ((1.2, z0 - 0.5, z0 + 0.9), (0.9, z0 + 0.9, z0 + 1.9), (0.65, z0 + 1.9, z0 + 2.9),
                           (0.42, z0 + 2.9, z0 + 3.9), (0.2, z0 + 3.9, z0 + 4.7), (0.68, z0 + 4.85, z0 + 6.4)):
            lv.slab("BigTop-col", mat["wall"], cx - half, cy - half, cx + half, cy + half, b, t, visual=False)
    # Checker columns with a zone-coloured ball on top; the pairs either side of the middle lane carry an arch.
    for c in columns:
        r = min(c.w, c.h) / 2
        lv.lathe("Columns", mat["bunker"], [(0, 0), (r, 0), (r, H["pillar"]), (0, H["pillar"])], bl(c.cx, c.cy, 0), n=24)
        lv.lathe("Columns", memphis_mat(zone_of(c.cx, c.cy)), sphere_prof(r * 0.95, 0), bl(c.cx, c.cy, H["pillar"]), n=24)
    pairs = {}
    for c in columns:
        if abs(c.cx - W / 2) < 4:
            pairs.setdefault(round(c.cy, 1), []).append(c)
    for cy, (a, b) in ((k, v) for k, v in pairs.items() if len(v) == 2):
        span = abs(b.cx - a.cx) / 2
        col = memphis_mat("sky" if cy < D / 2 else "pink")
        top = H["pillar"] + 1.1
        n = 14
        pts = [bl(W / 2 - span * math.cos(math.pi * i / n), cy, top + span * 0.9 * math.sin(math.pi * i / n)) for i in range(n + 1)]
        for p, q in zip(pts, pts[1:]):
            beam("Arches", col, p, q, 0.32)
        lv.lathe("Arches", memphis_mat("red"), sphere_prof(0.5, 0), bl(W / 2, cy, top + span * 0.9 + 0.25), n=24)
    # Square cover becomes terrazzo drums (small) and zone-coloured drums with a squiggle top (large).
    for d in drums:
        r = d.w / 2 - 0.02
        hc = H["cover"]
        if d.w < 1.8:
            lv.lathe("Drums", mat["floor"], [(0, 0), (r, 0), (r, hc - 0.18), (0, hc - 0.18)], bl(d.cx, d.cy, 0), n=28)
            lv.lathe("Drums", memphis_mat(zone_of(d.cx, d.cy)), [(0, 0), (r + 0.03, 0), (r + 0.03, 0.18), (0, 0.18)],
                     bl(d.cx, d.cy, hc - 0.18), n=28)
        else:
            lv.lathe("Drums", memphis_mat(zone_of(d.cx, d.cy)), [(0, 0), (r, 0), (r, hc - 0.06), (0, hc - 0.06)], bl(d.cx, d.cy, 0), n=32)
            lv.lathe("Drums", mat["pit"], [(0, 0), (r + 0.04, 0), (r + 0.04, 0.06), (0, 0.06)], bl(d.cx, d.cy, hc - 0.06), n=32)
    # Zigzag balustrades on the open edge of each balcony, red on the north one and cobalt on the south one.
    for c in catwalks:
        t = H["catwalk"]
        y = c.y1 - 0.08 if c.cy < D / 2 else c.y0 + 0.08
        col = memphis_mat("red" if c.cy < D / 2 else "cobalt")
        n = int(c.w / 0.6)
        pts = [bl(c.x0 + c.w * i / n, y, t + (1.0 if i % 2 else 0.35)) for i in range(n + 1)]
        for p, q in zip(pts, pts[1:]):
            beam("Balustrades", col, p, q, 0.045)
        beam("Balustrades", memphis_mat("ink"), bl(c.x0, y, t + 1.02), bl(c.x1, y, t + 1.02), 0.05)


# ------------------------------------------------------------------ Y2K dressing (Halcyon Expo)
# Synthesis for the 2001 tech pavilion: candy plastics over chrome and gloss white, frosted acrylic walls you can see
# silhouettes through (they still block movement and bullets), a pearly bubble dome over the sunken floor.
Y2K = CFG.get("dress") == "y2k"
Y2KC = {"tangerine": 0xFF8A1F, "sea": 0x2FA4D9, "grape": 0x8B5CC4, "lime": 0x9BD630, "silver": 0xC9CED6,
        "white": 0xF6F8FA, "ink": 0x1B2430, "pearl": 0xEADFF7, "frost": 0xDCEBF5, "chrome": 0xE4E8EE}


def y2k_mat(name, rough=0.16, metal=0.0, alpha=1.0, emissive=0.0, tag=""):
    return L.material(f"M_Y2K_{name.title()}{tag}", Y2KC[name], rough=rough, metal=metal, alpha=alpha, emissive=emissive)


def rbox(lv, part, m, cx, cy, z0, w, d, h, r):
    """Rounded box standing on z0, centred on plan point (cx, cy); w along x, d along y (plan metres)."""
    lv.builder(part).add(L._rbox, (w, h, d, r, 3), m, Matrix.Translation(bl(cx, cy, z0 + h / 2)) @ L.PROTO_TO_BL)


def dress_y2k(lv, mat, landmark, lamps, covers, pods, frosts):
    beam = lambda part, m, a, b, r: lv.builder(part).add(_beam, (a, b, r), m, Matrix.Identity(4), sharp_angle=20)  # noqa: E731
    chrome = y2k_mat("chrome", rough=0.22, metal=0.35)   # low metalness: the web build has no reflection map
    pearl = y2k_mat("pearl", rough=0.2, metal=0.3)
    # The swoosh: a chrome ribbon spiralling up out of a pearl drum on the dome floor (collision: the pillar box).
    if landmark:
        cx, cy, z0 = landmark.cx, landmark.cy, H["pit"]
        lv.lathe("Swoosh", pearl, [(0, 0), (1.0, 0), (1.0, 0.5), (0.8, 0.7), (0, 0.7)], bl(cx, cy, z0), n=40)
        n = 34
        pts = []
        for i in range(n + 1):
            t = i / n
            a = 1.75 * math.pi * t
            r = 0.35 + 1.2 * math.sin(math.pi * t) + 0.2 * t
            pts.append(bl(cx + r * math.cos(a), cy + r * math.sin(a), z0 + 0.7 + 6.0 * t ** 0.85))
        for p, q in zip(pts, pts[1:]):
            beam("Swoosh", chrome, p, q, 0.2)
        lv.lathe("Swoosh", y2k_mat("lime", emissive=2.0, tag="Glow"), sphere_prof(0.42, 0, 14), pts[-1] + Vector((0, 0, -0.2)), n=24)
        lv.slab("Swoosh-col", mat["wall"], cx - 1.0, cy - 1.0, cx + 1.0, cy + 1.0, z0, z0 + 0.7, visual=False)
    # Lava-lamp columns: chrome base and cap, a tall grape glass body with glowing blobs inside.
    glass = y2k_mat("grape", rough=0.08, alpha=0.55, tag="Glass")
    for i, c in enumerate(lamps):
        r = min(c.w, c.h) / 2
        at = bl(c.cx, c.cy, 0)
        lv.lathe("LavaLamps", chrome, [(0, 0), (r, 0), (r * 0.7, 0.9), (0, 0.9)], at, n=24)
        lv.lathe("LavaLamps", glass, [(r * 0.6, 0.9), (r * 0.95, 2.2), (r * 0.75, 3.6), (r * 0.45, 4.1)], at, n=24)
        lv.lathe("LavaLamps", chrome, [(r * 0.45, 4.1), (r * 0.6, 4.2), (r * 0.4, H["pillar"]), (0, H["pillar"])], at, n=24)
        for k, (h, rr) in enumerate(((1.4, 0.22), (2.3, 0.28), (3.2, 0.18))):
            col = ("tangerine", "lime", "sea")[(i + k) % 3]
            lv.lathe("LavaLamps", y2k_mat(col, emissive=2.2, tag="Glow"), sphere_prof(rr * r / 0.5, 0, 10),
                     bl(c.cx + 0.05 * (k - 1), c.cy, h), n=16)
    # Cover: small squares are orb speakers on a stand, long pieces are glossy blob sofas.
    grille = mat["metal"]
    for r, on in covers:
        hc = H["cover"]
        if abs(r.w - r.h) < 0.2 and r.w <= 1.6:
            rad = r.w / 2
            lv.lathe("OrbSpeakers", chrome, [(0, 0), (rad * 0.8, 0), (rad * 0.3, 0.25), (0, 0.3)], bl(r.cx, r.cy, on), n=20)
            lv.lathe("OrbSpeakers", y2k_mat("white", rough=0.1), sphere_prof(rad * 0.98, 0, 14), bl(r.cx, r.cy, on + 0.25), n=28)
            lv.lathe("OrbSpeakers", grille, [(0, 0), (rad * 0.55, 0), (rad * 0.55, 0.03), (0, 0.03)],
                     bl(r.cx, r.cy, on + 0.25 + rad), n=20, rot=Matrix.Rotation(math.pi / 2, 4, "X"))
            continue
        long_x = r.w >= r.h
        w, d = r.w, r.h
        col = "white" if on > 0 else ("sea" if (r.cx < W / 2) != (r.cy < D / 2) else "tangerine")
        col = {"sea": "grape", "tangerine": "lime"}.get(col, col)        # team colours stay on the bases
        seat = y2k_mat(col, rough=0.14)
        rbox(lv, "BlobSofas", seat, r.cx, r.cy, on, w, d, hc * 0.55, min(w, d) * 0.45)
        # a fat rounded back along the side facing away from the map centre
        if long_x:
            by_ = r.y0 + d * 0.25 if r.cy < D / 2 else r.y1 - d * 0.25
            rbox(lv, "BlobSofas", seat, r.cx, by_, on, w, d * 0.5, hc, d * 0.24)
        else:
            bx = r.x0 + w * 0.25 if r.cx < W / 2 else r.x1 - w * 0.25
            rbox(lv, "BlobSofas", seat, bx, r.cy, on, w * 0.5, d, hc, w * 0.24)
    # Display pods: a chrome lip, and an egg kiosk (monitor on a stalk) on the far corner of each pod.
    screen = y2k_mat("sea", emissive=1.6, tag="Screen")
    for r in pods:
        t = H["tower"]
        lv.slab("PodLip", chrome, r.x0 - 0.03, r.y0 - 0.03, r.x1 + 0.03, r.y1 + 0.03, t - 0.18, t - 0.01)
        kx = r.x1 - 1.0 if r.cx > W / 2 else r.x0 + 1.0
        ky = r.y0 + 1.0 if r.cy < D / 2 else r.y1 - 1.0
        lv.lathe("EggKiosks", chrome, [(0, 0), (0.45, 0), (0.1, 0.15), (0.1, 1.0), (0, 1.0)], bl(kx, ky, t), n=20)
        egg = [(0.0, 0.0)] + [(0.62 * math.sin(math.pi * k / 12) * (1 - 0.18 * k / 12), 1.5 * (1 - math.cos(math.pi * k / 12)) / 2) for k in range(1, 12)] + [(0.0, 1.5)]
        lv.lathe("EggKiosks", y2k_mat("white", rough=0.1), egg, bl(kx, ky, t + 0.9), n=28)
        face = Vector((W / 2 - kx, -(D / 2 - ky))).normalized()
        lv.lathe("EggKiosks", screen, [(0, 0), (0.36, 0), (0.36, 0.02), (0, 0.02)],
                 bl(kx, ky, t + 1.65) + Vector((face.x * 0.56, face.y * 0.56, 0)),
                 n=24, rot=Matrix.Rotation(math.atan2(-face.x, face.y), 4, "Z") @ Matrix.Rotation(-math.pi / 2, 4, "X"))
        lv.slab("EggKiosks-col", mat["wall"], kx - 0.5, ky - 0.5, kx + 0.5, ky + 0.5, t, t + 2.4, visual=False)
    # Frosted acrylic dividers get chrome frames top and bottom.
    for r in frosts:
        lv.slab("FrostFrames", chrome, r.x0 - 0.04, r.y0 - 0.04, r.x1 + 0.04, r.y1 + 0.04, 0, 0.25)
        lv.slab("FrostFrames", chrome, r.x0 - 0.04, r.y0 - 0.04, r.x1 + 0.04, r.y1 + 0.04, 3.4, 3.6)
        lv.slab("FrostFrames", chrome, r.x0 - 0.04, r.y0 - 0.04, r.x1 + 0.04, r.y1 + 0.04, H["wall"] - 0.25, H["wall"])
    # The bubble dome over the sunken floor: a pearly frosted shell on a chrome ring, iridescent ribs, and trusses
    # out to the hall walls. Visual only (it sits above the walls, out of reach).
    cx, cy, base, R = W / 2, D / 2, H["wall"], 13.0
    shell = y2k_mat("frost", rough=0.35, alpha=0.32, tag="Dome")
    prof = [(R * math.cos(math.pi / 2 * k / 16), 0.55 * R * math.sin(math.pi / 2 * k / 16)) for k in range(17)]
    lv.lathe("Dome", shell, prof, bl(cx, cy, base), n=64)
    ribm = y2k_mat("pearl", rough=0.18, metal=0.25, tag="Rib")
    for j in range(12):
        a = 2 * math.pi * j / 12
        pts = [bl(cx + R * math.cos(math.pi / 2 * k / 12) * math.cos(a), cy + R * math.cos(math.pi / 2 * k / 12) * math.sin(a),
                  base + 0.55 * R * math.sin(math.pi / 2 * k / 12) + 0.03) for k in range(13)]
        for p, q in zip(pts, pts[1:]):
            beam("DomeRibs", ribm, p, q, 0.09)
    lv.builder("DomeRibs").add(L._torus, (R, 0.28, 64, 8), chrome, Matrix.Translation(bl(cx, cy, base)) @ L.PROTO_TO_BL @ Matrix.Rotation(math.pi / 2, 4, "X"))
    for (ex, ey) in ((0, cy), (W, cy), (cx, 0), (cx, D)):
        d = Vector((ex - cx, ey - cy)).normalized()
        a = bl(cx + d.x * R, cy + d.y * R, base)
        b = bl(ex, ey, base)
        beam("DomeTruss", chrome, a, b, 0.22)
        beam("DomeTruss", chrome, a + Vector((0, 0, 0.9)), b + Vector((0, 0, 0.9)), 0.12)
        for k in range(1, 8):
            f = k / 8
            p = a.lerp(b, f)
            beam("DomeTruss", chrome, p, p + Vector((0, 0, 0.9)), 0.07)


# ------------------------------------------------------------------ prop kits for the first three maps (pass 1)
# Plain cover boxes become props from each map's style (maps and props doc). Collision stays the same boxes, hidden
# inside the props, so the layouts play exactly as before. Only Spindle gains something solid: four mirror pillars.
KIT = CFG.get("kit")


def kmat(name, color, rough=0.5, metal=0.0, emissive=0.0, alpha=1.0):
    return L.material(f"M_Kit_{name}", color, rough=rough, metal=metal, emissive=emissive, alpha=alpha)


def toward_centre(r):
    """Unit direction (plan x, plan y) from a box to the map centre, snapped to the box's main axis."""
    dx, dy = W / 2 - r.cx, D / 2 - r.cy
    if abs(dx) * r.h >= abs(dy) * r.w or abs(dy) < 1e-6:
        return (1 if dx > 0 else -1, 0)
    return (0, 1 if dy > 0 else -1)


def face_rot(fx, fy):
    """Blender rotation that turns a lathe's axis (after laying it down along +Y) to face plan direction (fx, fy)."""
    bx, by = fx, -fy
    return Matrix.Rotation(math.atan2(-bx, by), 4, "Z") @ Matrix.Rotation(-math.pi / 2, 4, "X")


def lay(axis):
    """Rotation that lays a lathe (axis up) along plan x or plan y."""
    return Matrix.Rotation(math.pi / 2, 4, "Y") if axis == "x" else Matrix.Rotation(-math.pi / 2, 4, "X")


def egg_prof(r, h, n=8):
    return [(0.0, 0.0)] + [(r * math.sin(math.pi * k / n) * (1 - 0.22 * k / n), h * (1 - math.cos(math.pi * k / n)) / 2) for k in range(1, n)] + [(0.0, h)]


def dress_relay(lv, mat, covers):
    orange = kmat("Ultra_Orange", 0xE8661E, rough=0.3)
    cream = kmat("Ultra_Cream", 0xF2E6CC, rough=0.6)
    brown = kmat("Ultra_Brown", 0x6A3A22, rough=0.6)
    amber = kmat("Ultra_Amber", 0xF2A93B, rough=0.4)
    chrome = kmat("Ultra_Chrome", 0xD8D4CC, rough=0.25, metal=0.4)
    glass = kmat("Ultra_Porthole", 0x2A2030, rough=0.08, metal=0.2)
    green = kmat("Ultra_Plant", 0x4E7A3A, rough=0.8)
    for r, kind in covers:
        fx, fy = toward_centre(r)
        if kind == "kiosk":           # porthole kiosk: cream booth, stripe bands, a porthole facing the middle, orange step
            hc = H["tall_crate"]
            rbox(lv, "Kiosks", cream, r.cx, r.cy, 0, r.w, r.h, hc, 0.45)
            for k, (m, z) in enumerate(((orange, 0.55), (amber, 0.8), (brown, 1.05))):
                rbox(lv, "Kiosks", m, r.cx, r.cy, z, r.w + 0.03, r.h + 0.03, 0.17, 0.08)
            px, py = r.cx + fx * (r.w / 2 + 0.01), r.cy + fy * (r.h / 2 + 0.01)
            lv.lathe("Kiosks", glass, [(0, 0), (0.42, 0), (0.42, 0.04), (0, 0.04)], bl(px, py, 1.55), n=28, rot=face_rot(fx, fy))
            lv.builder("Kiosks").add(L._torus, (0.45, 0.07, 28, 8), chrome,
                                    Matrix.Translation(bl(px, py, 1.55)) @ face_rot(fx, fy) @ L.PROTO_TO_BL @ Matrix.Rotation(math.pi / 2, 4, "X"))
            # the 1 m step beside it becomes an orange bench
            sx0 = r.x1 if fx > 0 else r.x0 - 1.2
            rbox(lv, "Kiosks", orange, sx0 + 0.6, r.cy, 0, 1.2, r.h - 0.8, H["step"], 0.25)
            continue
        long_side, short = max(r.w, r.h), min(r.w, r.h)
        if long_side / short >= 2.4:  # tube planter stack: a row of cut-pipe cylinders, plants on top
            n = max(2, int(long_side / short / 1.1))
            rad = min(short / 2, long_side / n / 2) - 0.02
            for i in range(n):
                t = (i + 0.5) / n
                cx = r.x0 + r.w * t if r.w > r.h else r.cx
                cy = r.cy if r.w > r.h else r.y0 + r.h * t
                h = H["cover"] * (1.0 if i % 2 == 0 else 0.78)
                lv.lathe("Planters", orange, [(0, 0), (rad, 0), (rad, h), (rad * 0.86, h), (rad * 0.86, h - 0.08), (0, h - 0.08)], bl(cx, cy, 0), n=16)
                lv.lathe("Planters", brown, [(0, 0), (rad + 0.01, 0), (rad + 0.01, 0.12), (0, 0.12)], bl(cx, cy, h * 0.55), n=16)
                lv.lathe("Planters", green, sphere_prof(rad * 0.62, 0, 5), bl(cx, cy, h - 0.25), n=10)
            continue
        # egg pod chairs: two or three fibreglass eggs on swivel bases, openings facing the middle
        n = 3 if r.w * r.h >= 3.9 else 2
        rad = min(r.w, r.h) / (2.2 if n == 2 else 2.6)
        if n == 3:
            spots = [(r.cx - r.w * 0.24, r.cy - r.h * 0.22), (r.cx + r.w * 0.24, r.cy - r.h * 0.22), (r.cx, r.cy + r.h * 0.25)]
        elif r.w >= r.h:
            spots = [(r.cx - r.w * 0.25, r.cy), (r.cx + r.w * 0.25, r.cy)]
        else:
            spots = [(r.cx, r.cy - r.h * 0.25), (r.cx, r.cy + r.h * 0.25)]
        for k, (ex, ey) in enumerate(spots):
            lv.lathe("EggPods", chrome, [(0, 0), (rad * 0.7, 0), (0.08, 0.12), (0.08, 0.3), (0, 0.3)], bl(ex, ey, 0), n=12)
            lv.lathe("EggPods", orange if k != 1 else amber, egg_prof(rad, H["cover"] - 0.3), bl(ex, ey, 0.3), n=18)
            ox, oy = ex + fx * rad * 0.62, ey + fy * rad * 0.62
            lv.lathe("EggPods", cream, sphere_prof(rad * 0.62, 0, 6), bl(ox, oy, 0.45), n=12)


def dress_spindle(lv, mat, covers, walls):
    black = kmat("Laser_Black", 0x0E0C16, rough=0.12)
    chrome = kmat("Laser_Chrome", 0xC8CCD8, rough=0.15, metal=0.5)
    blocks = kmat("Laser_GlassBlock", 0x7FD8FF, rough=0.1, alpha=0.8, emissive=0.9)
    mag = kmat("Laser_Magenta", 0xFF3FC8, emissive=3.0)
    cyan = kmat("Laser_Cyan", 0x3FE8FF, emissive=3.0)
    # glass-block planters: walls of glowing glass blocks around a black gloss top, neon strip on the rim
    for r, kind in covers:
        hc, b, g = H["cover"], 0.5, 0.035
        lv.slab("GlassBlockCore", black, r.x0 + 0.5, r.y0 + 0.5, r.x1 - 0.5, r.y1 - 0.5, 0, hc - 0.02)
        nx, ny, nz = int(r.w / b), int(r.h / b), int(round(hc / (hc / 3)))
        hz = hc / 3
        for k in range(3):
            z0 = k * hz
            for i in range(nx):
                for (y0, y1) in ((r.y0, r.y0 + b), (r.y1 - b, r.y1)):
                    lv.slab("GlassBlocks", blocks, r.x0 + i * b + g, y0 + g, r.x0 + (i + 1) * b - g, y1 - g, z0 + g, z0 + hz - g)
            for j in range(1, ny - 1):
                for (x0, x1) in ((r.x0, r.x0 + b), (r.x1 - b, r.x1)):
                    lv.slab("GlassBlocks", blocks, x0 + g, r.y0 + j * b + g, x1 - g, r.y0 + (j + 1) * b - g, z0 + g, z0 + hz - g)
        lv.slab("GlassBlockCore", black, r.x0, r.y0, r.x1, r.y1, hc - 0.06, hc)
        for (x0, y0, x1, y1) in ((r.x0, r.y0, r.x1, r.y0 + 0.06), (r.x0, r.y1 - 0.06, r.x1, r.y1),
                                 (r.x0, r.y0, r.x0 + 0.06, r.y1), (r.x1 - 0.06, r.y0, r.x1, r.y1)):
            lv.slab("NeonTrim", mag, x0, y0, x1, y1, hc - 0.01, hc + 0.02)
    # arcade cabinet rows built into the face of each long wall that looks at the atrium
    for r in walls:
        east = r.cx > W / 2
        face = r.x0 if east else r.x1          # the side facing the middle
        back0, back1 = (r.x0 + 1.0, r.x1) if east else (r.x0, r.x1 - 1.0)
        lv.slab("Walls", mat["wall"], back0, r.y0, back1, r.y1, H["pit"] - 0.5, H["wall"])
        lv.slab("Walls", mat["wall"], r.x0, r.y0, r.x1, r.y1, 2.2, H["wall"])
        n = int((r.h - 0.4) / 1.0)
        y = r.cy - n * 1.0 / 2
        d = 1.0 if east else -1.0               # depth goes from the face into the wall
        f0 = face + (0.02 if east else -0.02)
        bk = sorted((face + d * 0.92, face + d))
        lv.slab("Walls", black, bk[0], r.y0, bk[1], r.y1, 0, 2.2)                  # dark back panel behind the cabinets
        for i in range(n):
            y0, y1 = y + i * 1.0 + 0.06, y + (i + 1) * 1.0 - 0.06
            xa, xb = sorted((f0, f0 + d * 0.9))
            lv.slab("Arcade", black, xa, y0, xb, y1, 0, 1.0)
            # sloped control deck and the screen above it
            lo, hi = (1.0, 1.05)
            xs = sorted((f0, f0 + d * 0.35))
            lv.slab("Arcade", chrome, xs[0], y0, xs[1], y1, 1.0, 1.08)
            sx = sorted((f0 + d * 0.3, f0 + d * 0.36))
            scr = mag if i % 2 == 0 else cyan
            lv.slab("Arcade", scr, sx[0], y0 + 0.08, sx[1], y1 - 0.08, 1.25, 1.85)
            mx = sorted((f0, f0 + d * 0.2))
            lv.slab("Arcade", cyan if i % 2 == 0 else mag, mx[0], y0, mx[1], y1, 1.95, 2.15)
    # mirror pillars off the atrium corners: chrome columns with neon rings at three heights (new collision)
    pits = [r for r in KIT_RECTS if r.kind == "pit"]
    PO = 2.4                      # far enough out that the corners stay open for bots and players
    for p in pits:
        for (px, py) in ((p.x0 - PO, p.y0 - PO), (p.x1 + PO, p.y0 - PO), (p.x0 - PO, p.y1 + PO), (p.x1 + PO, p.y1 + PO)):
            top = CFG.get("ceiling", H["wall"])
            lv.lathe("MirrorPillars", chrome, [(0, 0), (0.42, 0), (0.42, top), (0, top)], bl(px, py, 0), n=20)
            for k, z in enumerate((0.6, 2.4, 5.2)):
                lv.builder("MirrorPillars").add(L._torus, (0.45, 0.05, 20, 4), cyan if k == 1 else mag,
                                                Matrix.Translation(bl(px, py, z)) @ L.PROTO_TO_BL @ Matrix.Rotation(math.pi / 2, 4, "X"))
            lv.slab("Pillars-col", mat["wall"], px - 0.4, py - 0.4, px + 0.4, py + 0.4, 0, top, visual=False)


def dress_cistern(lv, mat, covers):
    beige = kmat("Cass_Beige", 0xD8CDB0, rough=0.6)
    grey = kmat("Cass_Grey", 0x8A8478, rough=0.6)
    dark = kmat("Cass_Dark", 0x2A2824, rough=0.7)
    amber = kmat("Cass_Amber", 0xFFB040, emissive=2.2)
    red = kmat("Cass_Red", 0xD8402A, rough=0.4)
    pipe = kmat("Cass_Pipe", 0x7A8A84, rough=0.35, metal=0.4)
    led_g = kmat("Cass_LedGreen", 0x5AFF7A, emissive=3.0)
    led_r = kmat("Cass_LedRed", 0xFF4A3A, emissive=3.0)
    for r, kind in covers:
        fx, fy = toward_centre(r)
        hc = H["cover"]
        if r.w * r.h <= 4.1:          # CRT control console: beige desk, sloped keyboard deck, amber CRT at the back
            lv.slab("Consoles", beige, r.x0 + 0.05, r.y0 + 0.05, r.x1 - 0.05, r.y1 - 0.05, 0, 0.8)
            # slope rises away from the side facing the middle
            if fx:
                tops = (0.8, 1.0, 1.0, 0.8) if fx < 0 else (1.0, 0.8, 0.8, 1.0)
            else:
                tops = (0.8, 0.8, 1.0, 1.0) if fy < 0 else (1.0, 1.0, 0.8, 0.8)
            lv.slab("Consoles", grey, r.x0 + 0.05, r.y0 + 0.05, r.x1 - 0.05, r.y1 - 0.05, 0.8, 1.0, tops=tops)
            # CRT on the back half, screen facing the middle
            bx = r.cx - fx * r.w * 0.22; by_ = r.cy - fy * r.h * 0.22
            hw, hd = (0.35, 0.7) if fx else (0.7, 0.35)
            lv.slab("Consoles", beige, bx - hw, by_ - hd, bx + hw, by_ + hd, 1.0, hc)
            sx, sy = bx + fx * (hw + 0.01), by_ + fy * (hd + 0.01)
            for m, e, z0, z1, half in ((dark, 0.012, 1.02, hc - 0.02, 0.6), (amber, 0.022, 1.06, hc - 0.06, 0.5)):
                if fx:
                    lv.slab("Consoles", m, sx - e, sy - half, sx + e, sy + half, z0, z1)
                else:
                    lv.slab("Consoles", m, sx - half, sy - e, sx + half, sy + e, z0, z1)
            # keyboard strip on the sloped deck, nearest the open side
            kx, ky = r.cx + fx * r.w * 0.25, r.cy + fy * r.h * 0.25
            kw, kd = (0.2, 0.75) if fx else (0.75, 0.2)
            lv.slab("Consoles", dark, kx - kw, ky - kd, kx + kw, ky + kd, 0.82, 0.93)
            continue
        if min(r.w, r.h) <= 2.05:      # coolant pipe manifold: two fat pipes on saddles, a red valve wheel, a gauge
            axis = "x" if r.w > r.h else "y"
            L_ = max(r.w, r.h)
            for z, rad in ((0.38, 0.32), (0.98, 0.26)):
                for off in (-0.45, 0.45):
                    if axis == "x":
                        at = bl(r.x0, r.cy + off, z)
                    else:
                        at = bl(r.cx + off, r.y0, z)
                    rot = lay(axis) if axis == "x" else Matrix.Rotation(math.pi / 2, 4, "X")
                    lv.lathe("PipeRuns", pipe, [(0, 0), (rad, 0), (rad, L_), (0, L_)], at, n=18, rot=rot)
            for t in (0.15, 0.85):
                if axis == "x":
                    lv.slab("PipeRuns", grey, r.x0 + L_ * t - 0.12, r.y0 + 0.1, r.x0 + L_ * t + 0.12, r.y1 - 0.1, 0, 1.2)
                else:
                    lv.slab("PipeRuns", grey, r.x0 + 0.1, r.y0 + L_ * t - 0.12, r.x1 - 0.1, r.y0 + L_ * t + 0.12, 0, 1.2)
            lv.lathe("PipeRuns", grey, [(0, 0), (0.07, 0), (0.07, 0.15), (0, 0.15)], bl(r.cx, r.cy, 1.2), n=10)
            lv.builder("PipeRuns").add(L._torus, (0.32, 0.045, 24, 6), red,
                                       Matrix.Translation(bl(r.cx, r.cy, hc)) @ L.PROTO_TO_BL @ Matrix.Rotation(math.pi / 2, 4, "X"))
            for k in range(3):
                a = math.pi * k / 3
                p = bl(r.cx, r.cy, hc)
                d = Vector((math.cos(a), math.sin(a), 0)) * 0.32
                lv.builder("PipeRuns").add(_beam, (p - d, p + d, 0.03), red, Matrix.Identity(4))
            continue
        # server cabinets: a bank of three beige cabinets with vent slots and LED strips
        long_x = r.w >= r.h
        n = 3
        for i in range(n):
            if long_x:
                x0, x1 = r.x0 + r.w * i / n + 0.03, r.x0 + r.w * (i + 1) / n - 0.03; y0, y1 = r.y0, r.y1
            else:
                y0, y1 = r.y0 + r.h * i / n + 0.03, r.y0 + r.h * (i + 1) / n - 0.03; x0, x1 = r.x0, r.x1
            lv.slab("ServerCabinets", beige, x0, y0, x1, y1, 0, hc)
            lv.slab("ServerCabinets", grey, x0 - 0.01, y0 - 0.01, x1 + 0.01, y1 + 0.01, hc - 0.08, hc)
            for k in range(5):        # vent slots on both long faces
                z = 0.25 + k * 0.13
                if long_x:
                    for yy in (y0 - 0.012, y1 + 0.002):
                        lv.slab("ServerCabinets", dark, x0 + 0.1, yy, x1 - 0.1, yy + 0.01, z, z + 0.05)
                else:
                    for xx in (x0 - 0.012, x1 + 0.002):
                        lv.slab("ServerCabinets", dark, xx, y0 + 0.1, xx + 0.01, y1 - 0.1, z, z + 0.05)
            for k in range(4):        # LED strip
                led = led_g if (i + k) % 3 else led_r
                if long_x:
                    xa = x0 + 0.15 + k * 0.12
                    for yy in (y0 - 0.015, y1 + 0.005):
                        lv.slab("ServerCabinets", led, xa, yy, xa + 0.06, yy + 0.01, 1.05, 1.1)
                else:
                    ya = y0 + 0.15 + k * 0.12
                    for xx in (x0 - 0.015, x1 + 0.005):
                        lv.slab("ServerCabinets", led, xx, ya, xx + 0.01, ya + 0.06, 1.05, 1.1)


KIT_RECTS = []


def main():
    global W, D
    sc = L.reset_scene()
    rects, marks, ground = parse_plan()
    W, D = ground.w, ground.h
    by = lambda k: [r for r in rects if r.kind == k]  # noqa: E731
    for r in by("catwalk"):            # a big square of catwalk colour is a tower; thin bands are catwalks/bridges
        if abs(r.w - r.h) < 0.5 and r.w > 6:
            r.kind = "tower"

    m = L.material
    mat = {
        "floor": m("M_Grey_Floor", 0x8A8296, rough=0.85), "pit": m("M_Grey_Pit", 0x3A4A6C, rough=0.85),
        "cover": m("M_Grey_Cover", 0x6F6690, rough=0.8), "wall": m("M_Grey_Wall", 0x4A4060, rough=0.9),
        "ramp": m("M_Grey_Ramp", 0xA49ABD, rough=0.8), "catwalk": m("M_Grey_Catwalk", 0xB8AFD0, rough=0.7, metal=0.2),
        "deck": m("M_Grey_Deck", 0xD9CFB8, rough=0.8), "bunker": m("M_Grey_Bunker", 0xF2E6CC, rough=0.7),
        "metal": m("M_Grey_Metal", 0x8D93A0, rough=0.35, metal=0.8),
        "ember": m("M_Team_Ember", 0xE8642A, emissive=1.5), "tide": m("M_Team_Tide", 0x2F7FD6, emissive=1.5),
        "lift": m("M_Lift", 0x3FF6FF, emissive=2.5),
        "dish": m("M_Prop_Dish", 0xEEE3CC, rough=0.4, metal=0.1), "solar": m("M_Prop_Solar", 0x1D2A44, rough=0.2, metal=0.6),
        "water": m("M_Water_Coolant", 0x3FD8FF, rough=0.05, metal=0.0, alpha=0.45),
        "window": m("M_Glass_Window", 0x9FE8FF, rough=0.05, metal=0.2, alpha=0.18),
        "ceiling": m("M_Grey_Ceiling", 0x5A5270, rough=0.9),
    }
    if Y2K:                                     # bright brushed aluminium rails and posts, not dark mirror metal
        mat["metal"].node_tree.nodes["Principled BSDF"].inputs["Metallic"].default_value = 0.3
    for mm in mat.values():
        if mm.name in TEX_OF:
            texture(mm, TEX_OF[mm.name])
    lv = Level()
    notes = []
    landmark, columns, drums = None, [], []      # filled for the Memphis dressing
    y2k_lamps, y2k_covers, y2k_pods, y2k_frosts = [], [], [], []   # and for the Y2K one
    kit_covers, kit_walls = [], []                                   # and for the pass-1 prop kits
    KIT_RECTS[:] = rects

    # ---- ramps: which surfaces each end joins
    ramps = []
    for r in by("ramp"):
        ux, uy = r.uphill or (0, 0)
        if ux:
            hi_pt = (r.x1 + 0.5 if ux > 0 else r.x0 - 0.5, r.cy)
            lo_pt = (r.x0 - 0.5 if ux > 0 else r.x1 + 0.5, r.cy)
        else:
            hi_pt = (r.cx, r.y1 + 0.5 if uy > 0 else r.y0 - 0.5)
            lo_pt = (r.cx, r.y0 - 0.5 if uy > 0 else r.y1 + 0.5)
        ends = ("tower", "deck", "catwalk", "pit", "ground") if CFG.get("ramps_to_catwalks") else ("tower", "deck", "pit", "ground")
        hi = surface_height(rects, *hi_pt, ends) or 0.0
        lo = surface_height(rects, *lo_pt, ends) or 0.0
        if hi == lo == 0.0:
            # a ramp up to nothing: it climbs to the nearest catwalk within 8 m, joined by a short bridge
            for c in by("catwalk"):
                if ux == 0:
                    near = c.x0 <= r.x1 + 0.5 and c.x1 >= r.x0 - 0.5
                    end = r.y1 if uy > 0 else r.y0
                    gap = (c.y0 - end) if uy > 0 else (end - c.y1)
                    if near and -0.1 <= gap <= 8:
                        far = c.y1 if uy > 0 else c.y0
                        lv.slab("Catwalks-col", mat["catwalk"], r.x0, min(end, far), r.x1, max(end, far),
                                H["catwalk"] - 0.3, H["catwalk"])
                        hi = H["catwalk"]; notes.append(f"ramp at {r.cx:.0f},{r.cy:.0f} m bridged to a catwalk")
                        break
                else:
                    near = c.y0 <= r.y1 + 0.5 and c.y1 >= r.y0 - 0.5
                    end = r.x1 if ux > 0 else r.x0
                    gap = (c.x0 - end) if ux > 0 else (end - c.x1)
                    if near and -0.1 <= gap <= 8:
                        far = c.x1 if ux > 0 else c.x0
                        lv.slab("Catwalks-col", mat["catwalk"], min(end, far), r.y0, max(end, far), r.y1,
                                H["catwalk"] - 0.3, H["catwalk"])
                        hi = H["catwalk"]; notes.append(f"ramp at {r.cx:.0f},{r.cy:.0f} m bridged to a catwalk")
                        break
        elif hi == lo:
            lo = 0.0
        ramps.append((r, lo, hi, ux, uy))

    # ---- floor with holes for pits and ramps that dig down into them
    holes = by("pit") + [r for r, lo, hi, *_ in ramps if min(lo, hi) < 0]
    for c in cells_without(ground, holes):
        lv.slab("Floor-col", mat["floor"], *c, H["pit"] - 0.5, 0.0)
    for p in by("pit"):
        lv.slab("Pit-col", mat["pit"], p.x0, p.y0, p.x1, p.y1, H["pit"] - 0.5, H["pit"])
    for r, lo, hi, ux, uy in ramps:
        tops = {(1, 0): (lo, hi, hi, lo), (-1, 0): (hi, lo, lo, hi), (0, 1): (lo, lo, hi, hi),
                (0, -1): (hi, hi, lo, lo)}.get((ux, uy), (lo,) * 4)
        lv.slab("Ramps-col", mat["ramp"], r.x0, r.y0, r.x1, r.y1, min(lo, hi, 0) - 0.5, 0, tops)
    # perimeter wall just outside the play space
    t = 1.0
    for x0, y0, x1, y1 in ((-t, -t, W + t, 0), (-t, D, W + t, D + t), (-t, 0, 0, D), (W, 0, W + t, D)):
        lv.slab("Walls-col", mat["wall"], x0, y0, x1, y1, H["pit"] - 0.5, H["wall"])

    # ---- decks, towers, bunkers
    for r in by("deck"):
        if DRESS and abs(r.w - r.h) < 0.1:        # Confetti ziggurats: glossy zone colour with a checker cornice
            lv.slab("Decks-col", memphis_mat(zone_of(r.cx, r.cy)), r.x0, r.y0, r.x1, r.y1, 0, H["deck"])
            lv.slab("Cornice", mat["bunker"], r.x0 - 0.02, r.y0 - 0.02, r.x1 + 0.02, r.y1 + 0.02, H["deck"] - 0.3, H["deck"] - 0.01)
            continue
        if Y2K:                                   # Halcyon product pods: glossy team-colour plastic with a chrome cap
            lv.slab("Decks-col", y2k_mat("tangerine" if r.cx < W / 2 else "sea", rough=0.14), r.x0, r.y0, r.x1, r.y1, 0, H["deck"])
            lv.slab("Cornice", y2k_mat("chrome", rough=0.22, metal=0.35), r.x0 - 0.03, r.y0 - 0.03, r.x1 + 0.03, r.y1 + 0.03,
                    H["deck"] - 0.25, H["deck"] - 0.01)
            continue
        lv.slab("Decks-col", mat["deck"], r.x0, r.y0, r.x1, r.y1, 0, H["deck"])
    for r in by("tower"):
        if Y2K:                                   # display pods: lime (north) and grape (south) candy plastic
            lv.slab("Tower-col", y2k_mat("lime" if r.cy < D / 2 else "grape", rough=0.14), r.x0, r.y0, r.x1, r.y1, 0, H["tower"])
            y2k_pods.append(r)
            continue
        lv.slab("Tower-col", mat["catwalk"], r.x0, r.y0, r.x1, r.y1, 0, H["tower"])
    for r in by("bunker"):
        if CFG.get("solid_bunker"):
            base = surface_height(rects, r.cx, r.cy, ("pit", "ground")) or 0.0
            lv.slab("Pump-col", mat["bunker"], r.x0, r.y0, r.x1, r.y1, base, CFG["solid_bunker"])
            for i in range(3):     # pipe rings so the landmark reads as machinery
                k = 0.6 + i * 1.1
                lv.slab("Pump-col", mat["metal"], r.x0 - 0.15, r.y0 - 0.15, r.x1 + 0.15, r.y1 + 0.15, k, k + 0.3)
            lv.lathe("Pump", mat["lift"], [(0, 0), (0.6, 0), (0.6, 0.25), (0, 0.25)], bl(r.cx, r.cy, CFG["solid_bunker"]))
            continue
        t, b, th = H["roof"], H["deck"], 0.4
        east = r.x1 > W / 2
        door_x = r.x0 if east else r.x1
        cx, cy = r.cx, r.cy
        lv.slab("Bunkers-col", mat["bunker"], r.x0, r.y0, r.x1, r.y0 + th, b, t)
        lv.slab("Bunkers-col", mat["bunker"], r.x0, r.y1 - th, r.x1, r.y1, b, t)
        back = r.x1 - th if east else r.x0
        lv.slab("Bunkers-col", mat["bunker"], back, r.y0, back + th, r.y1, b, t)
        fx = door_x if east else door_x - th
        lv.slab("Bunkers-col", mat["bunker"], fx, r.y0, fx + th, cy - 1.4, b, t)
        lv.slab("Bunkers-col", mat["bunker"], fx, cy + 1.4, fx + th, r.y1, b, t)
        lv.slab("Bunkers-col", mat["bunker"], fx, cy - 1.4, fx + th, cy + 1.4, b + 2.6, t)
        hole = R("hole", cx - 1.1, cy - 1.1, cx + 1.1, cy + 1.1)
        for c in cells_without(R("roof", r.x0, r.y0, r.x1, r.y1), [hole]):
            lv.slab("Bunkers-col", mat["bunker"], *c, t - 0.35, t)
        for (x0, y0, x1, y1) in ((r.x0, r.y0, r.x1, r.y0 + 0.25), (r.x0, r.y1 - 0.25, r.x1, r.y1),
                                 (back, r.y0, back + th, r.y1)):
            lv.slab("Bunkers-col", mat["bunker"], x0, y0, x1, y1, t, t + 1.0)

    # ---- catwalks and bridges
    for r in by("catwalk"):
        t = H["catwalk"]
        lv.slab("Catwalks-col", mat["catwalk"], r.x0, r.y0, r.x1, r.y1, t - 0.3, t)
        along_x = r.w > r.h
        if t > 0.5:
            n = max(2, int((r.w if along_x else r.h) / 6) + 1)
            for i in range(n):
                f = i / (n - 1)
                for side in (0, 1):
                    if along_x:
                        x = r.x0 + 0.3 + f * (r.w - 0.6); y = r.y0 + 0.3 if side == 0 else r.y1 - 0.3
                    else:
                        y = r.y0 + 0.3 + f * (r.h - 0.6); x = r.x0 + 0.3 if side == 0 else r.x1 - 0.3
                    base = surface_height(rects, x, y, ("pit", "ground")) or 0.0
                    lv.slab("CatwalkPosts-col", mat["metal"], x - 0.12, y - 0.12, x + 0.12, y + 0.12, base, t - 0.3)
        # thin rails on long edges, with gaps where another catwalk joins
        def rail_x(y, x0, x1):
            gaps = sorted((b.x0, b.x1) for b in by("catwalk") + by("ramp")
                          if b is not r and b.x0 < x1 and b.x1 > x0 and b.y0 - 0.1 <= y <= b.y1 + 0.1)
            xa = x0
            for g0, g1 in gaps + [(x1, x1)]:
                lv.slab("Rails", mat["metal"], xa, y - 0.04, max(xa, g0), y + 0.04, t + 0.95, t + 1.0)
                xa = max(xa, g1)

        def rail_y(x, y0, y1):
            gaps = sorted((b.y0, b.y1) for b in by("catwalk") + by("ramp")
                          if b is not r and b.y0 < y1 and b.y1 > y0 and b.x0 - 0.1 <= x <= b.x1 + 0.1)
            ya = y0
            for g0, g1 in gaps + [(y1, y1)]:
                lv.slab("Rails", mat["metal"], x - 0.04, ya, x + 0.04, max(ya, g0), t + 0.95, t + 1.0)
                ya = max(ya, g1)
        if DRESS:
            continue                      # Memphis balconies get zigzag balustrades in dress_memphis instead
        if along_x:
            for yy in (r.y0 + 0.05, r.y1 - 0.05):
                if 0.3 < yy < D - 0.3:
                    rail_x(yy, r.x0, r.x1)
        else:
            for xx in (r.x0 + 0.05, r.x1 - 0.05):
                if 0.3 < xx < W - 0.3:
                    rail_y(xx, r.y0, r.y1)

    # ---- cover, walls, trims
    for r in by("cover"):
        on = surface_height(rects, r.cx, r.cy) or 0.0
        if KIT and on == 0:                       # ground cover becomes a kit prop; the same box stays as hidden collision
            if CFG.get("tall_crates") and abs(r.w - r.h) < 0.1 and r.w > 2.2:
                lv.slab("Cover-col", mat["cover"], r.x0, r.y0, r.x1, r.y1, 0, H["tall_crate"], visual=False)
                toward = 1 if r.cx < W / 2 else -1
                sx0 = r.x1 if toward > 0 else r.x0 - 1.2
                lv.slab("Cover-col", mat["cover"], sx0, r.y0 + 0.4, sx0 + 1.2, r.y1 - 0.4, 0, H["step"], visual=False)
                kit_covers.append((r, "kiosk"))
            else:
                lv.slab("Cover-col", mat["cover"], r.x0, r.y0, r.x1, r.y1, 0, H["cover"], visual=False)
                kit_covers.append((r, "cover"))
            continue
        if CFG.get("tall_crates") and abs(r.w - r.h) < 0.1 and r.w > 2.2 and on == 0:
            lv.slab("Cover-col", mat["cover"], r.x0, r.y0, r.x1, r.y1, 0, H["tall_crate"])
            toward = 1 if r.cx < W / 2 else -1                     # 1 m step faces the middle
            sx0 = r.x1 if toward > 0 else r.x0 - 1.2
            lv.slab("Cover-col", mat["cover"], sx0, r.y0 + 0.4, sx0 + 1.2, r.y1 - 0.4, 0, H["step"])
            continue
        if DRESS and on == 0 and abs(r.w - r.h) < 0.1 and r.w <= 2.1:   # square cover becomes a drum (dressed below)
            lv.slab("Cover-col", mat["cover"], r.x0, r.y0, r.x1, r.y1, 0, H["cover"], visual=False)
            drums.append(r)
            continue
        if Y2K:                                   # dressed as orb speakers and blob sofas in dress_y2k
            lv.slab("Cover-col", mat["cover"], r.x0, r.y0, r.x1, r.y1, on, on + H["cover"], visual=False)
            y2k_covers.append((r, on))
            continue
        lv.slab("Cover-col", mat["cover"], r.x0, r.y0, r.x1, r.y1, min(on, 0) if on < 0 else on, on + H["cover"])
    for r in by("wall"):
        full = min(r.w, r.h) < 1.0 or max(r.w, r.h) > 4.0
        if DRESS and not full:              # pillars become checker columns; the one in the middle is the Big Top
            if r.contains(W / 2, D / 2):
                landmark = r
            else:
                lv.slab("Walls-col", mat["wall"], r.x0, r.y0, r.x1, r.y1, 0, H["pillar"], visual=False)
                columns.append(r)
            continue
        if Y2K:
            if full:                              # frosted acrylic: see-through blur, still solid
                lv.slab("Frosted-col", y2k_mat("frost", rough=0.5, alpha=0.5, tag="Acrylic"), r.x0, r.y0, r.x1, r.y1, 0, H["wall"])
                y2k_frosts.append(r)
            elif r.contains(W / 2, D / 2):
                landmark = r
                lv.slab("Walls-col", mat["wall"], r.x0, r.y0, r.x1, r.y1, H["pit"], H["pit"] + 6.5, visual=False)
            else:
                lv.slab("Walls-col", mat["wall"], r.x0, r.y0, r.x1, r.y1, 0, H["pillar"], visual=False)
                y2k_lamps.append(r)
            continue
        if KIT == "spindle" and full and min(r.w, r.h) >= 1.9 and max(r.w, r.h) < 12:   # long walls get arcade rows
            lv.slab("Walls-col", mat["wall"], r.x0, r.y0, r.x1, r.y1, H["pit"] - 0.5, H["wall"], visual=False)
            kit_walls.append(r)
            continue
        lv.slab("Walls-col", mat["wall"], r.x0, r.y0, r.x1, r.y1, H["pit"] - 0.5, H["wall"] if full else H["pillar"])
    for r in by("trim_ember") + by("trim_tide"):
        mt = mat["ember"] if r.kind == "trim_ember" else mat["tide"]
        lv.slab("TeamTrim", mt, r.x0, r.y0, r.x1, r.y1, H["deck"] - 0.6, H["deck"] + 0.02)

    # ---- per-map dressing
    if CFG.get("props") == "canyon":       # Relay callouts: Dish (north), Solar (south)
        lv.lathe("Prop_Dish", mat["dish"], [(0, 0), (1.5, 0.25), (3.0, 1.0), (2.9, 1.08), (1.4, 0.38), (0, 0.12)],
                 bl(W / 2, -0.6, 11.0), rot=Matrix.Rotation(-0.6, 4, "X"))
        lv.slab("Prop_Dish", mat["metal"], W / 2 - 0.3, -0.8, W / 2 + 0.3, -0.2, H["wall"], 11.2)
        for i in range(6):
            x0 = W / 2 - 6 + i * 2.1
            lv.slab("Prop_Solar", mat["solar"], x0, D + 0.2, x0 + 1.9, D + 1.6, H["wall"] + 0.3, H["wall"] + 0.4,
                    tops=(H["wall"] + 0.9, H["wall"] + 0.9, H["wall"] + 0.3, H["wall"] + 0.3))
    if DRESS:
        dress_memphis(lv, mat, landmark, columns, drums, by("catwalk"))
    if Y2K:
        dress_y2k(lv, mat, landmark, y2k_lamps, y2k_covers, y2k_pods, y2k_frosts)
    if KIT == "relay":
        dress_relay(lv, mat, kit_covers)
    elif KIT == "spindle":
        dress_spindle(lv, mat, kit_covers, kit_walls)
    elif KIT == "cistern":
        dress_cistern(lv, mat, kit_covers)
    if CFG.get("water") is not None:
        for p in by("pit"):
            lv.slab("Water", mat["water"], p.x0, p.y0, p.x1, p.y1, CFG["water"] - 0.02, CFG["water"])
    if CFG.get("ceiling"):
        top = CFG["ceiling"]
        pits = by("pit")
        for c in cells_without(R("c", -1, -1, W + 1, D + 1), pits if CFG.get("glass_over_pit") else []):
            lv.slab("Ceiling-col", mat["ceiling"], *c, top, top + 0.5)
        for p in pits:
            lv.slab("AtriumGlass-col", mat["window"], p.x0, p.y0, p.x1, p.y1, top + 0.2, top + 0.3)
            for i in range(1, 4):   # window mullions
                x = p.x0 + p.w * i / 4
                lv.slab("Ceiling-col", mat["ceiling"], x - 0.15, p.y0, x + 0.15, p.y1, top, top + 0.5)

    # ---- gameplay markers
    coll = L.new_collection(CFG["title"])
    mk = L.new_collection("Markers")
    counts = {}
    web = {"name": NAME, "title": CFG["title"], "size": [W, D], "wall": H["wall"], "ceiling": CFG.get("ceiling"),
           "water": CFG.get("water"), "waterSpeed": CFG.get("water_speed"), "underwater": CFG.get("underwater", False),
           "markers": [], "zones": []}

    def in_kind(k, x, y):
        return any(r.kind == k and r.contains(x, y) for r in rects)
    for kind, sub, x, y in marks:
        push = None
        if kind == "Lift":
            cw = next((r for r in by("catwalk") if r.contains(x, y)), None)
            if cw:   # a pad drawn on a catwalk becomes a jump pad below it, just clear of the catwalk edge
                by_mark = CFG.get("pad_side_by_mark")
                if cw.w > cw.h:
                    south = (y > cw.cy) if by_mark and abs(y - cw.cy) > 0.01 else cw.cy <= D / 2
                    y = cw.y1 + 1.4 if south else cw.y0 - 1.4
                    push = [0, -1 if y > cw.cy else 1]
                else:
                    east = (x > cw.cx) if by_mark and abs(x - cw.cx) > 0.01 else cw.cx < W / 2
                    x = cw.x1 + 1.4 if east else cw.x0 - 1.4
                    push = [-1 if x > cw.cx else 1, 0]
                kind = "JumpPad"
            z = surface_height(rects, x, y) or 0.0
        elif CFG.get("catwalk_pickups") and in_kind("catwalk", x, y):
            z = H["catwalk"]
        elif in_kind("tower", x, y) or in_kind("deck", x, y):
            z = surface_height(rects, x, y)
        elif in_kind("pit", x, y):
            z = H["pit"]
        elif sub == "Marksman" and in_kind("catwalk", x, y):
            z = H["catwalk"]
        else:
            z = surface_height(rects, x, y) or 0.0
        web["markers"].append({"kind": kind, "sub": sub, "x": round(x - W / 2, 3), "y": round(z, 3),
                               "z": round(y - D / 2, 3), "push": push})
        key = f"{kind}_{sub}" if sub else kind
        counts[key] = counts.get(key, 0) + 1
        e = bpy.data.objects.new(f"{key}_{counts[key]:02d}", None)
        e.empty_display_type = "SINGLE_ARROW" if kind == "Spawn" else "SPHERE"
        e.empty_display_size = 0.6
        e.location = bl(x, y, z)
        if kind == "Spawn":
            d = Vector((W / 2 - x, -(D / 2 - y)))
            e.rotation_euler = (0, 0, math.atan2(-d.x, d.y))   # local +Y (Godot -Z forward) faces the centre
        mk.objects.link(e)
        if kind in ("Lift", "JumpPad"):
            lv.lathe("Lifts", mat["lift"], [(0, 0), (0.9, 0), (0.9, 0.06), (0, 0.06)], bl(x, y, z), n=20)
        if kind == "Pickup":
            lv.slab("PickupPads", mat["metal"], x - 0.5, y - 0.5, x + 0.5, y + 0.5, z, z + 0.08)
    for k, zname in CFG.get("zones", {}).items():
        for r in by(k):
            if k == "pit":
                z0, z1 = H["pit"], (CFG.get("water") if zname == "Water" else CFG.get("ceiling", H["wall"]))
                add_zone(mk, zname, r.x0, r.y0, r.x1, r.y1, z0, z1)
            else:
                add_zone(mk, zname, r.x0 - 3, r.y0 - 3, r.x1 + 3, r.y1 + 3, H["pit"], CFG.get("solid_bunker", 4) + 3)

    web["zones"] = WEB_ZONES
    web["cols"] = lv.cols
    os.makedirs(os.path.join(ROOT, "export", "web"), exist_ok=True)
    with open(os.path.join(ROOT, "export", "web", f"{NAME}_level.json"), "w") as fh:
        json.dump(web, fh, separators=(",", ":"))

    objs = lv.build(coll)
    for o in objs.values():
        box_uvs(o)
    stats ={"size_m": [round(W, 1), round(D, 1)], "tris": {k: L.tri_count(o) for k, o in objs.items()},
             "markers": counts, "notes": notes}
    print("MAP_STATS", json.dumps(stats))
    with open(os.path.join(ROOT, "export", f"{NAME}_stats.json"), "w") as fh:
        json.dump(stats, fh, indent=2)

    bpy.ops.object.select_all(action="DESELECT")
    for o in list(coll.objects) + list(mk.objects):
        o.select_set(True)
    out = os.path.join(ROOT, "export", "godot", "maps", f"{NAME}_blockout.glb")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", use_selection=True, export_yup=True)
    os.makedirs(os.path.join(ROOT, "blender", "source"), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(ROOT, "blender", "source", f"{NAME}_blockout.blend"))
    if "norender" not in ARGS:
        render_views(sc, mk, objs)


def render_views(sc, mk, objs):
    # lighting per theme: Relay a 70s amber sunset, Spindle a dark station lit by neon, Cistern plant fluorescents
    L.setup_render(sc, 1800, 1220, bg={"relay": 0xD9946A, "spindle": 0x0A0814, "cistern": 0xB4C0C4, "confetti": 0xF4F0FF, "halcyon": 0xCFE9F7, "starlite": 0x7A3A78, "coralline": 0x0B2A3A}[NAME])
    sc.world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.9
    sun = bpy.data.lights.new("Sun", "SUN")
    sun.energy = 4.5 if NAME != "spindle" else 2.0
    sun.color = L.hex_rgb({"relay": 0xFFD7B0, "spindle": 0xDDE8FF, "cistern": 0xE8F4FF, "confetti": 0xFFF6EA, "halcyon": 0xF4FAFF, "starlite": 0xFFC89A, "coralline": 0xB9E6D6}[NAME])
    sun.angle = math.radians(3)
    if NAME == "confetti":       # flat, bright mall light: softer sun and shadows, less fill so pastels keep their colour
        sun.energy, sun.angle = 2.8, math.radians(12)
        sc.world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.6
    so = bpy.data.objects.new("Sun", sun)
    sc.collection.objects.link(so)
    so.rotation_euler = (math.radians(55), 0, math.radians(-125))
    if NAME == "spindle":        # interior lights so the station reads with the ceiling on
        for x in (-20, 0, 20):
            for y in (-10, 10):
                p = bpy.data.lights.new("Lamp", "POINT"); p.energy = 1500; p.use_shadow = False
                p.color = L.hex_rgb(0xFF5AC8 if (x // 20 + (y > 0)) % 2 else 0x5AE8FF)
                po = bpy.data.objects.new("Lamp", p); sc.collection.objects.link(po); po.location = (x, y, 6.5)

    src = os.path.join(ROOT, "blender", "source", "spaceman_mk2.blend")
    with bpy.data.libraries.load(src, link=False) as (fr, to):
        to.objects = [n for n in fr.objects if n in ("Mk2_Body", "Helmet_Slot")]
    body = next(o for o in to.objects if o.name.startswith("Mk2_Body"))
    helm = next(o for o in to.objects if o.name.startswith("Helmet_Slot"))
    team_mats = {"Ember": L.material("M_Team_EmberSuit", 0xE8642A, rough=0.45),
                 "Tide": L.material("M_Team_TideSuit", 0x2F7FD6, rough=0.45)}
    figs = L.new_collection("Figures")
    for e in mk.objects:
        if e.name.startswith("Spawn_") and e.name.endswith(("_01", "_03", "_05", "_07")):
            team = e.name.split("_")[1]
            for src_ob in (body, helm):
                o = src_ob.copy(); o.data = src_ob.data.copy(); o.modifiers.clear(); o.parent = None
                o.hide_render = False
                for i, sl in enumerate(o.material_slots):
                    if sl.material and sl.material.name.startswith("M_Team"):
                        o.data.materials[i] = team_mats[team]
                base = Matrix.Translation(e.location) @ Matrix.Rotation(e.rotation_euler.z + math.pi, 4, "Z")
                o.matrix_world = base @ (src_ob.matrix_world if src_ob is helm else Matrix.Identity(4))
                figs.objects.link(o)

    roof = [o for k, o in objs.items() if k in ("Ceiling-col", "AtriumGlass-col")]
    for o in roof:
        o.hide_render = True
    cam = L.camera("Top", (0, 0, 80), (0, 0, 0), ortho=max(W, D * 1800 / 1220) + 4)
    cam.rotation_euler = (0, 0, 0)
    L.render(os.path.join(ROOT, "renders", f"{NAME}_top.png"))
    cam.data.type = "PERSP"; cam.data.lens = 24
    cam.location = (-0.65 * W, -0.8 * D, 0.46 * W); L.look_at(cam, (0, 0, 0))
    L.render(os.path.join(ROOT, "renders", f"{NAME}_aerial.png"))
    for o in roof:
        o.hide_render = False
    views = {
        "relay": [("ember_deck", (-25.0, 6.5, 4.7), (0, 0, 2.2)), ("dish_pit", (-6.0, 19.5, 1.65), (2.0, 15.5, -0.6))],
        "spindle": [("dock", (-W / 2 + 3, 0.5, 2.7), (0, 0, 0.0)), ("atrium", (-3, 11.0, 4.4), (1.0, 0, -1.5))],
        "cistern": [("intake", (-W / 2 + 4, 1.0, 4.7), (0, 0, 0.5)), ("channel", (-5.0, -8.0, 1.6), (0, 3.0, -0.8))],
        "confetti": [("stage", (-W / 2 + 3, 1.5, 3.7), (0, 0, 1.2)), ("pink_steps", (-6.0, 12.5, 1.65), (-14.0, 14.0, 1.5))],
        "halcyon": [("ember_pod", (-W / 2 + 3, 1.5, 4.7), (0, 0, 1.2)), ("dome_floor", (-9.0, -9.0, 1.65), (0, 0, 0))],
        "starlite": [("ember_wing", (-W / 2 + 3, 1.5, 4.7), (0, 0, 1.5)), ("lounge", (-9.0, -7.0, 1.65), (0, 0, 1.0))],
        "coralline": [("coral_grotto", (-W / 2 + 3, 0.5, 1.7), (0, 0, 1.0)), ("pool", (-9.0, -9.0, 1.65), (0, 0, 0))],
    }[NAME]
    cam.data.lens = 22
    for tag, loc, tgt in views:
        cam.location = loc; L.look_at(cam, tgt)
        L.render(os.path.join(ROOT, "renders", f"{NAME}_{tag}.png"))


main()
