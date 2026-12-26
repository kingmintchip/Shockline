# Shockline on Roblox: test build (Confetti)

A feel test of Shockline on Roblox: the Confetti map (Memphis fun-plex), players in Shockline armor over their own
Roblox avatar, Spaceman Mk2 robots as bots, and Slayer with the VK-3 Carbine and Mag Pistol. Not a port: the browser game in `../src` is untouched.

## What's here
- `assets/confetti_visual.glb` - Confetti's look (17 meshes, about 13,200 triangles, 512 px textures).
- `assets/starlite_visual.glb` - Starlite Motor Court's look (75 pieces in Studio, about 22,600 triangles).
- `assets/gunmetal_visual.glb` - Gunmetal's look (19 meshes, about 8,300 triangles, 512 px textures).
- `assets/spaceman_robot.glb` - the Mk2 split into the 15 R15 body parts (plus the Slot helmet).
- `assets/shockline_armor.glb` - the armor players wear over their own avatar, in one import (28 meshes, about 10,800
  triangles on a player).
- `assets/shockline_guns.glb` - the real Carbine and Pistol with first-person hands, in one import (33 meshes, about
  15,900 triangles).
- `src/shared` - tuning (`Tuning.luau`, copied from `src/config.js`, in studs), map data (`Maps/Confetti.luau`, generated),
  the map builder and the character builder. `Weapons/Guns.luau` turns the imported guns into
  `ReplicatedStorage.ShocklineModels`, using `Weapons/GunRig.luau` (generated: piece positions, muzzle points, colours).
  `Lanes.luau` runs Gunmetal's speed lanes (20 s on, 20 s off) and `Pads.luau` the jump pads, for players and bots.
- `src/server` - the match. `Main.server.luau` only starts things; the work is in the modules beside it: `Config`,
  `Remotes`, `World` (map), `Units` (players, bots, teams), `Match` (score, clock, phases), `Spawns`,
  `Lobby` (the room between matches), `Roster` (joining, leaving, bots in empty slots, even teams), `Combat`
  (shields, health, deaths), `Weapons` (ammo, rate, hit checks, melee), `Pickups` (health packs) and `Bots`.
- `src/client` - the player's side. `Main.client.luau` starts it: `Input` (keys and buttons), `Weapons` (firing, reload,
  swap, zoom), `Movement` (crouch, jump pads), `ViewModel` (the gun in your hands), `GunAnim` (its reload
  and melee moves), `HeldGuns` (guns in everyone else's hands), `Tracers`, `Hud`, `Scoreboard` and
  `Round` (match, final scores or lobby).
- `default.project.json` - a [Rojo](https://rojo.space) project. `rojo build -o Shockline_Confetti.rbxlx` makes the place file.

## Set up in Studio
1. Open `Shockline_Confetti.rbxlx` in Roblox Studio (built from `src/` with `rojo build`; rebuild it after script changes).
2. File > Import 3D, one file at a time, keeping the default options and inserting each into Workspace:
   `assets/confetti_visual.glb`, `assets/spaceman_robot.glb`, `assets/shockline_guns.glb`, `assets/shockline_armor.glb`.
   For the other maps, also `assets/gunmetal_visual.glb` and `assets/starlite_visual.glb`. The scripts find them by name,
   scale them and line them up; nothing needs placing.
3. Press Play. For a multiplayer check, use Test > Clients and Servers with 2 or more players.

Without the imports the game still runs: you see the blue collision boxes instead of the map, and players keep their
own avatars and hold plain block guns.

### Playing another map
Import that map's `assets/<map>_visual.glb` the same way (other maps' looks can stay; the builder puts them away) and set the `Map`
attribute (text) on `ServerScriptService.Shockline.Main` to its name, such as `starlite`. The default is `confetti`.

## Rules carried over
- Units: 1 stud = 0.28 m. Gravity 15 m/s², walk 6 m/s, jump apex about 1.9 m, 78 degree field of view.
- 70 shield (recharges 4.5 s after a hit) plus 45 health (health packs only). Unshielded headshots x3.3.
- Melee bleeds through shields; from behind it kills outright. Recoil moves only the gun model, never your aim.
- Invisible collision is built from the same slabs the browser game uses: blue blocks shots and bodies, red (railings
  and the outer fence) blocks bodies only. `require(game.ReplicatedStorage.Shockline.MapBuilder).showCollision(true)`
  in the command bar shows them.

## Match flow
A server goes round three phases without anyone rejoining: **Playing** (first to the score limit, or 10 minutes),
**Results** (8 s, everyone holds still, final scores), **Lobby** (15 s, a room in third person), then the next match.
- Joining mid-match drops you straight in. Joining between matches puts you in the lobby.
- Bots fill a match up to 6 fighters. A player who joins takes a bot's place; when one leaves, a bot comes back.
- In Team Slayer bots even out the sides, and players switch sides only between matches, if the teams are two apart.
- The scoreboard lists bots too, so it replaces Roblox's player list: hold Tab (View on a controller) or tap the score.
- Settings are attributes on `ServerScriptService.Shockline.Main`: `TeamMode` (true for Ember vs Tide), `Slots`, `Bots` (the
  most bots; 0 for none), `BotDifficulty`, `ResultsTime` and `LobbyTime`. `Config.luau` explains them.

## How players and bots look
Players keep their own Roblox avatar and wear Shockline armor over it. Bots are Mk2 robots.
- `Characters/Armor.luau` takes off hats, hair, face, neck, shoulder and back accessories, hides the head under the
  helmet, scales the avatar so every neck is at the same height, slims very wide bodies, then stretches each piece of
  armor to the avatar's limbs. `Characters/ArmorRig.luau` (generated) says what each piece fits.
- `Characters/Hitbox.luau` gives everyone the same three boxes, whatever they look like. Shots only see these and the
  map, so any new hitscan code must use `Hitbox.shotParams`.
- `client/HeldGuns.luau` and `Characters/GunPose.luau` put the gun in everyone else's hands and pose the arms: aiming,
  reloading, striking. There are no animation assets to upload.
- The collar and shoulder lights turn red when a shield breaks, and the backpack's three lights show how much is left.
- In Studio, set Avatar Settings > Movement > Collision to Single Collider, so wide avatars fit through the same gaps.

## Check a map
`python3 tools/roblox/check_map.py starlite` (needs [lune](https://github.com/lune-org/lune) and numpy) builds the map
with the real `MapBuilder` outside Studio. It fails on spots a player can enter but not leave, blocked spawns, pickups
out of reach, broken jump pads, an import left turned the wrong way, or a look too heavy for phones. Run it before
importing a map.

## Starlite
Import `assets/starlite_visual.glb` and set `Map` to `starlite`. In Studio, check:
- The orange trim and sign are on the west wing (-X), over the Ember spawns. The map looks the same after a half turn.
- The two middle pads land you on the rocket sign's platform, and the two outer pads on the canopies.
- It reads as dusk, but you can still see enemies in the shade. `LIGHTING` in `tools/roblox/export_map.py` holds first
  values, not yet compared with the browser.

## Gunmetal
Import `assets/gunmetal_visual.glb` the same way and set the `Map` attribute on `ServerScriptService.Shockline.Main` to
`gunmetal`. The looks of other maps can stay in Workspace: the builder puts them away. In Studio, check:
- Ember's orange trim is on the west side (-X), over the Ember spawns. The map looks the same after a half turn.
- Both shaft pads land you on the middle platform, from any edge of the pad. They are the only way out of the shaft.
- The four speed lanes push the way their arrows point, for bots too, and bots leave the shaft.
- Lighting: `LIGHTING` in `tools/roblox/export_map.py` holds first values, not yet compared with the browser.

## Regenerate
`python3 tools/roblox/export_map.py confetti` and `python3 tools/roblox/export_spaceman.py` rebuild the assets and the
generated Luau from `art/export/`. `python3 tools/roblox/export_guns.py` does the same for the guns, `python3 tools/roblox/export_armor.py` for the armor.
`python3 tools/roblox/test_armor.py` fits the armor, hitbox and guns to six very different body shapes, and
`python3 tools/roblox/test_guns.py` (needs [lune](https://github.com/lune-org/lune)) checks that they survive Studio's
importer changing their scale and turn and dropping their colours.

## Not in this test yet
Grenades, power weapons and pads, gun sounds and ambience (each sound has to be uploaded
to Roblox first), Roblox Server Authority (client prediction with rollback), and phone controls.
