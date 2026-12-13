"""The rest of the sandbox: Mag Pistol, Arc Repeater, Coil Marksman, Scatter Cannon, Longshot Rail,
Bounce Orb Launcher, plus the Pulse and Frag grenades. Also renders the full lineup with the Carbine.

    blender -b -P blender/scripts/build_weapons.py

Same conventions as build_carbine.py: grip at the origin, barrel along proto -Z (glTF +Z),
moving parts are separate nodes, sockets are Socket_* empties.
"""
import json
import math
import os
import sys

import bpy
from mathutils import Matrix

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import shk_lib as L  # noqa: E402
import build_carbine as BC  # noqa: E402

ROOT = BC.ROOT
PI = math.pi


def materials():
    G = BC.gun_materials()
    m = L.material
    G.update({
        "O": m("M_GunOrangeGlow", 0xFF8A2A, emissive=2.0),
        "Mg": m("M_GunMagentaGlow", 0xFF4FD8, emissive=2.5),
        "Cu": m("M_GunCopper", 0xC87A3A, rough=0.3, metal=0.9),
        "Orb": m("M_OrbCore", 0x3FF6FF, emissive=3.0),
        "Lens": m("M_GunLens", 0x9FF8FF, emissive=1.5),
        "Bore": m("M_GunBore", 0x050505, rough=0.9),
        "Glass": m("M_GunGlass", 0x9FE8FF, rough=0.05, metal=0.2, alpha=0.35),
        "Edge": m("M_BladeEdge", 0xFF6A1A, emissive=2.2),       # Ion Cleaver hard-light slab
        "Hot": m("M_BladeCore", 0xFFC48A, emissive=3.0),        # its white-hot cutting line
        "Flame": m("M_RocketFlame", 0x3FF6FF, emissive=3.5),    # Comet rocket tail glow
        "Ice": m("M_IceGlow", 0x9FE8FF, emissive=2.2),          # Chill Ray coolant and emitter
    })
    return G


def part(name, coll, parent, origin, fn):
    """A separately animated piece: build with fn(builder) in gun space, re-centre on origin."""
    b = L.MeshBuilder()
    fn(b)
    ob = b.build(name, coll)
    o = L.p2b(*origin)
    ob.data.transform(Matrix.Translation(-o))
    ob.location = o
    ob.parent = parent
    return ob


def sockets(coll, parent, table):
    for name, p in table.items():
        e = bpy.data.objects.new(f"Socket_{name}", None)
        e.empty_display_type = "ARROWS"
        e.empty_display_size = 0.05
        coll.objects.link(e)
        e.location = L.p2b(*p)
        e.parent = parent


# ------------------------------------------------------------------ guns
def pistol(G, coll):
    C, C2, D, K, Or, Cy = (G[k] for k in ("C", "C2", "D", "K", "Or", "Cy"))
    g = L.MeshBuilder()
    g.rbox(0.045, 0.12, 0.055, 0.015, D, 0, -0.04, 0.01, -0.25, seg=1)             # grip
    g.torus(0.03, 0.005, D, 0, -0.015, -0.035, 0, PI / 2, PI, arc=PI, n=10, m=6)  # trigger guard
    g.box(0.007, 0.025, 0.01, K, 0, -0.015, -0.035, 0.3)
    g.rbox(0.05, 0.03, 0.2, 0.01, D, 0, 0.0, -0.07, seg=1)                         # frame
    g.cylZ(0.014, 0.05, K, 0, 0.065, -0.2, n=12)                                   # twin muzzles
    g.cylZ(0.014, 0.05, K, 0, 0.03, -0.2, n=12)
    g.disk(0.009, G["Bore"], 0, 0.065, -0.226)
    g.disk(0.009, G["Bore"], 0, 0.03, -0.226)
    g.rbox(0.063, 0.015, 0.03, 0.006, Cy, 0, 0.09, -0.05, seg=1)                   # rear readout
    g.box(0.008, 0.015, 0.008, D, 0, 0.096, -0.17)                                 # front sight
    body = g.build("Pistol", coll)
    part("Pistol_Slide", coll, body, (0, 0.05, -0.07), lambda b: (
        b.rbox(0.06, 0.08, 0.22, 0.02, C, 0, 0.05, -0.07),
        b.rbox(0.062, 0.015, 0.12, 0.006, Or, 0, 0.07, -0.03, seg=1),
        [b.box(0.064, 0.04, 0.006, D, 0, 0.05, 0.0 + i * 0.012) for i in range(3)]))
    part("Pistol_RingMag", coll, body, (0, -0.03, -0.12), lambda b: (
        b.torus(0.045, 0.014, D, 0, -0.03, -0.12, 0, PI / 2, n=20, m=8),
        b.torus(0.045, 0.004, Cy, 0.0145, -0.03, -0.12, 0, PI / 2, n=20, m=4)))
    sockets(coll, body, {"Muzzle": (0, 0.048, -0.23), "Sight": (0, 0.1, -0.05), "MagWell": (0, -0.03, -0.12),
                         "EjectPort": (0.03, 0.06, -0.05)})
    return body


def arc(G, coll):
    C, C2, D, K, Cy = (G[k] for k in ("C", "C2", "D", "K", "Cy"))
    g = L.MeshBuilder()
    g.rbox(0.085, 0.11, 0.3, 0.025, C, 0, 0.04, -0.05)
    g.rbox(0.087, 0.022, 0.16, 0.008, G["Or"], 0, 0.075, -0.02, seg=1)
    g.cylZ(0.045, 0.06, D, 0, 0.04, -0.23)
    g.cylZ(0.025, 0.2, D, 0, 0.04, -0.32)
    g.cylZ(0.05, 0.05, D, 0, 0.04, -0.43)
    for i in range(4):
        g.box(0.102, 0.008, 0.01, K, 0, 0.04, -0.415 - i * 0.012)
    g.disk(0.03, Cy, 0, 0.04, -0.456)                                              # emitter face
    g.rbox(0.04, 0.14, 0.05, 0.012, D, 0, -0.08, -0.12, 0.1, seg=1)                # battery
    g.box(0.042, 0.03, 0.03, Cy, 0, -0.06, -0.147, 0.1)                            # charge window
    g.rbox(0.045, 0.12, 0.055, 0.015, D, 0, -0.06, 0.05, -0.25, seg=1)
    g.torus(0.032, 0.005, D, 0, -0.025, -0.0, 0, PI / 2, PI, arc=PI, n=10, m=6)
    g.rbox(0.05, 0.08, 0.14, 0.02, C2, 0, 0.03, 0.17)
    g.box(0.01, 0.04, 0.01, D, 0, 0.11, -0.15)
    g.box(0.01, 0.04, 0.01, D, 0, 0.11, 0.05)
    g.box(0.012, 0.012, 0.21, D, 0, 0.13, -0.05)
    body = g.build("Arc", coll)
    part("Arc_Coils", coll, body, (0, 0.04, -0.33), lambda b: [
        b.torus(0.04, 0.012, Cy, 0, 0.04, -0.27 - i * 0.028, n=18, m=6) for i in range(5)])
    sockets(coll, body, {"Muzzle": (0, 0.04, -0.46), "Sight": (0, 0.14, -0.05), "MagWell": (0, -0.08, -0.12)})
    return body


def marksman(G, coll):
    C, D, K, Or, Cy, Cu, O = (G[k] for k in ("C", "D", "K", "Or", "Cy", "Cu", "O"))
    g = L.MeshBuilder()
    g.rbox(0.07, 0.11, 0.36, 0.02, C, 0, 0.04, -0.06)
    g.rbox(0.072, 0.018, 0.2, 0.006, Or, 0, 0.074, -0.02, seg=1)
    g.cylZ(0.016, 0.5, K, 0, 0.05, -0.48, n=12)
    g.cylZ(0.024, 0.05, D, 0, 0.05, -0.74, n=12)                                  # muzzle cap
    for i in range(3):
        g.torus(0.03, 0.012, Cu, 0, 0.05, -0.3 - i * 0.13, n=18, m=8)
        g.torus(0.022, 0.006, O, 0, 0.05, -0.3 - i * 0.13, n=16, m=4)
    # 3x scope
    g.cylZ(0.025, 0.14, D, 0, 0.14, -0.06, n=14)
    g.cylZ(0.031, 0.03, D, 0, 0.14, -0.14, n=14)
    g.disk(0.026, G["Lens"], 0, 0.14, -0.156)
    g.torus(0.026, 0.006, Cy, 0, 0.14, -0.13, n=14, m=4)
    g.disk(0.02, G["Lens"], 0, 0.14, 0.012)
    g.box(0.015, 0.04, 0.015, D, 0, 0.11, -0.03)
    g.box(0.015, 0.04, 0.015, D, 0, 0.11, -0.1)
    g.rbox(0.045, 0.12, 0.06, 0.015, D, 0, -0.06, 0.03, -0.25, seg=1)
    g.torus(0.034, 0.005, D, 0, -0.025, -0.02, 0, PI / 2, PI, arc=PI, n=10, m=6)
    g.rbox(0.055, 0.11, 0.2, 0.025, Or, 0, 0.02, 0.2)                              # orange stock
    g.rbox(0.057, 0.12, 0.03, 0.01, D, 0, 0.02, 0.3, seg=1)
    body = g.build("Marksman", coll)
    part("Marksman_Mag", coll, body, (0, -0.06, -0.12), lambda b: (
        b.rbox(0.05, 0.11, 0.06, 0.015, D, 0, -0.06, -0.12, 0.15, seg=1),
        b.box(0.052, 0.012, 0.03, Cy, 0, -0.07, -0.12, 0.15)))
    sockets(coll, body, {"Muzzle": (0, 0.05, -0.77), "Sight": (0, 0.14, 0.02), "Scope": (0, 0.14, -0.06),
                         "SupportHand": (0, -0.01, -0.25), "MagWell": (0, -0.06, -0.12)})
    return body


def scatter(G, coll):
    C, C2, D, K, Or, O = (G[k] for k in ("C", "C2", "D", "K", "Or", "O"))
    g = L.MeshBuilder()
    g.rbox(0.11, 0.13, 0.36, 0.03, C, 0, 0.04, -0.12)
    g.rbox(0.112, 0.022, 0.2, 0.008, Or, 0, 0.08, -0.1, seg=1)
    g.cylZ(0.035, 0.18, D, -0.03, 0.04, -0.37)
    g.cylZ(0.035, 0.18, D, 0.03, 0.04, -0.37)
    g.rbox(0.15, 0.1, 0.07, 0.025, D, 0, 0.04, -0.44)                              # wide muzzle block
    for x in (-0.035, 0.035):
        g.disk(0.028, G["Bore"], x, 0.04, -0.476)
    for i in range(3):                                                            # shell window
        g.cylZ(0.013, 0.05, O, 0.06, 0.05 - i * 0.03, 0.0, n=10)
    g.rbox(0.05, 0.13, 0.06, 0.015, D, 0, -0.06, 0.07, -0.25, seg=1)
    g.torus(0.034, 0.005, D, 0, -0.03, 0.03, 0, PI / 2, PI, arc=PI, n=10, m=6)
    g.rbox(0.07, 0.11, 0.2, 0.025, C, 0, 0.03, 0.14)
    g.rbox(0.072, 0.12, 0.03, 0.01, D, 0, 0.03, 0.25, seg=1)
    g.box(0.01, 0.025, 0.01, Or, 0, 0.115, -0.28)                                  # bead sight
    body = g.build("Scatter", coll)
    part("Scatter_Pump", coll, body, (0, -0.05, -0.28), lambda b: (
        b.rbox(0.09, 0.07, 0.14, 0.025, C2, 0, -0.05, -0.28),
        [b.box(0.092, 0.06, 0.008, D, 0, -0.05, -0.33 + i * 0.025) for i in range(4)]))
    sockets(coll, body, {"Muzzle": (0, 0.04, -0.48), "Sight": (0, 0.13, -0.28), "SupportHand": (0, -0.07, -0.28),
                         "EjectPort": (0.06, 0.03, 0.0)})
    return body


def rail(G, coll):
    C, C2, D, Mg = (G[k] for k in ("C", "C2", "D", "Mg"))
    g = L.MeshBuilder()
    g.rbox(0.075, 0.12, 0.42, 0.02, C, 0, 0.04, 0.0)
    g.rbox(0.077, 0.02, 0.24, 0.006, G["Or"], 0, 0.075, 0.03, seg=1)
    for y in (0.075, 0.005):
        g.rbox(0.05, 0.025, 0.62, 0.008, C2, 0, y, -0.5, seg=1)                    # open twin rails
    g.rbox(0.01, 0.04, 0.6, 0.004, Mg, 0, 0.04, -0.5, seg=1)                       # glowing gap
    for i in range(4):
        g.rbox(0.06, 0.1, 0.02, 0.006, D, 0, 0.04, -0.28 - i * 0.14, seg=1)
    g.rbox(0.06, 0.1, 0.04, 0.01, D, 0, 0.04, -0.82, seg=1)                        # rail tip block
    g.cylZ(0.03, 0.2, D, 0, 0.15, -0.03, n=14)                                     # scope
    g.torus(0.031, 0.007, Mg, 0, 0.15, -0.13, n=14, m=4)
    g.torus(0.031, 0.007, Mg, 0, 0.15, 0.07, n=14, m=4)
    g.disk(0.026, G["Lens"], 0, 0.15, -0.131)
    g.box(0.015, 0.04, 0.015, D, 0, 0.115, -0.03)
    g.rbox(0.045, 0.12, 0.06, 0.015, D, 0, -0.07, 0.07, -0.25, seg=1)
    g.torus(0.034, 0.005, D, 0, -0.03, 0.03, 0, PI / 2, PI, arc=PI, n=10, m=6)
    g.rbox(0.06, 0.13, 0.22, 0.03, C, 0, 0.02, 0.3)
    g.rbox(0.062, 0.04, 0.1, 0.01, D, 0, -0.02, 0.32, seg=1)
    body = g.build("Rail", coll)
    part("Rail_Cell", coll, body, (0, -0.06, -0.1), lambda b: (
        b.rbox(0.05, 0.13, 0.06, 0.015, D, 0, -0.06, -0.1, 0.1, seg=1),
        b.box(0.052, 0.05, 0.03, Mg, 0, -0.06, -0.104, 0.1)))
    sockets(coll, body, {"Muzzle": (0, 0.04, -0.85), "Sight": (0, 0.15, 0.07), "Scope": (0, 0.15, -0.03),
                         "SupportHand": (0, -0.02, -0.3), "MagWell": (0, -0.06, -0.1)})
    return body


def orb(G, coll):
    C, C2, D, Or, Cy = (G[k] for k in ("C", "C2", "D", "Or", "Cy"))
    g = L.MeshBuilder()
    # sphere chamber shell with side windows (the glowing core is a separate node so it can pulse/spin)
    g.sph(0.15, G["Glass"], 0, 0.06, -0.12, n=24, rings=14)                         # glass chamber
    g.cylY(0.11, 0.12, 0.03, C, 0, -0.08, -0.12, n=20)                             # chamber cradle
    g.cylY(0.12, 0.11, 0.03, C, 0, 0.2, -0.12, n=20)
    g.torus(0.15, 0.02, Or, 0, 0.06, -0.12, 0, PI / 2, n=28, m=8)
    g.cylZ(0.1, 0.1, D, 0, 0.06, -0.3, n=20)
    g.torus(0.09, 0.014, Cy, 0, 0.06, -0.355, n=20, m=6)
    g.disk(0.085, G["Lens"], 0, 0.06, -0.351)
    g.cylZ(0.07, 0.16, C2, 0, 0.06, 0.08, n=16)
    g.disk(0.07, D, 0, 0.06, 0.162)
    g.torus(0.08, 0.014, D, 0, 0.23, -0.12, 0, PI / 2, 0, arc=PI, n=14, m=6)       # top handle
    g.rbox(0.05, 0.13, 0.06, 0.015, D, 0, -0.1, 0.0, -0.25, seg=1)
    g.rbox(0.05, 0.12, 0.06, 0.015, D, 0, -0.09, -0.27, 0.1, seg=1)
    g.torus(0.034, 0.005, D, 0, -0.06, -0.04, 0, PI / 2, PI, arc=PI, n=10, m=6)
    for i in range(3):                                                            # orbs-left lights
        g.rbox(0.03, 0.018, 0.008, 0.004, Cy, -0.03 + i * 0.03, 0.12, 0.13, -0.6, seg=1)
    body = g.build("Orb", coll)
    part("Orb_Core", coll, body, (0, 0.06, -0.12), lambda b: b.sph(0.1, G["Orb"], 0, 0.06, -0.12, n=18, rings=10))
    sockets(coll, body, {"Muzzle": (0, 0.06, -0.36), "Sight": (0, 0.25, -0.12), "SupportHand": (0, -0.1, -0.27)})
    return body


def pulse_grenade(G, coll):
    C, D, Cy = G["C"], G["D"], G["Cy"]
    g = L.MeshBuilder()
    g.sph(0.055, C, 0, 0, 0, 1, 0.9, 1, n=18, rings=10)
    g.torus(0.056, 0.01, Cy, 0, 0, 0, PI / 2, n=24, m=6)                          # energy band
    for a in range(4):
        g.rbox(0.02, 0.05, 0.01, 0.004, Cy, 0.05 * math.cos(a * PI / 2), 0.02, 0.05 * math.sin(a * PI / 2),
               0, -a * PI / 2 + PI / 2, 0, seg=1)
    g.cylY(0.02, 0.025, 0.03, D, 0, 0.055, 0, n=12)                                # cap
    g.torus(0.014, 0.003, G["K"], 0.022, 0.07, 0, PI / 2, 0, 0, n=10, m=4)           # pull ring
    return g.build("Grenade_Pulse", coll)


def frag_grenade(G, coll):
    D, Or = G["D"], G["Or"]
    g = L.MeshBuilder()
    g.sph(0.05, D, 0, 0, 0, n=16, rings=10)
    for i in range(3):
        g.torus(0.051, 0.006, Or, 0, -0.025 + i * 0.025, 0, PI / 2, n=20, m=4)
    g.cylY(0.018, 0.022, 0.035, G["K"], 0, 0.055, 0, n=10)
    g.rbox(0.012, 0.05, 0.02, 0.004, G["K"], 0.022, 0.04, 0, 0, 0, -0.3, seg=1)     # spoon
    return g.build("Grenade_Frag", coll)


def _slab(bm, pts, t):
    """Flat prism: a 2D outline in proto (y, z), t thick along x. Used for the hard-light cleaver."""
    import bmesh as _bm
    lo = [bm.verts.new((-t / 2, y, z)) for y, z in pts]
    hi = [bm.verts.new((t / 2, y, z)) for y, z in pts]
    bm.faces.new(list(reversed(lo)))
    bm.faces.new(hi)
    n = len(pts)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((lo[i], lo[j], hi[j], hi[i]))


# hilt end at z=-0.19; spine runs along the top (y~0.05); the edge sweeps down and forward to a hooked point
CLEAVER = [(0.045, -0.19), (0.045, -0.74), (0.03, -0.8), (-0.005, -0.79), (-0.05, -0.72), (-0.075, -0.6),
           (-0.08, -0.45), (-0.07, -0.32), (-0.045, -0.22), (-0.03, -0.19)]


def blade(G, coll):
    """Ion Cleaver: a toy-like ceramic hilt that projects a flat hard-light cleaver slab
    along a chrome spine. Held like a sword pointing down proto -Z; the slab is its own node
    (Blade_Edge) so it can flicker and go dark when the battery is flat."""
    C, C2, D, K, Or, Cy = (G[k] for k in ("C", "C2", "D", "K", "Or", "Cy"))
    g = L.MeshBuilder()
    g.cylZ(0.024, 0.17, D, 0, 0, 0.02, n=14)                                       # grip
    for i in range(3):
        g.torus(0.025, 0.006, Or, 0, 0, -0.03 + i * 0.045, n=16, m=6)              # orange wraps
    g.sph(0.036, C, 0, 0, 0.125, n=16, rings=10)                                   # pommel
    g.torus(0.03, 0.006, Cy, 0, 0, 0.105, n=16, m=4)                               # charge ring
    g.rbox(0.075, 0.11, 0.075, 0.022, C, 0, 0.01, -0.1)                            # emitter housing
    g.rbox(0.077, 0.022, 0.06, 0.008, Or, 0, 0.045, -0.1, seg=1)                   # orange stripe
    for i in range(3):                                                            # battery pips
        g.box(0.079, 0.012, 0.012, Cy, 0, -0.025, -0.12 + i * 0.02)
    g.torus(0.075, 0.009, D, 0, -0.03, 0.02, 0, PI / 2, PI, arc=PI, n=16, m=6)     # knuckle guard loop
    g.rbox(0.05, 0.05, 0.05, 0.012, D, 0, 0.0, -0.165)                             # emitter neck
    g.rbox(0.022, 0.03, 0.62, 0.008, K, 0, 0.055, -0.48, seg=1)                    # chrome spine
    for i in range(3):
        g.rbox(0.03, 0.028, 0.022, 0.006, D, 0, 0.08, -0.26 - i * 0.12, seg=1)    # spine vents
    g.rbox(0.03, 0.02, 0.06, 0.006, D, 0, -0.045, -0.2, seg=1)                     # lower tine
    body = g.build("Blade", coll)

    def edge(b):
        b.add(_slab, (CLEAVER, 0.01), G["Edge"], L.trs())                          # flat hard-light cleaver
        inner = [(y * 0.38 + 0.012, z) for y, z in CLEAVER[:2]] + [(y * 0.38 + 0.012, z) for y, z in CLEAVER[2:]]
        inner = [(y, z * 0.97 - 0.006) for y, z in inner]
        b.add(_slab, (inner, 0.016), G["Hot"], L.trs())                            # white-hot core
    part("Blade_Edge", coll, body, (0, 0, -0.45), edge)
    sockets(coll, body, {"Tip": (0, 0, -0.78), "Muzzle": (0, 0, -0.2), "Sight": (0, 0.1, -0.1)})
    return body


def rocket(G, coll):
    """Comet Launcher: a fat ceramic shoulder tube with a flared Googie bell, kitsch tail fins
    and a porthole sight. The loaded round peeks out of the bell (Rocket_Round node)."""
    C, C2, D, K, Or, Cy = (G[k] for k in ("C", "C2", "D", "K", "Or", "Cy"))
    fwd = L.trs(rx=-PI / 2)
    g = L.MeshBuilder()
    g.cylZ(0.075, 0.86, C, 0, 0.12, -0.14, n=24)                                   # main tube
    g.cylZ(0.077, 0.16, C2, 0, 0.12, -0.02, n=24)                                  # shoulder pad section
    g.lathe([(0.07, 0.0), (0.085, 0.04), (0.13, 0.12), (0.135, 0.14), (0.12, 0.145), (0.068, 0.06), (0.066, 0.0)],
            Or, L.trs(0, 0.12, -0.56) @ fwd, n=28)                                  # flared bell muzzle
    g.disk(0.066, G["Bore"], 0, 0.12, -0.58)
    g.lathe([(0.075, 0.0), (0.09, -0.05), (0.095, -0.1), (0.085, -0.11), (0.06, -0.06), (0.058, 0.0)],
            D, L.trs(0, 0.12, 0.29) @ fwd, n=24)                                    # rear venturi
    g.disk(0.06, G["Bore"], 0, 0.12, 0.395)
    for z in (-0.38, 0.12):                                                       # stripe bands
        g.torus(0.077, 0.01, Or, 0, 0.12, z, n=28, m=6)
    for a in range(3):                                                            # tail fins
        ang = a * 2 * PI / 3 + PI / 2
        g.rbox(0.012, 0.07, 0.16, 0.005, Or, 0.1 * math.cos(ang), 0.12 + 0.1 * math.sin(ang), 0.22,
               0, 0, ang - PI / 2, seg=1)
    g.cylY(0.03, 0.03, 0.06, D, 0.0, 0.22, -0.2, n=14)                              # porthole sight post
    g.cylZ(0.035, 0.05, D, 0, 0.26, -0.2, n=16)
    g.disk(0.028, G["Lens"], 0, 0.26, -0.226)
    g.torus(0.035, 0.006, Cy, 0, 0.26, -0.226, n=16, m=4)
    for i in range(2):                                                            # rounds-left lights
        g.rbox(0.03, 0.018, 0.008, 0.004, Cy, -0.025 + i * 0.05, 0.21, 0.06, -0.6, seg=1)
    g.rbox(0.05, 0.13, 0.06, 0.015, D, 0, -0.03, 0.0, -0.25, seg=1)                # grip
    g.torus(0.034, 0.005, D, 0, 0.01, -0.05, 0, PI / 2, PI, arc=PI, n=10, m=6)
    g.rbox(0.05, 0.12, 0.06, 0.015, D, 0, -0.02, -0.36, 0.1, seg=1)                # fore grip
    body = g.build("Rocket", coll)
    part("Rocket_Round", coll, body, (0, 0.12, -0.52), lambda b: (
        b.lathe([(0.0, 0.0), (0.04, 0.03), (0.055, 0.07), (0.058, 0.1)], C, L.trs(0, 0.12, -0.6) @ fwd, n=20),
        b.lathe([(0.058, -0.1), (0.058, 0.0)], Or, L.trs(0, 0.12, -0.6) @ L.trs(rx=PI / 2), n=20)))
    sockets(coll, body, {"Muzzle": (0, 0.12, -0.7), "Sight": (0, 0.26, -0.2), "SupportHand": (0, -0.02, -0.36),
                         "Exhaust": (0, 0.12, 0.4)})
    return body


def rocket_round(G, coll):
    """The flying Comet round: cream body, orange nose and fins, teal tail glow. Nose down proto -Z."""
    C, D, Or = G["C"], G["D"], G["Or"]
    fwd = L.trs(rx=-PI / 2)
    g = L.MeshBuilder()
    g.lathe([(0.0, 0.0), (0.05, 0.0), (0.055, 0.06), (0.055, 0.2)], C, L.trs(0, 0, 0.1) @ L.trs(rx=-PI / 2), n=20)
    g.lathe([(0.055, 0.0), (0.045, 0.05), (0.025, 0.1), (0.0, 0.13)], Or, L.trs(0, 0, -0.1) @ fwd, n=20)  # nose
    g.torus(0.056, 0.008, D, 0, 0, -0.05, n=20, m=4)
    for a in range(3):
        ang = a * 2 * PI / 3 + PI / 2
        g.rbox(0.01, 0.06, 0.1, 0.004, Or, 0.07 * math.cos(ang), 0.07 * math.sin(ang), 0.06, 0, 0, ang - PI / 2, seg=1)
    g.cylZ(0.035, 0.03, D, 0, 0, 0.115, n=14)
    g.disk(0.03, G["Flame"], 0, 0, 0.132)
    return g.build("Rocket_Projectile", coll)


# ------------------------------------------------------------------ v0.13: Saucer Launcher, Chill Ray, Swarm Pod
def saucer(G, coll):
    C, C2, D, K, Or, Cy = (G[k] for k in ("C", "C2", "D", "K", "Or", "Cy"))
    g = L.MeshBuilder()
    g.rbox(0.09, 0.12, 0.42, 0.03, C, 0, 0.04, -0.1)                    # receiver
    g.rbox(0.092, 0.022, 0.24, 0.008, Or, 0, 0.075, -0.08, seg=1)
    g.rbox(0.24, 0.045, 0.13, 0.018, D, 0, 0.05, -0.36)                  # wide flat slot muzzle
    g.box(0.2, 0.018, 0.02, G["Bore"], 0, 0.05, -0.425)
    for s in (-1, 1):
        g.rbox(0.03, 0.06, 0.13, 0.01, Or, s * 0.115, 0.05, -0.36, seg=1)  # muzzle cheeks
    g.cylY(0.11, 0.11, 0.025, D, 0, 0.115, -0.1, n=28)                    # drum base
    g.cylY(0.105, 0.105, 0.1, G["Glass"], 0, 0.175, -0.1, n=28)           # clear drum
    for i in range(3):                                                    # stacked saucers inside
        g.sph(0.085, Or if i % 2 == 0 else C, 0, 0.145 + i * 0.03, -0.1, 1, 0.22, 1, n=24, rings=8)
    g.cylY(0.11, 0.11, 0.02, D, 0, 0.232, -0.1, n=28)                     # drum lid
    g.sph(0.03, Cy, 0, 0.245, -0.1, 1, 0.6, 1, n=14, rings=6)
    g.rbox(0.05, 0.13, 0.06, 0.015, D, 0, -0.07, 0.06, -0.25, seg=1)     # grip
    g.torus(0.034, 0.005, D, 0, -0.03, 0.02, 0, PI / 2, PI, arc=PI, n=10, m=6)
    g.rbox(0.07, 0.1, 0.2, 0.025, C2, 0, 0.03, 0.2)                       # stock
    g.rbox(0.05, 0.11, 0.06, 0.015, D, 0, -0.04, -0.25, 0.1, seg=1)      # fore grip
    return g.build("Saucer", coll)


def saucer_round(G, coll):
    g = L.MeshBuilder()
    g.sph(0.09, G["C"], 0, 0, 0, 1, 0.22, 1, n=28, rings=10)
    g.torus(0.088, 0.008, G["Or"], 0, 0, 0, PI / 2, n=28, m=6)
    g.sph(0.035, G["Glass"], 0, 0.015, 0, 1, 0.8, 1, n=16, rings=8)
    for a in range(6):
        g.sph(0.008, G["Cy"], 0.07 * math.cos(a * PI / 3), -0.01, 0.07 * math.sin(a * PI / 3), n=8, rings=4)
    return g.build("Saucer_Round", coll)


def chill(G, coll):
    C, D, K, Or, Ice = (G[k] for k in ("C", "D", "K", "Or", "Ice"))
    g = L.MeshBuilder()
    g.sph(0.075, C, 0, 0.05, 0.07, 1, 1, 1.35, n=22, rings=12)          # bulbous 50s body
    g.cylY(0.022, 0.05, 0.3, C, 0, 0.05, -0.15, -PI / 2, n=20)           # tapered barrel
    for i, r in enumerate((0.085, 0.072, 0.06, 0.048)):                   # stacked cooling fins
        g.cylZ(r, 0.012, K, 0, 0.05, -0.06 - i * 0.06, n=28)
    g.sph(0.03, Ice, 0, 0.05, -0.33, n=16, rings=10)                     # emitter bulb
    g.torus(0.03, 0.006, K, 0, 0.05, -0.31, n=16, m=6)
    for a in range(3):                                                    # emitter prongs
        ang = a * 2 * PI / 3
        g.rbox(0.008, 0.008, 0.07, 0.003, K, 0.035 * math.cos(ang), 0.05 + 0.035 * math.sin(ang), -0.33, seg=1)
    g.cylZ(0.032, 0.16, G["Glass"], 0, 0.15, 0.02, n=18)                  # coolant canister
    g.cylZ(0.022, 0.14, Ice, 0, 0.15, 0.02, n=14)
    for z in (-0.06, 0.1):
        g.cylZ(0.036, 0.02, D, 0, 0.15, z, n=18)
    g.rbox(0.05, 0.14, 0.06, 0.02, Or, 0, -0.06, 0.08, -0.3)              # bakelite grip
    g.torus(0.034, 0.005, D, 0, -0.01, 0.02, 0, PI / 2, PI, arc=PI, n=10, m=6)
    g.sph(0.018, Ice, 0.075, 0.06, 0.07, n=12, rings=6)                    # charge lamp
    return g.build("Chill", coll)


def swarm(G, coll):
    C, C2, D, K, Or, Cy = (G[k] for k in ("C", "C2", "D", "K", "Or", "Cy"))
    g = L.MeshBuilder()
    g.rbox(0.2, 0.19, 0.42, 0.04, C, 0, 0.11, -0.12)                     # pod body
    g.rbox(0.202, 0.03, 0.3, 0.01, Or, 0, 0.17, -0.1, seg=1)
    for x in (-0.05, 0.05):
        for y in (0.065, 0.155):
            g.cylZ(0.04, 0.06, D, x, y, -0.34, n=18)                       # 2x2 tube grid
            g.disk(0.033, G["Bore"], x, y, -0.372)
            g.sph(0.022, Or, x, y, -0.35, n=12, rings=6)                   # warheads inside
    g.rbox(0.21, 0.2, 0.03, 0.01, D, 0, 0.11, 0.1, seg=1)                # back plate
    g.cylY(0.008, 0.008, 0.08, K, 0.04, 0.24, -0.05, n=8)                 # radar mast
    g.lathe([(0.0, 0.0), (0.035, 0.01), (0.065, 0.03), (0.07, 0.035)], C2,
            L.trs(0.04, 0.29, -0.05, -0.9, 0, 0), n=24)                      # radar dish
    g.cylY(0.004, 0.004, 0.05, K, 0.04, 0.3, -0.07, -0.9, n=6)
    g.sph(0.008, Cy, 0.04, 0.32, -0.09, n=8, rings=4)
    g.rbox(0.006, 0.07, 0.11, 0.004, Cy, -0.103, 0.13, -0.1, seg=1)       # lock-on screen
    for i in range(4):
        g.box(0.008, 0.01, 0.012, Or, -0.106, 0.105, -0.14 + i * 0.025)
    g.rbox(0.05, 0.13, 0.06, 0.015, D, 0, -0.05, 0.0, -0.25, seg=1)       # grip
    g.torus(0.034, 0.005, D, 0, -0.01, -0.04, 0, PI / 2, PI, arc=PI, n=10, m=6)
    g.rbox(0.05, 0.12, 0.06, 0.015, D, 0, -0.04, -0.28, 0.1, seg=1)
    return g.build("Swarm", coll)


def swarm_round(G, coll):
    g = L.MeshBuilder()
    g.cylZ(0.022, 0.2, G["C"], 0, 0, 0.02, n=14)
    g.lathe([(0.022, 0.0), (0.016, 0.03), (0.0, 0.06)], G["Or"], L.trs(0, 0, -0.08) @ L.trs(rx=-PI / 2), n=14)
    for a in range(4):
        ang = a * PI / 2
        g.rbox(0.006, 0.035, 0.05, 0.002, G["Or"], 0.03 * math.cos(ang), 0.03 * math.sin(ang), 0.09, 0, 0, ang - PI / 2, seg=1)
    g.disk(0.016, G["Cy"], 0, 0, 0.122)
    return g.build("Swarm_Round", coll)


BUILDERS = {"pistol": pistol, "arc": arc, "marksman": marksman, "scatter": scatter, "rail": rail, "orb": orb,
            "blade": blade, "rocket": rocket, "rocket_round": rocket_round,
            "saucer": saucer, "saucer_round": saucer_round, "chill": chill, "swarm": swarm, "swarm_round": swarm_round,
            "grenade_pulse": pulse_grenade, "grenade_frag": frag_grenade}


def export(root, path):
    bpy.ops.object.select_all(action="DESELECT")
    stack = [root]
    while stack:
        o = stack.pop()
        o.select_set(True)
        stack.extend(o.children)
    bpy.context.view_layer.objects.active = root
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_yup=True)


def tris(root):
    t = L.tri_count(root) if root.type == "MESH" else 0
    return t + sum(tris(c) for c in root.children)


def main():
    sc = L.reset_scene()
    G = materials()
    roots, stats = {}, {}
    for key, fn in BUILDERS.items():
        coll = L.new_collection(key)
        root = fn(G, coll)
        roots[key] = root
        stats[key] = {"tris": tris(root), "length_m": round(root.dimensions.y, 3)}
        export(root, os.path.join(ROOT, "export", "godot", "weapons", f"{key}.glb"))
    coll = L.new_collection("carbine")
    roots["carbine"], _ = BC.build_carbine(G, coll)
    stats["carbine"] = {"tris": tris(roots["carbine"]), "length_m": round(roots["carbine"].dimensions.y, 3)}
    print("WEAPON_STATS", json.dumps(stats))
    with open(os.path.join(ROOT, "export", "weapons_stats.json"), "w") as fh:
        json.dump(stats, fh, indent=2)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(ROOT, "blender", "source", "weapons.blend"))
    if "norender" in sys.argv:   # headless machines without a GPU: export only, preview in the browser
        return

    # lineup: side profiles at the same scale, seen from the model's right, barrels pointing right
    L.setup_render(sc, 1800, 1500)
    order = ["carbine", "pistol", "arc", "marksman", "scatter", "rail", "orb"]
    rc = L.new_collection("Render")
    for i, k in enumerate(order):
        r = roots[k]
        col, row = i % 2, i // 2
        r.location = (0, -0.1 + col * 1.25 - 0.6, 1.25 - row * 0.55)
    roots["grenade_pulse"].location = (0, 0.55, -0.4)
    roots["grenade_frag"].location = (0, 0.8, -0.4)
    tgt = (0, 0.0, 0.45)
    L.area_light("Key", (-3, 1.5, 3.5), tgt, 380, 0xFFF1DD, 4, rc)
    L.area_light("Fill", (-3, -2.5, 0.5), tgt, 250, 0xC9D8FF, 4, rc)
    L.area_light("Rim", (2, 1, 2.5), tgt, 300, 0x9FE8FF, 3, rc)
    L.camera("Cam", (-6, 0.0, 0.45), (0, 0.0, 0.45), ortho=2.9, coll=rc)
    L.render(os.path.join(ROOT, "renders", "weapons_lineup.png"))
    # close 3/4 of the two new guns
    for k in order:
        roots[k].hide_render = True
        for c in roots[k].children_recursive:
            c.hide_render = True
    for g in ("grenade_pulse", "grenade_frag"):
        roots[g].hide_render = True
        for c in roots[g].children_recursive:
            c.hide_render = True
    for k, loc in (("marksman", (0, -0.2, 0.25)), ("orb", (0, 0.75, 0.2))):
        roots[k].location = loc
        roots[k].hide_render = False
        for c in roots[k].children_recursive:
            c.hide_render = False
    roots["grenade_pulse"].location = (0.3, 0.55, 0.0)
    for o in [roots["grenade_pulse"]] + list(roots["grenade_pulse"].children_recursive):
        o.hide_render = False
    cam = bpy.context.scene.camera
    cam.data.type = "PERSP"; cam.data.lens = 50
    cam.location = (-2.2, -1.0, 1.0); L.look_at(cam, (0, 0.05, 0.2))
    sc.render.resolution_x, sc.render.resolution_y = 1800, 1100
    L.render(os.path.join(ROOT, "renders", "weapons_new_34.png"))


if __name__ == "__main__":
    main()
