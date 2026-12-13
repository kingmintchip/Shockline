"""SHOCKLINE Blender build library.

Shared helpers for the scripted asset builds. Run builds with:
    blender -b -P blender/scripts/build_spaceman.py

Modelling convention (copied from the three.js prototype so numbers carry over):
parts are described in "proto space": +Y up, the model faces -Z, metres.
Every point is converted to Blender space on the way in (+Z up, model faces -Y,
the model's left side is +X), which glTF then exports as +Y up, facing +Z
(Godot's MODEL_FRONT).
"""
import math
import bmesh
import bpy
from mathutils import Matrix, Vector

# proto (x, y, z) -> blender (-x, z, y): a proper rotation, so normals stay valid.
PROTO_TO_BL = Matrix(((-1, 0, 0, 0), (0, 0, 1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))


def srgb_to_linear(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def hex_rgb(h):
    return tuple(srgb_to_linear(((h >> s) & 255) / 255) for s in (16, 8, 0))


# ------------------------------------------------------------------ materials
def material(name, color=0xffffff, rough=0.5, metal=0.0, emissive=0.0, alpha=1.0):
    """Principled material that the glTF exporter maps 1:1 to a Godot StandardMaterial3D."""
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes.get("Principled BSDF")
    rgb = hex_rgb(color)
    if emissive:
        b.inputs["Base Color"].default_value = (0, 0, 0, 1)
        b.inputs["Emission Color"].default_value = (*rgb, 1)
        b.inputs["Emission Strength"].default_value = emissive
    else:
        b.inputs["Base Color"].default_value = (*rgb, 1)
        b.inputs["Emission Strength"].default_value = 0.0
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    b.inputs["Alpha"].default_value = alpha
    if alpha < 1:
        if hasattr(m, "surface_render_method"):
            m.surface_render_method = "BLENDED"
        if hasattr(m, "blend_method"):
            m.blend_method = "BLEND"
    m.diffuse_color = (*rgb, alpha)
    return m


def set_emission(m, color, strength):
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Emission Color"].default_value = (*hex_rgb(color), 1)
    b.inputs["Emission Strength"].default_value = strength


def set_base(m, color):
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*hex_rgb(color), 1)
    m.diffuse_color = (*hex_rgb(color), 1)


# ------------------------------------------------------------------ transforms
def trs(x=0, y=0, z=0, rx=0, ry=0, rz=0, sx=1, sy=1, sz=1):
    """Proto-space transform with three.js Euler 'XYZ' order (R = Rx @ Ry @ Rz)."""
    R = Matrix.Rotation(rx, 4, "X") @ Matrix.Rotation(ry, 4, "Y") @ Matrix.Rotation(rz, 4, "Z")
    S = Matrix.Diagonal((sx, sy, sz, 1))
    return Matrix.Translation((x, y, z)) @ R @ S


# ------------------------------------------------------------------ primitive generators (proto space, temp bmesh)
def _rbox(bm, w, h, d, r, seg):
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=(w, h, d), verts=bm.verts)
    r = min(r, w / 2 - 1e-4, h / 2 - 1e-4, d / 2 - 1e-4)
    if r > 0.002 and seg > 0:
        bmesh.ops.bevel(bm, geom=list(bm.verts) + list(bm.edges), offset=r, offset_type="OFFSET",
                        segments=seg, profile=0.5, affect="EDGES", clamp_overlap=True)


def _lathe(bm, prof, n):
    """Revolve a (radius, y) profile, ordered bottom to top, around the Y axis."""
    rings = []
    for r, y in prof:
        if r < 1e-6:
            rings.append([bm.verts.new((0, y, 0))])
        else:
            rings.append([bm.verts.new((r * math.cos(2 * math.pi * i / n), y, -r * math.sin(2 * math.pi * i / n)))
                          for i in range(n)])
    for a, b in zip(rings, rings[1:]):
        for i in range(n):
            j = (i + 1) % n
            if len(a) == 1 and len(b) == 1:
                continue
            if len(a) == 1:
                bm.faces.new((a[0], b[j], b[i]))
            elif len(b) == 1:
                bm.faces.new((a[i], a[j], b[0]))
            else:
                bm.faces.new((a[i], a[j], b[j], b[i]))


def _cyl(bm, r1, r2, h, n):
    # three CylinderGeometry: radiusTop, radiusBottom
    _lathe(bm, [(0, -h / 2), (r2, -h / 2), (r1, h / 2), (0, h / 2)], n)


def _sphere(bm, r, n, rings):
    prof = [(r * math.sin(math.pi * k / rings), -r * math.cos(math.pi * k / rings)) for k in range(rings + 1)]
    _lathe(bm, prof, n)


def _capsule(bm, r, length, n, cap_rings):
    prof = []
    for k in range(cap_rings + 1):
        a = -math.pi / 2 + (math.pi / 2) * k / cap_rings
        prof.append((r * math.cos(a), -length / 2 + r * math.sin(a)))
    for k in range(cap_rings + 1):
        a = (math.pi / 2) * k / cap_rings
        prof.append((r * math.cos(a), length / 2 + r * math.sin(a)))
    _lathe(bm, prof, n)


def _torus(bm, R, t, n, m, arc=2 * math.pi):
    closed = arc >= 2 * math.pi - 1e-6
    count = n if closed else n + 1
    rings = []
    for i in range(count):
        u = arc * i / n
        cu, su = math.cos(u), math.sin(u)
        ring = []
        for j in range(m):
            v = 2 * math.pi * j / m
            ring.append(bm.verts.new(((R + t * math.cos(v)) * cu, (R + t * math.cos(v)) * su, t * math.sin(v))))
        rings.append(ring)
    for i in range(count if closed else count - 1):
        a, b = rings[i], rings[(i + 1) % count]
        for j in range(m):
            k = (j + 1) % m
            bm.faces.new((a[j], b[j], b[k], a[k]))
    if not closed:
        bm.faces.new(list(reversed(rings[0])))
        bm.faces.new(rings[-1])


# ------------------------------------------------------------------ the part builder
class MeshBuilder:
    """Accumulates parts into one mesh: per-face material, per-vertex bone (rigid skin)."""

    def __init__(self, base=None):
        self.bm = bmesh.new()
        self.deform = self.bm.verts.layers.deform.verify()
        self.mats = []
        self.groups = []
        self.base = base if base is not None else Matrix.Identity(4)
        self.parts = 0

    def _mat_index(self, m):
        if m not in self.mats:
            self.mats.append(m)
        return self.mats.index(m)

    def _group_index(self, g):
        if g not in self.groups:
            self.groups.append(g)
        return self.groups.index(g)

    def add(self, gen, args, mat, M, bone=None, sharp_angle=61.0):
        t = bmesh.new()
        gen(t, *args)
        bmesh.ops.recalc_face_normals(t, faces=t.faces)
        full = PROTO_TO_BL @ self.base @ M
        bmesh.ops.transform(t, matrix=full, verts=t.verts)
        if full.determinant() < 0:
            bmesh.ops.reverse_faces(t, faces=t.faces)
        mi = self._mat_index(mat)
        gi = self._group_index(bone) if bone else None
        vmap = {}
        for v in t.verts:
            nv = self.bm.verts.new(v.co)
            if gi is not None:
                nv[self.deform][gi] = 1.0
            vmap[v] = nv
        t.edges.ensure_lookup_table()
        for f in t.faces:
            try:
                nf = self.bm.faces.new([vmap[v] for v in f.verts])
            except ValueError:
                continue
            nf.material_index = mi
            nf.smooth = True
        lim = math.radians(sharp_angle)
        for e in t.edges:
            if len(e.link_faces) == 2 and e.calc_face_angle(0) > lim:
                ne = self.bm.edges.get((vmap[e.verts[0]], vmap[e.verts[1]]))
                if ne:
                    ne.smooth = False
        t.free()
        self.parts += 1

    # convenience wrappers mirroring models.js helpers -------------------
    def rbox(self, w, h, d, r, mat, x=0, y=0, z=0, rx=0, ry=0, rz=0, bone=None, seg=2):
        self.add(_rbox, (w, h, d, r, seg if r > 0.01 else 1), mat, trs(x, y, z, rx, ry, rz), bone)

    def box(self, w, h, d, mat, x=0, y=0, z=0, rx=0, ry=0, rz=0, bone=None):
        self.add(_rbox, (w, h, d, 0, 0), mat, trs(x, y, z, rx, ry, rz), bone)

    def sph(self, r, mat, x=0, y=0, z=0, sx=1, sy=1, sz=1, bone=None, n=16, rings=10):
        self.add(_sphere, (r, n, rings), mat, trs(x, y, z, sx=sx, sy=sy, sz=sz), bone)

    def cylY(self, r1, r2, h, mat, x=0, y=0, z=0, rx=0, ry=0, rz=0, bone=None, n=16):
        self.add(_cyl, (r1, r2, h, n), mat, trs(x, y, z, rx, ry, rz), bone)

    def cylZ(self, r, length, mat, x=0, y=0, z=0, bone=None, n=16):
        self.add(_cyl, (r, r, length, n), mat, trs(x, y, z, math.pi / 2), bone)

    def cylX(self, r, length, mat, x=0, y=0, z=0, bone=None, n=16):
        self.add(_cyl, (r, r, length, n), mat, trs(x, y, z, 0, 0, math.pi / 2), bone)

    def disk(self, r, mat, x=0, y=0, z=0, rx=0, ry=0, rz=0, bone=None, n=20):
        # flat-ish lens: a 4 mm cylinder whose axis is the disk normal (proto +Z before rotation)
        self.add(_cyl, (r, r, 0.004, n), mat, trs(x, y, z, rx, ry, rz) @ trs(rx=math.pi / 2), bone)

    def torus(self, R, t, mat, x=0, y=0, z=0, rx=0, ry=0, rz=0, arc=2 * math.pi, bone=None, n=24, m=8):
        self.add(_torus, (R, t, n, m, arc), mat, trs(x, y, z, rx, ry, rz), bone)

    def capsule(self, r, length, mat, x=0, y=0, z=0, bone=None, n=12, cap=3):
        self.add(_capsule, (r, length, n, cap), mat, trs(x, y, z), bone)

    def lathe(self, prof, mat, M, bone=None, n=16):
        self.add(_lathe, (prof, n), mat, M, bone)

    def build(self, name, collection=None):
        me = bpy.data.meshes.new(name)
        bmesh.ops.remove_doubles(self.bm, verts=self.bm.verts, dist=1e-6)
        self.bm.to_mesh(me)
        self.bm.free()
        for m in self.mats:
            me.materials.append(m)
        ob = bpy.data.objects.new(name, me)
        for g in self.groups:
            ob.vertex_groups.new(name=g)
        (collection or bpy.context.scene.collection).objects.link(ob)
        # face-weighted normals: big flat panels stay flat, bevels shade round
        mod = ob.modifiers.new("WeightedNormal", "WEIGHTED_NORMAL")
        mod.keep_sharp = True
        mod.weight = 100
        with bpy.context.temp_override(object=ob, active_object=ob, selected_objects=[ob]):
            bpy.ops.object.modifier_apply(modifier=mod.name)
        return ob


def tri_count(ob):
    return sum(len(p.vertices) - 2 for p in ob.data.polygons)


# ------------------------------------------------------------------ scene helpers
def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.unit_settings.system = "METRIC"
    return sc


def new_collection(name, parent=None):
    c = bpy.data.collections.new(name)
    (parent or bpy.context.scene.collection).children.link(c)
    return c


def p2b(x, y, z=0.0, scale=1.0):
    """Proto-space point to Blender-space Vector."""
    return Vector((-x * scale, z * scale, y * scale))


def setup_render(sc, w=1600, h=1000, samples=64, bg=0x1a1424, film_transparent=False):
    for eng in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT"):
        try:
            sc.render.engine = eng
            break
        except TypeError:
            continue
    sc.render.resolution_x, sc.render.resolution_y = w, h
    sc.render.resolution_percentage = 100
    sc.render.film_transparent = film_transparent
    try:
        sc.eevee.taa_render_samples = samples
        sc.eevee.use_shadows = True
    except AttributeError:
        pass
    for attr in ("use_raytracing",):
        if hasattr(sc.eevee, attr):
            setattr(sc.eevee, attr, True)
    sc.view_settings.view_transform = "Standard"
    try:
        sc.view_settings.look = "AgX - Medium High Contrast"
    except TypeError:
        pass
    world = bpy.data.worlds.new("World")
    world.use_nodes = True
    bgn = world.node_tree.nodes["Background"]
    bgn.inputs["Color"].default_value = (*hex_rgb(bg), 1)
    bgn.inputs["Strength"].default_value = 1.0
    sc.world = world
    sc.render.image_settings.file_format = "PNG"


def area_light(name, loc, target, energy, color=0xffffff, size=2.0, coll=None):
    ld = bpy.data.lights.new(name, "AREA")
    ld.energy = energy
    ld.size = size
    ld.color = hex_rgb(color)
    ob = bpy.data.objects.new(name, ld)
    (coll or bpy.context.scene.collection).objects.link(ob)
    ob.location = loc
    look_at(ob, target)
    return ob


def look_at(ob, target):
    d = Vector(target) - ob.location
    ob.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()


def camera(name, loc, target, lens=50, ortho=None, coll=None):
    cd = bpy.data.cameras.new(name)
    if ortho:
        cd.type = "ORTHO"
        cd.ortho_scale = ortho
    else:
        cd.lens = lens
    ob = bpy.data.objects.new(name, cd)
    (coll or bpy.context.scene.collection).objects.link(ob)
    ob.location = loc
    look_at(ob, target)
    bpy.context.scene.camera = ob
    return ob


def floor(size=30, color=0x231a31, coll=None):
    me = bpy.data.meshes.new("Floor")
    bm = bmesh.new()
    bmesh.ops.create_circle(bm, cap_ends=True, segments=64, radius=size / 2)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(material("M_RenderFloor", color, rough=0.7))
    ob = bpy.data.objects.new("RenderFloor", me)
    (coll or bpy.context.scene.collection).objects.link(ob)
    return ob


def render(path):
    bpy.context.scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
