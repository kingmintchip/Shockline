"""Lays the colours in export_map.py's TINTS over a map's textures, as new pictures in art/textures/roblox/.

Plain textures can't be tinted in Roblox, and the game gives every piece that doesn't glow a plain one (MapBuilder.luau).
Upload the results as Images and put their ids in TINTED in export_map.py.
Run: python3 tools/roblox/make_tints.py kosmograd
"""
import io, json, os, struct, sys
from PIL import Image, ImageChops
from export_map import ROOT, TINTS

name = sys.argv[1]
b = open(os.path.join(ROOT, f"roblox/assets/{name}_visual.glb"), "rb").read()
n = struct.unpack("<I", b[12:16])[0]
j, data = json.loads(b[20:20 + n]), b[28 + n:]
for mat in j["materials"]:
    tint = TINTS[name].get(mat["name"])
    if tint:
        image = j["images"][j["textures"][mat["pbrMetallicRoughness"]["baseColorTexture"]["index"]]["source"]]
        view = j["bufferViews"][image["bufferView"]]
        at = view.get("byteOffset", 0)
        picture = Image.open(io.BytesIO(data[at:at + view["byteLength"]])).convert("RGB")
        out = os.path.join(ROOT, "art/textures/roblox", f"{name}_{mat['name'].split('_')[-1].lower()}.png")
        ImageChops.multiply(picture, Image.new("RGB", picture.size, tuple(tint))).save(out, optimize=True)
        print("wrote", os.path.relpath(out, ROOT))
