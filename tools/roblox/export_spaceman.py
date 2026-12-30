"""Export the Spaceman Mk2 for the Roblox test as a rigid, R15-shaped character.

Roblox's R15 animations drive 15 body parts joined by Motor6Ds. The Mk2 is one skinned mesh, so this splits it by
bone into those 15 parts (plus the Slot helmet on the Head), turns it to face -Z (Roblox's forward) and writes:
  roblox/assets/spaceman_robot.glb             one node per (body part, material), named "<R15 part>__<material>"
  roblox/src/shared/Characters/SpacemanRig.luau  each part's box (the hitbox) and each joint's position, in metres
Spaceman.luau in the Roblox scripts builds the StarterCharacter from these.
Usage: python3 tools/roblox/export_spaceman.py
"""
import json, struct, os
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC = os.path.join(ROOT, "art/export/godot/spaceman_mk2.glb")
HELMET = os.path.join(ROOT, "art/export/godot/helmets/helmet_slot.glb")

BONE_TO_PART = {
    "root": "LowerTorso", "hips": "LowerTorso", "spine": "UpperTorso", "chest": "UpperTorso", "weapon_hold": "UpperTorso",
    "head": "Head",
    "upper_arm.L": "LeftUpperArm", "forearm.L": "LeftLowerArm", "hand.L": "LeftHand",
    "upper_arm.R": "RightUpperArm", "forearm.R": "RightLowerArm", "hand.R": "RightHand",
    "thigh.L": "LeftUpperLeg", "shin.L": "LeftLowerLeg", "foot.L": "LeftFoot",
    "thigh.R": "RightUpperLeg", "shin.R": "RightLowerLeg", "foot.R": "RightFoot",
}
# R15 joints: name, part0, part1, the bone whose head is the pivot
JOINTS = [
    ("Root", "HumanoidRootPart", "LowerTorso", "hips"),
    ("Waist", "LowerTorso", "UpperTorso", "spine"),
    ("Neck", "UpperTorso", "Head", "head"),
    ("LeftShoulder", "UpperTorso", "LeftUpperArm", "upper_arm.L"),
    ("LeftElbow", "LeftUpperArm", "LeftLowerArm", "forearm.L"),
    ("LeftWrist", "LeftLowerArm", "LeftHand", "hand.L"),
    ("RightShoulder", "UpperTorso", "RightUpperArm", "upper_arm.R"),
    ("RightElbow", "RightUpperArm", "RightLowerArm", "forearm.R"),
    ("RightWrist", "RightLowerArm", "RightHand", "hand.R"),
    ("LeftHip", "LowerTorso", "LeftUpperLeg", "thigh.L"),
    ("LeftKnee", "LeftUpperLeg", "LeftLowerLeg", "shin.L"),
    ("LeftAnkle", "LeftLowerLeg", "LeftFoot", "foot.L"),
    ("RightHip", "LowerTorso", "RightUpperLeg", "thigh.R"),
    ("RightKnee", "RightUpperLeg", "RightLowerLeg", "shin.R"),
    ("RightAnkle", "RightLowerLeg", "RightFoot", "foot.R"),
]
TURN = np.diag([-1.0, 1.0, -1.0])  # 180 degrees about Y: the Mk2 faces +Z, Roblox characters face -Z

CT = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
NC = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}


def load(path):
    b = open(path, "rb").read()
    jl = struct.unpack("<I", b[12:16])[0]
    j = json.loads(b[20:20 + jl])
    rest = b[20 + jl:]
    return j, rest[8:8 + struct.unpack("<I", rest[:4])[0]]


def acc(j, binc, i):
    a = j["accessors"][i]
    bv = j["bufferViews"][a["bufferView"]]
    dt = np.dtype(CT[a["componentType"]])
    n = NC[a["type"]]
    off = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
    stride = bv.get("byteStride", dt.itemsize * n)
    raw = np.frombuffer(binc, dtype=np.uint8, count=stride * (a["count"] - 1) + dt.itemsize * n, offset=off)
    out = np.lib.stride_tricks.as_strided(raw, shape=(a["count"], dt.itemsize * n), strides=(stride, 1)).copy()
    arr = out.view(dt).reshape(a["count"], n)
    if a.get("normalized"):
        arr = arr.astype(np.float32) / np.iinfo(dt).max
    return arr


def node_mat(n):
    if "matrix" in n:
        return np.array(n["matrix"], dtype=float).reshape(4, 4).T
    t = n.get("translation", [0, 0, 0]); x, y, z, w = n.get("rotation", [0, 0, 0, 1]); s = n.get("scale", [1, 1, 1])
    R = np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
                  [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                  [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])
    M = np.eye(4); M[:3, :3] = R * np.array(s); M[:3, 3] = t
    return M


def worlds(j):
    par = {c: i for i, n in enumerate(j["nodes"]) for c in n.get("children", [])}
    out = []
    for i in range(len(j["nodes"])):
        M = node_mat(j["nodes"][i]); k = i
        while k in par:
            k = par[k]; M = node_mat(j["nodes"][k]) @ M
        out.append(M)
    return out


class Builder:
    def __init__(self):
        self.bin = bytearray(); self.views = []; self.accs = []; self.meshes = []; self.nodes = []

    def add(self, arr, target, typ, minmax=False):
        arr = np.ascontiguousarray(arr)
        while len(self.bin) % 4:
            self.bin.append(0)
        self.views.append({"buffer": 0, "byteOffset": len(self.bin), "byteLength": arr.nbytes, "target": target})
        self.bin += arr.tobytes()
        a = {"bufferView": len(self.views) - 1, "componentType": 5126 if arr.dtype == np.float32 else 5125,
             "count": arr.shape[0], "type": typ}
        if minmax:
            a["min"] = arr.min(0).tolist(); a["max"] = arr.max(0).tolist()
        self.accs.append(a)
        return len(self.accs) - 1

    def mesh(self, name, pos, nrm, idx, mat):
        p = self.add(pos.astype(np.float32), 34962, "VEC3", True)
        n = self.add(nrm.astype(np.float32), 34962, "VEC3")
        i = self.add(idx.astype(np.uint32).reshape(-1, 1), 34963, "SCALAR")
        self.meshes.append({"name": name, "primitives": [{"attributes": {"POSITION": p, "NORMAL": n}, "indices": i, "material": mat}]})
        self.nodes.append({"name": name, "mesh": len(self.meshes) - 1})


def main():
    j, binc = load(SRC)
    W = worlds(j)
    names = [n.get("name", "") for n in j["nodes"]]
    skin = j["skins"][0]
    joint_part = [BONE_TO_PART[names[n]] for n in skin["joints"]]
    body = next(n for n in j["nodes"] if "skin" in n)
    groups = {}  # (part, material) -> lists

    def put(part, mat, P, Nn, tri):
        g = groups.setdefault((part, mat), {"P": [], "N": [], "I": [], "n": 0})
        used = np.unique(tri)
        remap = {v: k for k, v in enumerate(used)}
        g["I"].append(np.vectorize(remap.get)(tri) + g["n"])
        g["P"].append(P[used]); g["N"].append(Nn[used]); g["n"] += len(used)

    for prim in j["meshes"][body["mesh"]]["primitives"]:
        P = acc(j, binc, prim["attributes"]["POSITION"]).astype(float) @ TURN.T
        Nn = acc(j, binc, prim["attributes"]["NORMAL"]).astype(float) @ TURN.T
        J = acc(j, binc, prim["attributes"]["JOINTS_0"]); Wt = acc(j, binc, prim["attributes"]["WEIGHTS_0"])
        dom = J[np.arange(len(J)), np.argmax(Wt, axis=1)]
        I = acc(j, binc, prim["indices"]).reshape(-1, 3)
        vpart = np.array([joint_part[d] for d in dom])
        for part in set(vpart):
            # a triangle goes to the part most of its corners belong to
            tp = vpart[I]
            win = np.where((tp[:, 0] == tp[:, 1]) | (tp[:, 0] == tp[:, 2]), tp[:, 0], tp[:, 1])
            sel = I[win == part]
            if len(sel):
                put(part, prim["material"], P, Nn, sel)

    # Helmet_Slot sits under the head bone; bake its world transform.
    for i, n in enumerate(j["nodes"]):
        if "mesh" in n and "skin" not in n:
            M = W[i]
            for prim in j["meshes"][n["mesh"]]["primitives"]:
                P = acc(j, binc, prim["attributes"]["POSITION"]).astype(float)
                P = (np.c_[P, np.ones(len(P))] @ M.T)[:, :3] @ TURN.T
                Nn = (acc(j, binc, prim["attributes"]["NORMAL"]).astype(float) @ M[:3, :3].T) @ TURN.T
                Nn /= np.linalg.norm(Nn, axis=1, keepdims=True) + 1e-9
                put("Head", prim["material"], P, Nn, acc(j, binc, prim["indices"]).reshape(-1, 3))

    out = Builder()
    mats = j["materials"]
    boxes = {}
    for (part, mat), g in sorted(groups.items()):
        P = np.vstack(g["P"]); Nn = np.vstack(g["N"]); I = np.concatenate([x.reshape(-1) for x in g["I"]])
        out.mesh(f"{part}__{mats[mat]['name'][2:]}", P, Nn, I, mat)
        lo, hi = P.min(0), P.max(0)
        if part in boxes:
            boxes[part] = (np.minimum(boxes[part][0], lo), np.maximum(boxes[part][1], hi))
        else:
            boxes[part] = (lo, hi)
    gj = {"asset": {"version": "2.0", "generator": "Shockline export_spaceman.py"},
          "scene": 0, "scenes": [{"name": "spaceman_robot", "nodes": list(range(len(out.nodes)))}],
          "nodes": out.nodes, "meshes": out.meshes, "materials": mats,
          "accessors": out.accs, "bufferViews": out.views, "buffers": [{"byteLength": len(out.bin)}]}
    gj["materials"] = [{k: v for k, v in m.items() if k != "extensions"} for m in mats]
    js = json.dumps(gj, separators=(",", ":")).encode(); js += b" " * ((4 - len(js) % 4) % 4)
    bb = bytes(out.bin); bb += b"\0" * ((4 - len(bb) % 4) % 4)
    path = os.path.join(ROOT, "roblox/assets/spaceman_robot.glb")
    with open(path, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, 28 + len(js) + len(bb)))
        f.write(struct.pack("<II", len(js), 0x4E4F534A)); f.write(js)
        f.write(struct.pack("<II", len(bb), 0x004E4942)); f.write(bb)

    probes = []
    for nd in out.nodes:
        a = out.accs[out.meshes[nd["mesh"]]["primitives"][0]["attributes"]["POSITION"]]
        c = [(a["min"][i] + a["max"][i]) / 2 for i in range(3)]
        if nd["name"].startswith(("LeftHand__", "UpperTorso__PackLight1")) and len(probes) < 2 and not any(p["name"].split("__")[0] == nd["name"].split("__")[0] for p in probes):
            probes.append({"name": nd["name"], "center": [round(v, 4) for v in c]})
    allP = np.vstack([b for bx in boxes.values() for b in bx])
    pivots = {names[i]: (W[i][:3, 3] @ TURN.T) for i in range(len(names))}
    L = ["-- GENERATED by tools/roblox/export_spaceman.py from art/export/godot/spaceman_mk2.glb. Do not edit by hand.",
         "-- Metres, feet at y = 0, facing -Z. boxes: each R15 part's min/max (also its hitbox). joints: pivot of each Motor6D.",
         "return {",
         f"\theight = {round(float(allP[:, 1].max()), 4)},",
         "\t-- where two off-centre pieces belong, to undo any turn the importer gave the model",
         "\tprobes = {" + ", ".join(f'{{ name = \"{p["name"]}\", center = {{{p["center"][0]}, {p["center"][1]}, {p["center"][2]}}} }}' for p in probes) + "},",
         "\tboxes = {"]
    for part, (lo, hi) in sorted(boxes.items()):
        L.append(f"\t\t{part} = {{ min = {{{', '.join(str(round(float(v), 4)) for v in lo)}}}, max = {{{', '.join(str(round(float(v), 4)) for v in hi)}}} }},")
    L.append("\t},")
    L.append("\tjoints = {")
    for name, p0, p1, bone in JOINTS:
        p = pivots[bone]
        L.append(f"\t\t{{ name = \"{name}\", part0 = \"{p0}\", part1 = \"{p1}\", pivot = {{{', '.join(str(round(float(v), 4)) for v in p)}}} }},")
    L.append("\t},")
    L.append("\t-- each material's colour (the importer drops plain glTF colours), sRGB")
    L.append("\tpaints = {")
    for m in mats:
        pbr = m.get("pbrMetallicRoughness", {})
        base = pbr.get("baseColorFactor", [1, 1, 1, 1])[:3]
        em = m.get("emissiveFactor", [0, 0, 0])
        col = em if max(em) > 0.05 else base
        srgb = lambda c: round(255 * (12.92 * c if c <= 0.0031308 else 1.055 * c ** (1 / 2.4) - 0.055))
        L.append(f"\t\t{m['name'][2:]} = {{{', '.join(str(srgb(c)) for c in col)}}},")
    L.append("\t},")
    L.append("\t-- materials that glow (set to Neon) and the one that takes the team colour")
    L.append("\tglow = { \"ShieldGlow\", \"PackLight1\", \"PackLight2\", \"PackLight3\", \"AccentGlow\", \"Visor\" },")
    L.append("\tteam = \"Team\",")
    L.append("}")
    os.makedirs(os.path.join(ROOT, "roblox/src/shared/Characters"), exist_ok=True)
    open(os.path.join(ROOT, "roblox/src/shared/Characters/SpacemanRig.luau"), "w").write("\n".join(L) + "\n")
    print(f"wrote roblox/assets/spaceman_robot.glb: {len(out.nodes)} pieces over {len(boxes)} parts, "
          f"{sum(len(g['I'][0]) if False else sum(len(x) for x in g['I']) for g in groups.values())} tris")


if __name__ == "__main__":
    main()
