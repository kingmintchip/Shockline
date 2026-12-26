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
NAME = next((a for a in ARGS if a in ("relay", "spindle", "cistern", "confetti", "halcyon", "starlite", "coralline", "kosmograd", "gunmetal", "whirligig", "lumen", "palmside")), "relay")

# heights in metres, from the plans' key. Every number here is a GUESS to tune in play.
BASE_H = {"pit": -2.0, "cover": 1.3, "catwalk": 2.75, "deck": 3.0, "tower": 3.0, "roof": 6.5,
          "wall": 9.0, "pillar": 4.5, "tall_crate": 2.2, "step": 1.0, "upper": 6.0}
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
    # Googie motor court: 1.5 m lounge trench, 3 m motel decks, canopies and the rocket sign's star. Dressed in dress_googie.
    # Jump pads go on the side of the star their plan mark is on, and pickups drawn on a canopy or the star sit on it.
    "starlite": {"title": "Starlite Motor Court", "H": {"pit": -1.5, "deck": 3.0, "catwalk": 3.0, "wall": 8.0, "pillar": 3.0},
                 "ramps_to_catwalks": True, "zones": {"pit": "Hill"}, "pad_side_by_mark": True, "catwalk_pickups": True,
                 "dress": "googie"},
    # Nouveau Organic undersea resort: a 1 m flooded pit (half speed, muffled sound), a 2.5 m tower top over it reached by
    # current tubes (jump pads) and spiral ramps, under a 7.5 m ceiling with a stained-glass dome over the pit. Dressed in dress_nouveau.
    "coralline": {"title": "Coralline", "H": {"pit": -1.0, "catwalk": 2.5, "wall": 7.5, "pillar": 4.0}, "ceiling": 7.5,
                  "glass_over_pit": True, "water": -0.2, "water_speed": 0.5, "underwater": True,
                  "ramps_to_catwalks": True, "zones": {"pit": "Water"}, "pad_side_by_mark": True, "catwalk_pickups": True,
                  "dress": "nouveau"},
    # Cosmic-modernist space campus: a 2 m test trench under a saucer whose rim (3 m) and roof (6 m) make the centre
    # room's upper floors; 3 m lab decks and a 3 m gantry. Pillars run up to the underside of the saucer roof.
    "kosmograd": {"title": "Kosmograd", "H": {"pit": -2.0, "deck": 3.0, "catwalk": 3.0, "upper": 6.0, "wall": 9.0, "pillar": 5.7},
                  "ramps_to_catwalks": True, "zones": {"pit": "Hill"}, "pad_side_by_mark": True, "catwalk_pickups": True,
                  "dress": "cosmo"},
    # Metalheart server core: a 3 m shaft with a floating platform (3 m) reached by jump pads from the shaft floor, galleries
    # and bridges at 3 m, upper decks and high bridges at 6 m. Racks (pillars) stop at 2.7 m so they fit under a gallery.
    # pad_rise: each jump pad throws you high enough for the platform it serves, whatever floor it stands on.
    "gunmetal": {"title": "Gunmetal", "H": {"pit": -3.0, "deck": 3.0, "catwalk": 3.0, "upper": 6.0, "wall": 9.0, "pillar": 2.7},
                 "ramps_to_catwalks": True, "zones": {"pit": "Hill"}, "pad_side_by_mark": True, "catwalk_pickups": True,
                 "pad_rise": True, "floating_centre": True, "dress": "metalheart"},
    # Factory Pomo gadget factory: a 2.5 m goo vat (floods on a timer, see world.js), 3 m rim catwalks, docks and pipe
    # galleries. Stack columns (pillars) run full height. pad_rise: the vat-floor spring pads throw you up onto the rims.
    "whirligig": {"title": "Whirligig Works", "H": {"pit": -2.5, "deck": 3.0, "catwalk": 3.0, "wall": 9.0, "pillar": 9.0},
                  "ramps_to_catwalks": True, "zones": {"pit": "Hill"}, "pad_side_by_mark": True, "catwalk_pickups": True,
                  "pad_rise": True, "dress": "wacky"},
    # Utopian Scholastic school: the Time Capsule pit (2.5 m) under a floating 6 m observatory, a 3 m balcony ring, the
    # Hall of Maps (3 m) and two 3 m flag decks. The orrery planets that orbit the rotunda are moving boxes in world.js.
    # pit_first: a pickup drawn in the pit sits in the pit even though the observatory hangs over it.
    "lumen": {"title": "Lumen Academy", "H": {"pit": -2.5, "deck": 3.0, "catwalk": 3.0, "upper": 6.0, "wall": 9.0},
              "ramps_to_catwalks": True, "zones": {"pit": "Hill"}, "catwalk_pickups": True,
              "pad_rise": True, "floating_centre": True, "pit_first": True, "hill_top": 2.0, "dress": "scholastic"},
    # Vaporwave mall: a 2.5 m sunken food court under a 6 m skylight bridge (reached by two glass lifts, i.e. jump pads
    # on the food court floor), a 3 m gallery ring and two 3 m base decks. The shop grates that swap every 45 s are
    # timed collision boxes in world.js (look.shutters), not part of the plan.
    "palmside": {"title": "Palmside Galleria", "H": {"pit": -2.5, "deck": 3.0, "catwalk": 3.0, "upper": 6.0, "wall": 9.0},
                 "ramps_to_catwalks": True, "zones": {"pit": "Hill"}, "catwalk_pickups": True,
                 "pad_rise": True, "floating_centre": True, "hill_top": 2.0, "dress": "vapor"},
}
CFG = MAPS[NAME]
H = dict(BASE_H, **CFG["H"])
SVG = os.path.join(ROOT, "reference", f"map-{NAME}.svg")

FILL = {"#3b3550": "ground", "#1d2a44": "pit", "#857aa0": "ramp", "#9b8fb8": "catwalk",
        "#d9cfb8": "deck", "#f2e6cc": "bunker", "#6c6488": "cover", "#160c24": "wall",
        "#e8642a": "trim_ember", "#2f7fd6": "trim_tide", "#c4b8dc": "upper"}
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
    floor = bpy.data.materials.get("M_Grey_Floor")
    if THEME in ("googie", "cosmo", "scholastic", "wacky", "vapor") and floor:   # facades and murals on the sides only; the roofs are concrete walkways
        for p in me.polygons:
            mat = me.materials[p.material_index] if me.materials else None
            if mat and mat.name in ("M_Grey_Deck", "M_Googie_DeckTide", "M_Cosmo_DeckTide", "M_Schol_DeckTide", "M_Wacky_DeckTide", "M_Vapor_DeckTide") and p.normal.z > 0.5:
                if floor.name not in me.materials:
                    me.materials.append(floor)
                p.material_index = list(me.materials).index(floor)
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
    level = {"tower": H["tower"], "deck": H["deck"], "catwalk": H["catwalk"], "upper": H["upper"], "pit": H["pit"], "ground": 0.0}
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
    # An opening is left wherever a jump pad throws you up onto the balcony (PAD_GAPS).
    for c in catwalks:
        t = H["catwalk"]
        y = c.y1 - 0.08 if c.cy < D / 2 else c.y0 + 0.08
        col = memphis_mat("red" if c.cy < D / 2 else "cobalt")
        gaps = [(g[0], g[2]) for g in PAD_GAPS if g[1] - 0.2 <= y <= g[3] + 0.2]
        for x0, x1 in open_spans(c.x0, c.x1, gaps):
            n = max(2, round((x1 - x0) / 0.6))
            pts = [bl(x0 + (x1 - x0) * i / n, y, t + (1.0 if i % 2 else 0.35)) for i in range(n + 1)]
            for p, q in zip(pts, pts[1:]):
                beam("Balustrades", col, p, q, 0.045)
            beam("Balustrades", memphis_mat("ink"), bl(x0, y, t + 1.02), bl(x1, y, t + 1.02), 0.05)
            lv.slab("Balustrades-col", mat["metal"], x0 - 0.05, y - 0.05, x1 + 0.05, y + 0.05, t, t + 1.07, visual=False)


# ------------------------------------------------------------------ Y2K dressing (Halcyon Expo)
# Synthesis for the 2001 tech pavilion: candy plastics over chrome and gloss white, frosted acrylic walls you can see
# silhouettes through (they still block movement and bullets), a pearly bubble dome over the sunken floor.
Y2K = CFG.get("dress") == "y2k"
Y2KC = {"tangerine": 0xFF8A1F, "sea": 0x2FA4D9, "grape": 0x8B5CC4, "lime": 0x9BD630, "silver": 0xC9CED6,
        "white": 0xF6F8FA, "ink": 0x1B2430, "pearl": 0xEADFF7, "frost": 0xDCEBF5, "chrome": 0xE4E8EE}


def y2k_mat(name, rough=0.16, metal=0.0, alpha=1.0, emissive=0.0, tag=""):
    return L.material(f"M_Y2K_{name.title()}{tag}", Y2KC[name], rough=rough, metal=metal, alpha=alpha, emissive=emissive)


def rbox(lv, part, m, cx, cy, z0, w, d, h, r, seg=3):
    """Rounded box standing on z0, centred on plan point (cx, cy); w along x, d along y (plan metres)."""
    lv.builder(part).add(L._rbox, (w, h, d, r, seg), m, Matrix.Translation(bl(cx, cy, z0 + h / 2)) @ L.PROTO_TO_BL)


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


# ------------------------------------------------------------------ Googie dressing (Starlite Motor Court, synthesis)
# The greybox collision stays as it is; cover and pillars are hidden boxes inside the props, the same as Halcyon.
GOOGIE = CFG.get("dress") == "googie"
NOUVEAU = CFG.get("dress") == "nouveau"
SEARCH_Z = 10.5          # apex of the rocket sign's arches; the searchlights in world.js sit here (keep in step)


def gmat(name, color, rough=0.35, metal=0.0, emissive=0.0, alpha=1.0):
    return L.material(f"M_Googie_{name}", color, rough=rough, metal=metal, emissive=emissive, alpha=alpha)


def hring(lv, part, m, x, y, z, R, t, n=32, tilt=None, sides=6):
    """A horizontal ring (torus) around plan point (x, y) at height z."""
    lv.builder(part).add(L._torus, (R, t, n, sides), m,
                         Matrix.Translation(bl(x, y, z)) @ (tilt or Matrix.Identity(4)) @ L.PROTO_TO_BL @ Matrix.Rotation(math.pi / 2, 4, "X"))


def vring(lv, part, m, x, y, z, R, t, fx, fy, n=32, sides=6):
    """A ring standing up, facing plan direction (fx, fy)."""
    lv.builder(part).add(L._torus, (R, t, n, sides), m,
                         Matrix.Translation(bl(x, y, z)) @ face_rot(fx, fy) @ L.PROTO_TO_BL @ Matrix.Rotation(math.pi / 2, 4, "X"))


def disc(lv, part, m, x, y, z, r, fx, fy, n=28, th=0.03):
    lv.lathe(part, m, [(0, 0), (r, 0), (r, th), (0, th)], bl(x, y, z), n=n, rot=face_rot(fx, fy))


def chain(lv, part, m, pts, r):
    for a, b in zip(pts, pts[1:]):
        lv.builder(part).add(_beam, (a, b, r), m, Matrix.Identity(4), sharp_angle=20)


def rbox1(lv, part, m, cx, cy, z0, w, d, h, r):
    """rbox with a single bevel step: rounded enough at play distance, a fraction of the triangles."""
    rbox(lv, part, m, cx, cy, z0, w, d, h, r, seg=1)


def dress_googie(lv, mat, covers, pillars, catwalks, decks):
    tang, turq, pink = gmat("Tangerine", 0xFF7A3D, 0.3), gmat("Turquoise", 0x2BB3B1, 0.3), gmat("Flamingo", 0xF27BA5, 0.3)
    cream, gold = gmat("Cream", 0xF6EBD2, 0.45), gmat("Gold", 0xF2B53A, 0.3, 0.35)
    chrome = gmat("Chrome", 0xD6DBE2, 0.22, 0.35)
    tire, glass = gmat("Tire", 0x1E1630, 0.7), gmat("CarGlass", 0x9EE3E0, 0.1, 0.2, alpha=0.55)
    n_pink, n_turq = gmat("NeonPink", 0xF27BA5, emissive=3.0), gmat("NeonTurq", 0x2BB3B1, emissive=3.0)
    n_tang, n_gold = gmat("NeonTang", 0xFF7A3D, emissive=3.0), gmat("NeonGold", 0xF2B53A, emissive=3.0)
    pool = gmat("PoolWater", 0x5FD8E0, 0.05, emissive=0.6)
    cx, cy = W / 2, D / 2
    pylon = next((r for r in pillars if r.contains(cx, cy)), None)
    signs = [r for r in pillars if r is not pylon and max(r.w, r.h) > 1.5]
    cols = [r for r in pillars if r is not pylon and r not in signs]
    # ---- the rocket sign: four upswept boomerang arches from the diner columns meet over the star, the rocket on top
    apex = bl(cx, cy, SEARCH_Z)
    for c in cols:
        a = bl(c.cx, c.cy, H["pillar"])
        pts = []
        for k in range(17):
            t = k / 16
            p = a.lerp(apex, t)
            p.z = H["pillar"] + (SEARCH_Z - H["pillar"]) * (1 - (1 - t) ** 2.2)
            pts.append(p)
        chain(lv, "RocketArches", cream, pts, 0.24)
        chain(lv, "RocketArches", n_pink, [p + Vector((0, 0, -0.27)) for p in pts[1:-1]], 0.06)
        lv.lathe("DinerColumns", chrome, [(0, 0), (0.5, 0), (0.42, 0.2), (0.38, H["pillar"]), (0, H["pillar"])], bl(c.cx, c.cy, 0), n=14)
        for z in (0.9, 1.8):
            hring(lv, "DinerColumns", n_gold, c.cx, c.cy, z, 0.42, 0.05, 14, sides=4)
    lv.lathe("Rocket", chrome, [(0, -0.6), (1.5, -0.6), (1.5, -0.3), (1.0, 0.0), (0, 0.0)], apex, n=32)   # the saddle
    body = [(0, 0), (0.75, 0), (1.05, 0.7), (1.15, 2.2), (1.05, 3.6), (0, 3.6)]
    lv.lathe("Rocket", cream, body, apex, n=32)
    lv.lathe("Rocket", tang, [(0, 3.6), (1.05, 3.6), (0.85, 4.6), (0.45, 5.6), (0.0, 6.5)], apex, n=32)
    hring(lv, "Rocket", n_pink, cx, cy, SEARCH_Z + 1.2, 1.12, 0.07, 32)
    hring(lv, "Rocket", gold, cx, cy, SEARCH_Z + 2.4, 2.4, 0.08, 40, tilt=Matrix.Rotation(0.35, 4, "Y"))
    for fx, fy in ((1, 0), (-1, 0), (0, 1), (0, -1)):         # four swept fins in turquoise
        x0, x1 = (cx + 0.8, cx + 2.3) if fx > 0 else (cx - 2.3, cx - 0.8)
        y0, y1 = (cy + 0.8, cy + 2.3) if fy > 0 else (cy - 2.3, cy - 0.8)
        z = SEARCH_Z
        if fy == 0:
            tops = (z + 2.6, z + 0.6, z + 0.6, z + 2.6) if fx > 0 else (z + 0.6, z + 2.6, z + 2.6, z + 0.6)
            lv.slab("Rocket", turq, x0, cy - 0.07, x1, cy + 0.07, z - 0.4, z, tops)
        else:
            tops = (z + 2.6, z + 2.6, z + 0.6, z + 0.6) if fy > 0 else (z + 0.6, z + 0.6, z + 2.6, z + 2.6)
            lv.slab("Rocket", turq, cx - 0.07, y0, cx + 0.07, y1, z - 0.4, z, tops)
    for sx in (-1.6, 1.6):                                      # searchlight drums (beams in world.js)
        lv.lathe("Searchlights", chrome, [(0, 0), (0.5, 0), (0.55, 0.7), (0, 0.7)], bl(cx + sx, cy, SEARCH_Z - 0.6), n=20)
        disc(lv, "Searchlights", gmat("Lens", 0xFFF6DA, emissive=4.0), cx + sx, cy, SEARCH_Z + 0.12, 0.48, 0, 0, th=0.02)
    # ---- the star: a gold starburst round the platform edge, the pylon a chrome mast with orbit rings
    star = next((r for r in catwalks if r.contains(cx, cy)), None)
    if star:
        t = H["catwalk"]
        for k in range(12):
            a = 2 * math.pi * k / 12
            L_ = 2.9 if k % 2 == 0 else 2.1
            p = bl(cx + L_ * math.cos(a), cy + L_ * math.sin(a), t - 0.16)
            chain(lv, "Starburst", gold, [bl(cx, cy, t - 0.16), p], 0.07)
            lv.lathe("Starburst", n_gold, sphere_prof(0.12, -0.12, 4), p, n=6)
    if pylon:
        lv.lathe("Pylon", chrome, [(0, 0), (0.55, 0), (0.45, 0.3), (0.4, H["pillar"]), (0, H["pillar"])], bl(cx, cy, H["pit"]), n=16)
        for z, R_ in ((-0.4, 0.8), (0.6, 0.7), (1.6, 0.8)):
            hring(lv, "Pylon", n_turq if z > 0 else n_tang, cx, cy, z, R_, 0.05, 18, sides=4, tilt=Matrix.Rotation(0.5 * (1 if z > 0.5 else -1), 4, "X"))
    # ---- canopies: pink neon tubes under both long edges and a swept fin where each canopy leaves its wing
    for r in catwalks:
        if r is star:
            continue
        t = H["catwalk"]
        along_x = r.w > r.h
        for side in (0, 1):
            if along_x:
                y = r.y0 - 0.03 if side == 0 else r.y1 + 0.03
                chain(lv, "CanopyNeon", n_pink, [bl(r.x0 + 0.2, y, t - 0.2), bl(r.x1 - 0.2, y, t - 0.2)], 0.05)
            else:
                x = r.x0 - 0.03 if side == 0 else r.x1 + 0.03
                chain(lv, "CanopyNeon", n_pink, [bl(x, r.y0 + 0.2, t - 0.2), bl(x, r.y1 - 0.2, t - 0.2)], 0.05)
        wing = min(decks, key=lambda d: min(abs(d.x1 - r.x0), abs(d.x0 - r.x1)) + abs(d.cy - r.cy) * 0.01) if decks else None
        if wing and along_x:
            at_left = abs(wing.x1 - r.x0) < abs(wing.x0 - r.x1)
            outer = r.y0 if r.cy < cy else r.y1
            fy0, fy1 = (outer - 0.16, outer) if r.cy < cy else (outer, outer + 0.16)
            fx0, fx1 = (r.x0, r.x0 + 4.0) if at_left else (r.x1 - 4.0, r.x1)
            tops = (t + 4.5, t + 0.3, t + 0.3, t + 4.5) if at_left else (t + 0.3, t + 4.5, t + 4.5, t + 0.3)
            lv.slab("CanopyFins", cream, fx0, fy0, fx1, fy1, t, t + 0.3, tops)
            ex = fx0 if at_left else fx1
            chain(lv, "CanopyFins", n_turq if r.cx > cx else n_tang, [bl(ex, (fy0 + fy1) / 2, t + 4.5), bl(fx1 if at_left else fx0, (fy0 + fy1) / 2, t + 0.3)], 0.06)
    # ---- motel wings: neon roof line along the front and a starburst sign pole on the back
    for d in decks:
        team = n_tang if d.cx < cx else n_turq
        fx_ = d.x1 + 0.04 if d.cx < cx else d.x0 - 0.04
        chain(lv, "MotelNeon", team, [bl(fx_, d.y0 + 0.3, H["deck"] + 0.06), bl(fx_, d.y1 - 0.3, H["deck"] + 0.06)], 0.06)
        # on the back corner of the deck, clear of the spawns in the middle of the wing (point symmetric)
        px = d.x0 + 0.6 if d.cx < cx else d.x1 - 0.6
        py = d.y0 + 0.8 if d.cx < cx else d.y1 - 0.8
        lv.lathe("MotelSigns", chrome, [(0, 0), (0.16, 0), (0.12, 6.0), (0, 6.0)], bl(px, py, H["deck"]), n=12)
        lv.slab("MotelSigns-col", mat["wall"], px - 0.2, py - 0.2, px + 0.2, py + 0.2, H["deck"], H["deck"] + 6.0, visual=False)
        z = H["deck"] + 6.0
        lv.lathe("MotelSigns", gold, sphere_prof(0.3, -0.3), bl(px, py, z), n=14)
        for k in range(8):
            a = 2 * math.pi * k / 8
            L_ = 1.4 if k % 2 == 0 else 0.9
            q = Vector((0, -L_ * math.cos(a), L_ * math.sin(a)))   # a starburst in the plane facing the middle
            chain(lv, "MotelSigns", team, [bl(px, py, z), bl(px, py, z) + q], 0.06)
    # ---- vacancy signs: a flagstone plinth, a chrome pole and a pink neon arrow pointing to the nearer wing
    for r in signs:
        rbox1(lv, "VacancySigns", mat["wall"], r.cx, r.cy, 0, r.w, r.h, H["pillar"], 0.08)
        lv.lathe("VacancySigns", chrome, [(0, 0), (0.14, 0), (0.14, 3.2), (0, 3.2)], bl(r.cx, r.cy, H["pillar"]), n=12)
        s_ = -1 if r.cx < cx else 1
        z = H["pillar"] + 2.4
        rbox1(lv, "VacancySigns", gmat("Indigo", 0x2A2457, 0.5), r.cx - s_ * 0.1, r.cy, z - 0.55, 0.12, 3.4, 1.3, 0.05)
        y0, y1 = r.cy - 1.3, r.cy + 1.0
        xa = r.cx - s_ * 0.2
        chain(lv, "VacancySigns", n_pink, [bl(xa, r.cy + s_ * 1.2, z), bl(xa, r.cy - s_ * 1.0, z)], 0.07)
        tip = bl(xa, r.cy - s_ * 1.4, z)
        chain(lv, "VacancySigns", n_pink, [bl(xa, r.cy - s_ * 0.8, z + 0.45), tip, bl(xa, r.cy - s_ * 0.8, z - 0.45)], 0.07)
    # ---- cover props
    car_cols = [pink, turq, tang, cream]
    for i, (r, on) in enumerate(covers):
        px, pz = r.cx - cx, r.cy - cy
        long_, short = max(r.w, r.h), min(r.w, r.h)
        along_x = r.w >= r.h
        hc = H["cover"]
        if 3.0 <= abs(pz) <= 5.0 and abs(px) < 9 and long_ > 3:            # diner booths round the lounge
            out = 1 if pz > 0 else -1
            col = [turq, pink][i % 2]
            rbox1(lv, "DinerBooths", col, r.cx, r.cy, on, r.w, r.h, 0.5, 0.12)
            by_ = (r.y1 - 0.15) if out > 0 else (r.y0 + 0.15)
            rbox1(lv, "DinerBooths", col, r.cx, by_, on, r.w, 0.3, hc, 0.14)
            rbox1(lv, "DinerBooths", chrome, r.cx, by_, on + hc - 0.08, r.w + 0.04, 0.34, 0.1, 0.04)
            for k in range(int(r.w / 1.6)):
                lv.lathe("DinerBooths", chrome, [(0, 0), (0.05, 0), (0.05, 0.7), (0, 0.7)], bl(r.x0 + 0.8 + k * 1.6, r.cy - out * 0.05, on), n=6)
                lv.lathe("DinerBooths", mat["cover"], [(0, 0), (0.35, 0), (0.35, 0.05), (0, 0.05)], bl(r.x0 + 0.8 + k * 1.6, r.cy - out * 0.05, on + 0.7), n=12)
            continue
        if long_ / short >= 6 and abs(pz) > 17:                             # bowling ball returns in the lanes
            rbox1(lv, "BallReturns", tang, r.cx, r.cy, on, r.w, r.h, 0.95, 0.22)
            rbox1(lv, "BallReturns", chrome, r.cx, r.cy, on + 0.92, r.w + 0.04, r.h + 0.04, 0.06, 0.03)
            n = int(long_ / 1.2)
            for k in range(n):
                t = (k + 0.5) / n
                bx = r.x0 + r.w * t if along_x else r.cx
                by_ = r.cy if along_x else r.y0 + r.h * t
                lv.lathe("BallReturns", [turq, pink, gmat("Indigo", 0x2A2457, 0.2)][k % 3], sphere_prof(0.19, 0, 6), bl(bx, by_, on + 0.97), n=10)
            rbox1(lv, "BallReturns", chrome, r.cx, r.cy, on, 1.0 if along_x else r.w + 0.1, r.h + 0.1 if along_x else 1.0, hc, 0.35)
            continue
        if long_ / short >= 6 and abs(px) > 21:                             # reception desks in the wings
            rbox1(lv, "Desks", mat["cover"], r.cx, r.cy, on, r.w, r.h, 1.1, 0.12)
            rbox1(lv, "Desks", chrome, r.cx, r.cy, on + 1.08, r.w + 0.08, r.h + 0.08, 0.08, 0.03)
            lv.lathe("Desks", n_gold, sphere_prof(0.12, 0), bl(r.cx, r.cy, on + 1.16), n=10)
            continue
        if long_ / short >= 6:                                              # breeze-block screens round the pool
            rbox1(lv, "BreezeBlocks", cream, r.cx, r.cy, on, r.w, r.h, hc, 0.06)
            rbox1(lv, "BreezeBlocks", turq, r.cx, r.cy, on + hc - 0.12, r.w + 0.06, r.h + 0.06, 0.12, 0.04)
            n = int(long_ / 0.7)
            for k in range(n):
                t = (k + 0.5) / n
                for side in (-1, 1):
                    if along_x:
                        vring(lv, "BreezeBlocks", gold, r.x0 + r.w * t, r.cy + side * (r.h / 2 + 0.01), 0.7, 0.2, 0.035, 0, side, n=8, sides=3)
                    else:
                        vring(lv, "BreezeBlocks", gold, r.cx + side * (r.w / 2 + 0.01), r.y0 + r.h * t, 0.7, 0.2, 0.035, side, 0, n=8, sides=3)
            continue
        if long_ >= 3 and short >= 1.2:                                     # tail-fin cars in the lot
            col = car_cols[i % len(car_cols)]
            far = 1 if (r.cx - cx if along_x else r.cy - cy) > 0 else -1    # fins on the end away from the middle
            def at(u, v):  # noqa: E306  (u along the car, v across it, plan metres from its centre)
                return (r.cx + u, r.cy + v) if along_x else (r.cx + v, r.cy + u)
            L2, S2 = long_ / 2, short / 2
            w_, d_ = (r.w, r.h)
            rbox1(lv, "Cars", col, r.cx, r.cy, on + 0.25, w_, d_, 0.6, 0.25)
            cx_, cy_ = at(-far * 0.2, 0)
            rbox1(lv, "Cars", glass, cx_, cy_, on + 0.8, (long_ * 0.45 if along_x else short * 0.8), (short * 0.8 if along_x else long_ * 0.45), 0.5, 0.2)
            rbox1(lv, "Cars", cream, cx_, cy_, on + 1.22, (long_ * 0.42 if along_x else short * 0.76), (short * 0.76 if along_x else long_ * 0.42), 0.1, 0.05)
            for v in (-S2 + 0.12, S2 - 0.12):                               # tail fins
                a0, a1 = at(far * (L2 - 1.3), v), at(far * L2, v)
                xs, ys = sorted((a0[0], a1[0])), sorted((a0[1], a1[1]))
                hi, lo = on + 1.3, on + 0.85
                if along_x:
                    tops = (lo, hi, hi, lo) if far > 0 else (hi, lo, lo, hi)
                    lv.slab("Cars", col, xs[0], ys[0] - 0.06, xs[1], ys[0] + 0.06, on + 0.8, on + 0.85, tops)
                else:
                    tops = (lo, lo, hi, hi) if far > 0 else (hi, hi, lo, lo)
                    lv.slab("Cars", col, xs[0] - 0.06, ys[0], xs[0] + 0.06, ys[1], on + 0.8, on + 0.85, tops)
                tx, ty = at(far * (L2 - 0.15), v)
                lv.lathe("Cars", gmat("TailLight", 0xFF3A3A, emissive=2.5), sphere_prof(0.09, 0), bl(tx, ty, on + 0.95), n=10)
            for u in (-L2 + 0.8, L2 - 0.8):
                for v in (-S2, S2):
                    wx, wy = at(u, v)
                    if along_x:
                        vring(lv, "Cars", tire, wx, wy, on + 0.3, 0.22, 0.09, 0, 1, n=12, sides=5)
                    else:
                        vring(lv, "Cars", tire, wx, wy, on + 0.3, 0.22, 0.09, 1, 0, n=12, sides=5)
            for u in (-L2, L2):
                bx, by_ = at(u, 0)
                rbox1(lv, "Cars", chrome, bx, by_, on + 0.3, (0.14 if along_x else short + 0.06), (short + 0.06 if along_x else 0.14), 0.2, 0.06)
            continue
        if long_ <= 1.2:                                                    # atomic gas pumps
            lv.lathe("GasPumps", chrome, [(0, 0), (0.45, 0), (0.45, 0.1), (0.36, 0.15), (0.36, 1.0), (0.28, 1.15), (0, 1.15)], bl(r.cx, r.cy, on), n=12)
            rbox1(lv, "GasPumps", tang, r.cx, r.cy, on + 0.15, 0.66, 0.66, 0.75, 0.25)
            hring(lv, "GasPumps", gold, r.cx, r.cy, on + 0.55, 0.5, 0.035, 16, tilt=Matrix.Rotation(0.5, 4, "X"), sides=4)
            hring(lv, "GasPumps", gold, r.cx, r.cy, on + 0.55, 0.5, 0.035, 16, tilt=Matrix.Rotation(-0.5, 4, "Y"), sides=4)
            lv.lathe("GasPumps", n_turq, sphere_prof(0.2, 0, 6), bl(r.cx, r.cy, on + 1.12), n=10)
            continue
        rbox1(lv, "Counters", mat["cover"], r.cx, r.cy, on, r.w, r.h, hc, 0.15)
        rbox1(lv, "Counters", chrome, r.cx, r.cy, on + hc - 0.06, r.w + 0.05, r.h + 0.05, 0.06, 0.03)
    # ---- kidney pools in the pool courts (flat, walkable, just above the floor)
    for sx in (-1, 1):
        px, py = cx - sx * 15.2, cy + sx * 5.6
        for dx, dy, rr in ((-0.7, 0.2, 1.3), (0.8, -0.1, 0.95)):
            lv.lathe("Pools", pool, [(0, 0), (rr, 0), (rr, 0.015), (0, 0.015)], bl(px + dx, py + dy, 0.0), n=24)
            hring(lv, "Pools", cream, px + dx, py + dy, 0.0, rr + 0.04, 0.05, 24, sides=3)


# ------------------------------------------------------------------ Nouveau Organic dressing (Coralline, synthesis)
def nmat(name, color, rough=0.5, metal=0.0, emissive=0.0, alpha=1.0):
    return L.material(f"M_Nouveau_{name}", color, rough=rough, metal=metal, emissive=emissive, alpha=alpha)


def jellyfish(lv, x, y, z, R, tendril, glow, phase=0.0):
    bell = [(R * math.sin(math.pi / 2 * k / 8), 0.8 * R * math.cos(math.pi / 2 * k / 8)) for k in range(8, -1, -1)]
    lv.lathe("Jellyfish", glow, [(0, 0)] + bell[:-1] + [(0, 0.8 * R)], bl(x, y, z), n=14)
    lv.lathe("Jellyfish", nmat("JellyRim", 0xFFE1C4, emissive=2.0), [(R * 0.98, -0.04), (R * 1.04, 0.0), (R * 0.98, 0.06)], bl(x, y, z), n=14)
    for k in range(7):
        a = 2 * math.pi * k / 7 + phase
        rr = R * (0.65 if k % 2 else 0.35)
        pts = [bl(x + rr * math.cos(a) + 0.12 * math.sin(j * 0.9 + k), y + rr * math.sin(a) + 0.12 * math.cos(j * 0.9 + k), z - j * tendril / 5)
               for j in range(6)]
        chain(lv, "Jellyfish", glow, pts, 0.03)


def dress_nouveau(lv, mat, covers, pillars, catwalks, ramps, walls, pads):
    pearl, gold = nmat("Pearl", 0xF3EDE2, 0.45), nmat("GoldLeaf", 0xC9A23A, 0.3, 0.45)
    coral, teal = nmat("Coral", 0xFF7A5C, 0.4), nmat("Abalone", 0x1F8A8A, 0.3, 0.2)
    seaglass = nmat("SeaGlass", 0x8FD3B6, 0.05, 0.1, alpha=0.28)
    amber = nmat("JellyAmber", 0xFFC79A, emissive=2.2)
    kelp, urchin = nmat("Kelp", 0x3E7F69, 0.7), nmat("Urchin", 0x5A6FB0, 0.4)
    deep = nmat("DeepWindow", 0x0B3F52, 0.05, emissive=0.9)
    glow_c, glow_t = nmat("GlowCoral", 0xFF7A5C, emissive=2.2), nmat("GlowAbalone", 0x1F8A8A, emissive=2.6)
    shell = mat["cover"]; mosaic = mat["ramp"]; verd = mat["metal"]
    cx, cy = W / 2, D / 2
    top = CFG["ceiling"]
    # ---- the tower top: a gold scalloped lip, bone columns under it are the catwalk posts (verdigris)
    tower = next((r for r in catwalks if r.contains(cx, cy)), None)
    if tower:
        t = H["catwalk"]
        lv.slab("TowerLip", gold, tower.x0 - 0.05, tower.y0 - 0.05, tower.x1 + 0.05, tower.y1 + 0.05, t - 0.22, t - 0.02)
        for k in range(int(tower.w / 0.75)):                        # scallops hanging under the long edges
            x = tower.x0 + 0.375 + k * 0.75
            for y in (tower.y0 - 0.05, tower.y1 + 0.05):
                lv.lathe("TowerLip", gold, sphere_prof(0.32, -0.32, 6)[:4], bl(x, y, t - 0.22), n=8, rot=Matrix.Rotation(math.pi, 4, "X"))
    # ---- current tubes: sea-glass tubes from the pit floor, gold rings, rising bubbles are animated in world.js
    for (x, y, z) in pads:
        lv.lathe("CurrentTubes", seaglass, [(1.05, 0), (1.05, 3.2)], bl(x, y, z), n=20)
        for zz in (0.05, 1.6, 3.15):
            hring(lv, "CurrentTubes", gold, x, y, z + zz, 1.08, 0.07, 20, sides=4)
        for k in range(4):
            a = math.pi / 4 + k * math.pi / 2
            chain(lv, "CurrentTubes", verd, [bl(x + 1.1 * math.cos(a), y + 1.1 * math.sin(a), z), bl(x + 1.1 * math.cos(a), y + 1.1 * math.sin(a), z + 3.2)], 0.05)
    # ---- spiral ramps: verdigris handrails on whale-rib posts
    for r, lo, hi, ux, uy in ramps:
        for side in (0, 1):
            if ux:
                y = r.y0 + 0.06 if side == 0 else r.y1 - 0.06
                xa, xb = (r.x0, r.x1) if ux > 0 else (r.x1, r.x0)
                a, b = bl(xa, y, lo + 1.0), bl(xb, y, hi + 1.0)
            else:
                x = r.x0 + 0.06 if side == 0 else r.x1 - 0.06
                ya, yb = (r.y0, r.y1) if uy > 0 else (r.y1, r.y0)
                a, b = bl(x, ya, lo + 1.0), bl(x, yb, hi + 1.0)
            chain(lv, "RampRails", verd, [a, b], 0.04)
            # collision: a stepped wall under the handrail, flush with the ramp at the low end of each step and
            # running 7 cm past each end post, so the whole railing stops you (tools/qa/rails.mjs checks it)
            steps, e = 8, 0.07
            for k in range(steps):
                f0, f1 = k / steps, (k + 1) / steps
                z0, z1 = lo + (hi - lo) * f0, lo + (hi - lo) * f1
                if ux:
                    x0, x1 = sorted((xa + (xb - xa) * f0, xa + (xb - xa) * f1))
                    x0, x1 = (x0 - e if k == 0 or k == steps - 1 else x0), (x1 + e if k == 0 or k == steps - 1 else x1)
                    lv.slab("RampRails-col", verd, x0, y - e, x1, y + e, min(z0, z1), max(z0, z1) + 1.05, visual=False)
                else:
                    y0, y1 = sorted((ya + (yb - ya) * f0, ya + (yb - ya) * f1))
                    y0, y1 = (y0 - e if k == 0 or k == steps - 1 else y0), (y1 + e if k == 0 or k == steps - 1 else y1)
                    lv.slab("RampRails-col", verd, x - e, y0, x + e, y1, min(z0, z1), max(z0, z1) + 1.05, visual=False)
            for k in range(4):
                p = a.lerp(b, k / 3)
                chain(lv, "RampRails", shell, [p - Vector((0, 0, 1.0 - 0.05)), p], 0.06)
    # ---- bone columns: fluted shell plaster with knuckles and a gold collar
    for r in pillars:
        rad = min(r.w, r.h) / 2
        prof = [(0, 0), (rad * 1.05, 0)]
        for k in range(1, 9):
            z = H["pillar"] * k / 8
            prof.append((rad * (0.78 if k % 2 else 0.98), z))
        prof += [(0, H["pillar"])]
        lv.lathe("BoneColumns", shell, prof, bl(r.cx, r.cy, 0), n=10)
        hring(lv, "BoneColumns", gold, r.cx, r.cy, 1.3, rad * 0.95, 0.05, 12, sides=4)
        lv.lathe("BoneColumns", amber, sphere_prof(0.16, 0, 5), bl(r.cx, r.cy, H["pillar"]), n=8)
    # ---- whale-rib arches in every opening of the atrium walls
    atrium = [r for r in walls if max(r.w, r.h) < 9 and min(r.w, r.h) <= 0.7 and abs(r.cx - cx) < 14 and abs(r.cy - cy) < 14]
    seen = set()
    for a in atrium:
        for b in atrium:
            if a is b:
                continue
            horiz = a.w > a.h and b.w > b.h and abs(a.cy - b.cy) < 0.1 and 2.5 < b.x0 - a.x1 < 5.5
            vert = a.h > a.w and b.h > b.w and abs(a.cx - b.cx) < 0.1 and 2.5 < b.y0 - a.y1 < 5.5
            if not (horiz or vert):
                continue
            key = (round(a.cx, 1), round(a.cy, 1), round(b.cx, 1), round(b.cy, 1))
            if key in seen:
                continue
            seen.add(key)
            for off in (0.0,):
                pts = []
                for k in range(11):
                    ang = math.pi * k / 10
                    if horiz:
                        mx_ = (a.x1 + b.x0) / 2 - (b.x0 - a.x1) / 2 * math.cos(ang); my_ = a.cy + off
                    else:
                        mx_ = a.cx + off; my_ = (a.y1 + b.y0) / 2 - (b.y0 - a.y1) / 2 * math.cos(ang)
                    pts.append(bl(mx_, my_, 6.4 * math.sin(ang) ** 0.8))
                chain(lv, "RibArches", shell, pts, 0.17)
            gx, gy = ((a.x1 + b.x0) / 2, a.cy) if horiz else (a.cx, (a.y1 + b.y0) / 2)
            lv.lathe("RibArches", amber, sphere_prof(0.18, -0.18), bl(gx, gy, 6.55), n=12)
    # ---- portholes round the outer walls, and a big window to the deep at the end of each power-weapon grotto
    holes = []
    for u in (-20, -15.5, -11, -6.5, 6.5, 11, 15.5, 20):
        holes += [(cx + u, 0.0, 0, 1, 0.85), (cx + u, D, 0, -1, 0.85)]
    for v in (-20, -15.5, -11, 11, 15.5, 20):
        holes += [(0.0, cy + v, 1, 0, 0.85), (W, cy + v, -1, 0, 0.85)]
    holes += [(cx, 0.0, 0, 1, 1.5), (cx, D, 0, -1, 1.5)]
    for x, y, fx, fy, R in holes:
        z = 3.0 if R < 1 else 3.2
        px, py = x + fx * 0.03, y + fy * 0.03
        disc(lv, "Portholes", deep, px, py, z, R, fx, fy, n=16)
        vring(lv, "Portholes", gold, px + fx * 0.04, py + fy * 0.04, z, R + 0.05, 0.12, fx, fy, n=16, sides=4)
    # ---- the team shells on the grotto back walls (Coral west, Abalone east)
    for x, fx, g in ((0.0, 1, glow_c), (W, -1, glow_t)):
        base = bl(x + fx * 0.06, cy, 3.6)
        for k in range(9):
            a = math.pi * (0.1 + 0.8 * k / 8)
            chain(lv, "TeamShells", g, [base, base + Vector((0, -2.2 * math.cos(a), 2.2 * math.sin(a) * 0.9))], 0.06)
        lv.lathe("TeamShells", g, [(0, 0), (0.35, 0), (0.35, 0.04), (0, 0.04)], base, n=16, rot=face_rot(fx, 0))
    # ---- cover props
    for i, (r, on) in enumerate(covers):
        px, pz = r.cx - cx, r.cy - cy
        long_, short = max(r.w, r.h), min(r.w, r.h)
        along_x = r.w >= r.h
        hc = H["cover"]
        if long_ / short >= 4:                                      # shell booths and porthole benches
            if abs(pz) > 20:
                rbox1(lv, "PortholeBenches", pearl, r.cx, r.cy, on, r.w, r.h, 0.95, 0.22)
                rbox1(lv, "PortholeBenches", gold, r.cx, r.cy, on + 0.93, r.w + 0.06, r.h + 0.06, 0.12, 0.05)
                rbox1(lv, "PortholeBenches", mosaic, r.cx, r.cy, on, r.w + 0.04, r.h + 0.04, 0.3, 0.08)
                continue
            team = coral if px < -15 else teal if px > 15 else shell
            rbox1(lv, "ShellBooths", mosaic, r.cx, r.cy, on, r.w, r.h, 0.5, 0.15)
            n = max(5, int(long_ / 0.9))
            out = (1 if (pz > 0 if along_x else px > 0) else -1) if abs(px) < 15 else (1 if px < 0 else -1)
            for k in range(n):
                t = (k + 0.5) / n
                h = 0.85 + 0.45 * math.sin(math.pi * t)
                if along_x:
                    bx, by_ = r.x0 + r.w * t, (r.y1 - 0.14) if out > 0 else (r.y0 + 0.14)
                    rbox1(lv, "ShellBooths", team, bx, by_, on, r.w / n - 0.04, 0.26, h, 0.12)
                else:
                    bx, by_ = ((r.x1 - 0.14) if out > 0 else (r.x0 + 0.14)), r.y0 + r.h * t
                    rbox1(lv, "ShellBooths", team, bx, by_, on, 0.26, r.h / n - 0.04, h, 0.12)
                lv.lathe("ShellBooths", gold, sphere_prof(0.07, -0.02, 3), bl(bx, by_, on + h), n=6)
            continue
        if abs(r.w - r.h) < 0.2 and r.w <= 1.2:                    # urchin planters
            lv.lathe("Urchins", mosaic, [(0, 0), (0.5, 0), (0.46, 0.55), (0.38, 0.6), (0, 0.6)], bl(r.cx, r.cy, on), n=12)
            c = bl(r.cx, r.cy, on + 0.95)
            lv.lathe("Urchins", urchin, sphere_prof(0.38, -0.38, 6), c, n=10)
            for k in range(16):
                a = math.acos(1 - 2 * (k + 0.5) / 16); b = math.pi * (1 + 5 ** 0.5) * k
                d = Vector((math.sin(a) * math.cos(b), math.sin(a) * math.sin(b), math.cos(a)))
                if d.z < -0.5:
                    continue
                chain(lv, "Urchins", urchin, [c + d * 0.3, c + d * 0.62], 0.025)
            continue
        if abs(r.w - r.h) < 0.2:                                   # clam fountains
            R_ = r.w / 2
            lv.lathe("Clams", teal, [(0, 0), (R_ * 0.4, 0), (R_ * 0.5, 0.35), (R_ * 0.98, 0.65), (R_, 0.8), (R_ * 0.88, 0.8), (R_ * 0.5, 0.55), (0, 0.55)], bl(r.cx, r.cy, on), n=16)
            lv.lathe("Clams", nmat("FountainWater", 0x8FD3B6, 0.05, emissive=0.5, alpha=0.7), [(0, 0), (R_ * 0.86, 0), (R_ * 0.86, 0.02), (0, 0.02)], bl(r.cx, r.cy, on + 0.7), n=16)
            lv.lathe("Clams", pearl, sphere_prof(0.22, 0), bl(r.cx, r.cy, on + 0.62), n=16)
            fx, fy = toward_centre(r)
            back = Vector((-fx, fy, 0))                            # Blender-space vector away from the middle
            hinge = bl(r.cx, r.cy, on + 0.8) + back * (R_ * 0.9)
            for k in range(9):
                a = math.pi * (0.08 + 0.84 * k / 8)
                side = Vector((-back.y, back.x, 0))
                tip = hinge + side * (R_ * 0.95 * math.cos(a)) + Vector((0, 0, 0.3 + R_ * 0.9 * math.sin(a))) - back * 0.15
                chain(lv, "Clams", teal, [hinge, tip], 0.06)
            continue
        if long_ / short >= 1.6:                                   # kelp planters: soft sight blockers
            rbox1(lv, "Kelp", mosaic, r.cx, r.cy, on, r.w, r.h, 0.55, 0.15)
            n = 6
            for k in range(n):
                t = (k + 0.5) / n
                kx = r.x0 + r.w * (0.3 + 0.4 * (k % 2)) if not along_x else r.x0 + r.w * t
                ky = r.y0 + r.h * t if not along_x else r.y0 + r.h * (0.3 + 0.4 * (k % 2))
                hgt = 3.2 + 0.6 * math.sin(k * 1.7)
                pts = [bl(kx + 0.18 * math.sin(j * 1.3 + k), ky + 0.12 * math.cos(j * 1.1 + k), 0.55 + hgt * j / 6) for j in range(7)]
                chain(lv, "Kelp", kelp, pts, 0.045)
                for j in (2, 4):
                    p = pts[j]
                    lv.lathe("Kelp", kelp, sphere_prof(0.16, -0.16, 4), p + Vector((0.12 * (1 if j % 4 else -1), 0, 0)), n=5)
            continue
        rbox1(lv, "ShellBooths", shell, r.cx, r.cy, on, r.w, r.h, hc, 0.25)
    # ---- jellyfish lamps (the LOOK lamps in world.js) and a big one over the tower
    for x, y in ((cx - 10, cy - 10), (cx + 10, cy - 10), (cx - 10, cy + 10), (cx + 10, cy + 10)):
        jellyfish(lv, x, y, top - 1.2, 0.9, 1.8, amber, phase=x * 0.1)
        chain(lv, "Jellyfish", verd, [bl(x, y, top - 1.2 + 0.72), bl(x, y, top)], 0.03)
    # ---- the stained-glass dome frame: gold ring and ribs round the pit skylight
    pits = [r for r in KIT_RECTS if r.kind == "pit"]
    for p in pits:
        for x0, y0, x1, y1 in ((p.x0, p.y0, p.x1, p.y0), (p.x1, p.y0, p.x1, p.y1), (p.x1, p.y1, p.x0, p.y1), (p.x0, p.y1, p.x0, p.y0)):
            chain(lv, "DomeFrame", gold, [bl(x0, y0, top - 0.05), bl(x1, y1, top - 0.05)], 0.12)


# ------------------------------------------------------------------ prop kits for the first three maps (pass 1)
# Plain cover boxes become props from each map's style (maps and props doc). Collision stays the same boxes, hidden
# inside the props, so the layouts play exactly as before. Only Spindle gains something solid: four mirror pillars.
KIT = CFG.get("kit")


# ------------------------------------------------------------------ Cosmo dressing (Kosmograd)
# Synthesis on the greybox: the collision stays boxes; props are concrete, bronze and mustard steel, with snow on top.
COSMO = CFG.get("dress") == "cosmo"
METAL = CFG.get("dress") == "metalheart"
WACKY = CFG.get("dress") == "wacky"
SCHOL = CFG.get("dress") == "scholastic"
VAPOR = CFG.get("dress") == "vapor"


def cmat(name, color, rough=0.6, metal=0.0, emissive=0.0, alpha=1.0):
    return L.material(f"M_Cosmo_{name}", color, rough=rough, metal=metal, emissive=emissive, alpha=alpha)


def snowcap(lv, x0, y0, x1, y1, z, snow, th=0.08):
    lv.slab("Snow", snow, x0, y0, x1, y1, z, z + th)


def dress_cosmo(lv, mat, covers, pillars, catwalks, uppers, decks, pits, pads):
    conc, bronze, steel = cmat("Concrete", 0xA8A59E, 0.85), cmat("Bronze", 0x8A6A3A, 0.35, 0.6), mat["metal"]
    snow, dark = cmat("Snow", 0xF4F7FA, 0.9), cmat("Soot", 0x2E2C2A, 0.9)
    sodium, red = cmat("Sodium", 0xFF963C, emissive=3.0), cmat("WarnRed", 0xFF3B2F, emissive=3.5)
    dish_c, glow = cmat("DishWhite", 0xE8E2D4, 0.5), cmat("EngineGlow", 0xFF7A2A, emissive=2.5)
    rust, teal, sky = cmat("RustTile", 0xA63A22, 0.5), cmat("TealTile", 0x2F7F84, 0.5), cmat("SkyPaint", 0x8FB3C8, 0.6)
    cx, cy = W / 2, D / 2
    roof = uppers[0] if uppers else None
    # ---- the saucer: a thick concrete lip round the roof, slit windows lit from inside, a snowy crown, sodium lamps under
    if roof:
        t = H["upper"]
        R_ = max(roof.w, roof.h) / 2 + 0.9
        lv.lathe("Saucer", conc, [(R_ - 1.4, t - 0.55), (R_, t - 0.25), (R_ + 0.15, t), (R_, t + 0.25), (R_ - 1.2, t + 0.35), (R_ - 1.2, t + 0.05), (R_ - 1.4, t - 0.55)],
                 bl(cx, cy, 0), n=40)
        hring(lv, "Saucer", sodium, cx, cy, t - 0.28, R_ - 0.25, 0.05, 40, sides=4)
        lv.lathe("Saucer", snow, [(R_ - 1.2, t + 0.35), (R_ - 0.1, t + 0.27), (R_ - 0.1, t + 0.32), (R_ - 1.2, t + 0.42)], bl(cx, cy, 0), n=40)
        for sx in (-1, 1):
            for sy in (-1, 1):
                disc(lv, "Saucer", sodium, cx + sx * roof.w * 0.32, cy + sy * roof.h * 0.3, t - 0.33, 0.35, 0, 0, n=12)
    # ---- the stem and the rim columns: tapered concrete with bronze bands, the stem flaring into the saucer
    for r in pillars:
        base = surface_height(KIT_RECTS, r.cx, r.cy, ("pit", "ground")) or 0.0
        rad = min(r.w, r.h) / 2
        if r.contains(cx, cy):
            lv.lathe("Stem", conc, [(0, base), (rad * 1.1, base), (rad, base + 3.0), (rad * 1.5, H["pillar"] - 0.6), (rad * 2.6, H["pillar"]), (0, H["pillar"])], bl(cx, cy, 0), n=20)
            hring(lv, "Stem", bronze, cx, cy, 0.0, rad * 1.04, 0.06, 20, sides=4)
            continue
        if max(r.w, r.h) > 3:          # the test engine: a soot-black bell nozzle pointing down the trench, glowing throat
            fy = 1 if r.cy < cy else -1
            lv.slab("Engine", dark, r.x0, r.y0, r.x1, r.y1, base, H["pillar"], visual=True)
            rot = Matrix.Rotation(math.pi / 2 * fy, 4, "X")   # bell opens toward the trench
            lv.lathe("Engine", steel, [(0.35, 0), (0.9, 0.3), (1.5, 1.2), (1.6, 1.3), (0.35, 0.2)], bl(r.cx, r.y1 if fy > 0 else r.y0, base + 1.4), n=20, rot=rot)
            disc(lv, "Engine", glow, r.cx, (r.y1 if fy > 0 else r.y0) + 0.05 * fy, base + 1.4, 0.38, 0, fy, n=14)
            snowcap(lv, r.x0, r.y0, r.x1, r.y1, H["pillar"], snow)
            continue
        if rad < 0.7:                 # rim columns
            lv.lathe("RimColumns", conc, [(0, 0), (rad * 1.1, 0), (rad * 0.8, H["pillar"] - 0.4), (rad * 1.2, H["pillar"]), (0, H["pillar"])], bl(r.cx, r.cy, 0), n=12)
            hring(lv, "RimColumns", bronze, r.cx, r.cy, H["catwalk"] + 1.1, rad * 0.85, 0.05, 12, sides=4)
            continue
        north = r.cy < cy
        lv.slab("Plinths", conc, r.x0, r.y0, r.x1, r.y1, 0, 2.6)
        snowcap(lv, r.x0 - 0.05, r.y0 - 0.05, r.x1 + 0.05, r.y1 + 0.05, 2.6, snow)
        if north:                     # capsule mock-up on a plinth: a riveted descent capsule, scorched heat shield
            lv.lathe("Capsules", bronze, [(0, 0), (0.9, 0.05), (1.0, 0.25), (0.95, 0.5), (0.7, 1.4), (0.45, 2.0), (0.3, 2.3), (0, 2.35)], bl(r.cx, r.cy, 2.68), n=18)
            disc(lv, "Capsules", dark, r.cx, r.cy, 2.66, 0.95, 0, 0, n=18)
            disc(lv, "Capsules", sodium, r.cx + 0.6, r.cy, 3.9, 0.18, 1, 0, n=8)
            lv.lathe("Capsules", snow, [(0, 0), (0.28, 0), (0, 0.06)], bl(r.cx, r.cy, 5.0), n=10)
        else:                         # cosmonaut statue: helmeted figure in bronze, one arm raised to the sky
            z0 = 2.68
            lv.lathe("Statues", bronze, [(0, 0), (0.5, 0), (0.55, 0.9), (0.6, 1.6), (0.45, 1.9), (0, 1.95)], bl(r.cx, r.cy, z0), n=12)
            lv.lathe("Statues", bronze, sphere_prof(0.42, 0, 6), bl(r.cx, r.cy, z0 + 1.9), n=12)
            disc(lv, "Statues", cmat("Visor", 0x2A3038, 0.2, 0.6), r.cx, r.cy + (0.38 if r.cy < cy else -0.38) * -1, z0 + 2.32, 0.24, 0, -1 if r.cy > cy else 1, n=10)
            chain(lv, "Statues", bronze, [bl(r.cx + 0.4, r.cy, z0 + 1.6), bl(r.cx + 0.6, r.cy, z0 + 2.4), bl(r.cx + 0.55, r.cy, z0 + 2.95)], 0.1)
            lv.lathe("Statues", snow, [(0, 0), (0.3, 0), (0, 0.08)], bl(r.cx, r.cy, z0 + 2.74), n=10)
    # ---- covers: antenna dishes (north squares), instrument benches (long), snowy planters with a small fir (south squares)
    for r, on in covers:
        sq = abs(r.w - r.h) < 0.3
        h = H["cover"]
        if sq and r.cy < cy and on == 0:
            lv.slab("DishPosts", steel, r.cx - 0.3, r.cy - 0.3, r.cx + 0.3, r.cy + 0.3, 0, h)
            lv.lathe("Dishes", dish_c, [(0, 0), (0.6, 0.06), (1.2, 0.3), (1.6, 0.62), (1.52, 0.66), (1.12, 0.36), (0.55, 0.12), (0, 0.06)],
                     bl(r.cx, r.cy, h + 0.15), n=20, rot=Matrix.Rotation(0.75, 4, "X") @ Matrix.Rotation(0.4 * (1 if r.cx < cx else -1), 4, "Y"))
            chain(lv, "Dishes", steel, [bl(r.cx, r.cy, h + 0.2), bl(r.cx, r.cy - 0.8, h + 1.7)], 0.03)
            lv.lathe("Dishes", red, sphere_prof(0.06, 0, 3), bl(r.cx, r.cy - 0.8, h + 1.7), n=6)
        elif sq and on == 0:
            lv.slab("Planters", conc, r.x0, r.y0, r.x1, r.y1, 0, 0.8)
            snowcap(lv, r.x0 + 0.08, r.y0 + 0.08, r.x1 - 0.08, r.y1 - 0.08, 0.75, snow, 0.12)
            fir = cmat("Fir", 0x24412E, 0.8)
            for k, (rr_, zz) in enumerate(((0.65, 0.9), (0.5, 1.6), (0.32, 2.2))):
                lv.lathe("Planters", fir, [(0, 0), (rr_, 0), (0, 0.8)], bl(r.cx, r.cy, zz), n=8)
                lv.lathe("Planters", snow, [(0, 0.45), (rr_ * 0.45, 0.45), (0, 0.8)], bl(r.cx, r.cy, zz), n=8)
        else:                          # instrument bench: sky-blue cabinet, a slanted dial panel, sodium indicator lamps
            lv.slab("Benches", mat["cover"], r.x0, r.y0, r.x1, r.y1, on, on + h - 0.35)
            along_x = r.w >= r.h
            if along_x:
                lv.slab("Benches", sky, r.x0, r.y0, r.x1, r.y1, on + h - 0.35, on + h, (on + h, on + h, on + h - 0.25, on + h - 0.25))
            else:
                lv.slab("Benches", sky, r.x0, r.y0, r.x1, r.y1, on + h - 0.35, on + h, (on + h - 0.25, on + h, on + h, on + h - 0.25))
            n = max(2, int(max(r.w, r.h) / 0.8))
            for k in range(n):
                f = (k + 0.5) / n
                x = r.x0 + f * r.w if along_x else r.cx; y = r.cy if along_x else r.y0 + f * r.h
                lv.lathe("Benches", sodium if k % 2 else red, sphere_prof(0.05, 0, 3), bl(x, y, on + h - 0.1), n=6)
    # ---- the rocket gantry: mustard lattice towers on the platform corners, a red warning light on top
    gantry = next((r for r in catwalks if r.cy < cy - 12 and abs(r.cx - cx) < 3), None)
    if gantry:
        top = 12.0
        cs = [(gantry.x0 + 0.15, gantry.y0 + 0.15), (gantry.x1 - 0.15, gantry.y0 + 0.15)]
        for (x, y) in cs:
            chain(lv, "Gantry", steel, [bl(x, y, 0), bl(x, y, top)], 0.12)
        (xa, ya), (xb, yb) = cs
        for k in range(8):
            z0, z1 = H["catwalk"] + k * 1.15, H["catwalk"] + (k + 1) * 1.15
            chain(lv, "Gantry", steel, [bl(xa, ya, z0), bl(xb, yb, z1)] if k % 2 else [bl(xb, yb, z0), bl(xa, ya, z1)], 0.06)
        chain(lv, "Gantry", steel, [bl(xa, ya, top), bl(xb, yb, top)], 0.1)
        lv.lathe("Gantry", red, sphere_prof(0.22, 0, 4), bl((xa + xb) / 2, ya, top + 0.1), n=8)
        snowcap(lv, xa - 0.1, ya - 0.15, xb + 0.1, ya + 0.15, top + 0.1, snow, 0.06)
    # ---- lab blocks: a bronze cornice and sodium window strip along the front, snow along the roofline
    for d in decks:
        front = d.x1 if d.cx < cx else d.x0
        f0, f1 = (front - 0.1, front + 0.12) if d.cx < cx else (front - 0.12, front + 0.1)
        lv.slab("LabTrim", bronze, f0, d.y0, f1, d.y1, H["deck"] - 0.12, H["deck"] + 0.08)
        back = d.x0 if d.cx < cx else d.x1
        b0, b1 = (back, back + 0.6) if d.cx < cx else (back - 0.6, back)
        snowcap(lv, b0, d.y0, b1, d.y1, H["deck"], snow, 0.1)
        for y in (d.y0 + 2, d.y1 - 2):
            lv.slab("LabTrim", conc, (back + 0.2 if d.cx < cx else back - 0.8), y - 0.3, (back + 0.8 if d.cx < cx else back - 0.2), y + 0.3, H["deck"], H["deck"] + 2.4)
            lv.lathe("LabTrim", sodium, sphere_prof(0.22, 0, 4), bl((back + 0.5 if d.cx < cx else back - 0.5), y, H["deck"] + 2.4), n=8)
    # ---- the perimeter: snow capping the walls, lamp posts in the yard, birch trunks peeking over the wall
    t = 1.0
    for x0, y0, x1, y1 in ((-t, -t, W + t, 0), (-t, D, W + t, D + t), (-t, 0, 0, D), (W, 0, W + t, D)):
        snowcap(lv, x0, y0, x1, y1, H["wall"], snow, 0.15)
    birch, bark = cmat("Birch", 0xE8E4DA, 0.8), cmat("BirchBranch", 0x4A4640, 0.9)
    rng = __import__("random").Random(7)
    for k in range(22):
        side = k % 2
        x = rng.uniform(2, W - 2); y = (-2.2 - rng.uniform(0, 3)) if side else (D + 2.2 + rng.uniform(0, 3))
        hgt = rng.uniform(11, 15)
        chain(lv, "Birches", birch, [bl(x, y, 0), bl(x + rng.uniform(-0.4, 0.4), y, hgt)], 0.14)
        chain(lv, "Birches", bark, [bl(x, y, hgt - 2.5), bl(x + rng.uniform(-1.4, 1.4), y + rng.uniform(-1, 1), hgt + 0.6)], 0.05)
    for (x, y) in ((W / 2 - 14, 8.5), (W / 2 + 14, D - 8.5), (W / 2 - 14, D - 8.5), (W / 2 + 14, 8.5)):
        chain(lv, "LampPosts", steel, [bl(x, y, 0), bl(x, y, 5.2)], 0.06)
        lv.lathe("LampPosts", sodium, sphere_prof(0.26, 0, 5), bl(x, y, 5.2), n=10)


# ------------------------------------------------------------------ Scholastic dressing (Lumen Academy)
# Synthesis on the greybox: the collision stays boxes. Science (west, Ember) and Library (east, Tide) are the same
# shape, dressed differently: learning pods and display cases vs reading tables and bookcases.
def smat(name, color, rough=0.4, metal=0.0, emissive=0.0, alpha=1.0):
    return L.material(f"M_Schol_{name}", color, rough=rough, metal=metal, emissive=emissive, alpha=alpha)


def dress_scholastic(lv, mat, covers, uppers, decks, pits, walls):
    brass, beige, glass = mat["metal"], mat["cover"], mat["window"]
    chalk, navy = smat("Chalk", 0xF6F4EC, 0.6), smat("Navy", 0x1C2E6B, 0.5)
    red, blue, green = smat("AppleRed", 0xD63A2F, 0.25), smat("GlobeBlue", 0x2F7FD8, 0.25), smat("Rainforest", 0x2E9B4F, 0.5)
    pencil, oak, ivory = smat("Pencil", 0xF6C531, 0.3), smat("Oak", 0xA8743E, 0.55), smat("Bone", 0xEDE3C8, 0.7)
    screen, lamp = smat("CRT", 0x5FD0FF, emissive=1.6), smat("BankerLamp", 0x3FCF6F, emissive=1.8)
    lava, star = smat("Lava", 0xFF4A1A, emissive=3.0), smat("StarGold", 0xFFD86A, emissive=2.5)
    fern, clay = smat("Fern", 0x3E8E3A, 0.7), smat("Terracotta", 0xB8643A, 0.7)
    cx, cy = W / 2, D / 2
    # ---- the observatory: four brass posts carrying a navy star-chart dome over the orrery's sun
    obs = next((r for r in uppers if r.contains(cx, cy)), None)
    if obs:
        t, top, R_ = H["upper"], 10.6, 4.3
        for sx in (-1, 1):
            for sy in (-1, 1):
                x, y = cx + sx * (obs.w / 2 - 0.15), cy + sy * (obs.h / 2 - 0.15)
                lv.slab("DomePosts-col", brass, x - 0.1, y - 0.1, x + 0.1, y + 0.1, t, top)
                lv.lathe("DomePosts", brass, sphere_prof(0.16, 0, 3), bl(x, y, top - 0.16), n=8)
        prof = [(R_ * math.cos(a), top + 0.25 + 2.2 * math.sin(a)) for a in [k * math.pi / 2 / 7 for k in range(8)]]
        lv.lathe("Dome", navy, prof[:-1] + [(0, prof[-1][1])], bl(cx, cy, 0), n=28)
        hring(lv, "Dome", brass, cx, cy, top + 0.25, R_, 0.14, 28, sides=4)
        for k in range(4):   # brass meridians over the top and a scatter of lit stars on the underside
            a = k * math.pi / 4
            arc = [(-r_, z_) for r_, z_ in prof] + [(r_, z_) for r_, z_ in prof[::-1]]
            chain(lv, "Dome", brass, [bl(cx + math.cos(a) * u, cy + math.sin(a) * u, z_ - 0.06) for u, z_ in arc], 0.04)
        rng = __import__("random").Random(12)
        for k in range(26):
            a, ang = rng.uniform(0, 2 * math.pi), rng.uniform(0.15, 1.2)
            rr, zz = R_ * math.cos(ang) * 0.97, top + 0.25 + 2.2 * math.sin(ang) - 0.1
            lv.lathe("Dome", star, sphere_prof(0.07, 0, 2), bl(cx + math.cos(a) * rr, cy + math.sin(a) * rr, zz), n=4)
    # ---- the rotunda floor: a brass rim round the compass pit
    for p in pits:
        for (x0, y0, x1, y1) in ((p.x0 - 0.12, p.y0 - 0.12, p.x1 + 0.12, p.y0), (p.x0 - 0.12, p.y1, p.x1 + 0.12, p.y1 + 0.12),
                                 (p.x0 - 0.12, p.y0, p.x0, p.y1), (p.x1, p.y0, p.x1 + 0.12, p.y1)):
            lv.slab("PitRim", brass, x0, y0, x1, y1, -0.02, 0.02)
    # ---- every inside wall gets a chalk cornice with a brass bead on top
    for r in walls:
        lv.slab("Cornice", chalk, r.x0 - 0.12, r.y0 - 0.12, r.x1 + 0.12, r.y1 + 0.12, H["wall"] - 0.05, H["wall"] + 0.25)
        lv.slab("Cornice", brass, r.x0 - 0.15, r.y0 - 0.15, r.x1 + 0.15, r.y1 + 0.15, H["wall"] + 0.25, H["wall"] + 0.32)
    # ---- covers. Science (west): learning pods with CRTs, display cases, a volcano model. Library (east): reading
    # tables with banker's lamps, cases of old books. Both: giant globes by the Hall of Maps, fern planters on the walk
    for r, on in covers:
        h = H["cover"]
        sci = r.cx < cx
        sq = abs(r.w - r.h) < 0.3
        if not sq:
            along_x = r.w >= r.h
            if sci:   # learning pod: beige carrel, a navy divider, two boxy CRTs each side showing clip-art blue
                lv.slab("Pods", beige, r.x0, r.y0, r.x1, r.y1, on, on + 0.78)
                if along_x:
                    lv.slab("Pods", navy, r.x0 + 0.1, r.cy - 0.05, r.x1 - 0.1, r.cy + 0.05, on + 0.78, on + h)
                else:
                    lv.slab("Pods", navy, r.cx - 0.05, r.y0 + 0.1, r.cx + 0.05, r.y1 - 0.1, on + 0.78, on + h)
                for k in (0.27, 0.73):
                    for sd in (-1, 1):
                        x = r.x0 + k * r.w if along_x else r.cx + sd * 0.38
                        y = r.cy + sd * 0.38 if along_x else r.y0 + k * r.h
                        lv.slab("Pods", beige, x - 0.24, y - 0.22, x + 0.24, y + 0.22, on + 0.78, on + 1.2)
                        fx, fy = (0, sd) if along_x else (sd, 0)
                        sx0, sy0 = x + fx * 0.22, y + fy * 0.22
                        if along_x:
                            lv.slab("Pods", screen, sx0 - 0.17, min(sy0, sy0 + 0.02 * sd), sx0 + 0.17, max(sy0, sy0 + 0.02 * sd), on + 0.86, on + 1.12)
                        else:
                            lv.slab("Pods", screen, min(sx0, sx0 + 0.02 * sd), sy0 - 0.17, max(sx0, sx0 + 0.02 * sd), sy0 + 0.17, on + 0.86, on + 1.12)
            else:     # reading table: an oak bookcase spine down the middle, banker's lamps on the table top
                lv.slab("Reading", oak, r.x0, r.y0, r.x1, r.y1, on + 0.72, on + 0.8)
                lv.slab("Reading", mat["wallb"], r.x0 + 0.15, r.y0 + 0.15, r.x1 - 0.15, r.y1 - 0.15, on, on + 0.72)
                if along_x:
                    lv.slab("Reading", mat["wallb"], r.x0 + 0.2, r.cy - 0.18, r.x1 - 0.2, r.cy + 0.18, on + 0.8, on + h)
                else:
                    lv.slab("Reading", mat["wallb"], r.cx - 0.18, r.y0 + 0.2, r.cx + 0.18, r.y1 - 0.2, on + 0.8, on + h)
                for k in (0.25, 0.75):
                    for sd in (-1, 1):
                        x = r.x0 + k * r.w if along_x else r.cx + sd * 0.45
                        y = r.cy + sd * 0.45 if along_x else r.y0 + k * r.h
                        chain(lv, "Reading", brass, [bl(x, y, on + 0.8), bl(x, y, on + 1.15)], 0.02)
                        lv.lathe("Reading", lamp, [(0, 0), (0.2, 0), (0.12, 0.12), (0, 0.14)], bl(x, y, on + 1.12), n=8)
            continue
        north = r.cy < cy
        if north and abs(r.cx - cx) < 12:   # giant globe on an oak plinth, tilted in a brass meridian
            lv.slab("Globes", oak, r.x0 + 0.2, r.y0 + 0.2, r.x1 - 0.2, r.y1 - 0.2, on, on + 0.4)
            chain(lv, "Globes", brass, [bl(r.cx, r.cy, on + 0.4), bl(r.cx, r.cy, on + 0.55)], 0.06)
            tilt = Matrix.Rotation(0.41, 4, "Y")
            lv.lathe("Globes", blue, sphere_prof(0.62, -0.62, 10), bl(r.cx, r.cy, on + 1.2), n=16, rot=tilt)
            for k, (yy_, rr_) in enumerate(((0.25, 0.42), (-0.1, 0.5), (0.4, 0.3))):    # green continents bulging out
                lv.lathe("Globes", green, sphere_prof(rr_ * 0.6, -rr_ * 0.6, 5), bl(r.cx + (0.35 if k % 2 else -0.3), r.cy + 0.2 * (k - 1), on + 1.2 + yy_), n=8)
            vring(lv, "Globes", brass, r.cx, r.cy, on + 1.2, 0.7, 0.04, 1, 0, n=20, sides=4)
            continue
        if north:                            # display case: oak plinth, glass box, a fossil skull or an old atlas inside
            lv.slab("Cases", oak, r.x0, r.y0, r.x1, r.y1, on, on + 0.75)
            lv.slab("Cases", glass, r.x0 + 0.05, r.y0 + 0.05, r.x1 - 0.05, r.y1 - 0.05, on + 0.75, on + h)
            for (x, y) in ((r.x0 + 0.05, r.y0 + 0.05), (r.x1 - 0.05, r.y0 + 0.05), (r.x1 - 0.05, r.y1 - 0.05), (r.x0 + 0.05, r.y1 - 0.05)):
                chain(lv, "Cases", brass, [bl(x, y, on + 0.75), bl(x, y, on + h)], 0.03)
            if sci:
                lv.lathe("Cases", ivory, egg_prof(0.22, 0.75), bl(r.cx, r.cy, on + 0.8), n=10, rot=lay("x"))
            else:
                lv.slab("Cases", red, r.cx - 0.35, r.cy - 0.25, r.cx + 0.35, r.cy + 0.25, on + 0.75, on + 0.85)
                lv.slab("Cases", chalk, r.cx - 0.33, r.cy - 0.23, r.cx + 0.33, r.cy + 0.23, on + 0.85, on + 0.88)
            continue
        if abs(r.cx - cx) < 3:              # the volcano model: a stepped cone with a lava crater that glows
            lv.slab("Volcano", oak, r.x0, r.y0, r.x1, r.y1, on, on + 0.25)
            lv.lathe("Volcano", smat("Basalt", 0x5A4636, 0.8), [(0, on + 0.25), (0.98, on + 0.25), (0.75, 0.6), (0.4, 1.15), (0.28, 1.3), (0.18, 1.2), (0, 1.2)], bl(r.cx, r.cy, 0), n=14)
            lv.lathe("Volcano", green, [(0.99, on + 0.25), (0.86, 0.45), (0.55, 0.47), (0.0, 0.47)], bl(r.cx, r.cy, 0), n=14)
            disc(lv, "Volcano", lava, r.cx, r.cy, 1.21, 0.2, 0, 0, n=10)
            continue
        # fern planter on the Greenhouse Walk: terracotta box, a fan of fronds
        lv.slab("Planters", clay, r.x0 + 0.05, r.y0 + 0.05, r.x1 - 0.05, r.y1 - 0.05, on, on + 0.75)
        lv.slab("Planters", smat("Soil", 0x3A2A1E, 0.95), r.x0 + 0.15, r.y0 + 0.15, r.x1 - 0.15, r.y1 - 0.15, on + 0.75, on + 0.78)
        for k in range(7):
            a = k * 2 * math.pi / 7
            tipx, tipy = r.cx + math.cos(a) * 1.1, r.cy + math.sin(a) * 1.1
            chain(lv, "Planters", fern, [bl(r.cx, r.cy, on + 0.78), bl((r.cx + tipx) / 2, (r.cy + tipy) / 2, on + 1.75), bl(tipx, tipy, on + 1.35)], 0.07)
    # ---- over each flag deck, out of reach: a brass atom (Science) and a big hanging globe (Library)
    for d in decks:
        x, y = d.cx, d.cy
        if d.cx < cx:
            lv.lathe("DeckIcons", red, sphere_prof(0.55, -0.55, 8), bl(x, y, 7.6), n=12)
            for a in (0.0, math.pi / 3, -math.pi / 3):
                hring(lv, "DeckIcons", brass, x, y, 7.6, 1.8, 0.07, 28, tilt=Matrix.Rotation(a, 4, "Z") @ Matrix.Rotation(1.2, 4, "X"), sides=4)
            chain(lv, "DeckIcons", brass, [bl(0.0, y, 9.2), bl(x, y, 8.2)], 0.06)
        else:
            lv.lathe("DeckIcons", blue, sphere_prof(1.5, -1.5, 10), bl(x, y, 7.6), n=18, rot=Matrix.Rotation(0.41, 4, "Y"))
            for k, (dy, dz, rr_) in enumerate(((0.5, 0.6, 0.8), (-0.6, -0.3, 0.9), (0.2, -0.9, 0.6))):
                lv.lathe("DeckIcons", green, sphere_prof(rr_ * 0.8, -rr_ * 0.8, 5), bl(x - 0.75, y + dy, 7.6 + dz), n=8)
            vring(lv, "DeckIcons", brass, x, y, 7.6, 1.7, 0.07, 1, 0, n=24, sides=4)
            chain(lv, "DeckIcons", brass, [bl(W, y, 9.2), bl(x + 0.3, y, 9.3)], 0.06)
    # ---- Hall of Maps: navy compass-rose banners hung on the north wall, brass rods along the top
    ban = smat("MapBanner", 0xFFFFFF, 0.6)
    texture(ban, "pit")
    for k in (-24, -16, -8, 8, 16, 24):
        x = W / 2 + k
        lv.slab("Banners", ban, x - 1.4, 0.0, x + 1.4, 0.06, 6.6, 9.4)
        chain(lv, "Banners", brass, [bl(x - 1.6, 0.1, 9.45), bl(x + 1.6, 0.1, 9.45)], 0.05)
    # ---- Greenhouse Walk: a white-framed glass lean-to off the south wall, high over the walk
    gx0, gx1, gy0 = 4.0, W - 4.0, D - 5.0
    lv.slab("Greenhouse", glass, gx0, gy0, gx1, D, 6.7, 6.8, (6.8, 6.8, 9.1, 9.1))
    for k in range(int((gx1 - gx0) / 3) + 1):
        x = gx0 + k * 3.0
        chain(lv, "Greenhouse", chalk, [bl(x, D, 9.15), bl(x, gy0, 6.85)], 0.06)
        chain(lv, "Greenhouse", chalk, [bl(x, gy0, 6.85), bl(x, D, 5.4)], 0.04)
    chain(lv, "Greenhouse", chalk, [bl(gx0, gy0, 6.85), bl(gx1, gy0, 6.85)], 0.07)
    # ---- the Dino Hall skeleton: a long-neck skeleton of our own design standing behind the west wall, its neck
    # arching over the wall so the head looks down into the Science wing (out of reach, visual only)
    bx, by_ = -7.0, cy
    for (lx, ly) in ((-4.8, -1.3), (-4.8, 1.3), (-9.2, -1.3), (-9.2, 1.3)):
        chain(lv, "Dino", ivory, [bl(lx, by_ + ly, 0), bl(lx + 0.2, by_ + ly * 0.8, 3.2), bl(lx, by_ + ly * 0.6, 6.0)], 0.22)
    spine = [bl(bx - 5.5 - 4.0 * k / 4, by_ + 0.6 * math.sin(k), 6.2 - 1.4 * k) for k in range(5)][::-1]
    spine += [bl(bx + 3 - 6 * f, by_, 6.8 + 0.6 * math.sin(math.pi * f)) for f in (1.0, 0.75, 0.5, 0.25, 0.0)]
    neck = [bl(bx + 3 + 2.2 * f, by_, 6.8 + 6.4 * f ** 0.8) for f in (0.25, 0.5, 0.75, 1.0)]
    neck += [bl(bx + 6.6, by_, 13.6), bl(bx + 8.4, by_, 13.2)]
    chain(lv, "Dino", ivory, spine + neck, 0.2)
    for k in range(6):                       # ribcage hoops
        f = k / 5
        vring(lv, "Dino", ivory, bx - 2.6 + 5.0 * f, by_, 5.6, 1.1 + 0.5 * math.sin(math.pi * f), 0.07, 1, 0, n=12, sides=4)
    lv.lathe("Dino", ivory, egg_prof(0.42, 1.4), bl(bx + 8.2, by_, 13.15), n=10, rot=lay("x"))
    lv.lathe("Dino", navy, sphere_prof(0.09, 0, 3), bl(bx + 8.7, by_ - 0.32, 13.35), n=6)
    lv.lathe("Dino", navy, sphere_prof(0.09, 0, 3), bl(bx + 8.7, by_ + 0.32, 13.35), n=6)
    # ---- the Library's landmark behind the east wall: a tower of giant books with a brass reading lamp on top
    rng = __import__("random").Random(5)
    z = 0.0
    for k, col in enumerate((navy, red, green, blue, smat("Maroon", 0x6A2A2A, 0.5), pencil, navy)):
        th = rng.uniform(1.4, 2.1); ox = rng.uniform(-0.6, 0.6); oy = rng.uniform(-0.6, 0.6)
        x0, y0 = W + 3.0 + ox, cy - 4.0 + oy
        lv.slab("BookTower", col, x0, y0, x0 + 5.0, y0 + 8.0, z, z + th)
        lv.slab("BookTower", chalk, x0 + 0.15 if k % 2 else x0 - 0.05, y0 + 0.15, x0 + 0.2 if k % 2 else x0 + 0.1, y0 + 7.85, z + 0.15, z + th - 0.15)
        z += th
    lx, ly = W + 5.5, cy
    chain(lv, "BookTower", brass, [bl(lx, ly, z), bl(lx, ly, z + 2.4), bl(lx - 1.6, ly, z + 3.6)], 0.12)
    lv.lathe("BookTower", lamp, [(0, 0), (1.1, 0), (0.6, 0.7), (0, 0.8)], bl(lx - 1.9, ly, z + 2.9), n=12)


# ------------------------------------------------------------------ Metalheart dressing (Gunmetal)
def mmat(name, color, rough=0.35, metal=0.0, emissive=0.0, alpha=1.0):
    return L.material(f"M_Metal_{name}", color, rough=rough, metal=metal, emissive=emissive, alpha=alpha)


def dress_metal(lv, mat, covers, pillars, catwalks, uppers, pits, pads):
    chrome, gun = mmat("Chrome", 0xC8CED6, 0.18, 0.85), mmat("Gunmetal", 0x3A4048, 0.4, 0.6)
    void = mmat("Void", 0x15181C, 0.5, 0.3)
    yel, blue, red = mmat("SignalYellow", 0xFFC21A, emissive=3.0), mmat("CircuitBlue", 0x3D8BFF, emissive=3.0), mmat("AlertRed", 0xFF3B2F, emissive=3.0)
    white = mmat("KeyLight", 0xF4F8FF, emissive=4.0)
    haz = mmat("Hazard", 0xFFC21A, 0.5)
    cable = mmat("Cable", 0x101214, 0.7)
    cx, cy = W / 2, D / 2
    # ---- the core shaft: red strips on every edge you can fall from, a yellow ring round the shaft floor
    for p in pits:
        for (x0, y0, x1, y1) in ((p.x0, p.y0 - 0.06, p.x1, p.y0), (p.x0, p.y1, p.x1, p.y1 + 0.06), (p.x0 - 0.06, p.y0, p.x0, p.y1), (p.x1, p.y0, p.x1 + 0.06, p.y1)):
            lv.slab("EdgeLights", red, x0, y0, x1, y1, -0.08, 0.02)
        hring(lv, "EdgeLights", yel, p.cx, p.cy, H["pit"] + 0.04, min(p.w, p.h) * 0.42, 0.06, 40, sides=4)
    for r in catwalks + uppers:
        t = H[r.kind]
        if r.contains(cx, cy):
            continue
        along_x = r.w > r.h
        for side in (0, 1):
            if along_x:
                y = r.y0 - 0.02 if side == 0 else r.y1 + 0.02
                chain(lv, "EdgeLights", red, [bl(r.x0 + 0.1, y, t - 0.05), bl(r.x1 - 0.1, y, t - 0.05)], 0.03)
            else:
                x = r.x0 - 0.02 if side == 0 else r.x1 + 0.02
                chain(lv, "EdgeLights", red, [bl(x, r.y0 + 0.1, t - 0.05), bl(x, r.y1 - 0.1, t - 0.05)], 0.03)
        # cable bundles slung under each gallery and bridge
        if along_x:
            pts = [bl(r.x0 + 0.3 + (r.w - 0.6) * k / 8, r.cy, t - 0.45 - 0.25 * math.sin(math.pi * k / 8)) for k in range(9)]
        else:
            pts = [bl(r.cx, r.y0 + 0.3 + (r.h - 0.6) * k / 8, t - 0.45 - 0.25 * math.sin(math.pi * k / 8)) for k in range(9)]
        chain(lv, "Cables", cable, pts, 0.09)
    # ---- the floating platform: a chrome rim with hazard plating, a yellow glow underneath, four cables up into the dark
    plat = next((r for r in catwalks if r.contains(cx, cy)), None)
    if plat:
        t = H["catwalk"]
        lv.slab("Platform", haz, plat.x0 - 0.12, plat.y0 - 0.12, plat.x1 + 0.12, plat.y1 + 0.12, t - 0.32, t - 0.04)
        lv.lathe("Platform", chrome, [(0, 0), (min(plat.w, plat.h) * 0.45, 0), (0.25, -1.1), (0, -1.3)], bl(cx, cy, t - 0.32), n=16)
        disc(lv, "Platform", yel, cx, cy, t - 1.33, 0.35, 0, 0, n=12)
        for sx in (-1, 1):
            for sy in (-1, 1):
                chain(lv, "Platform", gun, [bl(cx + sx * (plat.w / 2 - 0.1), cy + sy * (plat.h / 2 - 0.1), t), bl(cx + sx * 3.5, cy + sy * 3.5, 14)], 0.03)
    # ---- the key light: a ring of white lamps high over the shaft
    hring(lv, "KeyLight", gun, cx, cy, 11.0, 6.5, 0.25, 32, sides=4)
    hring(lv, "KeyLight", white, cx, cy, 10.75, 6.5, 0.1, 32, sides=4)
    # ---- jump pads: chrome collars with yellow arrows
    for (x, y, z) in pads:
        hring(lv, "PadCollars", chrome, x, y, z + 0.05, 1.0, 0.07, 16, sides=4)
    # ---- data pylons (the racks): smoked-glass towers with status-light strips and a chrome cap
    for r in pillars:
        lv.slab("Racks", void, r.x0, r.y0, r.x1, r.y1, 0, H["pillar"])
        lv.slab("Racks", chrome, r.x0 - 0.05, r.y0 - 0.05, r.x1 + 0.05, r.y1 + 0.05, H["pillar"] - 0.12, H["pillar"])
        for k in range(5):
            z = 0.35 + k * 0.45
            col = yel if k % 2 else blue
            lv.slab("Racks", col, r.x0 - 0.02, r.y0 + 0.1, r.x0, r.y1 - 0.1, z, z + 0.06)
            lv.slab("Racks", col, r.x1, r.y0 + 0.1, r.x1 + 0.02, r.y1 - 0.1, z, z + 0.06)
    # ---- covers: wireframe cages (chrome edges) round a dark cable drum
    for r, on in covers:
        h = H["cover"]
        lv.slab("Cages", mat["cover"], r.x0 + 0.15, r.y0 + 0.15, r.x1 - 0.15, r.y1 - 0.15, on, on + h - 0.25)
        cs = [(r.x0, r.y0), (r.x1, r.y0), (r.x1, r.y1), (r.x0, r.y1)]
        for i in range(4):
            (xa, ya), (xb, yb) = cs[i], cs[(i + 1) % 4]
            chain(lv, "Cages", chrome, [bl(xa, ya, on), bl(xa, ya, on + h)], 0.035)
            chain(lv, "Cages", chrome, [bl(xa, ya, on + h), bl(xb, yb, on + h)], 0.035)
            chain(lv, "Cages", chrome, [bl(xa, ya, on + 0.03), bl(xb, yb, on + 0.03)], 0.035)
    # ---- the outer walls: stacked chrome fins and fan housings
    t = 0.0
    for k in range(int(W / 2)):
        x = 1.0 + k * 2.0
        for y, d_ in ((0.0, 1), (D, -1)):
            lv.slab("WallFins", chrome, x - 0.06, min(y, y + 0.22 * d_), x + 0.06, max(y, y + 0.22 * d_), 0.7, 8.4,
                    (8.4, 8.4, 8.4, 8.4))
    for k in range(int(D / 2)):
        y = 1.0 + k * 2.0
        for x, d_ in ((0.0, 1), (W, -1)):
            lv.slab("WallFins", chrome, min(x, x + 0.22 * d_), y - 0.06, max(x, x + 0.22 * d_), y + 0.06, 0.7, 8.4)
    for (x, y, fx, fy) in ((W / 2, 0.05, 0, 1), (W / 2, D - 0.05, 0, -1), (0.05, D / 2, 1, 0), (W - 0.05, D / 2, -1, 0)):
        vring(lv, "Fans", gun, x, y, 7.2, 1.3, 0.16, fx, fy, n=24, sides=4)
        disc(lv, "Fans", void, x, y, 7.2, 1.25, fx, fy, n=20)
        for a in range(5):
            ang = a * 2 * math.pi / 5
            dx, dz = math.cos(ang) * 1.1, math.sin(ang) * 1.1
            if fy:
                chain(lv, "Fans", chrome, [bl(x, y + 0.05 * fy, 7.2), bl(x + dx, y + 0.05 * fy, 7.2 + dz)], 0.06)
            else:
                chain(lv, "Fans", chrome, [bl(x + 0.05 * fx, y, 7.2), bl(x + 0.05 * fx, y + dx, 7.2 + dz)], 0.06)


# ------------------------------------------------------------------ Wacky Pomo dressing (Whirligig Works)
# Factory Pomo pushed cartoonish: industrial parts dressed as postmodern architecture (smokestacks as giant striped
# columns with cone and ball capitals, pediment gables on the docks), fat friendly pipes, sawtooth sheds in flat
# primaries beyond the walls. Collision stays the greybox boxes. The game adds the moving parts (goo, conveyor belts,
# cogs, the hypno wheel) and the navy cartoon outlines.
def wmat(name, color, rough=0.45, metal=0.0, emissive=0.0, alpha=1.0):
    return L.material(f"M_Wacky_{name}", color, rough=rough, metal=metal, emissive=emissive, alpha=alpha)


def stack_column(lv, x, y, r, h, band_m, cap_m, cream, navy, yel, cone):
    """A smokestack dressed as a pomo column: navy plinth, cream shaft with coloured bands, yellow ring capital, a
    cone or a ball on top."""
    lv.lathe("StackColumns", navy, [(0, 0), (r * 1.3, 0), (r * 1.3, 0.45), (r * 1.05, 0.55), (0, 0.55)], bl(x, y, 0), n=20)
    lv.lathe("StackColumns", cream, [(0, 0.5), (r, 0.5), (r, h), (0, h)], bl(x, y, 0), n=20)
    k = 0
    z = 1.4
    while z + 0.6 < h - 0.6:
        lv.lathe("StackColumns", band_m, [(0, z), (r * 1.03, z), (r * 1.03, z + 0.6), (0, z + 0.6)], bl(x, y, 0), n=20)
        z += 1.5; k += 1
    hring(lv, "StackColumns", yel, x, y, h, r * 1.15, r * 0.22, 24, sides=6)
    lv.lathe("StackColumns", navy, [(0, h), (r * 1.25, h), (r * 1.25, h + 0.18), (0, h + 0.18)], bl(x, y, 0), n=20)
    if cone:
        lv.lathe("StackColumns", cap_m, [(0, 0), (r * 1.25, 0), (0, r * 3.2)], bl(x, y, h + 0.18), n=20)
    else:
        lv.lathe("StackColumns", cap_m, sphere_prof(r * 1.1, 0, 8), bl(x, y, h + 0.18), n=20)


def dress_wacky(lv, mat, covers, pillars, catwalks, decks, pits, pads):
    navy, cream = wmat("Navy", 0x1B2340, 0.5), wmat("Cream", 0xFFF6DC, 0.5)
    red, yel, blue = wmat("Red", 0xE8452C, 0.35), wmat("Yellow", 0xFFD23F, 0.35), wmat("Blue", 0x2E6BE6, 0.35)
    orange, violet, pink = wmat("Orange", 0xF26B21, 0.35), wmat("Violet", 0x9B5DE5, 0.35), wmat("Pink", 0xFF7FB0, 0.35)
    lime = wmat("Goo", 0x9EE04A, 0.2, emissive=0.6)
    rubber, glass = wmat("Belt", 0x3A3F55, 0.8), wmat("Skylight", 0xE6F4FF, 0.15, emissive=0.35)
    cx, cy = W / 2, D / 2
    # ---- stack columns (the full-height pillars): red bands and cones on the Ember half, blue bands and balls on Tide's
    for r in pillars:
        west = r.cx < cx
        stack_column(lv, r.cx, r.cy, min(r.w, r.h) / 2, H["pillar"], red if west else blue, violet if west else red,
                     cream, navy, yel, cone=west)
    # ---- the two giant smokestacks behind the docks: the map's skyline landmarks, seen from everywhere
    for x, y, west in ((-7.0, cy - 7, True), (W + 7.0, cy + 7, False)):
        stack_column(lv, x, y, 1.8, 24.0, red if west else blue, violet if west else red, cream, navy, yel, cone=west)
    # ---- covers: gizmo crates (the textured cover boxes) and pairs of goo barrels, alternating
    for i, (r, on) in enumerate(covers):
        h = H["cover"]
        if i % 2 == 0:
            rbox1(lv, "Crates", mat["cover"], r.cx, r.cy, on, r.w, r.h, h, 0.05)
            # a small crate on top, turned, for the toy-box silhouette (off the collision, so purely visual)
            lv.slab("Crates", mat["cover"], r.cx - 0.35, r.cy - 0.35, r.cx + 0.35, r.cy + 0.35, on + h, on + h + 0.7)
        else:
            along_x = r.w >= r.h
            rr = min(r.w, r.h) / 2 * 0.92
            for k in (-1, 1):
                x = r.cx + (k * r.w / 4 if along_x else 0); y = r.cy + (0 if along_x else k * r.h / 4)
                lv.lathe("Barrels", lime, [(0, 0), (rr, 0), (rr * 1.05, h * 0.5), (rr, h), (0, h)], bl(x, y, on), n=16)
                for z in (0.15, h * 0.5, h - 0.15):
                    hring(lv, "Barrels", navy, x, y, on + z, rr * 1.04, 0.04, 16, sides=4)
                lv.lathe("Barrels", lime, sphere_prof(0.16, 0, 4), bl(x + rr * 0.7, y, on + h - 0.05), n=8)   # a goo blob
    # ---- the vat: a hazard lip round the edge, fat pink feed pipes, a spout on the walls that have no ramp
    for p in pits:
        seg = 0.6
        for (x0, y0, x1, y1, along) in ((p.x0, p.y0 - 0.3, p.x1, p.y0, True), (p.x0, p.y1, p.x1, p.y1 + 0.3, True),
                                       (p.x0 - 0.3, p.y0, p.x0, p.y1, False), (p.x1, p.y0, p.x1 + 0.3, p.y1, False)):
            L_ = (x1 - x0) if along else (y1 - y0)
            for k in range(int(L_ / seg)):
                a = k * seg
                m = yel if k % 2 == 0 else navy
                if along:
                    lv.slab("VatLip", m, x0 + a, y0, min(x1, x0 + a + seg), y1, -0.03, 0.012)
                else:
                    lv.slab("VatLip", m, x0, y0 + a, x1, min(y1, y0 + a + seg), -0.03, 0.012)
        for sx in (-1, 1):   # spouts: a pipe mouth in each side wall of the vat, just under the floor
            x = p.x0 + 0.02 if sx < 0 else p.x1 - 0.02
            y = p.cy - 2.5 * sx
            disc(lv, "Spouts", navy, x, y, -1.1, 0.55, -sx, 0, n=16, th=0.05)
            vring(lv, "Spouts", pink, x - 0.04 * sx, y, -1.1, 0.5, 0.1, -sx, 0, n=16, sides=6)
    # ---- the hypno wheel's gantry: a yellow truss over the vat on two navy posts outside the walls (the game hangs
    # and spins the wheel from it)
    top = 14.5
    for y in (-1.2, D + 1.2):
        chain(lv, "WheelGantry", navy, [bl(cx, y, 0), bl(cx, y, top)], 0.35)
    chain(lv, "WheelGantry", yel, [bl(cx, -1.2, top), bl(cx, D + 1.2, top)], 0.32)
    for k in range(12):
        y0_ = -1.2 + (D + 2.4) * k / 12; y1_ = -1.2 + (D + 2.4) * (k + 1) / 12
        chain(lv, "WheelGantry", yel, [bl(cx, y0_, top - (0 if k % 2 else 1.0)), bl(cx, y1_, top - (1.0 if k % 2 else 0))], 0.1)
    chain(lv, "WheelGantry", yel, [bl(cx, -1.2, top - 1.0), bl(cx, D + 1.2, top - 1.0)], 0.12)
    # ---- docks: a pediment gable on the back of each, team colour with a navy coping and a cream porthole
    for d in decks:
        west = d.cx < cx
        m = orange if west else blue
        bx0, bx1 = (d.x0, d.x0 + 0.6) if west else (d.x1 - 0.6, d.x1)
        mid, peak, z0 = d.cy, H["deck"] + 5.0, H["deck"]
        lv.slab("Pediments", m, bx0, d.y0, bx1, mid, z0, peak, (z0, z0, peak, peak))
        lv.slab("Pediments", m, bx0, mid, bx1, d.y1, z0, peak, (peak, peak, z0, z0))
        for (ya, yb, za, zb) in ((d.y0, mid, z0, peak), (mid, d.y1, peak, z0)):
            chain(lv, "Pediments", navy, [bl((bx0 + bx1) / 2, ya, za + 0.15), bl((bx0 + bx1) / 2, yb, zb + 0.15)], 0.22)
        fx = 1 if west else -1
        px = bx1 + 0.02 if west else bx0 - 0.02
        disc(lv, "Pediments", cream, px, mid, z0 + 2.2, 1.3, fx, 0, n=24, th=0.04)
        vring(lv, "Pediments", navy, px, mid, z0 + 2.2, 1.35, 0.14, fx, 0, n=24, sides=6)
        front = d.x1 if west else d.x0
        lv.slab("DockTrim", navy, front - 0.12, d.y0, front + 0.12, d.y1, H["deck"] - 0.1, H["deck"] + 0.02)
    # ---- pipes: fat friendly pipes along the outer walls over the pipe galleries, with wiggles and elbows
    for y, side in ((0.35, 1), (D - 0.35, -1)):
        for z, m, off in ((5.2, pink, 0.0), (6.3, yel, 0.5)):
            pts = []
            for k in range(41):
                x = 1.0 + (W - 2.0) * k / 40
                wig = 0.45 * math.sin(k * 0.9 + off * 3) if 12 < k < 28 else 0.0
                pts.append(bl(x, y + side * 0.05, z + wig))
            chain(lv, "Pipes", m, pts, 0.26)
        for x in (6.0, 18.0, 32.0, 44.0):   # navy brackets holding them to the wall
            lv.slab("Pipes", navy, x - 0.1, min(y, y - side * 0.4), x + 0.1, max(y, y + side * 0.4), 4.7, 6.8)
    # ---- the conveyor belt: dark rubber laid flush on the lane boxes (the game moves chevrons over it)
    belts = ((-16, -13.5, 14, -11.5), (14, -13.5, 16, 11.5), (-14, 11.5, 16, 13.5), (-16, -11.5, -14, 13.5))
    for x0, y0, x1, y1 in belts:
        lv.slab("Conveyor", rubber, x0 + cx, y0 + cy, x1 + cx, y1 + cy, 0.0, 0.012)
    # ---- spring pads: a red coil collar round each
    for (x, y, z) in pads:
        for k in range(3):
            hring(lv, "Springs", red, x, y, z + 0.06 + k * 0.08, 1.0, 0.05, 20, sides=4)
    # ---- the skyline: sawtooth sheds in flat primaries beyond the north and south walls, skylights on the steep faces
    cols = (red, yel, blue, violet, orange)
    for side, (ya, yb) in ((1, (-16.0, -1.5)), (-1, (D + 1.5, D + 16.0))):
        for k in range(12):
            x0 = -8.0 + k * 5.5; x1 = x0 + 5.5
            lo, hi = 10.0, 13.5
            m = cols[(k + (0 if side > 0 else 2)) % len(cols)]
            if side > 0:
                lv.slab("Sheds", m, x0, ya, x1, yb, 0, hi, (lo, hi, hi, lo))
                lv.slab("Sheds", glass, x1 - 0.12, ya, x1, yb, lo, hi)
            else:
                lv.slab("Sheds", m, x0, ya, x1, yb, 0, hi, (hi, lo, lo, hi))
                lv.slab("Sheds", glass, x0, ya, x0 + 0.12, yb, lo, hi)
            lv.slab("Sheds", navy, x0, ya, x1, yb, 9.2, 9.6)


def vmat(name, color, rough=0.4, metal=0.0, emissive=0.0, alpha=1.0):
    return L.material(f"M_Vapor_{name}", color, rough=rough, metal=metal, emissive=emissive, alpha=alpha)


def _poly(bm, pts):
    """One flat face through Blender-space points (for the skylight's triangular panes)."""
    bm.faces.new([bm.verts.new(p) for p in pts])


SIGNS = []   # Palmside neon signs: (px0, px1, face_pz, facing_south, z0, z1, atlas cell), for sign_uvs


def sign_uvs(ob):
    """Map each sign's front face onto its cell of the 2 x 4 sign atlas (make_textures.vapor_signs); the edges get a
    corner of the backing board."""
    me = ob.data
    uv = me.uv_layers.active or me.uv_layers.new(name="UVMap")
    for p in me.polygons:
        c = p.center
        px, pz = c.x, -c.y
        sg = next((g for g in SIGNS if g[0] - 0.01 <= px <= g[1] + 0.01 and abs(pz - g[2]) < 0.2), None)
        if not sg:
            continue
        x0, x1, _, south, z0, z1, cell = sg
        col, row = cell % 2, cell // 2
        u0, vb = col * 0.5, 1 - (row + 1) * 0.25
        front = (p.normal.y < -0.5) if south else (p.normal.y > 0.5)
        for li in p.loop_indices:
            v = me.vertices[me.loops[li].vertex_index].co
            if front:
                f = (v.x - x0) / (x1 - x0)
                uv.data[li].uv = (u0 + 0.5 * (f if south else 1 - f), vb + 0.25 * (v.z - z0) / (z1 - z0))
            else:
                uv.data[li].uv = (u0 + 0.02, vb + 0.03)


def dress_vapor(lv, mat, covers, catwalks, uppers, decks, pits):
    """Palmside Galleria: lintels over the shop doors, lit shop windows, neon signs, gallery neon, chrome columns, the
    tiered fountain, palm planters, shop counters, and the mall roof with its pyramid skylight over the court."""
    cx, cy = W / 2, D / 2
    pink, aqua = vmat("NeonPink", 0xFF6FB5, emissive=2.2), vmat("NeonAqua", 0x3FE0D0, emissive=2.2)
    winA, winB = vmat("ShopGlowA", 0xFFC4DE, emissive=0.9), vmat("ShopGlowB", 0xB4F4EA, emissive=0.9)
    chrome = vmat("Chrome", 0xE8E6EE, rough=0.12, metal=0.9)
    plum = vmat("Plum", 0x241640, rough=0.5)
    trunk_a, trunk_b = vmat("PalmTrunk", 0x9A7650, rough=0.8), vmat("PalmTrunkDark", 0x6E5236, rough=0.8)
    frond, soil = vmat("PalmFrond", 0x2E7D5B, rough=0.6), vmat("Soil", 0x3A2A22, rough=0.95)
    water = vmat("FountainWater", 0x5FE8E0, rough=0.05, emissive=0.5, alpha=0.7)
    jet = vmat("FountainJet", 0xCFFFFA, rough=0.05, emissive=0.8, alpha=0.35)
    glass = vmat("SkylightGlass", 0x6A4FB0, rough=0.05, alpha=0.22)
    P = lambda px, pz, z: bl(px + cx, pz + cy, z)                      # noqa: E731  plan point -> Blender

    def slab(part, m, px0, pz0, px1, pz1, b, t):
        lv.slab(part, m, min(px0, px1) + cx, min(pz0, pz1) + cy, max(px0, px1) + cx, max(pz0, pz1) + cy, b, t)

    # ---- shops (north row; the south row is the same turned 180 degrees). Lintels close the space over each door,
    # so a grate that is down really shuts the shop (before, you could drop in from the gallery over a front grate).
    for i, a in enumerate((-16, -8, 0, 8)):
        for k in (1, -1):                                   # k = -1: the south row, point-mirrored
            m = lambda v: v * k                               # noqa: E731
            slab("Lintels-col", mat["wall"], m(a + 2.5), m(-12.125), m(a + 5.5), m(-11.875), 2.7, H["wall"])
            slab("Lintels-col", mat["wall"], m(a + 2.5), m(-16.125), m(a + 5.5), m(-15.875), 3.2, H["wall"])
            win = winA if i % 2 == 0 else winB
            for x0, x1 in ((a + 0.3, a + 2.2), (a + 5.8, a + 7.7)):    # lit display windows either side of the door
                slab("ShopWindows", win, m(x0), m(-11.875), m(x1), m(-11.835), 0.55, 2.35)
                slab("ShopWindows", mat["metal"], m(x0 - 0.06), m(-11.875), m(x1 + 0.06), m(-11.825), 0.45, 0.55)
            # neon sign on the gallery-level wall, centred over the door
            z0, z1 = 4.2, 5.7
            slab("Signs", plum, m(a + 1), m(-11.875), m(a + 7), m(-11.815), z0, z1)
            x0, x1 = sorted((m(a + 1), m(a + 7)))
            SIGNS.append((x0, x1, m(-11.845), k > 0, z0, z1, i + (0 if k > 0 else 4)))
    # ---- neon under every gallery and bridge edge: pink on the north and west, aqua on the south and east
    for r in catwalks + uppers:
        north = r.cy < cy - 0.1 or (abs(r.cy - cy) < 0.1 and r.cx < cx)
        m_ = pink if north else aqua
        top = H["upper"] if r in uppers else H["catwalk"]
        zb, zt = top - 0.26, top - 0.16
        e = 0.035
        lv.slab("GalleryNeon", m_, r.x0, r.y0 - e, r.x1, r.y0, zb, zt)
        lv.slab("GalleryNeon", m_, r.x0, r.y1, r.x1, r.y1 + e, zb, zt)
        lv.slab("GalleryNeon", m_, r.x0 - e, r.y0, r.x0, r.y1, zb, zt)
        lv.slab("GalleryNeon", m_, r.x1, r.y0, r.x1 + e, r.y1, zb, zt)
    # ---- mirrored chrome columns holding up the galleries over the street
    for px, pz in ((-4, -8.25), (4, -8.25), (4, 8.25), (-4, 8.25)):
        lv.slab("Columns-col", chrome, px - 0.25 + cx, pz - 0.25 + cy, px + 0.25 + cx, pz + 0.25 + cy, 0, H["catwalk"] - 0.3, visual=False)
        lv.lathe("Columns", chrome, [(0, 0), (0.34, 0), (0.34, 0.12), (0.26, 0.2), (0.26, 2.5), (0.34, 2.58), (0.34, 2.7), (0, 2.7)],
                 P(px, pz, 0), n=16)
        hring(lv, "Columns", mat["metal"], px + cx, pz + cy, 0.2, 0.27, 0.04, 16, sides=4)
        hring(lv, "Columns", mat["metal"], px + cx, pz + cy, 2.5, 0.27, 0.04, 16, sides=4)
    # ---- cover: the fountain (in the food court), palm planters (square, on the mall floor), shop counters
    for r, on in covers:
        h = H["cover"]
        top = on + h
        if r.contains(cx, cy):                              # the tiered fountain: memphis-tile basin, water, two bowls
            rbox1(lv, "Fountain", mat["cover"], r.cx, r.cy, on, r.w, r.h, h, 0.12)
            lv.slab("Fountain", water, r.x0 + 0.2, r.y0 + 0.2, r.x1 - 0.2, r.y1 - 0.2, top - 0.1, top + 0.005)
            lv.slab("Fountain-col", mat["cover"], r.cx - 0.7, r.cy - 0.7, r.cx + 0.7, r.cy + 0.7, top, top + 1.0, visual=False)
            lv.lathe("Fountain", chrome, [(0, 0), (0.42, 0), (0.3, 0.25), (0.22, 1.25), (0, 1.25)], bl(r.cx, r.cy, top - 0.1), n=16)
            for z, R_ in ((top + 0.35, 0.95), (top + 0.95, 0.55)):
                lv.lathe("Fountain", mat["metal"], [(0, 0), (0.18, 0), (R_, 0.22), (R_ + 0.05, 0.3), (R_ - 0.04, 0.3), (0, 0.12)],
                         bl(r.cx, r.cy, z), n=20)
                lv.lathe("Fountain", water, [(0, 0.2), (R_ - 0.04, 0.2), (R_ - 0.04, 0.26), (0, 0.26)], bl(r.cx, r.cy, z), n=20)
            lv.lathe("FountainJet", jet, [(0, 0), (0.16, 0), (0.05, 1.3), (0, 1.4)], bl(r.cx, r.cy, top + 1.2), n=10)
            for k in range(6):                              # six arcs falling into the top bowl
                a = k * math.pi / 3
                pts = [bl(r.cx + 0.45 * t * math.cos(a), r.cy + 0.45 * t * math.sin(a), top + 2.2 + 0.5 * t - 1.1 * t * t) for t in (0, 0.5, 1.0, 1.3)]
                chain(lv, "FountainJet", jet, pts, 0.03)
            continue
        if abs(r.w - r.h) < 0.1 and on == 0:                # palm planter: round pot, a curved trunk and drooping fronds
            R_ = r.w / 2
            lv.lathe("Planters", mat["cover"], [(0, 0), (R_ * 0.92, 0), (R_ * 1.02, h - 0.1), (R_ * 1.04, h), (0, h)], bl(r.cx, r.cy, 0), n=20)
            hring(lv, "Planters", mat["metal"], r.cx, r.cy, h, R_ * 1.02, 0.05, 20, sides=4)
            lv.lathe("Planters", soil, [(0, 0), (R_ * 0.98, 0), (R_ * 0.98, 0.02), (0, 0.02)], bl(r.cx, r.cy, h - 0.06), n=16)
            lx = 0.35 if r.cx < cx else -0.35                 # lean out over the court, away from the gallery edge
            lz = 0.7 if r.cy < cy else -0.7
            pts = [bl(r.cx + lx * t * t, r.cy + lz * t * t, h + 3.9 * t) for t in [k / 6 for k in range(7)]]
            for j, (a_, b_) in enumerate(zip(pts, pts[1:])):
                chain(lv, "Palms", trunk_a if j % 2 == 0 else trunk_b, [a_, b_], 0.17 - 0.01 * j)
            T = pts[-1]
            for k in range(8):
                ang = k * math.pi / 4 + 0.2
                pts_ = [T + Vector((math.cos(ang) * d, math.sin(ang) * d, z)) for d, z in ((0, 0), (0.5, 0.25), (0.95, 0.2), (1.3, -0.05), (1.5, -0.4))]
                for j, (a_, b_) in enumerate(zip(pts_, pts_[1:])):
                    chain(lv, "Palms", frond, [a_, b_], 0.075 - 0.013 * j)
            continue
        # shop counter: tiled front, brass top, a little plum till
        rbox1(lv, "Counters", mat["cover"], r.cx, r.cy, on, r.w, r.h, h - 0.06, 0.04)
        lv.slab("Counters", mat["metal"], r.x0 - 0.04, r.y0 - 0.04, r.x1 + 0.04, r.y1 + 0.04, top - 0.06, top)
        lv.slab("Counters", plum, r.cx - 0.22, r.cy - 0.18, r.cx + 0.22, r.cy + 0.18, top, top + 0.28)
    # ---- the mall roof, with a hole over the Fountain Court for the pyramid skylight (above reach, so no collision)
    sx, sz = 10.0, 8.0
    hole = R("skylight", cx - sx, cy - sz, cx + sx, cy + sz)
    for c in cells_without(R("roof", -1, -1, W + 1, D + 1), [hole]):
        lv.slab("Roof", mat["ceiling"], *c, H["wall"], H["wall"] + 0.4)
    base, apex = H["wall"] + 0.4, H["wall"] + 6.5
    A = P(0, 0, apex)
    corners = [P(-sx, -sz, base), P(sx, -sz, base), P(sx, sz, base), P(-sx, sz, base)]
    for k in range(4):
        lv.builder("SkylightGlass").add(_poly, ([corners[k], corners[(k + 1) % 4], A],), glass, Matrix.Identity(4))
        chain(lv, "Skylight", chrome, [corners[k], A], 0.09)
        chain(lv, "Skylight", chrome, [corners[k], corners[(k + 1) % 4]], 0.12)
        for f in (0.25, 0.5, 0.75):                         # mullions: horizontal rings round the pyramid
            a_ = corners[k].lerp(A, f); b_ = corners[(k + 1) % 4].lerp(A, f)
            chain(lv, "Skylight", chrome, [a_, b_], 0.05)
    # the neon ring round the skylight's edge, seen from the whole court
    for (x0, y0, x1, y1) in ((-sx, -sz, sx, -sz + 0.08), (-sx, sz - 0.08, sx, sz), (-sx, -sz, -sx + 0.08, sz), (sx - 0.08, -sz, sx, sz)):
        slab("SkylightNeon", pink if y0 < 0 or x0 < 0 else aqua, x0, y0, x1, y1, H["wall"] - 0.12, H["wall"])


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


PAD_GAPS = []   # openings in railed edges where a jump pad throws you over: (x0, y0, x1, y1), plan metres


def open_spans(a0, a1, gaps):
    """[a0, a1] minus the (g0, g1) gaps, as a list of spans."""
    out, a = [], a0
    for g0, g1 in sorted(gaps):
        if g0 > a:
            out.append((a, min(g0, a1)))
        a = max(a, g1)
    if a < a1:
        out.append((a, a1))
    return [(u, v) for u, v in out if v - u > 1e-3]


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
    if GOOGIE:                                  # Tide's motel wing gets turquoise doors
        mat["deckb"] = m("M_Googie_DeckTide", 0xD9CFB8, rough=0.8)
        TEX_OF["M_Googie_DeckTide"] = "deckb"
    if COSMO:                                   # Tide's Orbit lab gets the teal orbit mural
        mat["deckb"] = m("M_Cosmo_DeckTide", 0xD9CFB8, rough=0.7)
        TEX_OF["M_Cosmo_DeckTide"] = "deckb"
    if VAPOR:                                   # Tide's anchor store is Lagoon Court (teal)
        mat["deckb"] = m("M_Vapor_DeckTide", 0xD9CFB8, rough=0.5)
        TEX_OF["M_Vapor_DeckTide"] = "deckb"
    if WACKY:                                   # Tide's dock gets the blue corrugated front
        mat["deckb"] = m("M_Wacky_DeckTide", 0xD9CFB8, rough=0.5)
        TEX_OF["M_Wacky_DeckTide"] = "deckb"
    if SCHOL:                                   # Tide's Library deck panel and the Library wing's bookcase walls
        mat["deckb"] = m("M_Schol_DeckTide", 0xD9CFB8, rough=0.3)
        TEX_OF["M_Schol_DeckTide"] = "deckb"
        mat["wallb"] = m("M_Schol_Bookcases", 0xA8743E, rough=0.7)
        TEX_OF["M_Schol_Bookcases"] = "wallb"
    if NOUVEAU:                                 # the stained-glass skylight over the Pool of Pearls
        mat["stained"] = m("M_Nouveau_StainedGlass", 0xFFFFFF, rough=0.1, alpha=0.6)
        TEX_OF["M_Nouveau_StainedGlass"] = "glass"
    for mm in mat.values():
        if mm.name in TEX_OF:
            texture(mm, TEX_OF[mm.name])
    lv = Level()
    notes = []
    landmark, columns, drums = None, [], []      # filled for the Memphis dressing
    y2k_lamps, y2k_covers, y2k_pods, y2k_frosts = [], [], [], []   # and for the Y2K one
    kit_covers, kit_walls = [], []                                   # and for the pass-1 prop kits
    d_covers, d_pillars, d_pads = [], [], []                         # and for the Googie / Nouveau dressing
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
        ends = ("upper", "tower", "deck", "catwalk", "pit", "ground") if CFG.get("ramps_to_catwalks") else ("tower", "deck", "pit", "ground")
        if CFG.get("pit_first"):   # Lumen: the pit ramp's low end is under the observatory, so it must find the pit first
            ends = ("pit",) + tuple(k for k in ends if k != "pit")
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
    if SCHOL:      # Lumen: the Library half (east of the rotunda) is lined with bookcases; the Science half stays chalk
        sx = W / 2 + 11
        for x0, y0, x1, y1, wm in ((-t, -t, sx, 0, "wall"), (sx, -t, W + t, 0, "wallb"), (-t, D, sx, D + t, "wall"),
                                   (sx, D, W + t, D + t, "wallb"), (-t, 0, 0, D, "wall"), (W, 0, W + t, D, "wallb")):
            lv.slab("Walls-col", mat[wm], x0, y0, x1, y1, H["pit"] - 0.5, H["wall"])
    else:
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
        lv.slab("Decks-col", mat["deckb"] if (GOOGIE or COSMO or SCHOL or WACKY or VAPOR) and r.cx > W / 2 else mat["deck"], r.x0, r.y0, r.x1, r.y1, 0, H["deck"])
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

    # ---- jump pads: a lift mark drawn on an upper deck or a catwalk becomes a jump pad just outside its edge that
    # throws you over that edge onto it. Returns (kind, x, y, push, upper or None, (rect, side) or None).
    def pad_throw(kind, x, y):
        if kind != "Lift":
            return kind, x, y, None, None, None
        up = next((r for r in by("upper") if r.contains(x, y)), None)
        if up:
            gap = {"w": x - up.x0, "e": up.x1 - x, "n": y - up.y0, "s": up.y1 - y}
            side = min(gap, key=gap.get)
            x = {"w": up.x0 - 1.4, "e": up.x1 + 1.4}.get(side, x)
            y = {"n": up.y0 - 1.4, "s": up.y1 + 1.4}.get(side, y)
            push = {"w": [1, 0], "e": [-1, 0], "n": [0, 1], "s": [0, -1]}[side]
            return "JumpPad", x, y, push, up, (up, side)
        cw = next((r for r in by("catwalk") if r.contains(x, y)), None)
        if not cw:
            return kind, x, y, None, None, None
        by_mark = CFG.get("pad_side_by_mark")
        if cw.w > cw.h:
            south = (y > cw.cy) if by_mark and abs(y - cw.cy) > 0.01 else cw.cy <= D / 2
            y = cw.y1 + 1.4 if south else cw.y0 - 1.4
            return "JumpPad", x, y, [0, -1 if y > cw.cy else 1], None, (cw, "s" if south else "n")
        east = (x > cw.cx) if by_mark and abs(x - cw.cx) > 0.01 else cw.cx < W / 2
        x = cw.x1 + 1.4 if east else cw.x0 - 1.4
        return "JumpPad", x, y, [-1 if x > cw.cx else 1, 0], None, (cw, "e" if east else "w")

    # Where a jump pad throws you over a railed edge, the railing gets a 2.6 m opening (mesh and collision both).
    # (also in the Memphis balustrades, see dress_memphis)
    pad_gaps = PAD_GAPS   # (x0, y0, x1, y1) in plan metres: a rail segment inside one is left out
    pad_gaps.clear()
    for kind, sub, x, y in marks:
        kind, px, py, push, up, edge = pad_throw(kind, x, y)
        if kind in ("Lift", "JumpPad"):   # and no railing right beside the pad itself, where you stand to ride it
            pad_gaps.append((px - 1.3, py - 1.3, px + 1.3, py + 1.3))
        if edge:
            r, side = edge
            ex = {"w": r.x0, "e": r.x1}.get(side)
            ey = {"n": r.y0, "s": r.y1}.get(side)
            if ex is not None:
                pad_gaps.append((ex - 0.3, py - 1.3, ex + 0.3, py + 1.3))
            else:
                pad_gaps.append((px - 1.3, ey - 0.3, px + 1.3, ey + 0.3))

    # ---- catwalks and bridges
    for r in by("catwalk") + by("upper"):      # upper: a second, higher catwalk level (Kosmograd's saucer roof)
        t = H[r.kind]
        lv.slab("Catwalks-col", mat["catwalk"], r.x0, r.y0, r.x1, r.y1, t - 0.3, t)
        along_x = r.w > r.h
        floating = CFG.get("floating_centre") and r.contains(W / 2, D / 2)   # Gunmetal's platform hangs on cables
        if t > 0.5 and not floating:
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
        # thin rails on long edges, with gaps where another catwalk, upper bridge or ramp joins. Each rail gets a
        # collision box from the walkway up to the bar (tools/qa/rails.mjs checks it): a railing must stop you.
        def rail_x(y, x0, x1):
            gaps = sorted((b.x0, b.x1) for b in by("catwalk") + by("upper") + by("ramp")
                          if b is not r and b.x0 < x1 and b.x1 > x0 and b.y0 - 0.1 <= y <= b.y1 + 0.1)
            gaps = sorted(gaps + [(g[0], g[2]) for g in pad_gaps if g[0] < x1 and g[2] > x0 and g[1] <= y <= g[3]])
            xa = x0
            for g0, g1 in gaps + [(x1, x1)]:
                lv.slab("Rails", mat["metal"], xa, y - 0.04, max(xa, g0), y + 0.04, t + 0.95, t + 1.0)
                lv.slab("Rails-col", mat["metal"], xa, y - 0.04, max(xa, g0), y + 0.04, t, t + 1.0, visual=False)
                xa = max(xa, g1)

        def rail_y(x, y0, y1):
            gaps = sorted((b.y0, b.y1) for b in by("catwalk") + by("upper") + by("ramp")
                          if b is not r and b.y0 < y1 and b.y1 > y0 and b.x0 - 0.1 <= x <= b.x1 + 0.1)
            gaps = sorted(gaps + [(g[1], g[3]) for g in pad_gaps if g[1] < y1 and g[3] > y0 and g[0] <= x <= g[2]])
            ya = y0
            for g0, g1 in gaps + [(y1, y1)]:
                lv.slab("Rails", mat["metal"], x - 0.04, ya, x + 0.04, max(ya, g0), t + 0.95, t + 1.0)
                lv.slab("Rails-col", mat["metal"], x - 0.04, ya, x + 0.04, max(ya, g0), t, t + 1.0, visual=False)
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
        if GOOGIE or NOUVEAU or COSMO or METAL or SCHOL or WACKY or VAPOR:   # dressed as cars, booths, pumps, shells, dishes, benches, cages, desks
            lv.slab("Cover-col", mat["cover"], r.x0, r.y0, r.x1, r.y1, on, on + H["cover"], visual=False)
            d_covers.append((r, on))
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
        if (GOOGIE or NOUVEAU or COSMO or METAL or WACKY) and not full:   # pillars: columns, pylons, signs, statues, racks
            base = H["pit"] if GOOGIE and r.contains(W / 2, D / 2) else 0
            if COSMO or METAL or WACKY:
                base = surface_height(rects, r.cx, r.cy, ("pit", "ground")) or 0.0
            lv.slab("Walls-col", mat["wall"], r.x0, r.y0, r.x1, r.y1, base, H["pillar"], visual=False)
            d_pillars.append(r)
            continue
        if KIT == "spindle" and full and min(r.w, r.h) >= 1.9 and max(r.w, r.h) < 12:   # long walls get arcade rows
            lv.slab("Walls-col", mat["wall"], r.x0, r.y0, r.x1, r.y1, H["pit"] - 0.5, H["wall"], visual=False)
            kit_walls.append(r)
            continue
        wm = mat["wallb"] if SCHOL and r.x0 > W / 2 + 12 else mat["wall"]
        lv.slab("Walls-col", wm, r.x0, r.y0, r.x1, r.y1, H["pit"] - 0.5, H["wall"] if full else H["pillar"])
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
            lv.slab("AtriumGlass-col", mat.get("stained", mat["window"]), p.x0, p.y0, p.x1, p.y1, top + 0.2, top + 0.3)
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
        kind, x, y, push, up, _ = pad_throw(kind, x, y)
        if up:   # a pad drawn on an upper deck: a jump pad just outside its nearest edge, throwing you onto it
            z = surface_height(rects, x, y, ("tower", "deck", "catwalk", "pit", "ground")) or 0.0
        elif kind in ("Lift", "JumpPad"):
            z = surface_height(rects, x, y) or 0.0
        elif CFG.get("pit_first") and in_kind("pit", x, y):
            z = H["pit"]
        elif in_kind("upper", x, y):
            z = H["upper"]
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
        if push and CFG.get("pad_rise"):   # how far up the pad's platform is, so the game can throw you that high
            web["markers"][-1]["rise"] = round((H["upper"] if up else H["catwalk"]) - z, 3)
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
        if kind == "JumpPad":
            d_pads.append((x, y, z))
        if kind in ("Lift", "JumpPad"):
            lv.lathe("Lifts", mat["lift"], [(0, 0), (0.9, 0), (0.9, 0.06), (0, 0.06)], bl(x, y, z), n=20)
        if kind == "Pickup":
            lv.slab("PickupPads", mat["metal"], x - 0.5, y - 0.5, x + 0.5, y + 0.5, z, z + 0.08)
    if GOOGIE:
        dress_googie(lv, mat, d_covers, d_pillars, by("catwalk"), by("deck"))
    if NOUVEAU:
        dress_nouveau(lv, mat, d_covers, d_pillars, by("catwalk"), ramps, by("wall"), d_pads)
    if COSMO:
        dress_cosmo(lv, mat, d_covers, d_pillars, by("catwalk"), by("upper"), by("deck"), by("pit"), d_pads)
    if METAL:
        dress_metal(lv, mat, d_covers, d_pillars, by("catwalk"), by("upper"), by("pit"), d_pads)
    if WACKY:
        dress_wacky(lv, mat, d_covers, d_pillars, by("catwalk"), by("deck"), by("pit"), d_pads)
    if SCHOL:
        dress_scholastic(lv, mat, d_covers, by("upper"), by("deck"), by("pit"), by("wall"))
    if VAPOR:
        dress_vapor(lv, mat, d_covers, by("catwalk"), by("upper"), by("deck"), by("pit"))
    for k, zname in CFG.get("zones", {}).items():
        for r in by(k):
            if k == "pit":
                z0, z1 = H["pit"], (CFG.get("water") if zname == "Water" else CFG.get("hill_top", CFG.get("ceiling", H["wall"])))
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
    if "Signs" in objs:
        sign_mat = L.material("M_Vapor_Signs", 0xFFFFFF, rough=0.4)
        texture(sign_mat, "signs")
        objs["Signs"].data.materials[0] = sign_mat
        sign_uvs(objs["Signs"])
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
