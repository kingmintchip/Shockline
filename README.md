# SHOCKLINE (working title): design build v0.5

A quick browser feel test for an original, retro-future sci-fi arena shooter. You play free-for-all against local bots.
The plan is to rebuild it properly in Godot 4 once the feel is right.

## Play
- **Easiest:** double-click `dist/shockline.html`. It runs offline in Chrome or Edge with nothing to install. Pick **Relay**, **Spindle**, **Cistern** or **Confetti** in the menu (or add `?map=spindle`).
- **From source:** `node server.js`, then open http://localhost:8080. Add `?demo` to the URL to watch bots play each other.

## Controls
Keyboard and mouse: WASD to move, Space to jump, C or Shift to crouch, left mouse to fire, right mouse to zoom, F to melee, G for a grenade,
R to reload, Q or the mouse wheel to swap weapons, hold E to pick up, Tab for scores, Esc to pause.
Controller (Xbox layout): the sticks move and aim, A jumps, RT fires, LT throws a grenade, B melees, X reloads (hold it to pick up), Y swaps,
click the right stick to zoom, click the left stick to crouch, Start pauses. A controller gets light aim assist.

## What's in it
- Slower movement (6 m/s), floaty high jumps (about 1.9 m), and a little air control
- 70 shield that recharges 4.5 s after your last hit, plus 45 health that only comes back from health packs
- Carry two weapons, and swap with what's on the floor or what dead players drop
- Melee with a short lunge. It bleeds through shields, and a hit from behind kills instantly
- Frag grenades that bounce, knock players back and chain with melee
- Five weapons: VK-3 Carbine (3-round burst), Mag Pistol, Arc Repeater (shreds shields), Scatter Cannon, and Longshot Rail (a headshot kills instantly)
- Three maps built from the design plans (see v0.5)
- A proximity sensor that shows enemies who are moving or firing. Crouch-walking hides you from it
- 1 to 7 bots on Easy, Normal or Hard. First to 15 kills or 10 minutes wins

## Bots that play like people
The bot brain is in `src/bots.js`, with its tuning in `DIFFICULTY` and `BOT_PROFILES` in `src/config.js`. Bots see other players about 0.15 to 0.3 s late, in a forward view cone, and only hear roughly where gunfire came from. They aim with a springy "hand" that overshoots and settles, and they need a moment to re-aim when you reverse a strafe or jump, so good movement beats them. Each named bot also has a personality (Rook camps with the rail, Talon rushes with the scatter cannon, and so on).

- `?botdebug` draws a dot where each bot thinks its target is, and keeps hit counts in `window.__botStats` (open the console).
- In a test against a target strafing like a player, carbine hit rates dropped from 29% / 35% / 54% (easy / normal / hard) to about 9% / 15% / 28%.

## v0.8: real gun sounds and map ambience
- Guns, melee and explosions now play **real recorded gunshots** from the CC0 [Free Firearm Sound Library](https://opengameart.org/content/the-free-firearm-sound-library), layered with a sub-bass thump, light saturation and each gun's signature: the pistol's slide, the carbine's burst rattle, the arc's electric zap (it pitches up as it spins), the scatter's cannon boom and pump, the rail's thunder and recharge whine, and the marksman's coil chirp. Every gun has 2 to 4 variations, so no two shots sound identical.
- **Each map has its own room sound.** Relay is a long, airy canyon with a slap-back echo. Spindle is a tighter, brighter metal station. Cistern is a long, dark, wet concrete channel. Confetti is a bright, tiled indoor atrium. Distant shots get darker and more reverberant.
- **Ambience loops:** Relay has canyon wind, transformer hum, 70s telemetry chirps and radio static. Spindle has an 80s synth drone, laser-grid buzz, air handlers and a far-off arpeggio. Cistern has running coolant, echoing drips, a pump thrum, pipe groans and valve hiss. Confetti is an empty 80s fun-plex: mall air handling, a food-court fountain, arcade cabinets in attract mode and a far-off chime jingle.
- How it is built: `tools/audio/build_sfx.py` slices the recordings, renders the layers and ambience into `art/audio/*.ogg`, and embeds them in `src/audio_data.js` (so `dist/shockline.html` still works offline). `src/audio.js` plays them with per-map reverb. Credits and licenses: `art/audio/CREDITS.md`.

## v0.9: Halcyon Expo (Y2K map)
The fifth map, built with the mood board, greybox, synthesis process: a 2001 launch-night tech pavilion under a frosted bubble dome. Pick **Halcyon Expo** in the map menu, or open `?map=halcyon`.
- Layout ideas from classic Quake and Skulltag deathmatch maps: one multi-floor room in the middle (sunken dome floor, ground, 2 m display pods, 3 m catwalks) with loops all the way round it, three ways into every base, power weapons in risky spots, and jump pads as the shortcut up.
- Point-symmetric: turn the plan 180 degrees and Ember becomes Tide. The Scatter sits on the dome floor; the Rail and Orb sit in dead-end alleys behind the two S-curve catwalks.
- Frosted acrylic walls show silhouettes through them but still block movement and bullets.
- The look: gloss white and brushed aluminium, candy plastics (tangerine and sea-blue team pods, lime and grape display pods), lava-lamp columns, blob sofas, orb speakers, egg kiosks and a chrome swoosh sculpture. `make_textures.py` has a new `y2k` theme, `build_map.py` a `dress_y2k` pass, and `make_maps.py` draws the plan.
- Sound: a bright hall reverb with a soft slap off the dome, and an ambience loop (hall air, a dreamy PA pad, crowd murmur, kiosks chiming). `python3 tools/audio/build_sfx.py --ambience amb_halcyon` re-renders just that loop.

## v0.10: Starlite Motor Court (Googie map, greybox)
The sixth map, at step 2 of mood board, greybox, synthesis: opening night 1958 at a roadside rocket diner, motel and bowling alley. Pick **Starlite Motor Court** in the map menu, or open `?map=starlite`. It is plain grey for now: the Googie dressing, searchlights and sound come next.
- The diner is the multi-floor centre room: a 1.5 m lounge trench under the rocket sign, the diner floor, and two 3 m boomerang canopies, with a loop round it through the parking lot, the bowling lanes and the pool court.
- Point-symmetric. The Orb sits on the rocket sign's star, reached only by the two jump pads beside the lounge, in full view of both canopies. The Rail and Scatter sit in dead-end alleys on the centre line.
- Each motel wing (team base, 3 m deck) has three ways in: two front ramps and a canopy walkway. The vacancy sign and pool partitions break the base-to-base sightline.
- `make_maps.py` draws the plan; `build_map.py -- starlite` builds it. Two new map options there: `pad_side_by_mark` (a pad goes on the side of a platform its plan mark is on, so the star gets one each side) and `catwalk_pickups` (a pickup drawn on a catwalk sits on top of it).

## v0.11: Coralline (Nouveau Organic map, greybox)
The seventh map, at step 2: a 1992 undersea resort of mosaic, wavy plaster and verdigris copper. Pick **Coralline** in the map menu, or open `?map=coralline`. Dressed in v0.12.
- The kelp atrium is the multi-floor centre room: a flooded pit, the ring floor and a 2.5 m tower top under a glass dome, with a porthole ring that loops all the way round. Every atrium wall has two openings.
- Mirror-symmetric for 2v2 (Coral grotto west, Abalone grotto east) and square enough for FFA. The Scatter sits in the flooded pit; the Rail and Orb sit in dead-end grottos on the centre line; a Marksman waits on the tower top.
- Underwater: the pit halves your speed (other maps' water stays at 65%) and muffles every sound while you are in it. Level JSON gains `waterSpeed` and `underwater`.
- Current tubes are jump pads from the pit to the tower top; spiral ramps are the slow way up.
- `build_map.py` now finds the plan's edge from the floor rect instead of a fixed x of 860, so bigger plans don't pick up the legend.

## v0.12: Starlite and Coralline dressed (step 3, synthesis)
Both new maps now wear their mood boards. Same layouts and collision as the greyboxes, so they play exactly as before.
- **Starlite Motor Court** (Googie, late dusk): stacked-flagstone walls under a cream frieze with pink neon, pebble-concrete lot, boomerang terrazzo in the lounge, motel facades with tangerine (Ember) or turquoise (Tide) doors and lit windows. Four upswept arches carry the rocket sign over the star; tail-fin cars, atomic gas pumps, diner booths, ball returns, breeze-block screens, kidney pools and a neon vacancy arrow replace the grey cover.
- **Searchlights**: two beams sweep the sky from the rocket sign. Each one drags a light pool round the canopy ring, so anyone on a canopy roof lights up as it passes. Stars come out overhead.
- **Coralline** (Nouveau Organic, deep sea): wavy pearl plaster over a broken-tile mosaic dado, nacre floors, mosaic ramps and tower top, a stained-glass skylight, verdigris rails. Bone columns, whale-rib arches in every atrium opening, shell booths (coral and abalone in the grottos), clam fountains, urchin planters, kelp, brass portholes onto the deep and jellyfish lamps.
- **Current tubes** are sea-glass tubes with bubbles streaming up them, and rippling caustic light moves over every surface.
- New `googie` and `nouveau` texture sets in `make_textures.py`, `dress_googie` / `dress_nouveau` in `build_map.py`, `World.animate()` for per-frame map effects, a per-map `env` reflection strength, and `amb_starlite` / `amb_coralline` ambience loops.

## v0.20: Palmside Galleria dressed (step 3, synthesis)
- **Textures** (`vapor` theme in `make_textures.py`; render just this set with `python3 make_textures.py vapor`): polished cream terrazzo with brass divider strips, coral stucco walls with lit glass-block windows at street level, a chrome band and pink neon tube at gallery height, night-plum upper walls with an aqua neon line and a coral cornice with grape Memphis triangles; diamond-bordered gallery floors, ribbed escalator steps with yellow edges, a coral and cream checker food court, Memphis-tile planters and counters, polished brass rails. The anchor stores are the base fronts: SUNSET COURT (coral, a striped 80s sun) and LAGOON COURT (teal, waves). No frosted white, lilac or iridescence, so it stays apart from Halcyon Expo.
- **Props** (`dress_vapor` in `build_map.py`, about 9.5k triangles): eight neon shop signs with our own names (Lagoon Video, Sunset Shoes, Mirage Fitness, Pyramid Pretzel, Palm Tronics, Cabana Cassette, Aqua Arcade, Dream Perfume) from one sign atlas, lit display windows, neon strips under every gallery and bridge edge, four mirrored chrome columns under the galleries, a tiered fountain with water and jets, palm planters, shop counters with tills, and a mall roof with a chrome-framed pyramid skylight over the Fountain Court.
- **Gameplay fix:** solid lintels now close the wall above every shop door. Before, you could step off the gallery and drop into a shop over its front grate, so a closed shop was never really shut. The lintels block shots too.
- The four chrome columns are solid (thin cover under the galleries) and the fountain's centre column is solid up to about head height. Nothing else changes the layout.
- **Ambience** `amb_palmside`: slowed, warbly smooth jazz from the ceiling speakers (our own chords and tune), the fountain, an escalator humming and ticking, and a fluorescent buzz.

## v0.19: Palmside Galleria (vaporwave mall map, greybox)
Map 15, at step 2: a 1989 shopping mall at two in the morning. Pick **Palmside Galleria** in the map menu, or open `?map=palmside`. 4v4, 56 x 40 m.
- **Point symmetric**: turn the plan 180 degrees and Sunset Court (Ember, west) becomes Lagoon Court (Tide, east). Each court has a 3 m deck with three ways in (two front ramps and a bridge from the gallery), plus the service corridor behind it.
- The **Fountain Court** is the multi-floor centre room: the sunken food court (-2.5 m) with the fountain, the mall floor, a gallery ring (3 m) reached by four escalators, and a skylight bridge (6 m) that only the two glass lifts (jump pads in the food court) reach. The gallery ring and the street each loop the court; the service corridors loop behind the shops.
- **Closing time:** eight shops connect the street to the service corridor through roll-up grates at the front and back. Every 45 s a mall chime plays and the two sets swap over 3 s: pink grates roll down, teal roll up, then back. A grate that is down stops bodies but not shots, sight or grenades. Bots route round closed shops (`look.shutters`, `World.shutterOpen`, `setShutters` in `src/world.js`).
- Comet (taking turns with the Scatter) by the fountain, Rail (or Swarm) on the skylight bridge, Marksman/Saucer in the service corridors, Arc/Chill on the galleries, health inside two shops (front grates swap with the clock, but the side door between paired shops always stays open), grenades on the decks.
- Bots no longer plan a drop onto ground that is underneath the ledge they are standing on (a gallery over the street), which got them stuck on the gallery.
- Everything is plain grey until the dressing pass (terrazzo, neon, palms, the fountain and the pyramid skylight). No ambience loop yet.

## v0.18: Whirligig Works dressed (step 3, synthesis)
- **Textures** (`wacky` theme in `make_textures.py`, render just this set with `python3 make_textures.py wacky`): putty factory floor with a blueprint grid, corrugated walls in loud red, yellow and blue panels under a navy blueprint band of cogs, spirals and dimension lines, a cream cornice with red dentils, polka checker-plate catwalks, yellow ramps with navy treads, mint riveted vat walls with lime goo stains, roller-door docks ("DOCK 1" orange, "DOCK 2" blue), yellow gizmo crates with violet spirals, signal-red steel.
- **Props** (`dress_wacky` in `build_map.py`): striped postmodern stack columns (red with a violet cone, blue with a red ball), two giant smokestacks outside the walls, a yellow truss gantry carrying the hypno wheel, team-colour pediment gables with porthole windows on the docks, fat wiggly pink and yellow pipes along the long walls, hazard-striped vat lip, pink goo spouts, red spring rings on the jump pads, rubber belts on the conveyor, crates and lime goo barrels, and sawtooth-roof sheds with skylights beyond the walls. About 20k triangles.
- **Cartoon ink:** every prop gets a navy outline (an inverted hull, `World.addOutline`, `look.outline` in `src/world.js`). The cogs are now painted in the board's primaries with cream hubs and spokes, and the hypno wheel hangs from the gantry.
- **Ambience** `amb_whirligig`: a stamping press on a swung beat, conveyor rollers and motor hum, spring boings, goo burps from the vat and a two-tone PA chime.
- Map menu labels no longer say "(greybox)" for maps that have been dressed.
- **Psychedelic goo** (player feedback): the vat's goo is now opaque, dense wavy stripes in red, yellow, sky blue, cream and black that swirl as you watch, with a rainbow sheen at grazing angles and twinkling glitter (`World.gooMaterial`). Pink glow instead of lime.

## v0.18: Lumen Academy (Utopian Scholastic map)
Map 12, greybox plus dressing (step 3): a 1997 edutainment magnet school. Pick **Lumen Academy** in the map menu, or open `?map=lumen`. 4v4, 64 x 40 m.
- **Mirror symmetric**, our first map laid out for CTF: flip it left to right and the Science wing (Ember) becomes the Library wing (Tide). Each flag deck (3 m) has three ways in: two front ramps and a catwalk from the Hall of Maps. There is no CTF mode yet, so for now it plays Slayer, Hill Hop and Live Wire.
- The Orrery Rotunda is the multi-floor centre room: the Time Capsule pit (-2.5 m, a dead end with one ramp out), the floor, a balcony ring (3 m) and a floating observatory (6 m). The Hall of Maps (3 m) and the Greenhouse Walk (floor) each loop the whole map.
- **Orrery:** four planets circle the rotunda, 48 s a lap, and you can stand on them and ride (`look.orrery` and `World.carry` in `src/world.js`). The low pair rises from the floor to the balcony at the wing bridges; the high pair rises from the balcony to the observatory at the north and south. A planet that swings into you lifts you onto it or nudges you aside; it never crushes.
- Comet (taking turns with the Scatter) in the pit, Rail (or Swarm) on the observatory, reached by planet or by one jump pad in full view. Marksman/Saucer on the Hall of Maps, Arc/Chill in the greenhouse, grenades on the flag decks.
- Bots walk everywhere except the observatory (they don't use jump pads or planets yet).
- **Dressing:** texture theme `scholastic` in `make_textures.py` (brass-inlaid terrazzo, a compass-rose pit, chalk walls with pilasters, collage panels and a navy frieze, Library bookcases, oak and navy-runner balconies, red SCIENCE and blue LIBRARY deck panels) and `dress_scholastic` in `build_map.py`: a navy star-chart dome over the observatory on four brass posts, giant globes by the Hall of Maps, learning pods with CRTs (Science) and reading tables with banker's lamps (Library), display cases, a volcano model, fern planters under a glass lean-to on the Greenhouse Walk, compass banners in the Hall of Maps, a brass atom and a hanging globe over the flag decks, a long-neck skeleton peering over the west wall and a tower of giant books behind the east wall. All cover keeps its greybox collision boxes. Ambience `amb_lumen`: gears ticking, a synth-pad chime, a calm PA voice, page turns and a fountain.
## v0.17: Whirligig Works (Factory Pomo / Wacky Pomo map, greybox)
The tenth map, at step 2: a cartoon gadget factory from 1991. Pick **Whirligig Works** in the map menu, or open `?map=whirligig`. 4v4, 50 x 46 m.
- The Goo Room is the multi-floor centre room: the mixing vat floor (-2.5 m), the factory floor, and two rim catwalks (3 m) along the vat. A ramp climbs out of each side of the vat, and spring pads on the vat floor throw you up onto the rims.
- Point-symmetric: turn it 180 degrees and the Orange dock (Ember) becomes the Blue dock (Tide). Each dock has three ways in: two front ramps and its pipe gallery, which bridges onto the near rim.
- **Fill cycle:** every 50 s of match time a klaxon honks for 3 s, then lime goo floods the vat for 12 s. Goo slows you to about half pace and burns 32 per second, shield first, then health (`look.goo` in `src/world.js`). The Scatter (taking turns with the Cleaver) waits on the vat floor. Bots climb out when the klaxon goes and avoid the vat until it drains.
- **Conveyor loop:** a belt runs all the way round the Goo Room, clockwise from above. It always runs: with it you move about half again faster, against it you crawl. Lanes can now carry a `speed` (`look.lanes.speed`).
- Moving parts: greybox cogs turn on the outer walls and the hypno wheel over the vat spins up when the goo comes in. They have no collision; the dressing pass replaces them.
- Rail (or Swarm) on the north rim, Orb (or Comet) on the south rim, Marksman/Saucer on the pipe galleries, Arc/Chill on the factory floor, grenades on the docks.

## v0.16: Kosmograd and Gunmetal dressed (step 3, synthesis)
- **Kosmograd** (`cosmo` textures, `dress_cosmo`): board-marked concrete walls with a hammered star-and-orbit frieze, smalt mosaic murals on the labs (Ember a rust-red sun, Tide a teal orbit), worn terrazzo on the saucer, mustard-painted steel, a scorched trench. Props: the saucer's concrete lip with slit-window glow and sodium lamps under it, a tapered stem, the test engine's bell nozzle, a mustard lattice gantry with a warning light, antenna dishes, instrument benches, capsule mock-ups, bronze cosmonaut statues, snowy fir planters, lamp posts, birches over the wall. Winter dusk: snow on every ledge and light snowfall (`World.addSnow`).
- **Gunmetal** (`metalheart` textures, `dress_metal`): scuffed diamond tread plate, server-bay walls with blinking yellow and blue status lights and a hazard band, perforated silver grating, a stencilled hazard ring on the shaft floor. Props: chrome wall fins and fan housings, smoked-glass data racks, wireframe cages, cable bundles under every gallery, red edge lights wherever you can fall, a ring of white key lights over the shaft. The floating platform now really floats (no posts) on four cables, with a chrome cone and a yellow glow underneath.
- Ambience loops: `amb_kosmograd` (wind, sodium buzz, crows, a flapping roof sheet, a loudspeaker in a made-up language) and `amb_gunmetal` (machine hum, fans, relay clicks, data chirps, a metallic ring from the shaft).
- Lower `env` reflections on both maps so the sunset environment doesn't tint the chrome and snow pink.

## v0.15: Gunmetal (Metalheart map, greybox)
The ninth map, at step 2: the inside of a broadcast server, 2001. Pick **Gunmetal** in the map menu, or open `?map=gunmetal`. Small and vertical on purpose: it plays at any player count.
- Four floors round the core shaft: the shaft floor (-3 m), the ground ring, galleries and bridges (3 m), upper decks and high bridges (6 m). The spiral climbs ground to gallery to the far upper deck, and a high bridge brings you back across.
- Point-symmetric: turn it 180 degrees and the Yellow bay (Ember) becomes the Blue bay (Tide).
- The Orb (taking turns with the Comet Launcher) hangs on a floating platform in the shaft, reached only by the jump pads on the shaft floor. Scatter/Cleaver and the Rail wait on the shaft floor, Marksmen on the high bridges, Arcs on the galleries.
- Speed lanes on the ground ring and both galleries switch on for 20 s and off for 20 s on match time. While on, they push you along at about double pace (`World.laneAt`), with a swell as they power up.
- Jump pads can now carry a `rise` (level JSON), so a pad on a low floor throws you high enough for its platform. Only maps with `pad_rise` set use it.

## v0.14: Kosmograd (cosmic modernism map, greybox)
The eighth map, at step 2: a 1970s space-research campus at winter dusk. Pick **Kosmograd** in the map menu, or open `?map=kosmograd`.
- The saucer hall is the multi-floor centre room: a 2 m test trench under the saucer, the hall floor, the saucer rim at 3 m and the roof at 6 m. The dish yard (north) and statue court (south) loop all the way round it.
- Mirror-symmetric for 4v4 and CTF: Red Sun lab (Ember) west, Orbit lab (Tide) east. Each lab has two front ramps and a bridge to the rim; rim columns break the lab-to-lab line.
- Engine test: every 90 s of match time a siren sounds for 3 s, then the test engine fills the trench with smoke for 10 s. Bots can't see into or through thick smoke (`World.sight`); bullets and blasts still go through. Runs on match time, so every player sees it at the same moment.
- The Scatter (taking turns with the Ion Cleaver) waits at the bottom of the trench, the Rail on the saucer roof, the Orb (taking turns with the Comet Launcher) on the gantry. The roof and gantry are reached only by jump pads.
- `build_map.py` gains an `upper` plan level (6 m decks, drawn in the plan's lilac) and jump pads for pad marks drawn on one.

## v0.13: new modes (Hill Hop, Live Wire, Low Orbit, Grab Bag)
Pick them in the menu (solo) or the party lobby (host). Every mode has a free-for-all and a team version (**Teams**: Ember vs Tide), and solo now has team games with bots too.
- **Slayer**: most kills, as before. With Teams on it's Team Slayer.
- **Hill Hop**: a glowing zone sits on the map and hops somewhere new every 60 s. Stand in it with no enemies inside to score a point a second. First to 60 (teams: 100). A waypoint and the radar diamond show where it is; it flashes when contested.
- **Live Wire**: grab the charged core and hold it to score a point a second. The carrier holds the crackling core in hand instead of a gun (you see it in first person, others see it in your hand) and can't shoot or throw grenades; fire swings it, and a hit shocks the target with a burst of lightning (a one-hit kill up close). Drop it by dying; a dropped core goes home after 15 s. First to 60 (teams: 100).
- **Low Orbit** (Gravity option): works with any mode. Gravity is 45% and jumps go roughly three times as high. Lifts and jump pads still land you in the same places.
- Bots play the objectives: they head for the hill or the core, fight their way onto the hill, escort a teammate carrying the core and hunt an enemy one.
- Tuning: `MODES` and `LOW_ORBIT` in `src/config.js`; the rules live in `src/modes.js`.
- QA mode strings: `ffa` or `team` plus rules joined with `+`, for example `team+hill`, `ffa+wire`, `ffa+grabbag+low`. Test links: `?game=hill|wire&mode=team&gravity=low&weapons=grabbag`.

### Grab Bag (random weapons)
- A weapons rule on top of Free-for-all or Team Slayer. Pick **Weapons: Grab Bag** in the menu (solo) or the party lobby (host).
- Every spawn hands you two different random guns and 1-3 frags. Power weapons (Longshot Rail, Bounce Orb, Ion Cleaver, Comet Launcher) come up about half as often. Spare ammo is 1.5x (2x for the Orb).
- There are no guns lying on the map, only health and grenades, so you fight with what you're dealt or grab what people drop.
- Tuning: `GRAB_BAG` in `src/config.js`. QA: `node tools/qa/run.mjs --modes ffa+grabbag,team+grabbag` (the nightly run includes `ffa+grabbag`). Test link: `?weapons=grabbag`.

## Changing code: run the stamp
After editing anything in `src/` or `vendor/`, run `node tools/stamp.js` and commit `index.html` with your change. It tags every script with a hash of its contents, so players who loaded an older version never get a mix of old and new files from their browser cache. A check on each pull request fails if you forget.

## QA bots: automated bug hunting
Bot-only matches run in headless Chromium on every map, in FFA and Team Slayer, and report anything that looks like a bug:
bots stuck or trapped, players inside walls, through the floor or outside the arena, spots the bots' walking routes can't
reach (spawns and pickups included), deaths right after spawning, matches that never end, long stretches with no kills,
script errors and slow simulation ticks. Each report has the map, position, a screenshot and the seed to replay it.

- **Every pull request** runs a 2-minute match per map and mode and posts one comment with the results. It fails only on crashes.
- **Every night** (and on demand from the Actions tab) longer matches with 3 seeds each file one GitHub issue per likely bug,
  labelled `qa-bot`, and keep a rolling `[QA] Nightly bot report` issue. A known bug updates its issue instead of filing a new one.
  Close an issue when it's fixed; it reopens if the bots see it again. Label it `qa-ignore` to stop that.
- **Locally:** `npm i playwright && npx playwright install chromium`, then `node tools/qa/run.mjs` (report in `qa-report/`).
  `--only spindle:ffa:3` replays one match exactly. Matches are seeded and fixed-step, so a replay gives the same result.
- In the browser, `?qa&seed=N&mode=team` loads a paused, seeded bot match driven by `window.__step(n)`.

## v0.4: play with friends (peer-to-peer test)
Milestone 1 from the [multiplayer plan](https://claude.ai/artifact/KiXpeSUDEaTq61khGNqS9T). No server to pay for: the host's browser runs the match.

- **Host:** open the game from a web address (GitHub Pages, any static host, or `node server.js` on your network), type a name, press **Host a party**, and send the link.
- **Join:** open the link, type a name, press **Join**. Up to 8 people per party.
- The host picks **Free-for-all** or **Team Slayer** (first to 30) and whether bots fill the empty slots, then presses **Start match**. Click a player in the lobby to switch their team.
- After each match everyone goes back to the same lobby. People can also drop into a match already running; they replace a bot.
- The host also picks the map. Joining players load the host's map automatically.
- `dist/shockline.html` now includes party play too, but to invite friends the game has to be opened from a web address.

How it works: [PeerJS](https://peerjs.com)'s free public server introduces the browsers, then game traffic goes straight between them over WebRTC (PeerJS falls back to its free relay when a router blocks direct connections). The host simulates everything at its frame rate and sends 30 snapshots a second. Your own movement is predicted on your screen and corrected from the host; other players are drawn 100 ms in the past and blended smoothly. The host checks your shots against where you saw people (rewinding up to 200 ms). The host has zero lag, which is fine among friends. Code: `src/net.js` (connections) and the multiplayer sections of `src/game.js`.

Testing switches in the URL:
- `?lag=120` adds 120 ms each way, `?loss=5` drops 5% of position updates. Put them on a joining player's link to feel a bad connection.
- `?peerhost=127.0.0.1:9000` uses your own PeerJS server (`npx peer --port 9000`) instead of the public one.

## v0.5: the Blender design build
Everything you see now comes from the Blender production assets in `art/`: the scripts in `art/blender/scripts` build them, and the glTF files land in `art/export/godot` (the same files the Godot version will use).
- Every player is the Blender **Spaceman Mk2**, with the six helmets. Team colour shows in all five places, and the shield lights on the body drain, then flash red.
- All seven guns and the frag grenade use the Blender models, in your hands, in other players' hands and on the floor.
- The three planned maps are playable as greyboxes: **Relay** (canyon relay station), **Spindle** (a roofed station with a low-gravity atrium) and **Cistern** (a coolant channel that slows you down). **Confetti** (v0.7) is the first map made with the mood board, greybox, synthesis process: a 1980s Memphis-Milano fun-plex with a sunken food court, four colour-coded ziggurats and two balconies. `confetti_moodboard.py` renders its board, `make_maps.py` draws its plan, and `build_map.py` dresses the greybox with Memphis solids (cones, drums, checker columns, arches) while collision stays boxes.
- Bot navigation (v0.7): nav nodes and walk checks sample just off the grid, so box edges on even metres no longer drop whole lines of nodes. On Relay and Cistern, bots could only reach part of the map from some spawns before this.
  The old hand-built test arena is gone.
- Jump pads throw you onto the catwalk beside them. Lifts throw you straight up; step off and back on to ride one again.
- Team Slayer uses the decided teams, **Ember** (orange) vs **Tide** (blue), and each team spawns on its own side of the map.
- How it is wired: `src/glb.js` reads the glTF files, `src/mk2.js` builds the spaceman and guns from them, and `src/world.js` builds collision, spawns, pickups, pads and zones from `art/export/web/<map>_level.json` (written by `build_map.py`).
- Maps are textured (v0.6): `art/blender/scripts/make_textures.py` draws a tileable 512 px albedo + normal set (floor, walls, ramps, catwalk grating, decks, bunkers, crates, pit, metal, ceiling) into `art/textures`, and `build_map.py` lays them out in metres and embeds them in the map glTF. The web build stores each texture once.
- After any Blender change: run the `build_*.py` script (see `art/blender/scripts`), then `node tools/make_assets.mjs`, `node tools/bundle.mjs` (writes `dist/shockline.html`) and `node tools/stamp.js`.
- Guesses to tune: pad and lift strength, low gravity (0.38x), water slow-down (65%), and pickup respawn times (`src/world.js`, `padStep` in `src/game.js`).

## v0.7: ragdolls, safer spawns, smooth ramps
- **Ragdoll deaths.** Bodies go limp where they die and keep their momentum, so a player killed mid-jump falls out of the air. Grenades and Bounce Orb bursts throw bodies, and a killing shot or melee knocks the body away from the killer (Scatter, Rail and melee hit hardest). It's cosmetic: every screen runs its own ragdoll, host and clients alike, so nothing extra goes over the network. Code: `src/ragdoll.js` (a 13-point Verlet skeleton that collides with the map).
- **Safer spawns.** Every spawn point gets a score: the closest enemy's distance counts most, an enemy within 11 m rules a point out, enemies who could see you appear count against it, and nobody spawns on top of anyone, on a point used in the last 5 s, or next to a live grenade. Near-equal points are picked at random. In Team Slayer, if the enemy is camping all of your side's spawns, the rest of the map is used. Tuning: `SPAWN` in `src/game.js`.
- **Smooth ramps.** Ramps used to be 0.2 m stairs for movement, so walking up or down one bounced the camera and the gun. Movement now follows the real slope (`World.query`); shots, sight lines and bot paths still use the stairs.
- **Less flicker.** Team trims, rails, ramps and windows that sit exactly on another surface are nudged forward so they stop flickering through it. Shadows got a normal bias to stop striped acne on slanted faces. Shaders and textures load when the map and match start, instead of the first time each one comes into view (those first looks caused hitches, worst in Chrome on Windows).

## v0.2: weapon and melee feel
Each gun now has its own layered synth sound (crack, sub-bass body, arena reverb tail, mechanical signature), camera kick that springs back, view-model recoil, FOV punch, muzzle flash and tracer style. Signatures: the pistol slide, the carbine burst rattle, the arc spin-up whine and lightning, the scatter pump rack, and the rail thunder beam with recharge whine. Melee has a wind-up, a bash, a freeze-frame on hit and a heavier hit from behind. Feel numbers are in each weapon's `feel` block in `src/config.js`.

## v0.3: design pass in the game
- Every player is now Spaceman Mk2 (models in `src/models.js`). Each bot wears a different helmet and paint. Shields show on the body: the collar, shoulder and chest lights, and three lights on the backpack drain as shields drop, then flash red when they break.
- All guns use the new models, in your hands and on the floor.
- New: **Coil Marksman**, a semi-auto with 3x zoom for long range. One sits on top of each corner crate by the side ramps.
- New: **Bounce Orb**, a power weapon that lobs a plasma ball. It bounces up to 3 times and bursts when an enemy gets close. It replaces one of the two Scatter Cannons.
- Testing shortcut: add `?give=orb,marksman` to the URL to spawn with any two guns (ids: carbine, pistol, arc, marksman, scatter, rail, orb). With `?demo` every bot gets them.
- `concept.html` (run `node server.js`, then open http://localhost:8080/concept.html) shows the models in a turntable viewer.

## Guesses to tune (all in `src/config.js`)
Every number is a first guess: speed, jump, shield and health split, recharge delay, time to kill, weapon stats, melee damage, grenade fuse,
score limit and bot skill. The name "SHOCKLINE" is a placeholder.

## Not in it yet
Final textures and lighting for the maps, real audio (the sounds are synthesized), and cosmetics.

## v0.12: Ion Cleaver and Comet Launcher (two new power weapons)
- **Ion Cleaver** (energy blade). A toy-like ceramic hilt that projects a flat, hooked hard-light cleaver along a chrome spine. Fire or melee slashes. When an enemy is within about 6 m in front of you the crosshair turns red, and a slash then launches you at them (in 3D, so it reaches ledges and jumpers) and kills in one hit, shields or not. Up close a plain slash kills too. The battery holds 10 slashes; walking over another Cleaver recharges it. It can't shoot.
- **Comet Launcher** (rocket launcher). A fat shoulder tube with a flared Googie bell, tail fins and a porthole sight. Rockets fly dead straight (no drop) at 30 m/s with a smoke trail, and burst on anything they touch: a 5 m blast that kills a full-shield player on a direct or near hit. Your own rockets hurt you at 60%, so rocket jumps are possible. 2 in the tube, 4 spare, 2x zoom.
- **Spawns:** power weapon pads now take turns. Each respawn brings the next weapon in the pad's list: the Scatter pad alternates Cleaver and Scatter, the Orb pad alternates Comet and Orb (Relay's Rail pad alternates Rail and Comet; Spindle's Orb pad cycles Comet, Cleaver, Orb). The table is now `PADS` in `src/world.js` (see weapon placement below). Clients follow the host's pads.
- Bots use both: they close in before swinging the Cleaver, aim rockets at your feet, and won't fire a rocket at point-blank range.
- Testing shortcut: `?give=blade,rocket`. Models: `blade`, `rocket` and `rocket_round` in `art/blender/scripts/build_weapons.py` (`build_weapons.py norender` exports without rendering, for machines without a GPU).

## Ion Cleaver swing rework
- **A real slash.** The Cleaver no longer borrows the punch animation. Slashes alternate between a forehand (cocked over the right shoulder, carved down and across to the left) and a backhand (drawn across the body, cut out to the right). Keyframes and easing live in `src/blade.js`.
- **Wind-up, then the cut.** Each slash cocks the blade for 0.075 s, then cuts. Up close the hit lands at the cut, not at the click. When you lunge, the blade stays cocked and trembling while you fly in, and the cut lands on contact.
- **The contact frame.** On a hit the swing snaps to mid-sweep and freezes for a tenth of a second with its smear lit up, the camera whips into the cut, the screen edge flares, and a crescent of hard light flashes across the victim.
- **Hard-light smear.** A ribbon trail follows the edge through the arc. It samples the swing's own curve between frames, so it stays smooth at any frame rate.
- **Other players' swings** whip their upper body round and leave a diagonal crescent in front of them (a lunge shows its crescent at the cut instead).
- **Sound in two halves:** a rising hum as the blade cocks (`bladeWind`), a heavy whoosh on the cut (`bladeStrike`), a tightening whine through a lunge (`bladeCharge`) and a harder crack and drop on a kill. Other players hear both halves as one `blade` sound.

## Weapon placement pass
- The VK-3 Carbine is no longer a map pickup: everyone spawns with it, so its pads now hold something worth the walk.
- Each map has a hand-placed layout in `PADS` (`src/world.js`): `[x, z, contents]`, where contents is a weapon, `health`, `grenade`, or a list of weapons that take turns on that pad. An entry takes over the nearest pad on the plan, and a missing pad shows a `[map]` warning in the console.
- Power weapons sit on the centre line in risky spots (pits, dead-end alleys, the jump-pad star), field weapons in contested ground between bases, and bases keep only grenades or health.
- Relay: Rail and Comet take turns on the tower, a fixed Ion Cleaver in the Dish pit and a Scatter in the Solar pit, the Arc moves out to the courtyards and the decks resupply grenades.
- Spindle gets a second power weapon: an Ion Cleaver in the south ring corridor. The atrium alternates Orb and Comet. Docks resupply grenades.
- Cistern: Rail, Scatter/Cleaver and Orb/Comet stay down in the coolant channel; the middle lane gets the map's first grenades.
- Confetti: Sky and Lemon Steps now hold the Coil Marksman (Pink and Mint keep the Arc); the stages resupply grenades.
- Halcyon Expo and Starlite: the base pads resupply grenades. Coralline: health beside each base grotto.
- A pad that takes turns waits as long as its slowest weapon (60 s for the Scatter/Cleaver pads, up from 45 s). GUESS: tune with play and the QA bots' pickup counts.

## v0.13: Saucer Launcher, Chill Ray and Swarm Pod
- **Saucer Launcher** (field weapon). A ceramic launcher with a clear drum of stacked saucers on top and a flat slot muzzle. It fires little flying-saucer discs that ricochet off walls twice, so you can bank shots round corners. A disc that has bounced can hit you too. (Reworked in v0.14.)
- **Chill Ray** (field weapon). A 1950s bulb-and-fins ray gun with a coolant canister. A short (15 m) icy beam with light damage, but every hit chills: the target slows by up to 55% while you hold it on them and thaws a moment after. Frost creeps in round the edges of a chilled player's screen. Party clients get their chill from the host.
- **Swarm Pod** (power weapon). A boxy 4-tube pod with a radar dish. Hold the crosshair on an enemy and the ring closes in, then turns red with a lock tone (0.7 s). The next volley of four mini-rockets curves after them at a fixed turn rate, so hard strafing or ducking into cover beats it. Without a lock the rockets fly straight. Bots wait for their lock.
- **Pickups:** field pads now take turns too: the Chill Ray alternates with the Arc and the Saucer Launcher with the Marksman, starting with the new gun. The Swarm Pod joins the Rail pads (Relay: the Solar pit with the Scatter; Spindle: the atrium with the Orb and Comet). All three are in the Grab Bag pool. Layouts are `PADS` in `src/world.js`.
- Testing shortcut: `?give=saucer,swarm` or `?give=chill,pistol`. Models are in `art/blender/scripts/build_weapons.py`.

## v0.14: Saucer Launcher rework, faster Mag Pistol
- **Saucer Launcher** now hits like it looks. The discs are spinning blades, so they cut through shields (bleed): **two hits kill** a full-shield player. Before, 40 damage with no bleed wasted the overflow when a shield popped, so it really took four hits, not the three the notes claimed. Discs also fly faster (34 m/s, was 26) with a wider hit, so they're easier to land. A disc that bounces back into you does half damage. It cycles a little slower (0.5 s, was 0.36) to keep the two-hit kill fair.
- **Mag Pistol** fires faster: 0.2 s between shots, was 0.3 (a perfect six-shot kill now takes 1.0 s, was 1.5 s).
- **Click buffer** for every semi-auto gun: a click up to 0.15 s before the gun is ready fires the moment it is, so fast clicking isn't eaten by the cooldown.
- In 2-minute bot matches on Relay with everyone holding the gun, the Saucer Launcher went from 19 shots per kill to 11 (41 kills to 59), and bots fire the pistol about 30% more often.

## v0.15: Funhouse toggles (Big Head, Big Hands, Bobblehead, Confetti Kills)
Silly toggles that stack on top of any mode, map and rule. Tick any mix under **Funhouse** in the menu (solo) or the party lobby (host). The host's picks go to everyone in the party, and the mode name shows them (for example "Free-for-all + Big Head + Confetti Kills").
- **Big Head**: helmets grow to 3x from the neck. The head hit sphere grows with them (about 2.6x), so headshots get a lot easier. Bots aim for the new head.
- **Big Hands**: giant gloves on everyone's body, and a pair of giant mitts in first person (the off hand throws a punch when you melee). Melee reaches 1.5x as far, the lunge starts from 1.3x as far, and a hit shoves 1.8x as hard.
- **Bobblehead**: heads sit on a spring (and grow a little). They wobble with every footstep, tip back when you speed up, nod when you stop and swing out when you turn. On death the head pops off with a boing and bounces round the level. An explosion throws it higher.
- **Confetti Kills**: every death bursts into a cloud of confetti with a popper crack and a party horn. It takes the place of the ragdoll and the special deaths (explode and melt), and the scraps flutter down and land. With Bobblehead on too, the head still pops off out of the confetti.
- **The mess stays (v0.16)**: confetti and popped heads now stay on the map for the whole match, so the floor fills up as the kills pile up. With Big Head on, every death drops the giant head too (Bobblehead or not). Limits, oldest first: 30,000 confetti scraps (about 136 deaths' worth) and 200 heads. Landed confetti is never simulated again and lives in one instanced mesh; a head that has settled is merged with the others into a few shared meshes, so a room full of heads costs a handful of draw calls. Heads are scenery: they don't block shots or movement.
- Only the head hit sphere and melee reach change the game. Everything else is cosmetic and runs on each screen, like the ragdolls.
- Tuning: `FUNHOUSE` in `src/config.js`; the effects live in `src/funhouse.js`. Test link: `?fun=bighead,bighands,bobble,confetti` (any mix). QA mode strings take them with `+`, for example `ffa+bighead+confetti`.
