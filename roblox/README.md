# Shockline on Roblox: test build (Confetti)

A feel test of Shockline on Roblox: the Confetti map (Memphis fun-plex), players in Shockline armor over their own
Roblox avatar, Spaceman Mk2 robots as bots, and Team Slayer, Hill Hop and free-for-all.
Everyone starts with the VK-3 Carbine, the Mag Pistol and two Frags, and fights over five power weapons and four field weapons. Not a port: the browser game in `../src` is untouched.

## What's here
- `assets/confetti_visual.glb` - Confetti's look (17 meshes, about 13,200 triangles, 512 px textures).
- `assets/starlite_visual.glb` - Starlite Motor Court's look (75 pieces in Studio, about 22,600 triangles).
- `assets/gunmetal_visual.glb` - Gunmetal's look (19 meshes, about 8,300 triangles, 512 px textures).
- `assets/halcyon_visual.glb` - Halcyon Expo's look (41 pieces in Studio, about 23,100 triangles, 512 px textures).
- `assets/kosmograd_visual.glb` - Kosmograd's look (54 pieces in Studio, about 9,500 triangles).
- `assets/palmside_visual.glb` - Palmside Galleria's look (42 pieces in Studio, about 9,600 triangles).
- `assets/coralline_visual.glb` - Coralline's look (49 pieces, about 26,400 triangles, 18 textures).
- `assets/lumen_visual.glb` - Lumen Academy's look (67 pieces, about 11,100 triangles, 22 textures).
- `assets/whirligig_visual.glb` - Whirligig Works' look (84 pieces, about 38,400 triangles, 18 textures), with its cogs and cartoon outlines.
- `assets/spindle_visual.glb` - Spindle's look (27 pieces, 12,000 triangles, 16 textures).
- `assets/relay_visual.glb` - Relay's look (33 pieces, about 32,000 triangles, 18 textures).
- `assets/cistern_visual.glb` - Cistern's look (28 pieces, about 6,700 triangles, 16 textures).
- `assets/spaceman_robot.glb` - the Mk2 split into the 15 R15 body parts (plus the Slot helmet).
- `assets/shockline_armor.glb` - the armor players wear over their own avatar, in one import (28 meshes, about 10,800
  triangles on a player).
- `assets/shockline_helmets.glb` - the Dome, Porthole, Mast, Bulwark and Hare helmets, in one import. Without it everyone wears the Slot.
- `assets/shockline_skins.glb` - the raised patterns of the nine gun skins, in one import (34 meshes, 600 to 4,400 triangles a
  skin). Without it skins only change a gun's colours.
- `assets/shockline_guns.glb` - all eleven guns with first-person hands, both grenades, the Comet and the disc, in one import (192
  meshes, about 5,000 to 9,000 triangles a gun).
- `src/shared` - tuning (`Tuning.luau`, copied from `src/config.js`, in studs), map data (`Maps/Confetti.luau`, generated),
  the map builder and the character builder. `Weapons/Guns.luau` turns the imported guns into
  `ReplicatedStorage.ShocklineModels`, using `Weapons/GunRig.luau` (generated: piece positions, muzzle points, colours).
  `Lanes.luau` runs Gunmetal's speed lanes (20 s on, 20 s off) and `Pads.luau` the jump pads, for players and bots.
  `Smoke.luau` times Kosmograd's engine test and says who its smoke hides. `Shutters.luau` swaps Palmside's shop grates, and
  tells bots which shops they can walk through (`client/Grates.luau` draws them).
  `Water.luau` slows whoever wades in Coralline's pit or Cistern's channel. `Orrery.luau` moves Lumen Academy's planets, which you can ride
  (`client/Planets.luau` draws them).
  `Goo.luau` floods Whirligig Works' vat (`client/Factory.luau` draws it).
  `Float.luau` makes everything fall slower in Spindle's atrium.
  `PickupPads.luau` says what waits on each map's pads, `Projectiles.luau` how things fly and bounce, and
  `BladeLock.luau` who the Ion Cleaver goes for.
- `src/server` - the match. `Main.server.luau` only starts things; the work is in the modules beside it: `Config`,
  `Remotes`, `World` (map), `Modes` (which mode is on), `Units` (players, bots, teams), `Match` (score, clock, phases),
  `Host` (a private server's owner picks them), `Friends`, `Newcomers`, `Hill` (Hill Hop's zone), `Vote` (the next map and mode), `Spawns`,
  `Lobby` (the room between matches; `LobbyRooms` has the three it can be), `Roster` (joining, leaving, bots in empty slots, even teams), `Profile` (saved data), `Cosmetics` (skins, helmets and trims), `Bolts` (the currency players earn), `Shop` (selling and delivering), `Career`
  (what a match adds to it), `Progress` (levels and challenges), `Boards` (leaderboards and win streaks), `Crown` and `Rivals` (reasons to play one more), `Seasons` (seasonal hats), `Recap` (what the card after a match says), `Analytics` (counts for the Creator Dashboard), `Events` (how
  modules tell those what happened), `Combat`
  (shields, health, deaths), `Weapons` (ammo, rate, hit checks, melee, throwing), `Projectiles` (what flies, and
  blasts), `Guard`, `Rewind` and `Suspicion` (cheat checks), `Cleaver` (the Ion Cleaver), `Pickups` (guns, grenades and health on pads, dropped guns) and `Bots`.
- `src/client` - the player's side. `Main.client.luau` starts it: `Input` (keys, mouse, controller), `Touch`
  (on-screen buttons), `Aim` (aim help for sticks and thumbs, the red crosshair), `Weapons` (firing, reload,
  swap, zoom, grenades), `Movement` (crouch, jump pads, blasts, lunges), `ViewModel` (the gun in your hands), `GunAnim`
  (its reload, melee, throw and slash moves), `HeldGuns` (guns in everyone else's hands), `Projectiles` (what is in the
  air), `Pickups` (what lies on the pads, and swapping), `Effects` (drawn blasts: fire for Comets and Frags, cyan for Orbs and Pulses), `Impacts` (hits: sparks, flashes and flinches), `Rumble` (controller vibration), `Ragdolls`
  (deaths), `Quality` (fewer effects on slow devices), `Frames` (measures the frame rate), `Tracers`, `TeamMarks` (team outlines and
  teammates' names), `Crown`, `Hill` (drawing the zone), `Vote` (the lobby's cards), `Menus` (the menu buttons and the panel they open), `Social` (friends menu), `Progress` (your level and challenges, and messages), `Recap` (the card after a match), `Icons` (their little pictures), `Boards` (the lobby's leaderboards), `LobbyLife` (its TVs and lava lamps), `Locker` (skins, helmets, trims, emotes, kill effects), `Patterns` (skins on guns), `Emotes`, `KillFx` (kill effects), `Shop`, `Preview` (pictures of items for those two), `Device` (tells the server what you play on), `Settings`, `SettingsMenu` and `TouchEditor` (moving the on-screen buttons),
  `Onboarding` (tips), `Range` (practice targets), `Audio` (everything you hear; `Sounds`, `Recordings`, `Bank` and `MapSounds` are its
  data and `SoundIds` the uploaded files), `Hud`, `Scoreboard` and
  `Round` (match, final scores or lobby).
- `default.project.json` - a [Rojo](https://rojo.space) project. `rojo build -o Shockline_Confetti.rbxlx` makes the place file.

## Set up in Studio
1. Open `Shockline_Confetti.rbxlx` in Roblox Studio (built from `src/` with `rojo build`; rebuild it after script changes).
2. File > Import 3D, one file at a time, keeping the default options and inserting each into Workspace:
   `assets/confetti_visual.glb`, `assets/spaceman_robot.glb`, `assets/shockline_guns.glb`, `assets/shockline_armor.glb`,
   `assets/shockline_helmets.glb`, `assets/shockline_skins.glb`.
   For the other maps, also `assets/gunmetal_visual.glb`, `assets/starlite_visual.glb`, `assets/halcyon_visual.glb`, `assets/kosmograd_visual.glb`, `assets/coralline_visual.glb`, `assets/lumen_visual.glb`, `assets/relay_visual.glb`, `assets/cistern_visual.glb`, `assets/whirligig_visual.glb` and `assets/spindle_visual.glb`. The scripts find them by name,
   scale them and line them up; nothing needs placing.
3. Press Play. For a multiplayer check, use Test > Clients and Servers with 2 or more players.

Without the imports the game still runs: you see the blue collision boxes instead of the map, and players keep their
own avatars and hold plain block guns.

### Playing another map
Import that map's `assets/<map>_visual.glb` the same way (other maps' looks can stay; the builder puts them away). Players
can then vote for it between matches. To start on it, set the `Map` attribute (text) on
`ServerScriptService.Shockline.Main` to its name, such as `starlite`. The default is `confetti`.

## Rules carried over
- Units: 1 stud = 0.28 m. Gravity 15 m/s², walk 6 m/s, jump apex about 1.9 m, 78 degree field of view.
- 70 shield (recharges 4.5 s after a hit) plus 45 health (health packs only). Unshielded headshots x3.3.
- Melee breaks a full shield and leaves 43 of 45 health; from behind it kills outright. It lunges at a foe up to 4.2 m away
  who is near the crosshair (`Tuning.meleeLunge`). Recoil moves only the gun model, never your aim.
- Invisible collision is built from the same slabs the browser game uses: blue blocks shots and bodies, red (railings
  and the outer fence) blocks bodies only. `require(game.ReplicatedStorage.Shockline.MapBuilder).showCollision(true)`
  in the command bar shows them.

## Power weapons and grenades
Numbers are in `Tuning.luau` (`Weapons`, `Projectiles`, `Grenades`), copied from `src/config.js` and `src/game.js`.
- **On the pads**: Rail, Scatter, Comet, Orb and Cleaver in the middle, two to a pad, taking turns, and the four
  field weapons on the side pads the same way. An empty pad shows a ghost of the
  next gun and counts down to it (45 s for the Scatter, 60 s for the rest, and a shared pad takes the longer).
  `PickupPads.luau` has the layouts. The field weapons are back after 30 s (Chill Ray, Arc) or 40 s (Saucer, Marksman).
- **Arc Repeater**: close range. Fires faster the longer you hold it (`Weapons/Spin.luau`), 60% harder on shields, softer
  on health.
- **Coil Marksman**: long range. One shot a click, 3x zoom, for headshots once a shield is down.
- **Saucer Launcher**: discs fly flat and bounce off two walls. Two hits kill. After a bounce your own disc can hit you,
  for half.
- **Chill Ray**: a 15 m beam that slows whoever it is on, by up to 55%. Frost creeps in from the edges of their screen.
- **Picking up**: hold E, or X on a controller, to swap the gun in your hand. Walking over a gun you already have takes
  its ammo. A gun you swap away or die with stays on the floor for 30 s.
- **Grenades**: G or L2 throws, H or L1 changes kind. You start with 2 Frags. Grenade pads alternate Frag and Pulse.
- **Pulse**: the browser game only has its model, so its rules are new here: it empties shields and never touches health.
- **Ion Cleaver**: the crosshair turns red when a foe is in reach. Fire or melee then lunges at them, and a hit kills.
- **Who decides**: your own shots and throws show at once. The server flies the real projectile and decides every hit, and
  each client flies its own copy of the same path.

In Studio, check:
- Hold positions, reloads and the Cleaver's swing, for you and for bots. Shots and throws leave the barrel or the hand.
- A Comet at your feet while jumping lifts you, and costs shields and some health.
- A lunge stops at the victim, and doesn't snap back with a real connection (Test > Clients and Servers, with lag).
- Grenades come to rest on floors and ramps, and yours doesn't jump when the server takes over.
- Arc, Marksman, Saucer and Chill Ray need `shockline_guns.glb` imported again. Each sits right in the hand, its reload
  reads (battery, magazine, drum, canister), and its shot leaves the barrel: lightning, an orange line, a disc, a beam.
- The Arc's fire rate climbs over 1.5 s with no gaps or lost ammo on a laggy connection.
- Being frozen feels slow but not stuck, and the frost never covers the crosshair.
- Discs bounce where you expect, and bots with a Saucer aren't too deadly.
- The swap prompt, countdowns and the Rail's scope read well on a phone-sized screen.

## Hits and deaths
All of this is drawn by each client; the server only says what happened (`Remotes.HitFx` and `Remotes.Death`).
- **Hits**: a shield hit is cyan (sparks, the whole body lights up, white hit marker), a breaking shield is a big cyan burst and marker,
  and a body hit is a red flash with orange sparks and a yellow marker. The body flinches. Kills turn the marker red. Your own hits show at once.
- **Being hit**: the whole screen tints cyan while the shield takes it, and red when it doesn't.
- **Vibration** (`client/Rumble.luau`): on a controller, for your shots (`rumble` in `Tuning.Weapons`), shields you break, kills, melee,
  what hits you, and blasts nearby. A small one never cuts a big one short.
- **Deaths**: the body goes limp in the pose it died in, falls away from the killer, and stays 7 seconds. The camera follows
  yours until you respawn. Power weapons sometimes burst the body into armor plates, sparks and confetti,
  and the Ion Cleaver melts it (`Tuning.Deaths`).
- **Content rating**: unlike in the browser, no limb or head ever comes off a body, and nothing sprays red. Roblox counts
  those as gore and blood, and the rating answers say there is none. Keep it so in new effects.
- New damage goes through `Combat.damage`, which sends the effects. Pass `at` (where it landed) and, for blasts, `from`.
- Slow devices get fewer sparks and bodies: `Quality.luau` watches the frame rate. See "Phones".

In Studio, check:
- The lunge carries you to someone about 4 m away, on the flat and on ramps, and stops in front of them.
- Flashes fill the body, not the unseen hitboxes, both in team modes and in free-for-all.
- A burst body leaves only plates, orange sparks and confetti, and it reads as a big hit.
- Ragdolls topple without jerking or stretching, on robots and on avatars, and lie on the floor instead of sinking in.
- Nobody trips over a body, and you get first person back when you respawn.

## Sound
- Most sounds come from the bank, one long file played by region: `python3 tools/audio/build_roblox_bank.py [folder]` mixes it
  from the CC0 recordings in `art/audio/roblox2/src` and writes `client/Bank.luau`. After a change, upload `bank.ogg` and
  `amb_confetti2.ogg` and put their ids in `SoundIds.luau` as `bank` and `amb_confetti2`. The two must match: a new bank with an old
  `Bank.luau` plays the wrong stretches. Most sounds have three takes (`TAKES` in the script), picked at random, never the same twice running. With no `bank` id, the game falls back to the recordings below.
- The rest is the browser game's sound: the same files, at the same moments and volumes. `node tools/audio/record_roblox_sfx.mjs <folder>`
  (needs playwright and ffmpeg) plays every sound through the browser game's own mixer (`src/audio.js`), with Confetti's
  echo and the compressor in it, and records what comes out. It writes `art/audio/roblox/`, `Recordings.luau` (how loud each
  is) and the set to upload, 91 files. Run it again when the browser game's sounds change, and upload what changed.
- `Audio.luau` plays them: `Audio.own` for you, `Audio.at` for a place in the world, fading with distance as in the browser game
  but also coming from that direction. The guns have a second recording from far off. `Sounds.luau` says what a burst or a
  bounce sounds like. Every map has Confetti's echo for now; each has its own ambience loop.
- Roblox plays only uploaded files. Import them with Studio's Asset Manager while signed in as the game's owner, then put
  each asset id in `SoundIds.luau`. A file without an id is silent. A new gun needs its volume in `OWN` in the recorder.
- The lobby's rooms have a song each (`music_` and the room's name in `SoundIds.luau`), by numimg, from Roblox's licensed music. They are used
  by id, so they cost no upload. Roblox can take a licensed song away at any time: the log (F9) then says it has not loaded, the lobby
  plays the map's ambience instead, and another id goes in its place. Each song goes on where it left off at your last visit.
- Our uploads are private to the account that uploads them, so a copy of the game on another account needs its own uploads.
- Licenses: the recordings are CC0 and the rest is ours (`art/audio/CREDITS.md`), so all of it may be uploaded.

## Cheat checks
Each player's own machine moves their character and says what their shots hit, so the server checks both. The numbers are
in `Tuning.FairPlay`.
- **Movement** (`server/Guard.luau`): walking too fast, teleporting, flying, jumping too high, going through walls, and
  ignoring the Chill Ray's slowing. The player goes back to where they last stood, and for a second can't hit anyone or
  pick anything up.
- **Shots** (`server/Weapons.luau`, `server/Rewind.luau`): faster than the gun, from somewhere the player isn't, off the
  line of the shot, or not on the victim's body at any time in the last second. These don't count. Hitting people while
  the body faces elsewhere, and hardly ever missing at a distance, are only logged.
- **Messages**: a client that sends far more than a game needs is ignored.
- **The log** (`server/Suspicion.luau`): each failed check adds to a player's score, which fades with time, since bad
  connections fail some too. At 10 and at 30 the server log gets a line that starts with `[Fair play]`, with the player's
  name, id, ping and what they did. In a published game it is also the custom event `FairPlay` in Roblox's analytics.
- **Settings** on `ServerScriptService.Shockline.Main`: `CheatChecks` is `on`, `log` (movement is logged but nobody is
  sent back) or `off`. `CheatKicks` set to true disconnects players who reach 30. It is off until real matches show how often honest
  players get near that.

When you add something:
- Anything that moves players fast must tell `Guard` (`Guard.push`, `Guard.lunge`), or they get sent back.
- Connect remotes that clients fire with `Suspicion.listen`, and check hits with `checkHit`.

Tried in Studio on 2027-01-01, one player with no lag: firing 23 times a second gave no more shots than holding the trigger and was
logged; shots reported off their line did no damage; a full magazine and 24 aimed shots, a third of them missing, gave no strikes.

What the server can't see: aim help that turns the view itself and still misses now and then, no spread, and seeing
through walls.

In Studio, with 2 or more players (Test > Clients and Servers), check that nobody is sent back while riding pads, being
blown up, lunging, standing on someone's head or walking Gunmetal's lanes, also with network lag simulated
(Studio Settings > Network > Incoming Replication Lag). Then raise your own `WalkSpeed` on a client and expect to be sent back.

## The first minutes
Aim: shooting within 15 seconds of joining, and learning by playing. A player is new until they have finished
a match (the `Newcomer` attribute, from their saved data; `server/Newcomers.luau`). If their data can't be read, they count as new.
- **First life**: a new player lands at the spawn nearest a fight, facing it.
- **Easier bots**: for 90 seconds or 5 kills, bots react slower to them, aim worse, and throw no grenades. Players are never
  slowed down and damage is untouched.
- **Joining between matches**: targets to shoot in the lobby room instead of waiting (`client/Range.luau`). Only that player
  sees them, and the server hears nothing of it.
- **Tips** (`client/Onboarding.luau`): shooting, shields, melee, health, power weapons and grenades, one at a time, each when it
  is useful. A tip is ticked off when you do it, and never shows if you did it first. An arrow marks the pad it is about.

In Studio, check:
- Time from pressing Play to the first shot, on a phone too.
- Tips don't cover the ammo, the swap prompt or the touch buttons, and the arrow sits over the right pad.
- The practice targets (join during the lobby) can be hit, and the gun shows in first person.

## Friends and private servers
- **Friends panel** (`client/Social.luau`): P, down on the D-pad, or the Friends button. It opens by itself in the lobby for mouse
  players. Invite friends (Roblox's own prompt), or join one who is playing in another server.
- **One team**: party members, people who invited or followed each other, and Roblox friends land on the same side while it has
  room (4). Friends who end up apart are brought together at the next match, and sides are evened out by moving whole groups,
  so four friends can face four bots. `server/Friends.luau` knows who belongs together; `Roster.luau` picks the sides.
- **Private servers** (`server/Host.luau`): the owner gets map and mode buttons in the same panel, and can start the next match at
  once. The pick holds until they change it, clear it or leave; without one, everyone votes. Guests see whose pick it is.
- To try the owner's settings in Studio, set the `Private` attribute (true) on `ServerScriptService.Shockline.Main`.
- Nothing here sells or prices anything. Private servers have to be switched on in the Creator Hub, after the game is public.

In Studio, check (inviting and joining other servers only work in the published game):
- The mouse comes free when the panel opens in a fight, and shooting stops until it closes.
- A controller can reach every button, and B closes the panel.
- With Test > Party Simulator, a party lands on one team.

## Match flow
A server goes round three phases without anyone rejoining: **Playing** (first to the score limit, or 10 minutes),
**Results** (8 s, everyone holds still, final scores), **Lobby** (15 s, a room in third person, with a vote), then the
next match.
- Joining mid-match drops you straight in. Joining between matches puts you in the lobby.
- Bots fill a team match up to 4v4 and a free-for-all up to 6 fighters. A player who joins takes a bot's place; when one leaves, a bot comes back.
- In team modes bots even out the sides, and players switch sides only between matches, if the teams are two apart or friends are split.
- The scoreboard lists bots too, so it replaces Roblox's player list: hold Tab (View on a controller) or tap the score.
- Settings are attributes on `ServerScriptService.Shockline.Main`: `Mode` and `Map` (what the first match plays; at random if not set), `Party`, `Vote`
  (false to keep playing that), `Slots`, `Bots` (the most bots; 0 for none), `BotDifficulty`, `ResultsTime` and
  `LobbyTime`, `Lobby` (which room). `Config.luau` explains them.
- Set the place's maximum players to 8 (Game Settings > Places), so nobody joins a full 4v4.

## The lobby's rooms
Three rooms take turns, a different one every hour, the same on every server: Rec Room, Orbit Lounge and Cosmic Arcade.
- `server/LobbyRooms` has one file each and `Kit.luau`, the parts and furniture they share. Everything is a plain part: nothing to import.
- `server/Lobby.luau` picks the room. It changes as a match ends, never while someone is in it.
- To look at one in Studio, set the attribute `Lobby` on `ServerScriptService.Shockline.Main` to `rec`, `orbit` or `arcade`.
- Walk into a couch to sit down, jump to get up.
- `lune run tools/roblox/test_lobby.luau` checks that players don't arrive inside furniture, that nothing hides the practice targets, and the turns.

In Studio, check in each room:
- The light: bright enough to see your armor on every map (the room gets the map's sky and light), and no lamp too hot on the ceiling.
- The scores and both leaderboards can be read from where you arrive.
- Sitting and getting up, with armor on, and that the next match starts normally for someone who is sitting.
- The camera behind you when you arrive, and the frame rate on a phone.

## Saved data
Each player has one record in the data store `Players`, under `player_<user id>`: matches, wins, kills and deaths, levels
(`xp`), Bolts (`currency`), owned items, what is equipped, and the shop's receipts. `src/server/Profile.luau` explains the rules at the top.
- Read or change it with `Profile.get(player)`. It is nil until the data has loaded, so don't sell or grant anything then.
  To confirm a purchase, change the data and wait for `Profile.save(player)` to return true.
- To add a field, give it a starting value in `START`. Older saves get it when they load.
- Players get the attributes `NewPlayer` (never finished a match before this visit) and `MatchesPlayed` once loaded.
- To save while testing in Studio, publish the place and turn on Studio's access to API services in its security settings.
  Studio uses its own store, `PlayersStudio`, so tests can't touch real players. Without access you play with a blank record.
- `lune run tools/roblox/test_profile.luau` tests it against a pretend data store: quick rejoins, crashes, outages, shutdowns.

## Levels and challenges
Playing earns XP, and levels unlock two helmets and four trims in the locker. Nothing earned changes a fight.
- `src/shared/Levels.luau` has every number: XP for a kill (5), finishing a match (100), winning (50 more), a daily challenge (100)
  and a weekly one (400); what each level needs; the reward levels; and the lists of challenges.
- Three daily and three weekly challenges, the same for everyone. They change at midnight UTC, the weekly ones on Mondays.
- Bots count as opponents. Finishing only pays players who dealt damage or held the hill, so waiting around earns nothing.
- `server/Progress.luau` counts and saves (`xp` and `challenges` in the saved data). What you earn before your data loads is
  added once it does. Players see it under Level (J, or the menus on a controller).
- To add a challenge, add a line to `DAILY` or `WEEKLY`. Never rename an id: it is in players' data.

In Studio, check:
- The Level menu opens, counts move during a match, and messages don't cover anything important, on a phone too.
- Reaching level 3 puts the Gold trim in the locker. XP and challenges survive leaving and rejoining.

## Rewards, codes and badges
The second page of the Level menu (J). The menu's button says "Reward!" while the daily one waits. Numbers are in
`src/shared/Rewards.luau`; the server hands everything out (`server/Rewards.luau`, `Codes.luau`, `Badges.luau`).
- **Daily reward**: 10, 10, 10, 15, 15, 15, then 40 Bolts, and round again. Missing a day doesn't set anyone back. Days change at
  midnight UTC.
- **Playtime**: 5, 10 and 15 Bolts at 10, 25 and 45 minutes of fighting in a day. Paid by itself. Standing about doesn't count.
- **Codes** are on the experience's Configs page, not in this repository, so nobody can read them before they are announced. Add a
  text config `Codes`, such as `LAUNCH=100, MINTY=carbine_mint, SPRING=150 until 2027-03-01`: Bolts (1 to 1000) or an item, and
  perhaps the last day (UTC). Live servers pick up changes within a minute or so. Items sold for Robux are refused. Someone who has the
  item gets its price in Bolts. A used code is saved by name, so don't use a name twice.
- **Community reward**: the Crew trim, for members of the Roblox community. Hidden until `Rewards.GROUP` has its id.
- **Badges**: five, listed in `Rewards.BADGES`. Create each in the Creator Hub (five a day are free) with the name and text there,
  and put its id in the list. Players who have earned one already get it on their next visit.
- Bolts from here are left out of the card after a match (`Bolts.gift`).
- `lune run tools/roblox/test_rewards.luau` tests all of it.

In Studio, set `Codes` (text, as above) on `ServerScriptService.Shockline.Main`, and check:
- Typing a code works with a keyboard, on a phone (its keyboard mustn't cover the box) and with a controller.
- Claiming the daily reward adds the Bolts, and it is still claimed after rejoining.

## Shop
The approved plan's launch shop: 16 offers for Robux and 12 for Bolts. No crates, keys or anything random, and nothing that changes a fight.
**An offer is on sale for Robux once its product id is in `Shop.PRODUCTS`**; without one it says "Coming soon". All 16 have one. The
seasonal hats don't yet: their prices need the owner's OK first.
- **What is sold**: `src/shared/Shop.luau` has prices, sets, the starter pack and the daily stock. An offer appears once all its
  items are in `Cosmetics.luau`, and never if one of them is free.
- **Today**: three skins (one of each rarity, for three different guns) and two Bolts items. They change at midnight UTC with
  the daily challenges, and the menu counts down to it. Sets, helmets and the starter pack are always there.
- **Bolts** are earned only by playing: 15 for a match you took part in, 10 more for a win, 10 a daily and 50 a weekly challenge
  (`Levels.BOLTS`). Rewards and codes give a few more. To give some out, `Bolts.earn(player, n, why)` on the server.
- **Delivery**: a Robux purchase is confirmed to Roblox only once the item and the receipt's id are saved in the player's data. If they leave or
  the server crashes first, Roblox asks again on their next visit and they get it then. `src/server/Shop.luau` explains it.
- **Never paying twice**: a set isn't sold to someone who has any of it, nor a skin to someone with its set, nor anything while a
  purchase of it is on its way. If Roblox takes money for something they have anyway, they get 2 Bolts for each Robux.
- **Test in Studio**: set `ShopTest` (true) on `ServerScriptService.Shockline.Main` to buy Robux offers for nothing. It runs the real
  delivery code, and is ignored outside Studio. Leave `UnlockAll` off, or you own everything already.
- `lune run tools/roblox/test_shop.luau` tests it: disconnects, crashes, failed saves, double purchases.

The products belong to the game on the owner's own account, and may not move with it if it goes to a community. To put another offer
on sale (only with the owner's OK on its price):
1. In the Creator Hub, under Monetization, make one developer product for each Robux offer, at the price in `Shop.luau`.
   Leave them unlisted: listed ones are also sold outside the game, where we can't stop someone buying what they have.
2. Put each id in `Shop.PRODUCTS`, by offer id, such as `helmet_mast = 123456789`. Publish.
3. Buy one thing in the published game, leave straight after paying, and check that it is there when you return.

In Studio, check:
- The countdown runs, prices show with Roblox's Robux sign, and each picture shows the right gun, helmet or trim.
- With `ShopTest` on, buy a skin and a set, stop, and play again: both are still yours, and the shop won't sell them again.
- Everything fits and can be tapped on a phone, with the menu buttons three to a line.

## Leaderboards and win streaks
The lobby's side walls show most wins and most kills: this week (from Monday, midnight UTC) and of all time. Your own number is
under each. The same lists are in the Leaders menu (K), which is how to read them on a phone. The scoreboard shows every player's win streak and wins of all time next to this match's kills and deaths.
- **What counts**: public matches you took part in, bots included. Private servers don't count, and neither does a match in which
  someone's cheat score reached `Tuning.FairPlay.kickAt`.
- **Win streak**: a win adds one, a draw changes nothing, a loss ends it. Leaving while behind is a loss. Losing a match you
  joined more than a minute in is not, and neither is a server shutting down.
- `server/Boards.luau` keeps the numbers in the saved data (`stats.boardWins`, `stats.boardKills`, `week`, `streak`) and copies them to
  ordered data stores: `Board_allWins`, `Board_allKills`, and `Board_weekWins_<week>` and `Board_weekKills_<week>`, new each week.
  The key is the user id. In Studio their names end in `Studio`, so tests stay off the real boards.
- To take someone off a board, or to erase a player's data on request, change or delete their `player_<user id>` record while
  they are offline, and delete their key in those stores. Otherwise the next match writes it again.
- `lune run tools/roblox/test_boards.luau` tests it on pretend servers.

In Studio, check (needs access to API services):
- Both walls can be read from the middle of the lobby on a computer, the Leaders menu on a phone, and the names fit.
- After a match your wins and kills are on the walls and the streak on the scoreboard, and they survive Stop and Play.

## The card after a match
One card shows what a match gave, in about ten seconds, and nothing has to be clicked away.
- **XP and Bolts** at the top: the XP bar fills, with a level up if there was one, and Bolts fly into the count.
- **One line below** slides through what happened: "So close!" for a match lost by three kills or fewer, a win streak, the crown,
  rivals and challenges, then new items with their picture. Last comes the nearest reward and how far this match moved it, in gold.
- `server/Recap.luau` gathers it: other modules say `Events.tell("note", player, icon, text, bolts)`. It is always the true
  count: never round up how close someone was. `client/Recap.luau` draws it and has the timings.
- On a computer it stands under the scores, then at the top of the lobby. On a phone it waits for the lobby, and steps aside for menus.
- During a match a kill shows a small "+5 XP" by the crosshair, and messages have a picture and count their Bolts (`Progress.say`).
- `lune run tools/roblox/test_recap.luau` tests the server's side.

In Studio, check:
- The card covers neither the scores nor the vote, on a phone too, and the next match closes it.
- The pictures (emoji) and the item previews show, and the XP and Bolts end at what the menus say.

## The crown and rivals
Reasons to play one more match. Both are only for show: they change nothing in a fight.
- **The crown** (`server/Crown.luau`, drawn by `client/Crown.luau`): with nobody wearing it, the next kill takes it. Kill its
  wearer and it is yours. It stays on into the next match; falling to your death or leaving drops it. Wearing it at the
  final whistle, with a kill in that match, gives 10 Bolts and 50 XP. Bots can take it, and get nothing.
- **Rivals** (`server/Rivals.luau`): after a match, whoever killed you at least twice, and as often as you them, becomes your rival,
  players before bots. Kill them more often than they kill you in a later match for 10 Bolts and 50 XP, or half for a bot.
  Until then they stay your rival, as long as you are both on the server. The scoreboard says who it is.
- Ten crowns kept unlock the Regent helmet, ten rivals beaten the Grudge pistol skin. The counts are saved as `stats.crowns` and
  `stats.rivals`. All the numbers are in `Tuning.Crown` and `Tuning.Rivals`.
- `lune run tools/roblox/test_crown.luau` tests both.

In Studio, check:
- The crown sits clear of the tallest helmets (Mast, Hare) and teammates' names, moves with the head, and is gone from a body that falls.
- You don't see your own in first person, and do in the lobby.

## Seasonal hats
Hats that come back every year on the same days. Only for show: a hat stands on any helmet and never changes the hitbox.
- **Seasons and numbers**: `shared/Seasons.luau`. So far Spring, March 20 to April 20 (UTC): Propeller cap, Flower crown, Rain hat.
- **Getting one** (`server/Seasons.luau`): 10 finished matches in the season earn its first hat. Any finished match has a 1 in 15
  chance of turning up one of the others, at most one a season, and by the 30th match it is certain. Never one you have.
- **The shop** has a Hats page while there is something on it: the two that can be found (249 Robux), in their season only.
  Nothing random is sold. Like the rest of the shop, none of it is on sale until its products exist, and they don't yet.
- **When it shows**: in its season, or all year for whoever has its `year_` item. That comes with a hat that is bought, or for
  99 Robux with one that was earned or found. The crown takes a hat's place while you wear it.
- **Shapes**: `shared/Characters/Hats.luau`, built from plain parts, so there is nothing to import. To add a season, add its hats
  there and to `shared/Cosmetics.luau`, and a line to `Seasons.list`.
- **Test in Studio**: set `Season` to `spring` (text) on `ServerScriptService.Shockline.Main`, with `UnlockAll` to wear them all.
- `lune run tools/roblox/test_hats.luau` tests the days and the handing out; `test_armor.py` puts every hat on every helmet, and
  `preview_armor.py <folder> hats` draws them.

In Studio, check:
- Each hat sits right on every helmet, moves with the head, and falls with the body.
- The Hat tab in the locker and the Hats page in the shop show their pictures, also on a phone.
- With `Season` off, a hat is gone from your head and the locker says when it is back.
- Wearing the crown hides your hat, and losing it brings the hat back.

## Phones
The goal: 4v4 on every map at 30 frames a second or better on a mid-range phone.
- `client/Quality.luau` watches the frame rate and gives a level: 1 (everything), 0.5 or 0.25. Phones and tablets start at
  0.5. New effects should multiply their counts by `Quality.level()`.
- Below 1, guns on pads more than 30 m away stop turning, and bodies behind you aren't posed. At 0.25 the bloom goes too.
- Measured 2027-01-01 on a simulated phone, without fighters: each map takes 40 to 100 draw calls from a usual spot and up to 150 from
  the worst, and the lobbies under 60. `roblox/src` has no gradients on things that move: each one is a draw call of its own (Whirligig
  Works' goo took 265), while plain frames are drawn together.
- The maps are light (7,000 to 38,000 triangles). Fighters are the heavy part: 39 pieces of armor each, 52 on a robot. Only the helmet and
  backpack shells throw shadows, since the body under the rest throws its own. Robots (bots) throw 16 of 52. Keep `CastShadow` off on small or moving parts.
- Team outlines draw every fighter again (32 draw calls and 61,000 triangles with seven in view), so they go at 0.25, all but the hit flash.
- Glowing pieces that fade are drawn one by one: melting bodies did, at some 50 draw calls each. Fallen bodies, which don't glow, fade for free.
- `client/Frames.luau` measures each match on the player's device; see `FrameRateLow` under Analytics.

## Analytics
`server/Analytics.luau` sends counts to Roblox's own Creator Dashboard. No names or ids, and nothing to a third party.

| Question | Where to look |
|---|---|
| Where do new players quit? | Funnel `Onboarding`, by device: joined, landed on a map, fired, hit someone, finished a match, started another |
| How far did those who left get, and after how long? | Event `Left`: seconds played, by device, new or returning, and last step |
| Do matches get finished? | Funnel `Match`, by device, mode and map (not private servers) |
| Do people play one more? | Event `AnotherMatch` against `FinishedMatch`: matches started right after finishing one |
| Do the crown and rivals work? | Events `CrownKept` and `RivalBeaten` (a player or a bot) |
| Which guns are used, and do they hit? | Events `WeaponShots`, `WeaponHits`, `WeaponKills`, by device, gun and mode |
| Does it run well on phones? | Events `FrameRate` (average) and `FrameRateLow` (95% of the match was faster), once a match, by device, map and mode |
| Do levels and challenges work? | Events `LevelReached` and `ChallengeDone` |
| Who visits the shop, and what do they look at and buy? | Funnel `Shop` (opened, looked, asked to buy, bought) and event `ShopItem` |
| Are rewards and codes used? | Event `RewardClaimed`: daily (which day), playtime, code (which one) or group |
| Do Bolts come in as fast as they go out? | The Economy page: matches, challenges, rewards and codes in, items out |

- Roblox only takes events from a published game's servers, not from Studio. To read them in Studio's Output instead, set
  `AnalyticsLog` (true) on `ServerScriptService.Shockline.Main`.
- Roblox allows 120 events a minute and 20 more per player. Gun counts are added up and sent once a match to stay well under.
- `lune run tools/roblox/test_progress.luau` tests levels, challenges and analytics.

## Controls
Walking, jumping and looking are Roblox's own. The rest is one list in `client/Input.luau`, built on
Roblox's Input Action System.

| | Keyboard and mouse | Controller | Phone or tablet |
|---|---|---|---|
| Fire | Left mouse | RT | Fire button (slide the same thumb to aim) |
| Zoom | Right mouse, held | LT, held, or click right stick | Zoom button, if the gun zooms |
| Reload | R | X | Tap the ammo, or the Reload button from half empty |
| Swap guns | Q, 1, 2 or wheel | Y | Swap button |
| Take a gun | Hold E | Hold X | Hold the prompt |
| Melee | F | B | Melee button |
| Throw, change grenade | G, H | LB, left on the D-pad | Throw button while you have any, and a small one while you have both kinds |
| Crouch | Hold C or Shift | Click left stick | Crouch button |
| Friends | P | D-pad down (LB and RB change menu) | Menu button, then Friends |
| Settings | M | D-pad down (LB and RB change menu) | Menu button, then Settings |
| Shop | B | D-pad down, then LB and RB | Shop button in the lobby, or Menu button, then Shop |
| Level and challenges | J | D-pad down, then LB and RB | Menu button, then Level |
| Emotes (lobby, and after a match) | T | Y | Emotes button |
| Leaderboards | K | D-pad down, then LB and RB | Menu button, then Leaders |
| Scoreboard | Hold Tab | Hold View | Tap the score |

- The buttons sit in an arc around Roblox's jump button, clear of the notch, and show only while touch is in use, unless the player moves them (Settings).
- Phones keep the screen clear: buttons have pictures instead of words, are hidden while they would do nothing, and never move by
  themselves. In a match the menus are behind one button; the lobby adds Shop and Locker (`quick` in `Menus.add`). A dot on it means
  a reward is waiting. Think twice before adding anything that is always on screen.
- On touch the vote folds up to your pick; tap it to see all three again.
- Sticks and thumbs get the browser game's aim help (`Tuning.Assist`): the view turns slower on an enemy and while zoomed,
  and a shot within about 2 degrees of an enemy goes to them. A mouse gets none.
- The crosshair is red while a shot would hit an enemy, on every device. Teammates don't turn it red.

## Menus and settings
- **Menus** (`client/Menus.luau`): buttons at the left edge (one button on touch) and one panel. A menu adds itself with `Menus.add` and draws its rows;
  freeing the mouse, stopping fire, fitting phones and controller use are done for it. Input picks its key up by itself.
- **Settings** (M, D-pad down, or the Settings button): look speed for what you are playing with, speed when zoomed, field of
  view (60 to 105 degrees up and down), volume and the lobby's music, and with a controller its vibration. Look speeds multiply the player's own Roblox sensitivity.
- **Move buttons** (touch): drag a button, tap it to change its size. Places are kept in jump button widths from Roblox's
  jump button, so they suit another device too. Buttons can't cover Roblox's thumbstick area or the menu buttons, and the
  thumbstick and jump button themselves stay where Roblox puts them.
- **Saving**: changes count at once, and go to the server a second after the last one, into `settings` in the saved data. Only
  what differs from normal is kept. `shared/Settings.luau` has the limits; the server applies them to what it is sent.
- **Top bar**: everything but the crosshair, scope and screen tints uses `CoreUISafeInsets`, so nothing is under Roblox's
  buttons or a notch. New screens should too.

In Studio, check:
- The match bars, score and menu buttons sit clear of the top bar and each other, on a phone too.
- Turning feels even at look speeds of 0.2 and 3, for mouse, stick and thumb, and the view still stops straight up and down.
- On a phone: drag Fire, press Done, and Fire works in its new place. No button fires while you move it.
- Volume at 0 is silent, once the sounds are uploaded. Lobby music at 0 stops only the music.
- Settings survive leaving and rejoining (needs access to API services).

## Modes and voting
Rules are in `Tuning.Modes` and `Tuning.Hill`. A server's first match is any imported map and any mode but the party ones, drawn at random. Set `Mode` and `Map` on the Main script to choose them; `lune run tools/roblox/test_first_match.luau` checks the draw, and `test_vote.luau` beside it the vote's maps.
- **Team Slayer** (`slayer`): Ember vs Tide, 4v4, first team to 50 kills.
- **Hill Hop** (`hill`): Ember vs Tide, 4v4. Stand in the zone with no enemies inside to score a point a second, first to
  100. The zone hops every 60 seconds to another pickup spot at least 14 m away. The first is always the one nearest the
  middle. Spots with floor under less than half the zone are skipped, so new maps need no setup.
- **Free-for-all** (`ffa`): first to 15 kills.
- **Free-for-all Hill Hop** (`hillffa`): six players, each for themselves. Hold the hill with nobody else in it, first to 60
  seconds. The zone is green while it is yours, red while it is someone else's.
- **Voting**: three cards in the lobby, each a different map and mode, never the match just played. Maps come up like a
  shuffled deck: the ones offered least go first, and none twice running (with six maps or more). Click, tap, press 1 to
  3 or use the D-pad. A tie is drawn at random. It closes 5 seconds before the match, to load the map. Only maps whose
  look has been imported are offered (or all of them, if none has).
- **Telling teams apart**: team trim on the armor, an outline in the team's colour that walls hide, and names over
  teammates that show through walls. Enemies get no name.
- Code that needs the map must use `World.onLoad`, because `World.root` is replaced whenever the map changes.

In Studio, check:
- Outlines hug the bodies, not the unseen hitboxes, and names sit just above helmets.
- Bots walk onto the hill and hold it on all three maps, Gunmetal's shaft included.
- After a vote for another map, its look, lighting and jump pads are right, and nobody drops in before it has loaded.
- The vote cards leave room to walk about on a phone.

## Party modes
As in the browser game: party rules go on top of any mode, by adding their ids to its own with a `+`, such as
`slayer+grabbag+orbit`. Rules are in `Tuning.Party` and `Tuning.Wire`; `shared/Party.luau` tells both sides what is on.
- **Grab Bag** (`grabbag`): two random guns each life with extra ammo, and 1 to 3 Frags. The gun pads stay empty.
- **Low Orbit** (`orbit`): 0.45 of the gravity. Jumps go higher and grenades fly further; jump pads land you where they
  always do. The cheat checks use the same numbers.
- **Live Wire** (`wire`, a mode of its own): carry the core and your team scores a point a second, first to 100. You can't
  shoot while you have it: fire or melee swings it. It falls where you die and goes back to its pad after 15 seconds.
- **Free-for-all Live Wire** (`wireffa`): the same, each for themselves, first to 60.
- **Funhouse**: Big Head (`bighead`), Big Hands (`bighands`: longer melee reach, harder shove), Bobblehead (`bobble`) and
  Confetti Kills (`confetti`). With Big Head or
  Bobblehead a death knocks the helmet off and leaves the head on. Those helmets and the confetti stay until the next match. There are fewer scraps than in the
  browser, because each one is a Part: 70 a death and 2,100 in all, less on slow devices (`Tuning.Party.confetti`).

**Turning them on without a new build** (`server/Playlist.luau`). By default two of the three cards in every vote are party
modes and the third is a regular one. `weekend` limits them to Friday 17:00 to Monday 08:00 UTC. To change that in the published game, open the experience's Configs
page on Creator Hub (or File > Open Configs in Studio), add any of these keys and publish them. Servers use the new
values from their next vote; a key that is missing or makes no sense falls back to `Tuning.Playlist`.

| Key | Type | Value |
| --- | --- | --- |
| `PartyWhen` | string | `weekend`, `always` or `off` |
| `PartyCards` | number | how many of the three cards are party modes, 0 to 3 |
| `PartyPlaylist` | string | the modes, with commas between: `slayer+grabbag, wire, hill+orbit+confetti` |

The owner of a private server can pick any mode on the playlist on any day, unless `PartyWhen` is `off`.
To try one in Studio, set `Mode` on the Main script to its id, or `Party` to `weekend` or `off` to change the cards in the vote.

In Studio, check:
- Low Orbit: jumps and pads feel right, and nobody is sent back, also with simulated lag.
- Live Wire: the core in your hand and in others', the GRAB, KILL and ESCORT markers, and bots going for it on all maps.
- In both free-for-all versions: the corner shows your seconds, the zone, beam and marker turn green for you and red for others,
  and the match ends with the winner's name at 60.
- Big heads and hands sit right on the armor and on the robots, in Grab Bag's guns too, and a shot at the edge of a big
  head hits it.
- Heads wobble without shaking, popped helmets bounce and come to rest with the avatar's own head left on the body, and confetti lands flat. Watch the frame rate on a
  phone once the floor is covered.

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
- `server/Spawns.luau` gives every player's avatar the same collision box (Roblox's Single Collider), so wide avatars fit
  through the same gaps. It replaces Studio's Avatar Settings, so nothing needs setting there.

## Check a map
`python3 tools/roblox/check_map.py starlite` (needs [lune](https://github.com/lune-org/lune) and numpy) builds the map
with the real `MapBuilder` outside Studio. It fails on spots a player can enter but not leave, blocked spawns, pickups
out of reach, broken jump pads, an import left turned the wrong way, or a look too heavy for phones. Run it before
importing a map.

## Starlite
Import `assets/starlite_visual.glb` and set `Map` to `starlite`. In Studio, check:
- The orange trim and sign are on the west wing (-X), over the Ember spawns. The map looks the same after a half turn.
- The two middle pads land you on the rocket sign's platform, and the two outer pads on the canopies.
- It reads as dusk, but you can still see enemies in the shade. `LIGHTING` in `tools/roblox/export_map.py` has the
  values, not yet compared with the browser.

## Halcyon Expo
Import `assets/halcyon_visual.glb` and set `Map` to `halcyon`. In Studio, check:
- The orange deck is on the west side (-X), under the Ember spawns, and the lime pod is in the north-east (+X, -Z). The
  map looks almost the same after a half turn.
- The frosted dome shows from inside. The exporter turns it to face in (`INWARD`), in case Studio draws one side only.
- The frosted walls let you see shapes through them, but stop bodies and shots. Look through two at once for flicker.
- Whites aren't blown out, and an enemy in white armor stands out against the walls. `LIGHTING` in
  `tools/roblox/export_map.py` has the values; the low exposure is what keeps the sunlit floor from washing out.
- Both jump pads land you on the catwalks, and bots use them.
- Frame rate on a phone from the west deck, looking east: dome, glass walls and most of the map at once.
- Its background loop plays (the expo hall: air, a soft pad, crowd murmur, kiosks chiming).

## Kosmograd
Import `assets/kosmograd_visual.glb` and set `Map` to `kosmograd`. In Studio, check:
- The deck with orange trim and a red front is on the west side (-X), under the Ember spawns, the engine at the north end of the trench (-Z), and the
  cosmonaut statues in the south (+Z).
- The two pads on the rim land you on the saucer's roof, and the two at the north wall on the gantry. Bots use them.
- 77 s into a match a siren and a message warn you, at 80 s smoke rolls south down the trench, and by 90 s it is gone. You
  can't see through it, also at the lowest graphics level, and enemies in it lose their outline. Shots still go through.
- Snow falls round you on the map, not in the lobby.
- The sky is painted on a drum round the map (`addSky` in `src/shared/MapBuilder.luau`): navy overhead, a striped sun
  low on the +X side with a peach glow round it, slate behind the other walls. No seams or gaps show, also from the saucer's roof, and never Roblox's own sky.
- Sunlight comes from the +X side. It reads as a cold, warm-lit dusk, and you can still see
  enemies in the shade. Steel is rust brown, not yellow, and the statues brown, not black. `LIGHTING`, `TINTS` and `PAINTS`
  in `tools/roblox/export_map.py` have the values.
- Frame rate on a phone, standing in the smoke.
- Its background loop plays, the siren comes with the warning, and the engine roars as the smoke starts.

`lune run tools/roblox/test_smoke.luau` checks when the smoke comes and who it hides.

## Palmside Galleria
Import `assets/palmside_visual.glb` and set `Map` to `palmside`. In Studio, check:
- The deck with orange trim is on the west side (-X), under the Ember spawns. The map looks the same after a half turn.
- It reads as a mall at night: floors lit pink and aqua, dark walls with glowing cornices, neon shop signs, and a violet sky, not
  Roblox's own, through the skylight. The roof throws no shadow on the floor. `LIGHTING`, `PAINTS`, `GLOWS` and `SHADELESS` in
  `tools/roblox/export_map.py` have the values.
- **Plain grey pieces.** Roblox packs each SurfaceAppearance's pictures into one file, and those packs fail now and then: the piece is
  plain grey, perhaps only on the next run. So after importing a map, paste `tools/roblox/plain_textures.luau` into the command bar in
  Edit mode. It swaps each SurfaceAppearance for a plain texture; only fine bumps are lost. The game warns in the output if a map
  still needs it. Pieces with an `EmissiveMaskContent` glow and must keep theirs. If one of those is grey, make a new one with
  the same colour and glow pictures but no normal map (or `AlphaMode` Transparency). Done so in the Studio copy for Spindle's
  `Walls-col`, `Walls`, `Ceiling-col` and `Ramps-col`; an import undoes it.
- **Flickering pieces.** Two pieces with a face in exactly the same place flicker through each other as you move. Set one of them off
  a touch in `NUDGES` (`export_map.py`), and export again; the model needs no new import. The glowing trim is done in `MapBuilder`.
- **Tints.** A plain texture can't be tinted, so `tools/roblox/make_tints.py` paints the colours in `TINTS` (`export_map.py`) into new
  pictures. Upload them as Images and put their ids in `TINTED`. Kosmograd has four.
- The importer leaves the glow pictures of `Signs`, `Walls-col` and `Lintels-col` pointing at files that don't exist, and scripts
  may not set them. After every import, set `EmissiveMaskContent` on their SurfaceAppearances by hand: `rbxassetid://111711212571724`
  for the signs, `rbxassetid://74396116349965` for the walls and lintels.
- The two glass lifts by the fountain land you on the skylight bridge. Bots use them.
- 42 s into a match a chime and a message warn you, and at 45 s the shop grates swap over 3 s: those under a pink strip come down and
  those under an aqua one go up. 45 s later they swap back. You can shoot and see through a grate that is down, but not walk
  through it, and one never closes on someone in its doorway. A shop whose grates are down can be left through the one next door.
- Bots take the shops whose grates are up, and don't run against the others.
- Its background loop, the chime and the rattle come from the maps' sound file (`maps` in `src/client/SoundIds.luau`).

`lune run tools/roblox/test_shutters.luau` checks when the grates swap and what bots plan for.

## Coralline
Import `assets/coralline_visual.glb` and set `Map` to `coralline`. In Studio, check:
- The coral shells and orange trim are on the west side (-X), over the Ember spawns, the teal ones in the east.
- Wading in the pit halves your speed and dulls every sound; both end as you climb out. Bots prefer the dry way round, and
  leave the pit when they do go in.
- Both pads in the pit land you on the tower top, and bubbles stream up their tubes.
- Ripples of light lie flat on floors, water, walls and ceilings, and drift. They are Beams (`src/client/SeaLight.luau`),
  drawn with `art/textures/roblox/caustics.png`. If they stand on edge, the attachments' axes are wrong.
- The stained glass glows. The importer leaves the glow mask of `AtriumGlass-col` broken: after every import, set its
  SurfaceAppearance's `EmissiveMaskContent` to `rbxassetid://93799046631460` in Edit mode.
- Light falls through the stained glass onto the pool. The plaster is warm by the jellyfish lamps and cool away from them, and
  you can still see enemies in the ring. `LIGHTING` in `tools/roblox/export_map.py` has the values, tuned in Studio.
- Frame rate on a phone from the tower top. Phones get the ripples on floors only (10 beams, not 72).
- Its background loop plays once `maps` has an id in `src/client/SoundIds.luau`.

`lune run tools/roblox/test_water.luau` checks where the water slows you, and `python3 tools/roblox/make_caustics.py` redraws the ripples.

## Lumen Academy
Import `assets/lumen_visual.glb` and set `Map` to `lumen`. In Studio, check:
- The deck with the red SCIENCE front and the dinosaur are on the west side (-X), over the Ember spawns, the LIBRARY and its book tower in the east.
- Four planets circle the rotunda, one lap in 48 s. Standing on one carries you along, up and down, without sliding or
  jitter, also with lag (Test > Clients and Servers). Blue and green rise to just above the balcony in the east and west, red and
  yellow to just above the observatory in the north and south; from there you jump across.
- Riding a whole lap never sends you back (the cheat checks, `Guard.luau`).
- Standing where a low planet comes by, it pushes you aside and never presses you into the floor. The same for bots.
- The jump pad north of the pit lands you on the observatory. Bots use it.
- Bots still find their way at a normal pace: the moving platforms are left out of pathfinding (`PassThrough`), but they may still
  make the server rebuild its navigation mesh. Look at the server's script and navigation time.
- A gun dropped on a planet lies on the floor under it.
- It reads as late morning: white plaster that isn't blown out, blue sky, navy inside of the dome with gold stars, a glowing
  sun under it. `LIGHTING` in `tools/roblox/export_map.py` has the values, tuned in Studio.
- Its background loop comes from the maps' sound file. There are no glow masks to set.

`lune run tools/roblox/test_orrery.luau` checks where the planets go, that they never run into the map, and who they push.

## Whirligig Works
Import `assets/whirligig_visual.glb` and set `Map` to `whirligig`. In Studio, check:
- The orange dock is on the west side (-X), under the Ember spawns, the blue one in the east.
- Props have a thin navy outline. It is one mesh, `Ink` (and the last piece of each cog), which is inside out, so it only works if the
  importer leaves `DoubleSided` off. If everything is covered in navy, turn that off on those pieces, or delete them.
- The conveyor carries you clockwise at about half walking pace, and its arrows ride along.
- The cogs on the walls and the spiral wheel over the vat turn, each round its own middle. The wheel speeds up while the vat floods.
- 35 s into a match a klaxon and a message warn you, and at 38 s goo fills the vat for 12 s, then again every 50 s. It moves in
  bright stripes (a SurfaceGui, nothing to upload). In it you walk at about half speed and die in about 4 s, which is nobody's kill.
- Bots leave the vat when the klaxon sounds, by the ramps and jump pads, and stay out until it has drained.
- Morning light, and whites that don't blow out. `LIGHTING` in `tools/roblox/export_map.py` has the values, tuned in Studio.
- Frame rate on a phone, above all while the vat is flooded. Phones redraw the goo 15 times a second.
- Its loop, the klaxon and the glug come from the maps' sound file (`maps` in `src/client/SoundIds.luau`).

`lune run tools/roblox/test_goo.luau` checks when the vat floods, who it burns and how bots get out. The cogs, the wheel and the
outlines are made by `tools/roblox/factory_parts.py` as the map is exported.

## Spindle
Import `assets/spindle_visual.glb` and set `Map` to `spindle`. In Studio, check:
- The dock with orange trim is on the west side (-X), under the Ember spawns. The map looks the same after a half turn.
- In the sunken atrium, balconies included, gravity is 0.38 of normal: a jump goes about 5 m up, enough to reach the balconies, and
  you fall slowly. It ends at the atrium's edge. Bodies, burst armor, popped helmets and confetti float too; grenades and Orbs don't, as in
  the browser. In Low Orbit the atrium stays at 0.38.
- The four pads on the atrium floor land you on the balconies, and those by the spine corridors on the spine. In the browser game
  the atrium's throw you against the glass roof and often past the balcony, so here they throw slower.
- Bots climb out of the atrium, by a jump at its east and west edges or by the pads.
- Jumping about in the atrium never sends you back (the cheat checks, `Guard.luau`).
- The Arc and health pads in the corners lie on top of the glass-block planters. The plan has them inside.
- The importer leaves the glow pictures of the floors, pit, ramps, walls, docks and ceiling pointing at files that don't exist, and
  scripts may not set them. After every import, set `EmissiveMaskContent` on their SurfaceAppearances by hand, or the neon grids
  are dull: `Floor-col` `rbxassetid://99823653527793`, `Pit-col` `rbxassetid://134268671548274`, `Ramps-col`
  `rbxassetid://81999065630054`, `Walls-col` and `Walls` `rbxassetid://97860895725249`, `Decks-col` `rbxassetid://134829887253619`,
  `Ceiling-col` `rbxassetid://93072195333919`.
- Black gloss with magenta and cyan grids, a violet dark beyond the glass roof, and enemies that still stand out. `LIGHTING` in
  `tools/roblox/export_map.py` has the values, tuned in Studio.
- Its background loop comes from the maps' sound file (`maps` in `src/client/SoundIds.luau`).

`lune run tools/roblox/test_float.luau` checks where things are light, how high jumps go there and where the pads take you.

## Relay
Import `assets/relay_visual.glb` and set `Map` to `relay`. In Studio, check:
- The orange trim is on the west deck (-X), under the Ember spawns, and the radar dish is over the north wall (-Z).
- An amber sunset: a painted sky from aubergine through burnt orange to gold, with a big striped sun low in the east. Cream walls
  stay cream in the sun and go violet in the shade. `LIGHTING` in `tools/roblox/export_map.py` has the values, tuned in Studio.
- The lift in each bunker takes you up through the hatch and sets you down beside it on the roof, and bots use it. In the browser you
  steer off it yourself; here it nudges you (`LIFTS`) unless you steer.
- The four corner jump pads land you on the catwalks, through the gap in the railing.
- You can't get onto the outer wall from a bunker's roof, or into the slot behind a base (`BARRIERS`, invisible, shots pass).
- Every orange bench by a kiosk is solid. The browser's west side has them on the wrong side of the kiosk (`SHIFTS` moves them).
- Its loop comes from the maps' sound file (`maps` in `src/client/SoundIds.luau`).

## Cistern
Import `assets/cistern_visual.glb` and set `Map` to `cistern`. In Studio, check:
- The orange trim is on the west deck (-X), under the Ember spawns, the blue one in the east.
- Wading in the channel slows you to about two thirds, without dulling the sound. The power weapons wait in it.
- You can jump out of the channel anywhere along its sides. Bots do too: watch that none stays down there, above all at its
  north and south ends, where the end is a wall.
- The bridges are too low to wade under, and the middle one ends at the pump on both sides, as in the browser game.
- The lift on each base deck throws you high and straight up, with nothing over it: steer to land in the middle lane.
- A flat slate-blue sky, pale beige walls that don't blow out, and floors dark but not black. `LIGHTING` in
  `tools/roblox/export_map.py` has the values, tuned in Studio.
- The rows of small lights on the walls and the pump are painted on (`PAINTED_GLOW`), so no glow masks need mending after an import.
- Its background loop comes from the maps' sound file (`maps` in `src/client/SoundIds.luau`).

`lune run tools/roblox/test_water.luau` checks where the water slows you, and which way bots leave it.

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
importer changing their scale and turn and dropping their colours. `python3 tools/roblox/preview_guns.py` (needs lune
and `pip install bpy pillow`) renders any gun as you hold it, at any moment of a reload, throw or slash.

## Not in this test yet
The Swarm Pod, Roblox Server Authority (client prediction with rollback), and phone controls.

## Skins, helmets and trims
- `src/shared/Cosmetics.luau` lists every item and the rules for colours. An id is saved in players' data, so never rename
  one. Only the Night Slot helmet is free; the rest are for the shop or for levels.
- Gun skins are colours plus raised shapes (`tools/roblox/export_skins.py`), so nothing is uploaded as a picture. The shapes
  are in groups, A to E; `client/Patterns.luau` colours each group, and moves the colours along the gun on Legendary skins.
  See them with `python3 tools/roblox/preview_skins.py lune OUT.jpg carbine_confetti,blade_starlite`.
- Emotes are poses in code (`client/Emotes.luau`), so they fit every avatar. They play in the lobby and after a match:
  the emote wheel (T, `client/EmoteWheel.luau`) has all of a player's emotes, and a winner's worn one plays by itself. Walking ends one.
- Kill effects (`client/KillFx.luau`) play where someone you eliminated falls, for everyone, on top of the usual death. For the content rating
  they are only paper, bubbles and light: nothing red, and nothing that looks like part of a body.
- Players choose in the Locker (L, or the menus on a controller; `src/client/Locker.luau`). `src/server/Cosmetics.luau` checks
  that they own it and saves it. Other players see it at once. Skins and trims never cover the team colour or shield lights.
- To hand out an item: `Cosmetics.grant(player, id)` on the server. It doesn't save by itself.
- To try everything in Studio, set `UnlockAll` (true) on `ServerScriptService.Shockline.Main`.
- To add a helmet shape, add it to `HELMETS` in `tools/roblox/export_armor.py`, run that, and import
  `shockline_helmets.glb` again. To add a pattern, see `patterns()` in `export_skins.py`.
- Tests: `lune run tools/roblox/test_cosmetics.luau` and `python3 tools/roblox/test_armor.py`.

## Sounds of the newer maps
`node tools/audio/build_roblox_maps.mjs` records the background loops of Palmside, Coralline, Lumen, Whirligig, Relay, Spindle and Cistern,
and those maps' own sounds, into one file, `art/audio/roblox3/maps.ogg`, so that they cost a single upload. It also writes
`src/client/MapSounds.luau`, which says where each one is. Put the uploaded file's id in `src/client/SoundIds.luau` as `maps`.
Rebuilding changes the file, so it would have to be uploaded again.
