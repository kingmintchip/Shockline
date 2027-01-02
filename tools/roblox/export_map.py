"""Export a Shockline map for the Roblox test build.

Writes two things from art/export/:
  roblox/assets/<map>_visual.glb      the map's look (mesh nodes only, markers stripped), to bring in with File > Import 3D
  roblox/src/shared/Maps/<Map>.luau   collision slabs, markers, pads and lighting as Luau data (in metres)

The Roblox scripts build invisible collision parts from the slabs, so the imported meshes are only for looks.
Usage: python3 tools/roblox/export_map.py confetti
"""
import io, json, math, struct, sys, os, re

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
RAILING = re.compile(r"Rail|Balustrade|Banister|Fence|Guard", re.I)  # same as RAILING in src/config.js

# Lighting per map, copied from LOOKS in src/world.js (colours as hex).
LOOKS = {
    "confetti": {"sky": 0xfff4fa, "ground": 0xe8d4e0, "sun": 0xfff6ea, "fog": [0xf2ecfa, 70, 190],
                 "skyGrad": [0x6cc4f0, 0xbfe4f8, 0xfbdcec]},
    "starlite": {"sky": 0xffb48a, "ground": 0x4a3058, "sun": 0xffa070, "fog": [0x6a3a6e, 55, 170],
                 "skyGrad": [0x1c1840, 0x7a3a78, 0xf2a65a]},
    "gunmetal": {"sky": 0xdfe6ee, "ground": 0x15181c, "sun": 0xf4f8ff, "fog": [0x0e1013, 30, 90],
                 "skyGrad": [0x050607, 0x0e1013, 0x2a3038]},
    "halcyon": {"sky": 0xf4faff, "ground": 0xc8d4e4, "sun": 0xf4faff, "fog": [0xe4eefa, 70, 200],
                "skyGrad": [0x4fb3e6, 0xb8a4ec, 0xffc28a]},
    "kosmograd": {"sky": 0xb8c8e8, "ground": 0x3a3c48, "sun": 0xffc8a0, "fog": [0x56607a, 45, 150],
                  "skyGrad": [0x141c34, 0x4a5a82, 0xe0a07a]},
    "palmside": {"sky": 0xc8a8ff, "ground": 0x3a2a5a, "sun": 0xd8c8ff, "fog": [0x2b1b4f, 50, 150],
                 "skyGrad": [0x140a2a, 0x2b1b4f, 0x7b3fe4]},
    "coralline": {"sky": 0x5fb8c8, "ground": 0x0b2a3a, "sun": 0x7fd0d8, "fog": [0x155f6e, 26, 110],
                  "skyGrad": [0x071820, 0x0b2a3a, 0x2a8c8c]},
    "lumen": {"sky": 0xf4f8ff, "ground": 0xb8c2d4, "sun": 0xfff8ec, "fog": [0xdce8f6, 70, 200],
              "skyGrad": [0x2f5db8, 0x7fb0ea, 0xe6f0fa]},
    "whirligig": {"sky": 0xfff0c8, "ground": 0x6a6050, "sun": 0xffe8b0, "fog": [0xe8dcc0, 60, 170],
                  "skyGrad": [0x5a8ad8, 0xb8d0f0, 0xffe08a]},
    "spindle": {"sky": 0x8a70ff, "ground": 0x1a0a2a, "sun": 0xb8a8ff, "fog": [0x0a0814, 30, 120],
                "skyGrad": [0x05030c, 0x2a0a3a, 0x8a1a6a]},
    "relay": {"sky": 0xffd2a8, "ground": 0x6a3a22, "sun": 0xffc080, "fog": [0xc07a58, 50, 170],
              "skyGrad": [0x3a1430, 0xc8582e, 0xffb860]},
    "cistern": {"sky": 0xeef4f8, "ground": 0x5a5650, "sun": 0xf4f2ea, "fog": [0x9aa6ac, 45, 160],
                "skyGrad": [0x6a8098, 0xa8b8c4, 0xe4e6e0]},
}

# Roblox lighting per map, laid over MapBuilder's defaults (which are tuned for Confetti). All parts are optional:
# lighting, atmosphere, grade and bloom hold Roblox property values (a colour is [r, g, b], 0 to 255). backdrop is a
# colour for an unlit shell that hides the sky. lights are lamps: pos and range in metres.
LIGHTING = {
    # Late dusk: a low warm sun, and a thick magenta haze in place of the browser's painted sky. GUESS: tune in Studio.
    # Lamps are the browser's three: ember and tide glow over the motel wings, pink under the rocket.
    "starlite": {
        "lighting": {"ClockTime": 16.2, "Brightness": 2.2, "ExposureCompensation": 0, "Ambient": [90, 63, 102],
                     "OutdoorAmbient": [138, 95, 134], "ColorShift_Top": [120, 70, 45]},
        "atmosphere": {"Density": 0.3, "Haze": 2, "Glare": 0.3, "Color": [168, 88, 143], "Decay": [58, 36, 88]},
        "grade": {"Saturation": 0.2, "TintColor": [255, 238, 244]},
        "bloom": {"Intensity": 0.5, "Size": 24, "Threshold": 1.6},
        "lights": [{"pos": [-23, 6.4, 0], "range": 16, "color": [255, 122, 61], "brightness": 1.5},
                   {"pos": [23, 6.4, 0], "range": 16, "color": [43, 179, 177], "brightness": 1.5},
                   {"pos": [0, 6.4, 0], "range": 16, "color": [242, 123, 165], "brightness": 1.5}]},
    # Metalheart: no sky, a cold white light down the shaft, yellow round the platform, a team lamp over each base.
    # First values, not yet seen in Studio.
    "gunmetal": {
        "lighting": {"ClockTime": 12, "Brightness": 1.8, "ExposureCompensation": 0, "EnvironmentDiffuseScale": 0.2,
                     "EnvironmentSpecularScale": 0.3, "Ambient": [52, 56, 68], "OutdoorAmbient": [72, 78, 92],
                     "ColorShift_Top": [244, 248, 255]},
        "atmosphere": {"Density": 0.12, "Haze": 0, "Color": [14, 16, 19], "Decay": [14, 16, 19]},
        "grade": {"Saturation": 0.1, "Contrast": 0.12, "Brightness": 0},
        "bloom": {"Intensity": 0.4, "Size": 20, "Threshold": 1.4},
        "backdrop": [14, 16, 19],
        "lights": [
            {"pos": [0, 1.0, 0], "color": [255, 194, 26], "brightness": 1.5, "range": 9},
            {"pos": [-14, 8, 0], "color": [255, 160, 32], "brightness": 1.5, "range": 14},
            {"pos": [14, 8, 0], "color": [61, 139, 255], "brightness": 1.5, "range": 14},
        ],
    },
    # Y2K launch pavilion: cool daylight, and a lilac haze that goes peach near the sun, for the browser's painted sky.
    # Nearly everything is white, so the exposure is even lower than Confetti's: at its -0.4, sunlit floors blew out in
    # Studio. Lamps are the browser's three: team glow over each base, lilac under the dome.
    "halcyon": {
        "lighting": {"ClockTime": 14.5, "ExposureCompensation": -0.8, "Ambient": [70, 68, 84], "OutdoorAmbient": [142, 142, 162],
                     "EnvironmentSpecularScale": 0.6},
        "atmosphere": {"Density": 0.22, "Haze": 1, "Color": [206, 196, 240], "Decay": [255, 194, 138]},
        "lights": [{"pos": [-24.5, 6.4, 0], "range": 14, "color": [255, 138, 31], "brightness": 1},
                   {"pos": [24.5, 6.4, 0], "range": 14, "color": [47, 164, 217], "brightness": 1},
                   {"pos": [0, 6.4, 0], "range": 16, "color": [234, 223, 247], "brightness": 0.8}]},
    # Cosmic modernism: a cold winter dusk under a painted sky, since Roblox's own is a midday blue whenever its sun is high
    # enough to reach over the walls. So the sun can stand at about the browser's height.
    # Warm light, violet shade. Lamps are the browser's three, weak: brighter ones turned the whole map orange.
    # Tuned in Studio beside the browser game.
    "kosmograd": {
        "lighting": {"ClockTime": 15.6, "Brightness": 2.4, "ExposureCompensation": 0, "Ambient": [92, 70, 92],
                     "OutdoorAmbient": [134, 102, 122], "ColorShift_Top": [110, 60, 24], "EnvironmentDiffuseScale": 0.15,
                     "EnvironmentSpecularScale": 0.25},
        "atmosphere": {"Density": 0.18, "Haze": 0, "Glare": 0, "Color": [104, 100, 138], "Decay": [104, 100, 138]},
        "grade": {"Saturation": 0.15, "TintColor": [255, 238, 228]},
        "bloom": {"Intensity": 0.4, "Size": 22, "Threshold": 1.7},
        "sky": {"top": [20, 28, 52], "middle": [58, 72, 108], "low": [214, 150, 120], "away": [82, 82, 118],
                "ground": [34, 40, 66],
                "sun": [[255, 217, 89], [255, 96, 140]]},
        "lights": [{"pos": [-26, 6.4, 0], "range": 9.5, "color": [255, 176, 110], "brightness": 0.6},
                   {"pos": [26, 6.4, 0], "range": 9.5, "color": [255, 176, 110], "brightness": 0.6},
                   {"pos": [0, 4.8, 3.2], "range": 9.5, "color": [255, 176, 110], "brightness": 0.6}]},
    # Vaporwave mall at 2 a.m.: a violet night through the skylight, and the floors lit pink and aqua by the browser's seven
    # lamps. The roof throws no shadow (SHADELESS), so what little moonlight there is reaches the floor, as in the browser.
    # Tuned in Studio beside the browser game.
    "palmside": {
        "lighting": {"ClockTime": 15.4, "Brightness": 1.3, "ExposureCompensation": -0.2, "Ambient": [92, 74, 128],
                     "OutdoorAmbient": [122, 98, 160], "ColorShift_Top": [40, 20, 60], "EnvironmentDiffuseScale": 0.1,
                     "EnvironmentSpecularScale": 0.2},
        "atmosphere": {"Density": 0.12, "Haze": 0, "Glare": 0, "Color": [43, 27, 79], "Decay": [43, 27, 79]},
        "grade": {"Saturation": 0.15, "TintColor": [255, 242, 252]},
        "bloom": {"Intensity": 0.25, "Size": 22, "Threshold": 1.5},
        "sky": {"top": [20, 10, 42], "middle": [43, 27, 79], "low": [123, 63, 228], "away": [82, 44, 150], "ground": [20, 10, 42]},
        "lights": [{"pos": [-25, 7, 0], "range": 15, "color": [255, 179, 149], "brightness": 0.48},
                   {"pos": [106, 94, 89], "range": 15, "color": [120, 198, 204], "brightness": 0.48},
                   {"pos": [0, 7.4, 0], "range": 15, "color": [151, 217, 224], "brightness": 0.48},
                   {"pos": [-10, 6.4, -14], "range": 16, "color": [255, 161, 207], "brightness": 0.6},
                   {"pos": [10, 6.4, 14], "range": 16, "color": [255, 161, 207], "brightness": 0.6},
                   {"pos": [10, 6.4, -14], "range": 16, "color": [130, 235, 224], "brightness": 0.48},
                   {"pos": [-10, 6.4, 14], "range": 16, "color": [130, 235, 224], "brightness": 0.48}]},
    # Nouveau organic: a resort under the sea, all indoors. Teal light falls through the stained glass onto the pool, the
    # ambient light is a cool grey-lilac, and amber jellyfish lamps warm the plaster. The lamps are the browser's six.
    # Tuned in Studio beside the browser game.
    "coralline": {
        "lighting": {"ClockTime": 12, "Brightness": 1.2, "ExposureCompensation": -0.6, "Ambient": [88, 84, 98],
                     "OutdoorAmbient": [88, 90, 100], "ColorShift_Top": [30, 80, 84], "EnvironmentDiffuseScale": 0,
                     "EnvironmentSpecularScale": 0.2},
        "atmosphere": {"Density": 0.2, "Haze": 0, "Glare": 0, "Color": [21, 95, 110], "Decay": [21, 95, 110]},
        "grade": {"Saturation": 0.15, "Contrast": 0.12, "Brightness": 0},
        "bloom": {"Intensity": 0.15, "Size": 20, "Threshold": 1.6},
        "backdrop": [11, 42, 58],
        "lights": [{"pos": [x, 6.4, z], "range": 16, "color": [255, 207, 169], "brightness": 0.36}
                   for x in (-10, 10) for z in (-10, 10)]
                  + [{"pos": [-20, 6.4, 0], "range": 13, "color": [255, 142, 116], "brightness": 0.3},
                     {"pos": [20, 6.4, 0], "range": 13, "color": [83, 191, 191], "brightness": 0.3}]},
    # Utopian scholastic: late morning on a perfect school day. Roblox's own midday sky is the browser's deep blue. Mostly white
    # plaster, so the exposure is near Halcyon's. Lamps are the browser's three: red over Science, blue over the Library, and the
    # orrery's sun, which hangs under the dome (orb).
    # Tuned in Studio beside the browser game.
    "lumen": {
        "lighting": {"ClockTime": 14, "Brightness": 2.2, "ExposureCompensation": -0.7, "Ambient": [72, 72, 86],
                     "OutdoorAmbient": [140, 144, 160], "ColorShift_Top": [20, 14, 0]},
        "atmosphere": {"Density": 0.16, "Haze": 0.4, "Color": [220, 232, 246], "Decay": [150, 180, 230]},
        "orb": {"pos": [0, 8.2, 0], "radius": 1.3, "color": [190, 150, 84]},
        "lights": [{"pos": [-29, 6.4, 0], "range": 14, "color": [255, 106, 80], "brightness": 0.8},
                   {"pos": [29, 6.4, 0], "range": 14, "color": [79, 159, 255], "brightness": 0.8},
                   {"pos": [0, 6.4, 0], "range": 16, "color": [255, 231, 160], "brightness": 0.8}]},
    # Factory Pomo: a warm, bright first-shift morning, loud primaries on putty, and a cartoon sky that goes yellow at the
    # horizon. The floors are pale, so the exposure stays low. Lamps are the browser's three: a team glow over each dock and
    # lime over the vat. Tuned in Studio beside the browser game.
    "whirligig": {
        "lighting": {"ClockTime": 14.6, "Brightness": 2.3, "ExposureCompensation": -0.5, "Ambient": [84, 78, 72],
                     "OutdoorAmbient": [158, 148, 134], "ColorShift_Top": [60, 44, 16], "EnvironmentDiffuseScale": 0.3,
                     "EnvironmentSpecularScale": 0.2},
        "atmosphere": {"Density": 0.14, "Haze": 0, "Glare": 0, "Color": [232, 220, 192], "Decay": [232, 220, 192]},
        "grade": {"Saturation": 0.2, "TintColor": [255, 250, 240]},
        "sky": {"top": [90, 138, 216], "middle": [184, 208, 240], "low": [255, 224, 138], "away": [222, 222, 214],
                "ground": [150, 142, 128], "sun": [[255, 246, 200], [255, 206, 96]]},
        "lights": [{"pos": [-22, 6.4, 0], "range": 13, "color": [255, 149, 85], "brightness": 0.28},
                   {"pos": [22, 6.4, 0], "range": 13, "color": [97, 149, 255], "brightness": 0.28},
                   {"pos": [0, 6.4, 0], "range": 14, "color": [177, 255, 110], "brightness": 0.21}]},
    # Laser Grid: an 80s space station at night, all indoors but for the atrium's glass roof. Black gloss and glowing grids,
    # lit by the browser's six neon lamps, in turn magenta and cyan. The ambient light is a dim violet, higher than the
    # browser's so that enemies stand out. Space beyond the glass is a plain dark shell. Tuned in Studio beside the browser game.
    "spindle": {
        "lighting": {"ClockTime": 12, "Brightness": 0.8, "ExposureCompensation": 0, "Ambient": [78, 64, 112],
                     "OutdoorAmbient": [78, 64, 112], "ColorShift_Top": [30, 20, 60], "EnvironmentDiffuseScale": 0,
                     "EnvironmentSpecularScale": 0.2},
        "atmosphere": {"Density": 0.12, "Haze": 0, "Glare": 0, "Color": [10, 8, 20], "Decay": [10, 8, 20]},
        "grade": {"Saturation": 0.15, "Contrast": 0.12, "Brightness": 0},
        "bloom": {"Intensity": 0.35, "Size": 22, "Threshold": 1.4},
        "backdrop": [40, 24, 74],
        "lights": [{"pos": [x, 6.2, z], "range": 16, "color": [255, 106, 206] if (x == 0) == (z > 0) else [106, 234, 255],
                    "brightness": 0.48} for z in (-9, 9) for x in (-20, 0, 20)]},
    # Supergraphic ultramodern: an amber 1970s sunset over a canyon. The painted sky goes from aubergine through burnt orange to
    # gold behind the walls, warm sun rakes in from +X and the shade is violet. No lamps, as in the browser: it is all outdoors.
    # Tuned in Studio beside the browser game.
    "relay": {
        "lighting": {"ClockTime": 15.6, "Brightness": 2.6, "ExposureCompensation": -0.1, "Ambient": [92, 66, 80],
                     "OutdoorAmbient": [146, 106, 112], "ColorShift_Top": [110, 66, 24], "EnvironmentDiffuseScale": 0.15,
                     "EnvironmentSpecularScale": 0.25},
        "atmosphere": {"Density": 0.16, "Haze": 0, "Glare": 0, "Color": [192, 122, 88], "Decay": [192, 122, 88]},
        "grade": {"Saturation": 0.18, "TintColor": [255, 240, 228]},
        "bloom": {"Intensity": 0.4, "Size": 22, "Threshold": 1.7},
        "sky": {"top": [58, 20, 48], "middle": [150, 62, 48], "low": [255, 170, 84], "away": [206, 92, 46], "ground": [96, 50, 36],
                "sun": [[255, 226, 96], [255, 104, 120]]}},
    # Cassette futurism: a pumping works under a flat slate-blue overcast, with no sun to see and no lamps. Pale beige housings that
    # go mauve in the shade, over near-black rubber floors. Tuned in Studio beside the browser game.
    "cistern": {
        "lighting": {"ClockTime": 14.4, "Brightness": 2, "ExposureCompensation": 0, "Ambient": [96, 84, 98],
                     "OutdoorAmbient": [150, 134, 148], "ColorShift_Top": [16, 14, 6], "EnvironmentDiffuseScale": 0.3,
                     "EnvironmentSpecularScale": 0.3},
        "atmosphere": {"Density": 0.16, "Haze": 0, "Glare": 0, "Color": [154, 166, 172], "Decay": [154, 166, 172]},
        "grade": {"Saturation": 0.15, "TintColor": [255, 248, 250]},
        "sky": {"top": [84, 104, 128], "middle": [106, 128, 152], "low": [168, 184, 196], "away": [168, 184, 196],
                "ground": [120, 130, 138]}},
}

# Pieces drawn exactly where another piece's face is, so the two flicker through each other as you move. Each is set off a
# touch, in studs: `move` shifts it, `grow` adds to its size (half on each side), and `turn` turns it about the map's
# middle (radians), for faces that look one way in the north and the other way in the south.
NUDGES = {
    "starlite": {"BreezeBlocks2": {"move": [0, 0.06, 0]},  # the turquoise caps, over the low walls' own tops
                 "BreezeBlocks": {"grow": [0, 0, 0.12]}},  # the low walls, over the sides of the ramps
    "gunmetal": {"Racks2": {"move": [0, 0.06, 0]},  # lids
                 "Floor-col": {"grow": [0.2, 0, 0.2]}},  # the pit's rim steps back behind its red lights and ramps
    "cistern": {"ServerCabinets2": {"move": [0, 0.06, 0]}},  # lids
    "whirligig": {"Sheds2": {"turn": -0.0015},  # skylights
                  "VatLip": {"grow": [-0.1, 0, -0.1]}, "VatLip2": {"grow": [-0.1, 0, -0.1]}},
    "lumen": {"PitRim": {"grow": [-0.1, 0, -0.1]}},
}

# Tints over a map's textures, by material: the browser's warm light and tone curve turn some of them another colour, such
# as Kosmograd's yellow steel to rust. 255 leaves a channel as it is. make_tints.py paints them into new pictures, uploaded as TINTED.
TINTS = {"kosmograd": {"M_Grey_Metal": [178, 134, 150], "M_Grey_Cover": [158, 153, 217], "M_Cosmo_DeckTide": [140, 215, 255],
                       "M_Grey_Wall": [236, 218, 226]}}
TINTED = {"kosmograd": {"M_Grey_Metal": 132728306173742, "M_Grey_Cover": 123360004335638, "M_Cosmo_DeckTide": 78874287682962,
                        "M_Grey_Wall": 135697058819785}}

# Looks for untextured materials that come out wrong as they are: Metal goes black in the shade, and orange Neon yellow.
EMBER = {"color": [196, 88, 40], "neon": True, "metal": False}  # the team's own orange turns yellow when it glows
PAINTS = {"kosmograd": {"M_Cosmo_Bronze": {"color": [150, 84, 52], "neon": False, "metal": False},
                        "M_Cosmo_Sodium": {"color": [255, 206, 150], "neon": True, "metal": False}},
          "palmside": {"M_Vapor_Chrome": {"color": [206, 178, 218], "neon": False, "metal": False},
                       "M_Vapor_ShopGlowA": {"color": [150, 112, 128], "neon": True, "metal": False},
                       "M_Vapor_ShopGlowB": {"color": [104, 142, 134], "neon": True, "metal": False}, "M_Team_Ember": EMBER},
          "coralline": {"M_Team_Ember": EMBER},
          "lumen": {"M_Team_Ember": EMBER},
          "whirligig": {"M_Wacky_Goo": {"color": [125, 178, 57], "neon": False, "metal": False}, "M_Team_Ember": EMBER},
          "cistern": {"M_Team_Ember": EMBER},
          "spindle": {"M_Kit_Laser_Chrome": {"color": [176, 180, 204], "neon": False, "metal": False}, "M_Team_Ember": EMBER},
          "relay": {"M_Prop_Solar": {"color": [29, 42, 68], "neon": False, "metal": False}, "M_Team_Ember": EMBER}}

# How strongly a map's glowing textures glow, by material (neon signs). Others keep what the importer gives them.
GLOWS = {"palmside": {"M_Vapor_Signs": 2, "M_Grey_Wall": 1.5}, "coralline": {"M_Nouveau_StainedGlass": 1.5},
         "spindle": {f"M_Grey_{k}": 1.5 for k in ("Floor", "Pit", "Ramp", "Wall", "Deck", "Ceiling")}}

# Maps whose glow pictures are only small lights on pale walls. They are painted on (bake_glow) and left out of the export, since
# the importer breaks them and each would have to be mended by hand after every import.
PAINTED_GLOW = {"cistern"}

# Meshes that throw no shadow, besides glowing ones and glass: roofs that must let the light in, and trims too thin to matter
# (dressVisual in src/world.js leaves out the same).
SHADELESS = {"palmside": ["Roof", "Skylight", "Signs", "ShopWindows", "Rails", "PickupPads"],
             "coralline": ["AtriumGlass-col", "DomeFrame", "Portholes", "Jellyfish", "Rails", "RampRails", "PickupPads", "TowerLip"],
             "lumen": ["Rails", "PickupPads", "Dome", "DomePosts", "DomePosts-col"],
             "whirligig": ["Ink", "Rails", "PickupPads", "VatLip", "DockTrim", "Conveyor"],
             "spindle": ["Rails", "PickupPads", "AtriumGlass-col"],
             "cistern": ["Rails", "PickupPads"],
             "relay": ["Rails", "PickupPads"]}

# Floor strips that push whoever stands on them, copied from look.lanes in src/world.js. on and off are seconds, speed is
# a share of walking pace, box is x0, z0, x1, z1 and y the floor's height (metres), dir is x, z. With off 0 they never stop.
LANES = {
    "gunmetal": {"on": 20, "off": 20, "speed": 0.95, "list": [
        {"box": [-11.6, -9.4, -9.6, 2], "y": 0, "dir": [0, 1]}, {"box": [9.6, -2, 11.6, 9.4], "y": 0, "dir": [0, -1]},
        {"box": [-14, -9, 6, -7], "y": 3, "dir": [1, 0]}, {"box": [-6, 7, 14, 9], "y": 3, "dir": [-1, 0]}]},
    # the conveyor: a ring round the factory floor, clockwise from above
    "whirligig": {"on": 1, "off": 0, "speed": 0.55, "list": [
        {"box": [-16, -13.5, 14, -11.5], "y": 0, "dir": [1, 0]}, {"box": [14, -13.5, 16, 11.5], "y": 0, "dir": [0, 1]},
        {"box": [-14, 11.5, 16, 13.5], "y": 0, "dir": [-1, 0]}, {"box": [-16, -11.5, -14, 13.5], "y": 0, "dir": [0, -1]}]},
}

# The vat that floods with goo, copied from look.goo in src/world.js: every `every` s a klaxon sounds for `warn` s, then goo
# fills the box min to max for `lasts` s. It slows you to `pace` of walking speed and burns `dps`, shield first. exits are the ways out for
# bots: x, z to walk to, then x, z to go on to (the two ramps, and the two jump pads).
GOO = {"whirligig": {"every": 50, "lasts": 12, "warn": 3, "rise": 1.6, "fall": 1.4, "pace": 0.55, "dps": 32,
                     "min": [-7, -2.5, -5], "max": [7, -0.7, 5],
                     "exits": [[-6.6, 2.75, -13, 2.75], [6.6, -2.75, 13, -2.75], [-3, -3.6, -3, -3.6], [3, 3.6, 3, 3.6]]}}

# Turning cogs (x, y, z, radius, which way), the spiral wheel (x, y, z, radius) and the cartoon ink round the props, copied from
# look.cogs, look.hypno and look.outline in src/world.js. The ink doesn't grow with distance as the browser's does, so it is a
# little wider. plain: materials as dark as the ink, which need none.
FACTORY = {"whirligig": {
    "cogs": [[-24.9, 5.5, -17, 2.2, 1], [-24.9, 6.5, 16, 1.6, -1], [24.9, 5.5, 17, 2.2, 1], [24.9, 6.5, -16, 1.6, -1],
             [-10, 6, -22.9, 2.0, 1], [10, 6, 22.9, 2.0, 1], [-6, 5, -22.9, 1.2, -1], [6, 5, 22.9, 1.2, -1]],
    "hypno": [0, 10, 0, 3.2], "ink": (0.04, (0x1B, 0x2A, 0x5C)), "plain": ["M_Wacky_Navy"],
    "skip": re.compile(r"Floor|Walls|Pit|Rails|Ceiling|Conveyor|-col|VatLip|DockTrim|PickupPads|Lifts")}}

# An engine test that fills a box with smoke, copied from look.smoke in src/world.js: it fires at the end of every `every`
# seconds of a match and lasts `lasts`, after a siren `warn` seconds long. min and max are x, y, z in metres.
SMOKE = {"kosmograd": {"every": 90, "lasts": 10, "warn": 3, "min": [-3, -2, -14], "max": [3, 3.2, 14]}}
SNOW = ["kosmograd"]  # maps where it snows

# Shop grates that swap every `every` seconds of a match, copied from look.shutters in src/world.js: a chime `warn` seconds
# before, then one set rolls down and the other up over `roll`. list is x0, z0, x1, z1, height (metres) and the set, 0 or 1.
SHUTTERS = {"palmside": {"every": 45, "roll": 3, "warn": 3, "colors": [[255, 111, 181], [63, 224, 208]], "list": [
    [x0 * s if s > 0 else -x1, z * s - 0.125, x1 if s > 0 else -x0, z * s + 0.125, high, k]
    for x0, x1, k in ((-13.5, -10.5, 0), (-5.5, -2.5, 1), (2.5, 5.5, 0), (10.5, 13.5, 1))
    for z, high in ((-12, 2.7), (-16, 3.2)) for s in (1, -1)]}}

# Light from the sea above, rippling over floors, walls and ceilings, and bubbles that stream up the jump pads' tubes, as in
# addCaustics and addTubeBubbles in src/world.js. bubbles is how high they rise and tile how wide the ripples' picture is
# (metres), strength how bright they are. pit is a flooded hole in the floor, open to a skylight above: x0, z0, x1, z1.
SEA = {"coralline": {"bubbles": 3.2, "tile": 7.5, "strength": 0.2, "pit": [-7, -7, 7, 7]}}

# How far up the platform over a jump pad is, where the browser's own number (padRise, 3 m) is too low for Roblox, whose
# players would start to drift before they are over its edge. A table goes by the height of the pad's own floor.
# Relay's is the browser's own height, but listing it holds riders clear of the railings beside its pads. Spindle's are from the
# atrium floor to the balconies, 4.75 m up.
RISES = {"coralline": 3.5, "relay": 3, "spindle": {-2.0: 5.0}}

# Rooms with light gravity (the plan's LowGravity zone): the share of normal in there, as gravityScale in src/world.js.
FLOAT = {"spindle": 0.38}

# Lifts that need a nudge: push (x, z; the pad drifts you that way once you are up) and rise as in RISES. x says which side's.
# Relay's go up through a hatch in a bunker's roof, where the browser leaves it to you to steer off the hole. The nudge is toward
# the roof's side, which has a wall to stop at (its front has none), and steering still wins. Bots need it to use the lift at all.
LIFTS = {"relay": [{"x": -1, "push": [0, 1], "rise": 3.5}, {"x": 1, "push": [0, -1], "rise": 3.5}]}

# Pieces of scenery to move, where the browser's look and its collision disagree: every vertex of that mesh and material inside
# the box min to max goes `by` (all x, y, z in metres). Relay's western kiosks have their bench on the wrong side, which left an
# invisible step on the other one.
SHIFTS = {"relay": [{"mesh": "Kiosks", "material": "M_Kit_Ultra_Orange", "min": [-20.65, -0.1, z - 0.85], "max": [-19.35, 1.1, z + 0.85],
                     "by": [3.6, 0, 0]} for z in (-19, 19)]}

# Planets you can ride, copied from look.orrery in src/world.js: they circle the middle of the map, `period` seconds a lap at
# `radius` metres. The top of each platform, 2 * half wide and `thick` deep, is at mid + amp * cos(2 * angle).
ORRERY = {"lumen": {"period": 48, "radius": 6, "half": 1.0, "thick": 0.5, "planets": [
    {"phase": 0, "mid": 2.15, "amp": 1.25, "color": [47, 127, 216]}, {"phase": math.pi, "mid": 2.15, "amp": 1.25, "color": [46, 155, 79]},
    {"phase": math.pi / 2, "mid": 4.9, "amp": -1.5, "color": [214, 58, 47]},
    {"phase": math.pi * 1.5, "mid": 4.9, "amp": -1.5, "color": [246, 197, 49]}]}}

# Gaps worth jumping that Roblox's pathfinding would not try by itself, for bots: x, y, z on each side (metres).
HOPS = {
    "gunmetal": [[-1.1, 3, -0.6, -4.2, 3, -0.6], [1.1, 3, 0.6, 4.2, 3, 0.6]],  # shaft platform to the side bridges
    "spindle": [[s * 8.2, -2, z, s * 9.8, 0, z] for s in (-1, 1) for z in (-5, 5)],  # out of the atrium, by a floaty jump
}

# Meshes that are a thin shell facing out but only ever seen from inside. Roblox may draw one side only, so turn them in.
# "Mesh/Material" turns only the piece in that material.
INWARD = {"halcyon": ["Dome"], "lumen": ["Dome/M_Schol_Navy"]}


# Invisible barriers to add (x0, z0, x1, z1, bottom, top, in metres), which stop bodies but not shots. Relay's fill the 0.6 m slot
# behind each base deck, which only Roblox's slimmer bodies fit into, and keep the bunkers' roofs from being a way onto the outer
# wall, 9 m up with the whole map in view.
BARRIERS = {"relay": [[-37, -10, -36, 10, 0, 14], [36, -10, 37, 10, 0, 14]]}


def read_glb(path):
    b = open(path, "rb").read()
    jlen = struct.unpack("<I", b[12:16])[0]
    j = json.loads(b[20:20 + jlen])
    rest = b[20 + jlen:]
    blen = struct.unpack("<I", rest[0:4])[0]
    return j, rest[8:8 + blen]


def write_glb(path, j, binchunk):
    js = json.dumps(j, separators=(",", ":")).encode()
    js += b" " * ((4 - len(js) % 4) % 4)
    binchunk += b"\0" * ((4 - len(binchunk) % 4) % 4)
    total = 12 + 8 + len(js) + 8 + len(binchunk)
    with open(path, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, total))
        f.write(struct.pack("<II", len(js), 0x4E4F534A)); f.write(js)
        f.write(struct.pack("<II", len(binchunk), 0x004E4942)); f.write(binchunk)


def bounds(j):
    lo, hi = [1e9] * 3, [-1e9] * 3
    for n in j["nodes"]:
        if "mesh" not in n:
            continue
        for p in j["meshes"][n["mesh"]]["primitives"]:
            a = j["accessors"][p["attributes"]["POSITION"]]
            for i in range(3):
                lo[i] = min(lo[i], a["min"][i]); hi[i] = max(hi[i], a["max"][i])
    return lo, hi


def tris(j, mesh):
    t = 0
    for p in mesh["primitives"]:
        a = j["accessors"][p["indices"]] if "indices" in p else j["accessors"][p["attributes"]["POSITION"]]
        t += a["count"] // 3
    return t


def srgb(c):
    return round(255 * (12.92 * c if c <= 0.0031308 else 1.055 * c ** (1 / 2.4) - 0.055))


def paint(mat):
    """A glTF material as a Roblox look: sRGB colour, and Neon if it glows (glow colour wins over a black base)."""
    pbr = mat.get("pbrMetallicRoughness", {})
    base = pbr.get("baseColorFactor", [1, 1, 1, 1])[:3]
    em = mat.get("emissiveFactor", [0, 0, 0])
    glow = max(em) > 0.05
    col = em if glow else base
    out = {"color": [srgb(c) for c in col], "neon": glow, "metal": pbr.get("metallicFactor", 0) > 0.5}
    if mat.get("alphaMode") == "BLEND":
        out["alpha"] = round(pbr.get("baseColorFactor", [1, 1, 1, 1])[3], 2)  # glass
    return out


def turn_inward(j, binchunk, names):
    """Flip which way the named meshes or pieces face: swap two corners of every triangle and negate the normals."""
    b = bytearray(binchunk)
    for prim in (p for m in j["meshes"] for p in m["primitives"]
                 if m["name"] in names or "material" in p and f"{m['name']}/{j['materials'][p['material']]['name']}" in names):
        for a, flip in ((j["accessors"][prim["indices"]], False), (j["accessors"][prim["attributes"]["NORMAL"]], True)):
            v = j["bufferViews"][a["bufferView"]]
            assert v.get("byteStride", 12) == 12, "interleaved vertices"
            at = v.get("byteOffset", 0) + a.get("byteOffset", 0)
            fmt = "<3f" if flip else {5121: "<3B", 5123: "<3H", 5125: "<3I"}[a["componentType"]]
            size = struct.calcsize(fmt)
            for i in range(at, at + size * (a["count"] if flip else a["count"] // 3), size):
                x, y, z = struct.unpack_from(fmt, b, i)
                struct.pack_into(fmt, b, i, *((-x, -y, -z) if flip else (x, z, y)))
            for k in ("min", "max"):
                if flip:
                    a.pop(k, None)
    return bytes(b)


def shift(j, binchunk, moves):
    """Move the vertices each entry of SHIFTS names, and measure the pieces again."""
    b = bytearray(binchunk)
    for s in moves:
        moved = 0
        for prim in (p for m in j["meshes"] if m["name"] == s["mesh"] for p in m["primitives"]
                     if j["materials"][p["material"]]["name"] == s["material"]):
            a = j["accessors"][prim["attributes"]["POSITION"]]
            v = j["bufferViews"][a["bufferView"]]
            assert v.get("byteStride", 12) == 12, "interleaved vertices"
            at = v.get("byteOffset", 0) + a.get("byteOffset", 0)
            points = [struct.unpack_from("<3f", b, at + 12 * i) for i in range(a["count"])]
            for i, p in enumerate(points):
                if all(lo <= c <= hi for lo, c, hi in zip(s["min"], p, s["max"])):
                    points[i] = tuple(c + d for c, d in zip(p, s["by"]))
                    struct.pack_into("<3f", b, at + 12 * i, *points[i])
                    moved += 1
            a["min"], a["max"] = [min(c) for c in zip(*points)], [max(c) for c in zip(*points)]
        assert moved, f"nothing to move in {s}"
    return bytes(b)


def bake_glow(j, binchunk):
    """The importer has no slot for a glow texture, so paint each one onto its material's colour texture."""
    for mat in j["materials"]:
        pbr = mat.get("pbrMetallicRoughness", {})
        if "emissiveTexture" not in mat or "baseColorTexture" not in pbr:
            continue
        from PIL import Image, ImageChops  # only needed for maps with glow textures
        pics = []
        for t in (pbr["baseColorTexture"], mat["emissiveTexture"]):
            bv = j["bufferViews"][j["images"][j["textures"][t["index"]]["source"]]["bufferView"]]
            at = bv.get("byteOffset", 0)
            pics.append(Image.open(io.BytesIO(binchunk[at:at + bv["byteLength"]])).convert("RGB"))
        out = io.BytesIO()
        ImageChops.lighter(pics[0], pics[1].resize(pics[0].size)).save(out, "JPEG", quality=90)
        binchunk += b"\0" * ((4 - len(binchunk) % 4) % 4)
        img = j["images"][j["textures"][pbr["baseColorTexture"]["index"]]["source"]]
        j["bufferViews"].append({"buffer": 0, "byteOffset": len(binchunk), "byteLength": len(out.getvalue())})
        img["bufferView"], img["mimeType"] = len(j["bufferViews"]) - 1, "image/jpeg"
        binchunk += out.getvalue()
    j["buffers"][0]["byteLength"] = len(binchunk)
    return binchunk


def sea_sheets(level, pit):
    """Where the rippling light falls: flat strips just off the floor, the water, the ceiling and the walls. Each is
    [from, to, facing, width]: the middles of its two ends, the way it faces, and how wide it is. Floors come first."""
    off, half, top = 0.03, level["size"][0] / 2, level["ceiling"]
    x0, z0, x1, z1 = pit
    rows = [(-half, (z0 - half) / 2), ((z0 - half) / 2, z0), (z0, 0), (0, z1), (z1, (z1 + half) / 2), ((z1 + half) / 2, half)]
    floors, others = [], []
    for y, face, out in ((off, 1, floors), (top - off, -1, others)):
        for a, b in rows:
            for u, v in ([(-half, x0), (x1, half)] if z0 <= a < z1 else [(-half, half)]):
                out.append([[u, y, (a + b) / 2], [v, y, (a + b) / 2], [0, face, 0], b - a])
    for a, b in rows[2:4]:
        y = level["water"] + off
        floors.append([[x0, y, (a + b) / 2], [x1, y, (a + b) / 2], [0, 1, 0], b - a])
    for c in level["cols"]:
        if c["part"] != "Walls" or min(c["tops"]) < top:
            continue
        mx, mz, y = (c["x0"] + c["x1"]) / 2, (c["z0"] + c["z1"]) / 2, top / 2
        for s in (-1, 1):
            if c["x1"] - c["x0"] > c["z1"] - c["z0"]:
                z = (c["z1"] if s > 0 else c["z0"]) + s * off
                if abs(z) < half:  # not the far side of an outer wall
                    others.append([[max(c["x0"], -half), y, z], [min(c["x1"], half), y, z], [0, 0, s], top])
            else:
                x = (c["x1"] if s > 0 else c["x0"]) + s * off
                if abs(x) < half:
                    others.append([[x, y, max(c["z0"], -half)], [x, y, min(c["z1"], half)], [s, 0, 0], top])
    return floors, others


def lua(v, ind=""):
    if v is None:
        return "nil"
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return repr(round(v, 4)) if isinstance(v, float) else str(v)
    if isinstance(v, str):
        return json.dumps(v)
    if isinstance(v, list):
        return "{" + ", ".join(lua(x, ind) for x in v) + "}"
    if isinstance(v, dict):
        inner = ", ".join(f"{k if k.isidentifier() else '[' + json.dumps(k) + ']'} = {lua(x, ind)}" for k, x in v.items())
        return "{ " + inner + " }"
    raise TypeError(v)


def main(name):
    glb = os.path.join(ROOT, "art/export/godot/maps", f"{name}_blockout.glb")
    level = json.load(open(os.path.join(ROOT, "art/export/web", f"{name}_level.json")))
    j, binchunk = read_glb(glb)

    # Keep only nodes with meshes; Roblox would turn the empty marker nodes into clutter.
    keep = [i for i, n in enumerate(j["nodes"]) if "mesh" in n]
    for i in keep:
        m = j["meshes"][j["nodes"][i]["mesh"]]
        t = tris(j, m)
        assert t <= 20000, f"{m['name']} has {t} triangles, over Roblox's 20,000 per-mesh cap"
    remap = {old: new for new, old in enumerate(keep)}
    j["nodes"] = [j["nodes"][i] for i in keep]
    for n in j["nodes"]:
        n.pop("children", None)
    j["scenes"] = [{"name": f"{name}_visual", "nodes": list(range(len(keep)))}]
    j["scene"] = 0
    binchunk = shift(j, binchunk, SHIFTS.get(name, []))
    binchunk = turn_inward(j, binchunk, INWARD.get(name, []))
    binchunk = bake_glow(j, binchunk)
    if name in PAINTED_GLOW:
        for mat in j["materials"]:
            if mat.pop("emissiveTexture", None):
                mat.pop("emissiveFactor", None)
    spins = []
    if name in FACTORY:
        import factory_parts
        F = FACTORY[name]
        parts = factory_parts.Glb(j, binchunk)
        factory_parts.add_ink(parts, F["skip"], F["plain"], F["ink"])
        spins = factory_parts.add_spins(parts, F["cogs"], F["hypno"], F["ink"])
        binchunk = parts.done()
        j["scenes"][0]["nodes"] = list(range(len(j["nodes"])))
    out_glb = os.path.join(ROOT, "roblox/assets", f"{name}_visual.glb")
    write_glb(out_glb, j, binchunk)
    lo, hi = bounds(j)

    cols = []
    for c in level["cols"]:
        role = "rail" if RAILING.search(c["part"]) else "solid"
        cols.append([c["x0"], c["z0"], c["x1"], c["z1"], c["b"]] + c["tops"] + [role])
    cols += [[x0, z0, x1, z1, low] + [high] * 4 + ["rail"] for x0, z0, x1, z1, low, high in BARRIERS.get(name, [])]
    markers = [{"kind": m["kind"], "sub": m["sub"], "pos": [m["x"], m["y"], m["z"]], "push": m.get("push")} for m in level["markers"]]
    for m, src in zip(markers, level["markers"]):
        if src.get("rise"):
            m["rise"] = src["rise"]  # a jump pad that throws higher than usual: how far up its platform is
        elif m["kind"] == "JumpPad" and name in RISES:
            rise = RISES[name]
            rise = rise.get(src["y"]) if isinstance(rise, dict) else rise
            if rise:
                m["rise"] = rise
        elif m["kind"] == "Lift":
            for own in LIFTS.get(name, []):
                if own["x"] * m["pos"][0] > 0:
                    m["push"], m["rise"] = own["push"], own["rise"]
    for m in markers:
        if m["kind"] == "Pickup":
            # Spindle's plan draws four pads over its planters, which leaves them buried inside: put those on top
            x, y, z = m["pos"]
            m["pos"][1] = max([y] + [min(c["tops"]) for c in level["cols"]
                                     if c["x0"] < x < c["x1"] and c["z0"] < z < c["z1"] and c["b"] <= y + 0.01 < min(c["tops"])])
    zones = [{"name": z["name"], "min": z["min"], "max": z["max"]} for z in level.get("zones") or []]
    look = LOOKS.get(name, {})

    # The importer drops plain (untextured) glTF colours, so record them per piece. Roblox names a mesh's pieces
    # <mesh>, <mesh>2, <mesh>3... in primitive order.
    paints, textures, glows, shadeless = {}, {}, {}, {}
    for m in j["meshes"]:
        for k, prim in enumerate(m["primitives"]):
            mat = j["materials"][prim["material"]] if "material" in prim else {}
            pbr = mat.get("pbrMetallicRoughness", {})
            piece = m["name"] + (str(k + 1) if k else "")
            if m["name"] in SHADELESS.get(name, []):
                shadeless[piece] = True
            if mat.get("name") in GLOWS.get(name, {}):
                glows[piece] = GLOWS[name][mat["name"]]
            if "baseColorTexture" in pbr:
                if mat["name"] in TINTS.get(name, {}):
                    textures[piece] = f"rbxassetid://{TINTED[name][mat['name']]}"
                continue
            paints[piece] = PAINTS.get(name, {}).get(mat["name"]) or paint(mat)

    # Probes: where a few off-centre pieces should end up, so the scripts can undo the importer's turn of the model.
    # Pieces off both axes are best; a map that looks the same turned 180 degrees may only have some off one axis.
    probes = []
    for far in (lambda c: abs(c[0]) > 3 and abs(c[2]) > 3, lambda c: abs(c[0]) > 3 or abs(c[2]) > 3):
        if probes:
            break
        for m in j["meshes"]:
            for k, prim in enumerate(m["primitives"]):
                a = j["accessors"][prim["attributes"]["POSITION"]]
                c = [(a["min"][i] + a["max"][i]) / 2 for i in range(3)]
                if far(c) and len(probes) < 3:
                    probes.append({"name": m["name"] + (str(k + 1) if k else ""), "center": [round(v, 3) for v in c]})
    assert probes, "no off-centre piece to tell which way round the import is"

    title = level.get("title") or name.title()
    L = []
    L.append(f"-- GENERATED by tools/roblox/export_map.py from art/export/ ({name}). Do not edit by hand.")
    L.append("-- Units are metres, in the game's own axes (Roblox's axes match: Y up, -Z forward). Tuning.S turns metres into studs.")
    L.append("-- cols: {x0, z0, x1, z1, bottom, top at (x0,z0), (x1,z0), (x1,z1), (x0,z1), role}. role \"rail\" stops bodies, not shots.")
    L.append("return {")
    L.append(f"\tname = {lua(name)}, title = {lua(title)},")
    L.append(f"\tsize = {lua(level['size'])}, wall = {lua(level.get('wall'))},")
    L.append(f"\t-- bounding box of {name}_visual.glb, used to fit the imported model onto the collision")
    L.append(f"\tvisualMin = {lua([round(x, 4) for x in lo])}, visualMax = {lua([round(x, 4) for x in hi])},")
    L.append(f"\tlook = {lua(look)},")
    if name in LIGHTING:
        L.append(f"\tlighting = {lua(LIGHTING[name])},")
    if name in LANES:
        L.append(f"\tlanes = {lua(LANES[name])},")
    if name in GOO:
        L.append(f"\tgoo = {lua(GOO[name])},")
    if spins:
        L.append("\t-- pieces that turn: round which point and axis, how fast (radians a second), and how fast while the vat floods")
        L.append(f"\tspins = {lua(spins)},")
    if name in SMOKE:
        L.append(f"\tsmoke = {lua(SMOKE[name])},")
    if name in SHUTTERS:
        L.append(f"\tshutters = {lua(SHUTTERS[name])},")
    if name in ORRERY:
        L.append(f"\torrery = {lua(ORRERY[name])},")
    if name in SNOW:
        L.append("\tsnow = true,")
    water = next((z for z in level.get("zones") or [] if z["name"] == "Water"), None)
    if water:
        L.append("\t-- wading: how fast you go in it, as a share of walking pace, and whether it dulls what you hear")
        L.append(f"\twater = {lua({'speed': level.get('waterSpeed') or 0.65, 'muffles': bool(level.get('underwater')), 'min': water['min'], 'max': water['max']})},")
    light = next((z for z in level.get("zones") or [] if z["name"] == "LowGravity"), None)
    if light:
        L.append("\t-- a room where everything falls slower: the share of normal gravity in there (shared Float.luau)")
        L.append(f"\tfloat = {lua({'weight': FLOAT[name], 'min': light['min'], 'max': light['max']})},")
    if name in SEA:
        sea = dict(SEA[name])
        floors, others = sea_sheets(level, sea.pop("pit"))
        L.append("\t-- light rippling over the map, as strips: from, to, the way it faces, width (client SeaLight.luau)")
        L.append(f"\tsea = {lua(sea)},")
        for key, sheets in (("seaFloors", floors), ("seaWalls", others)):
            L.append(f"\t{key} = {{")
            L.extend(f"\t\t{lua(s)}," for s in sheets)
            L.append("\t},")
    if name in HOPS:
        L.append(f"\thops = {lua(HOPS[name])},")
    L.append(f"\tprobes = {lua(probes)},")
    L.append(f"\tzones = {lua(zones)},")
    L.append("\t-- colours for the untextured pieces of the imported look (the importer drops them)")
    L.append("\tpaints = {")
    for k, v in paints.items():
        L.append(f"\t\t[{lua(k)}] = {lua(v)},")
    L.append("\t},")
    if textures:
        L.append("\t-- tinted pictures these pieces wear instead of their own")
        L.append("\ttextures = {")
        for k, v in textures.items():
            L.append(f"\t\t[{lua(k)}] = {lua(v)},")
        L.append("\t},")
    if glows:
        L.append("\t-- how strongly these pieces' textures glow")
        L.append(f"\tglows = {lua(glows)},")
    if name in NUDGES:
        L.append("\t-- pieces set off a touch from the faces they share, or both would flicker (studs, radians)")
        L.append(f"\tnudges = {lua(NUDGES[name])},")
    if shadeless:
        L.append("\t-- pieces that throw no shadow")
        L.append(f"\tshadeless = {lua(shadeless)},")
    L.append("\tmarkers = {")
    for m in markers:
        L.append(f"\t\t{lua(m)},")
    L.append("\t},")
    L.append("\tcols = {")
    for c in cols:
        L.append(f"\t\t{lua(c)},")
    L.append("\t},")
    L.append("}")
    out_lua = os.path.join(ROOT, "roblox/src/shared/Maps", f"{title.replace(' ', '')}.luau")
    open(out_lua, "w").write("\n".join(L) + "\n")
    print(f"wrote {os.path.relpath(out_glb, ROOT)} ({len(j['meshes'])} meshes, {sum(tris(j, m) for m in j['meshes'])} tris)")
    print(f"wrote {os.path.relpath(out_lua, ROOT)} ({len(cols)} slabs, {len(markers)} markers); bounds {lo} .. {hi}")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "confetti")
