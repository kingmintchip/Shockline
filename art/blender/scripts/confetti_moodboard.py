"""Confetti mood-board vignette: the Memphis-Milano prop language in one small scene (form, before the greybox).

    blender -b --factory-startup -P art/blender/scripts/confetti_moodboard.py     ->  art/renders/confetti_mood_*.png

Uses the memphis_* textures from make_textures.py. Nothing here is exported to the game; the props get their own
build script once the board is approved.
"""
import math
import os
import sys

import bpy
from mathutils import Vector

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import shk_lib as L  # noqa: E402

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
TEX = os.path.join(ROOT, "textures")
PINK, MINT, LEMON, SKY, RED, COBALT, INK, PAPER = 0xF7A8C8, 0x9EE6C8, 0xFFE66B, 0x8FD3F4, 0xE8402A, 0x2A4BD7, 0x151515, 0xFAF7EE


def tex_mat(name, key, scale=1.0, rough=0.45):
    """Box-projected image material in object space (scale = copies per metre)."""
    m = L.material(name, 0xFFFFFF, rough=rough)
    nt = m.node_tree; b = nt.nodes["Principled BSDF"]
    tc = nt.nodes.new("ShaderNodeNewGeometry"); mp = nt.nodes.new("ShaderNodeMapping")   # world position, in metres
    mp.inputs["Scale"].default_value = (scale, scale, scale)
    ti = nt.nodes.new("ShaderNodeTexImage"); ti.projection = "BOX"; ti.projection_blend = 0.1
    ti.image = bpy.data.images.load(os.path.join(TEX, f"memphis_{key}_albedo.jpg"), check_existing=True)
    nt.links.new(tc.outputs["Position"], mp.inputs["Vector"]); nt.links.new(mp.outputs["Vector"], ti.inputs["Vector"])
    nt.links.new(ti.outputs["Color"], b.inputs["Base Color"])
    return m


def gloss(name, col):
    return L.material(name, col, rough=0.28)


def add(op, mat, loc=(0, 0, 0), rot=(0, 0, 0), scale=(1, 1, 1), smooth=True, **kw):
    op(location=loc, rotation=rot, **kw)
    o = bpy.context.active_object; o.scale = scale
    o.data.materials.append(mat)
    if smooth and hasattr(o.data, "polygons"):
        for p in o.data.polygons:
            p.use_smooth = True
    return o


def main():
    sc = L.reset_scene()
    m = bpy.ops.mesh
    floor = tex_mat("M_Terrazzo", "floor", 1 / 3.0, 0.35)
    wall = tex_mat("M_WallLaminate", "wall", 1 / 6.0, 0.6)
    squig = tex_mat("M_Squiggle", "pit", 1 / 2.0, 0.5)
    chk = tex_mat("M_Checker", "bunker", 1 / 2.0, 0.4)
    spr = tex_mat("M_Sprinkle", "deck", 1 / 2.0, 0.5)
    zig = tex_mat("M_Zigzag", "ramp", 1 / 2.0, 0.5)
    dots = tex_mat("M_CobaltDots", "cover", 1 / 2.0, 0.3)
    perf = tex_mat("M_MintPerf", "catwalk", 1 / 2.0, 0.5)
    pink, mint, lemon, sky, red, cobalt, ink = (gloss(f"M_{n}", c) for n, c in
                                                (("Pink", PINK), ("Mint", MINT), ("Lemon", LEMON), ("Sky", SKY), ("Red", RED), ("Cobalt", COBALT), ("Ink", INK)))

    # room: terrazzo floor, laminate back walls
    add(m.primitive_plane_add, floor, (0, 0, 0), scale=(14, 10, 1), smooth=False)
    add(m.primitive_cube_add, wall, (0, 10, 3), scale=(14, 0.2, 3), smooth=False)
    add(m.primitive_cube_add, wall, (-14, 0, 3), scale=(0.2, 10, 3), smooth=False)

    # centre landmark: red sphere balanced on a cobalt cone
    add(m.primitive_cone_add, cobalt, (0, 1, 1.6), vertices=48, radius1=1.6, radius2=0.0, depth=3.2)
    add(m.primitive_uv_sphere_add, red, (0, 1, 4.0), segments=48, ring_count=24, radius=0.95)
    # mint ziggurat (climbable, 3 steps of 0.7 m)
    for i, (w, h) in enumerate(((3.2, 0.7), (2.4, 0.7), (1.6, 0.7))):
        add(m.primitive_cube_add, mint if i != 1 else spr, (-7, 4, h / 2 + i * 0.7), scale=(w / 2, w / 2, h / 2), smooth=False)
    # tilted pink cylinder ramp
    add(m.primitive_cylinder_add, pink, (6.5, 4.5, 1.0), rot=(0, math.radians(72), math.radians(20)), vertices=48, radius=0.9, depth=6.5)
    # lemon cone + sky sphere cover pieces
    add(m.primitive_cone_add, lemon, (4.0, -3.5, 0.9), vertices=48, radius1=1.1, radius2=0.0, depth=1.8)
    add(m.primitive_uv_sphere_add, sky, (-4.5, -4.0, 0.75), segments=40, ring_count=20, radius=0.75)
    add(m.primitive_cube_add, dots, (-2.0, -5.0, 0.55), scale=(1.1, 0.5, 0.55), smooth=False)
    # checkerboard column with a sphere cap, and an arch gateway with a ball on top
    add(m.primitive_cylinder_add, chk, (-10.5, 7.5, 3.0), vertices=32, radius=0.55, depth=6.0)
    add(m.primitive_uv_sphere_add, lemon, (-10.5, 7.5, 6.5), radius=0.6)
    for x in (8.6, 12.4):
        add(m.primitive_cube_add, zig, (x, 8.6, 1.8), scale=(0.6, 0.6, 1.8), smooth=False)
    add(m.primitive_cylinder_add, sky, (10.5, 8.6, 3.6), rot=(math.radians(90), 0, 0), vertices=48, radius=1.9, depth=1.2)
    add(m.primitive_cylinder_add, wall, (10.5, 8.6, 3.0), rot=(math.radians(90), 0, 0), vertices=48, radius=1.3, depth=1.4)
    add(m.primitive_uv_sphere_add, red, (10.5, 8.6, 5.9), radius=0.45)
    # squiggle-legged table: round sky top on three wavy legs
    add(m.primitive_cylinder_add, squig, (3.5, 0.5, 0.8), vertices=40, radius=0.8, depth=0.08, smooth=False)
    for k in range(3):
        a = k * 2 * math.pi / 3
        cu = bpy.data.curves.new("leg", "CURVE"); cu.dimensions = "3D"; cu.bevel_depth = 0.05
        sp = cu.splines.new("NURBS"); pts = [(math.cos(a) * 0.5 + 0.12 * math.sin(t * 3), math.sin(a) * 0.5, t * 0.78) for t in [i / 7 for i in range(8)]]
        sp.points.add(len(pts) - 1)
        for p, (x, y, z) in zip(sp.points, pts):
            p.co = (x, y, z, 1)
        sp.use_endpoint_u = True
        ob = bpy.data.objects.new("Leg", cu); ob.location = (3.5, 0.5, 0); cu.materials.append(ink); sc.collection.objects.link(ob)
    # zigzag balustrade (team colour) along a raised mint ledge
    add(m.primitive_cube_add, perf, (6, -8, 1.0), scale=(5, 1.2, 1.0), smooth=False)
    pts = [(1.2 + i * 0.5, -7.0, 2.0 + (0.5 if i % 2 else 0.0)) for i in range(20)]
    cu = bpy.data.curves.new("zig", "CURVE"); cu.dimensions = "3D"; cu.bevel_depth = 0.06
    sp = cu.splines.new("POLY"); sp.points.add(len(pts) - 1)
    for p, (x, y, z) in zip(sp.points, pts):
        p.co = (x, y, z, 1)
    ob = bpy.data.objects.new("Zigzag", cu); cu.materials.append(L.material("M_Ember", 0xE8642A, rough=0.3)); sc.collection.objects.link(ob)

    # a spaceman for scale
    src = os.path.join(ROOT, "blender", "source", "spaceman_mk2.blend")
    if os.path.exists(src):
        with bpy.data.libraries.load(src, link=False) as (fr, to):
            to.objects = [n for n in fr.objects if n == "Mk2_Body"]
        from mathutils import Matrix
        place = Matrix.Translation((1.8, -2.2, 0)) @ Matrix.Rotation(math.radians(200), 4, "Z")
        for o in to.objects:
            mw = o.matrix_world.copy()
            o.modifiers.clear(); o.parent = None
            sc.collection.objects.link(o)
            o.matrix_world = place @ (mw if o.name.startswith("Helmet") else Matrix.Identity(4))

    # flat, bright mall light: big soft sun + white world
    L.setup_render(sc, 1800, 1100, bg=0xF4F0FF)
    sc.world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.55
    sun = bpy.data.lights.new("Sun", "SUN"); sun.energy = 2.6; sun.angle = math.radians(12); sun.color = L.hex_rgb(0xFFF6EA)
    so = bpy.data.objects.new("Sun", sun); sc.collection.objects.link(so); so.rotation_euler = (math.radians(40), 0, math.radians(30))
    cam = L.camera("Cam", (12, -15, 7.5), (-1, 2, 1.6))
    cam.data.lens = 26
    L.render(os.path.join(ROOT, "renders", "confetti_mood_wide.png"))
    cam.location = (5.5, -6.5, 1.7); L.look_at(cam, (-1.5, 3.0, 2.0)); cam.data.lens = 22
    L.render(os.path.join(ROOT, "renders", "confetti_mood_eye.png"))


if __name__ == "__main__":
    main()
