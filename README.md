# SHOCKLINE (working title): arena feel test v0.4

A quick browser feel test for an original, retro-future sci-fi arena shooter. You play free-for-all against local bots.
The plan is to rebuild it properly in Godot 4 once the feel is right.

## Play
- **Easiest:** double-click `dist/shockline.html`. It runs offline in Chrome, Edge or Firefox with nothing to install.
- **From source:** `node server.js`, then open http://localhost:8080. Add `?demo` to the URL to watch bots play each other.

## Controls
Keyboard and mouse: WASD to move, Space to jump, Ctrl or C to crouch, left mouse to fire, right mouse to zoom, F to melee, G for a grenade,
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
- A small symmetric map with two raised bases, crate climbs, a central tower holding the rail and side lanes
- A proximity sensor that shows enemies who are moving or firing. Crouch-walking hides you from it
- 1 to 7 bots on Easy, Normal or Hard. First to 15 kills or 10 minutes wins

## v0.4: play with friends (peer-to-peer test)
Milestone 1 from the [multiplayer plan](https://claude.ai/artifact/KiXpeSUDEaTq61khGNqS9T). No server to pay for: the host's browser runs the match.

- **Host:** open the game from a web address (GitHub Pages, any static host, or `node server.js` on your network), type a name, press **Host a party**, and send the link.
- **Join:** open the link, type a name, press **Join**. Up to 8 people per party.
- The host picks **Free-for-all** or **Team Slayer** (first to 30) and whether bots fill the empty slots, then presses **Start match**. Click a player in the lobby to switch their team.
- After each match everyone goes back to the same lobby. People can also drop into a match already running; they replace a bot.
- `dist/shockline.html` is still the v0.3 offline solo build.

How it works: [PeerJS](https://peerjs.com)'s free public server introduces the browsers, then game traffic goes straight between them over WebRTC (PeerJS falls back to its free relay when a router blocks direct connections). The host simulates everything at its frame rate and sends 30 snapshots a second. Your own movement is predicted on your screen and corrected from the host; other players are drawn 100 ms in the past and blended smoothly. The host checks your shots against where you saw people (rewinding up to 200 ms). The host has zero lag, which is fine among friends. Code: `src/net.js` (connections) and the multiplayer sections of `src/game.js`.

Testing switches in the URL:
- `?lag=120` adds 120 ms each way, `?loss=5` drops 5% of position updates. Put them on a joining player's link to feel a bad connection.
- `?peerhost=127.0.0.1:9000` uses your own PeerJS server (`npx peer --port 9000`) instead of the public one.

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
Online multiplayer, teams, more maps, real art and audio (the sounds are synthesized and the models are boxes), and cosmetics.
