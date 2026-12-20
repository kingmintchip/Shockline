// Arena geometry, collision (axis-aligned boxes) and bot navigation graph.
import * as THREE from '../vendor/three.module.js';
import { RAILING, T } from './config.js';

const TEX = 2; // metres per texture tile

function panelTexture(base, line, { size = 128, div = 2, noise = 10, stripe = null } = {}) {
  const c = document.createElement('canvas'); c.width = c.height = size;
  const g = c.getContext('2d');
  g.fillStyle = base; g.fillRect(0, 0, size, size);
  const img = g.getImageData(0, 0, size, size);
  for (let i = 0; i < img.data.length; i += 4) {
    const n = (Math.random() - 0.5) * noise;
    img.data[i] += n; img.data[i + 1] += n; img.data[i + 2] += n;
  }
  g.putImageData(img, 0, 0);
  g.strokeStyle = line; g.lineWidth = 3; g.strokeRect(1.5, 1.5, size - 3, size - 3);
  g.lineWidth = 1; g.globalAlpha = 0.45;
  for (let i = 1; i < div; i++) {
    const p = (i * size) / div;
    g.beginPath(); g.moveTo(p, 0); g.lineTo(p, size); g.moveTo(0, p); g.lineTo(size, p); g.stroke();
  }
  g.globalAlpha = 1;
  if (stripe) { g.fillStyle = stripe; g.fillRect(0, size * 0.44, size, size * 0.12); }
  const t = new THREE.CanvasTexture(c);
  t.wrapS = t.wrapT = THREE.RepeatWrapping;
  t.colorSpace = THREE.SRGBColorSpace;
  t.anisotropy = 4;
  return t;
}

function scaleBoxUVs(geo, w, h, d) {
  const uv = geo.attributes.uv;
  const dims = [[d, h], [d, h], [w, d], [w, d], [w, h], [w, h]];
  for (let f = 0; f < 6; f++) for (let k = 0; k < 4; k++) {
    const i = f * 4 + k;
    uv.setXY(i, (uv.getX(i) * dims[f][0]) / TEX, (uv.getY(i) * dims[f][1]) / TEX);
  }
}

export function makeSky(radius = 300) {
  // Retro-future sunset: violet zenith, magenta band, orange horizon, striped sun.
  const geo = new THREE.SphereGeometry(radius, 32, 16);
  const mat = new THREE.ShaderMaterial({
    side: THREE.BackSide, depthWrite: false, fog: false,
    uniforms: {
      sunDir: { value: new THREE.Vector3(1, 0.12, -0.15).normalize() },
      zen: { value: new THREE.Color(0.10, 0.05, 0.25) }, mid: { value: new THREE.Color(0.55, 0.18, 0.55) },
      hor: { value: new THREE.Color(1.0, 0.55, 0.30) }, sunAmt: { value: 1 },
    },
    vertexShader: `varying vec3 vDir; void main(){ vDir = normalize(position); gl_Position = projectionMatrix * modelViewMatrix * vec4(position,1.0); }`,
    fragmentShader: `
      varying vec3 vDir; uniform vec3 sunDir, zen, mid, hor; uniform float sunAmt;
      void main(){
        float h = vDir.y;
        vec3 below = zen * 1.1;
        vec3 col = h > 0.0 ? mix(hor, mix(mid, zen, smoothstep(0.15,0.7,h)), smoothstep(0.0,0.18,h)) : mix(hor*0.6, below, smoothstep(0.0,0.2,-h));
        float s = dot(vDir, sunDir);
        float disc = smoothstep(0.985, 0.988, s);
        float bands = step(0.5, fract((vDir.y - sunDir.y) * 60.0)) + step(sunDir.y + 0.02, vDir.y);
        col = mix(col, mix(vec3(1.0,0.85,0.35), vec3(1.0,0.35,0.55), smoothstep(0.15,-0.02,vDir.y - sunDir.y + 0.05)), disc * clamp(bands,0.0,1.0) * sunAmt);
        col += vec3(1.0,0.5,0.4) * pow(max(s,0.0), 24.0) * 0.35 * sunAmt;
        gl_FragColor = vec4(col, 1.0);
      }`,
  });
  return new THREE.Mesh(geo, mat);
}

// Repaint a sky from makeSky() for a map's look (zenith, middle band, horizon; sunDisc 0 hides the striped sun).
export function paintSky(sky, look) {
  const u = sky.material.uniforms, [z, m, h] = look.skyGrad;
  const raw = THREE.LinearSRGBColorSpace; // the sky shader writes these values as they are
  u.zen.value.setHex(z, raw); u.mid.value.setHex(m, raw); u.hor.value.setHex(h, raw); u.sunAmt.value = look.sunDisc;
}

// Pickup markers from the map plans (Pickup_<Sub>_NN). The plan colour only says where a pad is and roughly what
// tier; PADS below decides what each pad actually holds.
const PICKUP = {
  Rail: ['weapon', 'rail'], Scatter: ['weapon', 'scatter'], Orb: ['weapon', 'orb'], Marksman: ['weapon', 'marksman'],
  Arc: ['weapon', 'arc'], Carbine: ['weapon', 'carbine'], Health: ['health', null], Grenades: ['grenade', null],
};
// Respawn times in seconds. Power weapons wait longer so control of them can change hands. GUESS: tune in play.
const RESPAWN = { rail: 60, scatter: 45, orb: 60, blade: 60, rocket: 60, swarm: 60, marksman: 40, saucer: 40, arc: 30, chill: 30, carbine: 25, health: 30, grenade: 20 };

// Weapon placement, per map: [x, z, contents]. Each entry takes over the pad nearest (x, z) on the plan.
// Field pads alternate the v0.13 field guns (Chill Ray with the Arc, Saucer Launcher with the Marksman); rail
// pads add the Swarm Pod.
// contents is 'health', 'grenade', a weapon id, or a list of weapon ids that take turns on that pad (each respawn
// brings the next one). Everyone spawns with the Carbine and Pistol, so the Carbine is never a map pickup.
// Rules of thumb (see the map-design notes): power weapons go where grabbing them is a risk (pits, dead-end alleys,
// a spot reached by jump pad) and on the centre line, field weapons (Arc, Marksman) go in contested ground between the
// bases, and each base keeps only grenades or health so spawning near one never hands out a better gun.
// GUESS: first layout, tune with play and the QA bots' pickup counts.
const PADS = {
  relay: [
    [0, 0, ['rail', 'rocket']],     // tower top: sees both decks, no hard cover from the catwalks
    [0, -19, 'blade'],              // Dish pit: a dead end under the bridge, so the Cleaver has to fight its way out
    [0, 19, ['scatter', 'swarm']],  // Solar pit: the Swarm Pod has to lock on from the bottom of a pit
    [-13, -3, ['chill', 'arc']], [13, -3, ['chill', 'arc']], // courtyards, between each base and the tower
    [0, -23.5, ['saucer', 'marksman']], [0, 23.5, ['saucer', 'marksman']], // both bridges (long, exposed catwalk lane)
    [-26.5, 0, 'grenade'], [26.5, 0, 'grenade'],   // base decks resupply grenades instead of handing out the Arc
  ],
  spindle: [
    [0, 0, ['orb', 'rocket', 'swarm']], // atrium floor, low gravity: the lowest, most exposed spot (and floaty targets for the Swarm)
    [-17, -15, ['chill', 'arc']], [17, -15, ['chill', 'arc']], [0, -15, ['saucer', 'marksman']], // ring corridors: banked discs
    [0, 15, 'blade'],               // south ring corridor: short sightlines and corners, made for the Cleaver
    [-24, 0, 'grenade'], [24, 0, 'grenade'],       // docks (bases)
  ],
  cistern: [
    [0, -7, ['rail', 'swarm']],     // all three wait down in the slow coolant channel, under the bridges
    [0, 7, ['scatter', 'blade']],
    [0, 20, ['orb', 'rocket']],
    [-22, 0, 'grenade'], [22, 0, 'grenade'],       // middle lane by each intake: the map's only grenades
    [-10, -18, ['saucer', 'marksman']], [10, -18, ['saucer', 'marksman']], [-10, 18, ['chill', 'arc']], [10, 18, ['chill', 'arc']],
  ],
  confetti: [
    [0, 3.5, ['scatter', 'blade']], // under the Big Top in the sunken food court (the hill)
    [0, -23.8, ['rail', 'swarm']],  // north balcony
    [0, 23.8, ['orb', 'rocket']],   // south balcony
    [-14, 14, ['saucer', 'marksman']], [14, 14, ['saucer', 'marksman']], // Sky and Lemon Steps tops
    [-14, -14, ['chill', 'arc']], [14, -14, ['chill', 'arc']],             // Pink and Mint Steps
    [-23, 0, 'grenade'], [23, 0, 'grenade'],       // Ember and Tide stages
  ],
  halcyon: [
    [0, -3.5, ['scatter', 'blade']],// Swoosh, on the dome floor
    [0, -18.5, ['rail', 'swarm']],  // Rail Alley (dead end behind the north catwalk)
    [12.2, -10.2, ['saucer', 'marksman']], [-12.2, 10.2, ['saucer', 'marksman']], [-10, -15, ['chill', 'arc']], [10, 15, ['chill', 'arc']],
    [0, 18.5, ['orb', 'rocket']],   // Orb Alley
    [-18.5, 0, 'grenade'], [18.5, 0, 'grenade'],   // in front of each base deck
  ],
  starlite: [
    [0, 0, ['orb', 'rocket']],      // the rocket sign's star, only reached by jump pad in full view of both canopies
    [0, -19.5, ['rail', 'swarm']],  // Rail Alley
    [-14, -11, ['saucer', 'marksman']], [14, 11, ['saucer', 'marksman']], [-10, -17, ['chill', 'arc']], [10, 17, ['chill', 'arc']],
    [0, 19.5, ['scatter', 'blade']],// Scatter Alley
    [-24, 8, 'grenade'], [24, -8, 'grenade'],      // motel wing decks
  ],
  coralline: [
    [0, 5.5, ['scatter', 'blade']], // flooded pit: half speed and muffled, so diving in is a real risk
    [0, -21, ['rail', 'swarm']],    // Rail Grotto
    [0, 0, ['saucer', 'marksman']], [-16, -16, ['chill', 'arc']], [16, -16, ['chill', 'arc']], // tower top, side grottos
    [0, 21, ['orb', 'rocket']],     // Orb Grotto
    [-20, -10, 'health'], [20, -10, 'health'],     // beside each base grotto
  ],
  kosmograd: [
    [0, 4.5, ['scatter', 'blade']], // bottom of the test trench: low, exposed, and smoked out every 90 s
    [0, 0, ['rail', 'swarm']],      // saucer roof, only reached by the rim jump pads
    [0, -17, ['orb', 'rocket']],    // gantry top over the engine, only reached by jump pad
    [-14, -17, ['chill', 'arc']], [14, -17, ['chill', 'arc']],             // dish yard
    [-14, 17, ['saucer', 'marksman']], [14, 17, ['saucer', 'marksman']],   // statue court
    [-26, 0, 'grenade'], [26, 0, 'grenade'],       // lab decks
  ],
  gunmetal: [
    [0, 0, ['orb', 'rocket']],      // floating platform, only reached by the shaft-floor jump pads
    [-2.5, 5.2, ['scatter', 'blade']], // shaft floor: the lowest spot, seen from every floor
    [2.5, -5.2, ['rail', 'swarm']], // shaft floor, the other side
    [0, -3.75, ['saucer', 'marksman']], [0, 3.75, ['saucer', 'marksman']], // high bridges
    [-10, -8, ['chill', 'arc']], [10, 8, ['chill', 'arc']],                // galleries
    // grenades on the upper decks, health on the ground ring
  ],
  whirligig: [
    [0, 0, ['scatter', 'blade']],   // vat floor: low, exposed, and flooded with goo every 50 s
    [4, -6.75, ['rail', 'swarm']],  // north rim, over the vat
    [-4, 6.75, ['orb', 'rocket']],  // south rim
    [-12, -18, ['saucer', 'marksman']], [12, 18, ['saucer', 'marksman']], // pipe galleries
    [-9, 9, ['chill', 'arc']], [9, -9, ['chill', 'arc']],                  // factory floor between the docks
    [-23, 0, 'grenade'], [23, 0, 'grenade'],       // dock decks
  ],
  lumen: [
    [0, 0, ['rocket', 'scatter']],  // Time Capsule pit under the observatory: a dead end with one ramp out
    [0, 2.4, ['rail', 'swarm']],    // observatory: ride the orrery up, or take the one jump pad in full view
    [-14, -18, ['saucer', 'marksman']], [14, -18, ['saucer', 'marksman']], // Hall of Maps
    [-14, 15.5, ['chill', 'arc']], [14, 15.5, ['chill', 'arc']],           // Greenhouse Walk
    [-30, 0, 'grenade'], [30, 0, 'grenade'],       // flag decks
  ],
  palmside: [
    [0, 3, ['rocket', 'scatter']],  // food court by the fountain: low, and overlooked from both galleries
    [0, 0, ['rail', 'swarm']],      // skylight bridge: only the two glass lifts reach it, in full view
    [1, -19, ['saucer', 'marksman']], [-1, 19, ['saucer', 'marksman']], // service corridors, behind the shops
    [-6, -9.5, ['chill', 'arc']], [6, 9.5, ['chill', 'arc']],              // north and south galleries
    [-4, -14, 'health'], [4, 14, 'health'],        // inside two shops: only reachable while their grates are up
    [-24, -13, 'health'], [24, 13, 'health'],      // beside each court
    [-25, 0, 'grenade'], [25, 0, 'grenade'],       // base decks
  ],
};

// Per-map light, one retro-future theme each (see art/blender/scripts/make_textures.py):
// Relay a 70s amber sunset, Spindle a dark Laser Grid station lit by magenta and cyan neon, Cistern plant fluorescents,
// Confetti a cheerful Memphis fun-plex, Halcyon Expo a bright Y2K launch pavilion, Starlite a Googie motor court at dusk,
// Coralline a 1992 undersea resort.
const LOOK = {
  relay: { hemi: 1.25, sun: 2.8, sky: 0xffd2a8, ground: 0x6a3a22, sunColor: 0xffc080, fog: [0xc07a58, 50, 170], lamps: [],
    skyGrad: [0x3a1430, 0xc8582e, 0xffb860], sunDisc: 1 },
  spindle: { hemi: 0.45, sun: 0.5, sky: 0x8a70ff, ground: 0x1a0a2a, sunColor: 0xb8a8ff, fog: [0x0a0814, 30, 120], skyGrad: [0x05030c, 0x2a0a3a, 0x8a1a6a], sunDisc: 0,
    lamps: [[-20, -9, 0xff5ac8], [0, -9, 0x5ae8ff], [20, -9, 0xff5ac8], [-20, 9, 0x5ae8ff], [0, 9, 0xff5ac8], [20, 9, 0x5ae8ff]] },
  cistern: { hemi: 1.4, sun: 2.4, sky: 0xeef4f8, ground: 0x5a5650, sunColor: 0xf4f2ea, fog: [0x9aa6ac, 45, 160], lamps: [],
    skyGrad: [0x6a8098, 0xa8b8c4, 0xe4e6e0], sunDisc: 0 },
  // Confetti (Memphis-Milano): flat, bright mall light under a pastel sky, almost no fog.
  confetti: { hemi: 1.35, sun: 2.3, sky: 0xfff4fa, ground: 0xe8d4e0, sunColor: 0xfff6ea, fog: [0xf2ecfa, 70, 190], lamps: [],
    skyGrad: [0x6cc4f0, 0xbfe4f8, 0xfbdcec], sunDisc: 0 },
  // Halcyon Expo (Y2K): cool daylight under a starburst-gradient sky, team glow under each product pod.
  halcyon: { hemi: 1.3, sun: 2.6, sky: 0xf4faff, ground: 0xc8d4e4, sunColor: 0xf4faff, fog: [0xe4eefa, 70, 200],
    skyGrad: [0x4fb3e6, 0xb8a4ec, 0xffc28a], sunDisc: 0, lamps: [[-24.5, 0, 0xff8a1f], [24.5, 0, 0x2fa4d9], [0, 0, 0xeadff7]] },
  // Starlite Motor Court (Googie): late dusk, a magenta-to-indigo sky, low warm sun, neon glow at the wings and the rocket.
  // Two searchlights on the rocket sign sweep the sky; their light pools cross the canopies. First stars overhead.
  starlite: { hemi: 1.0, sun: 1.6, sky: 0xffb48a, ground: 0x4a3058, sunColor: 0xffa070, fog: [0x6a3a6e, 55, 170],
    skyGrad: [0x1c1840, 0x7a3a78, 0xf2a65a], sunDisc: 1, lamps: [[-23, 0, 0xff7a3d], [23, 0, 0x2bb3b1], [0, 0, 0xf27ba5]],
    searchlights: { at: [[-1.6, 10.6, 0], [1.6, 10.6, 0]], reach: 11, color: 0xfff1d0 }, stars: 420 },
  // Coralline (Nouveau Organic): blue-green light from the dome, deep-sea fog, amber jellyfish lamps, team glow in the grottos.
  coralline: { hemi: 0.8, sun: 0.9, sky: 0x5fb8c8, ground: 0x0b2a3a, sunColor: 0x7fd0d8, fog: [0x155f6e, 26, 110],
    skyGrad: [0x071820, 0x0b2a3a, 0x2a8c8c], sunDisc: 0,
    lamps: [[-10, -10, 0xffc79a], [10, -10, 0xffc79a], [-10, 10, 0xffc79a], [10, 10, 0xffc79a], [-20, 0, 0xff7a5c], [20, 0, 0x1f8a8a]],
    caustics: 0.2, tubeBubbles: 3.2, env: 0.2 },   // env: weaker sunset reflections, so the sea light wins
  // Kosmograd (cosmic modernism): cold winter dusk, a low pale sun, sodium lamps in the labs and under the saucer.
  // Every 90 s the test engine fills the trench with smoke (see smokeAt). GUESS: greybox values, the dressing pass tunes them.
  kosmograd: { hemi: 1.0, sun: 1.5, sky: 0xb8c8e8, ground: 0x3a3c48, sunColor: 0xffc8a0, fog: [0x56607a, 45, 150],
    skyGrad: [0x141c34, 0x4a5a82, 0xe0a07a], sunDisc: 1, lamps: [[-26, 0, 0xff963c], [26, 0, 0xff963c], [0, 0, 0xff963c]],
    smoke: { every: 90, lasts: 10, warn: 3, min: [-3, -2, -14], max: [3, 3.2, 14] }, snow: 1400, env: 0.45 },
  // Gunmetal (Metalheart): no sky, a cold white key light down the shaft, yellow under the platform, team status lights.
  // Speed lanes (see laneAt): 20 s on, 20 s off, each pushes along dir. min/max are the lane's box (x, y, z).
  gunmetal: { hemi: 0.7, sun: 1.8, sky: 0xdfe6ee, ground: 0x15181c, sunColor: 0xf4f8ff, fog: [0x0e1013, 30, 90],
    skyGrad: [0x050607, 0x0e1013, 0x2a3038], sunDisc: 0, lamps: [[0, 0, 0xffc21a], [-14, 0, 0xffa020], [14, 0, 0x3d8bff]], env: 0.3,
    lanes: { on: 20, off: 20, list: [
      { min: [-11.6, -0.3, -9.4], max: [-9.6, 1.2, 2], dir: [0, 1] }, { min: [9.6, -0.3, -2], max: [11.6, 1.2, 9.4], dir: [0, -1] },
      { min: [-14, 2.7, -9], max: [6, 4.2, -7], dir: [1, 0] }, { min: [-6, 2.7, 7], max: [14, 4.2, 9], dir: [-1, 0] }] } },
  // Whirligig Works (Factory Pomo / Wacky Pomo): bright first-shift morning, warm sun, lime glow from the vat.
  // goo (see gooLevel): every `every` s a klaxon warns for `warn` s, then goo floods the vat box for `lasts` s, rising to
  // max[1]; it slows you to `slow` and burns `dps` (shield, then health). The conveyor ring is a set of always-on lanes,
  // clockwise from above, at `speed` x walk pace. Cogs and the hypno wheel only turn (no collision).
  // GUESS: greybox values, the dressing pass tunes them.
  whirligig: { hemi: 1.3, sun: 2.5, sky: 0xfff0c8, ground: 0x6a6050, sunColor: 0xffe8b0, fog: [0xe8dcc0, 60, 170],
    skyGrad: [0x5a8ad8, 0xb8d0f0, 0xffe08a], sunDisc: 1, lamps: [[-22, 0, 0xff7a2a], [22, 0, 0x3a7aff], [0, 0, 0x9eff4a]],
    goo: { every: 50, lasts: 12, warn: 3, rise: 1.6, fall: 1.4, slow: 0.55, dps: 32, min: [-7, -2.5, -5], max: [7, -0.7, 5] },
    lanes: { on: 1, off: 0, speed: 0.55, list: [
      { min: [-16, -0.3, -13.5], max: [14, 1.2, -11.5], dir: [1, 0] }, { min: [14, -0.3, -13.5], max: [16, 1.2, 11.5], dir: [0, 1] },
      { min: [-14, -0.3, 11.5], max: [16, 1.2, 13.5], dir: [-1, 0] }, { min: [-16, -0.3, -11.5], max: [-14, 1.2, 13.5], dir: [0, -1] }] },
    hypno: [0, 10, 0, 3.2],   // x, y, z, radius: the spiral wheel hung over the vat, on an axle up to the gantry
    outline: { width: 0.03, color: 0x1b2a5c, skip: /Floor|Walls|Pit|Rails|Ceiling|Conveyor|-col/ },   // navy cartoon ink
    cogs: [[-24.9, 5.5, -17, 2.2, 1], [-24.9, 6.5, 16, 1.6, -1], [24.9, 5.5, 17, 2.2, 1], [24.9, 6.5, -16, 1.6, -1],
      [-10, 6, -22.9, 2.0, 1], [10, 6, 22.9, 2.0, 1], [-6, 5, -22.9, 1.2, -1], [6, 5, 22.9, 1.2, -1]] },   // x, y, z, radius, spin
  // Lumen Academy (Utopian Scholastic): late morning on a perfect school day, clean white sun, soft blue sky bounce.
  // orrery (see orreryAt): planets you can stand on circle the rotunda, `period` s a lap at `radius` m. Each one's top
  // height swings with the angle: top = mid + amp * cos(2 * angle), so the low pair (amp > 0) rises to the balcony at
  // the wing bridges (east and west) and the high pair (amp < 0) rises to the observatory at the north and south.
  // GUESS: greybox values, the dressing pass tunes them.
  lumen: { hemi: 1.35, sun: 2.6, sky: 0xf4f8ff, ground: 0xb8c2d4, sunColor: 0xfff8ec, fog: [0xdce8f6, 70, 200],
    skyGrad: [0x2f5db8, 0x7fb0ea, 0xe6f0fa], sunDisc: 1, lamps: [[-29, 0, 0xff6a50], [29, 0, 0x4f9fff], [0, 0, 0xffe7a0]], env: 0.35,
    orrery: { period: 48, radius: 6, half: 1.0, thick: 0.5, planets: [
      { phase: 0, mid: 2.15, amp: 1.25, color: 0x2f7fd8 }, { phase: Math.PI, mid: 2.15, amp: 1.25, color: 0x2e9b4f },
      { phase: Math.PI / 2, mid: 4.9, amp: -1.5, color: 0xd63a2f }, { phase: Math.PI * 1.5, mid: 4.9, amp: -1.5, color: 0xf6c531 }],
      sun: [0, 8.2, 0, 1.3] } },
  // Palmside Galleria (vaporwave mall): night outside the skylight, the mall lit by neon (pink one side, aqua the other).
  // shutters (see shutterOpen): every shop has a roll-up grate at the front and the back, in set 0 (pink) or set 1
  // (teal). Each `every` s the sets swap over `roll` s: set 0 is up first. A grate that is down stops bodies (players,
  // bots, ragdolls) but not shots, sight or thrown things. A chime plays `warn` s before each swap. list entries are
  // [x0, z0, x1, z1, height, set]. GUESS: greybox values, the dressing pass tunes them.
  palmside: { hemi: 1.0, sun: 1.2, sky: 0xc8a8ff, ground: 0x3a2a5a, sunColor: 0xd8c8ff, fog: [0x2b1b4f, 50, 150],
    skyGrad: [0x140a2a, 0x2b1b4f, 0x7b3fe4], sunDisc: 0, env: 0.4,
    lamps: [[-25, 0, 0xff8a5c], [25, 0, 0x2fa8b0], [0, 0, 0x5fc4cf], [-10, -14, 0xff6fb5], [10, 14, 0xff6fb5], [10, -14, 0x3fe0d0], [-10, 14, 0x3fe0d0]],
    shutters: { every: 45, roll: 3, warn: 3, colors: [0xff6fb5, 0x3fe0d0], list: [
      [-13.5, -12.125, -10.5, -11.875, 2.7, 0], [10.5, 11.875, 13.5, 12.125, 2.7, 0], [-13.5, -16.125, -10.5, -15.875, 3.2, 0], [10.5, 15.875, 13.5, 16.125, 3.2, 0],
      [-5.5, -12.125, -2.5, -11.875, 2.7, 1], [2.5, 11.875, 5.5, 12.125, 2.7, 1], [-5.5, -16.125, -2.5, -15.875, 3.2, 1], [2.5, 15.875, 5.5, 16.125, 3.2, 1],
      [2.5, -12.125, 5.5, -11.875, 2.7, 0], [-5.5, 11.875, -2.5, 12.125, 2.7, 0], [2.5, -16.125, 5.5, -15.875, 3.2, 0], [-5.5, 15.875, -2.5, 16.125, 3.2, 0],
      [10.5, -12.125, 13.5, -11.875, 2.7, 1], [-13.5, 11.875, -10.5, 12.125, 2.7, 1], [10.5, -16.125, 13.5, -15.875, 3.2, 1], [-13.5, 15.875, -10.5, 16.125, 3.2, 1]] } },
};

// Railings (RAILING in config.js): a railing you can see must stop you, or it must not be there. build_map.py gives
// each one a "<Part>-col" box from the walkway up to the top bar, and tools/qa/rails.mjs fails if a railing mesh in a
// map .glb has no box. Railing boxes stop bodies only, not shots, sight lines or thrown things: the bars are thin and
// open underneath, so bullets, rockets and grenades still pass under or through them.

export class World {
  // level: the JSON written by blender/scripts/build_map.py, visual: Object3D from the map's .glb
  constructor(scene, level, visual) {
    this.scene = scene;
    this.name = level.name; this.title = level.title;
    this.size = level.size; this.look = LOOK[level.name] || LOOK.relay;
    this.waterSpeed = level.waterSpeed ?? 0.65; this.underwater = !!level.underwater;   // Coralline: half speed, muffled
    this.boxes = []; this.ramps = []; this._rampBoxes = []; this.spawns = []; this.pickupSpots = []; this.pads = []; this.zones = level.zones || [];
    this._q = [];
    this.root = new THREE.Group(); scene.add(this.root);
    this.dressVisual(visual);
    this.root.add(visual);
    if (this.look.outline) {
      const inked = []; visual.traverse((o) => { if (o.isMesh && !this.look.outline.skip.test(`${o.parent?.name} ${o.name}`)) inked.push(o); });
      for (const o of inked) this.addOutline(o);
    }
    this.rails = [];   // railings: block bodies (players, bots, ragdolls) but not shots, sight or thrown things
    for (const c of level.cols) if (RAILING.test(c.part)) this.addRail(c); else this.addSlab(c);
    this.addBounds(level);
    for (const m of level.markers) {
      const pos = new THREE.Vector3(m.x, m.y, m.z);
      if (m.kind === 'Spawn') this.spawns.push({ pos, yaw: Math.atan2(m.x, m.z), team: m.sub });
      else if (m.kind === 'Pickup' && PICKUP[m.sub]) {
        const [kind, weapon] = PICKUP[m.sub];
        this.pickupSpots.push({ kind, weapon, pos, respawn: RESPAWN[weapon || kind] });
      } else if (m.kind === 'Lift' || m.kind === 'JumpPad') this.pads.push({ kind: m.kind, pos, push: m.push, rise: m.rise });
    }
    this.placePickups(PADS[level.name] || []);
    for (const [x, z, col] of this.look.lamps) {
      const l = new THREE.PointLight(col ?? 0xcfe6ff, 60, 32, 1.6); l.position.set(x, (level.ceiling || 7) - 0.6, z); this.root.add(l);
    }
    this.fx = [];
    if (this.look.searchlights) this.addSearchlights(this.look.searchlights);
    if (this.look.stars) this.addStars(this.look.stars);
    if (this.look.caustics) this.addCaustics(visual, this.look.caustics);
    if (this.look.tubeBubbles) this.addTubeBubbles(this.look.tubeBubbles);
    this.clock = 0;   // match time (G.time), set by the game every tick so the smoke runs the same for everyone
    if (this.look.smoke) this.addSmoke(this.look.smoke);
    if (this.look.lanes) this.addLanes(this.look.lanes);
    if (this.look.goo) this.addGoo(this.look.goo);
    if (this.look.hypno || this.look.cogs) this.addCogs();
    if (this.look.snow) this.addSnow(this.look.snow);
    this.buildNav();
    this.movers = [];
    if (this.look.orrery) this.addOrrery(this.look.orrery);   // after buildNav: bots path round the planets, not over them
    if (this.look.shutters) this.addShutters(this.look.shutters);   // after buildNav too: links through a grate get tagged
  }

  dispose() { this.scene.remove(this.root); }

  // Fill the plan's pickup pads from a PADS layout. Runs the same on host and clients, so pad indices match.
  placePickups(layout) {
    for (const [x, z, what] of layout) {
      let best = null, bd = 2.5;   // metres: a layout entry must name a pad that is on the plan
      for (const s of this.pickupSpots) { const d = Math.hypot(s.pos.x - x, s.pos.z - z); if (d < bd) { bd = d; best = s; } }
      if (!best) { console.warn(`[map] ${this.name}: no pickup pad near ${x}, ${z}`); continue; }
      const list = Array.isArray(what) ? what : [what];
      const item = list[0] === 'health' || list[0] === 'grenade';
      Object.assign(best, { kind: item ? list[0] : 'weapon', weapon: item ? null : list[0], respawn: Math.max(...list.map((w) => RESPAWN[w])) });
      if (list.length > 1) Object.assign(best, { rotation: list, rot: 0 });
    }
    // The Carbine is the starting rifle: a plan pad left holding one gets nothing rather than a duplicate.
    this.pickupSpots = this.pickupSpots.filter((s) => s.weapon !== 'carbine');
  }

  // Per-frame map effects (searchlights, caustics, bubbles). t is seconds; called from the render loop.
  animate(t) { for (const f of this.fx) f(t); }

  // Starlite: two beams sweep the sky from the rocket sign, half a turn apart. Each one drags a spotlight pool round
  // the canopy ring underneath it, so anyone on a canopy roof lights up for about a second as it passes.
  addSearchlights({ at, reach, color }) {
    const geo = new THREE.CylinderGeometry(0.35, 5, 70, 24, 1, true).translate(0, -35, 0).rotateX(-Math.PI / 2);
    const mat = new THREE.ShaderMaterial({
      transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, side: THREE.DoubleSide, fog: false,
      uniforms: { col: { value: new THREE.Color(color) } },
      vertexShader: 'varying vec2 vUv; void main(){ vUv = uv; gl_Position = projectionMatrix * modelViewMatrix * vec4(position,1.0); }',
      fragmentShader: 'varying vec2 vUv; uniform vec3 col; void main(){ gl_FragColor = vec4(col * pow(vUv.y, 1.6) * 0.32, 1.0); }',
    });
    at.forEach(([x, y, z], i) => {
      const pivot = new THREE.Group(); pivot.position.set(x, y, z); pivot.rotation.order = 'YXZ';
      pivot.add(new THREE.Mesh(geo, mat)); this.root.add(pivot);
      const spot = new THREE.SpotLight(color, 900, 45, 0.16, 0.45, 1.3); spot.position.set(x, y, z);
      this.root.add(spot); this.root.add(spot.target);
      const phase = i * Math.PI;
      this.fx.push((t) => {
        const yaw = t * 0.42 + phase;
        pivot.rotation.y = yaw; pivot.rotation.x = -(0.55 + 0.3 * Math.sin(t * 0.23 + i * 2.1));
        // three's +Z after a Y rotation points along (sin yaw, 0, cos yaw)
        spot.target.position.set(x + Math.sin(yaw) * reach, 3, z + Math.cos(yaw) * reach);
      });
    });
  }

  addStars(n) {
    const P = new Float32Array(n * 3);
    for (let i = 0; i < n; i++) {
      const a = Math.random() * Math.PI * 2, e = 0.12 + Math.random() * 1.3, r = 240;
      P[i * 3] = Math.cos(a) * Math.cos(e) * r; P[i * 3 + 1] = Math.sin(e) * r; P[i * 3 + 2] = Math.sin(a) * Math.cos(e) * r;
    }
    const g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.BufferAttribute(P, 3));
    const stars = new THREE.Points(g, new THREE.PointsMaterial({ color: 0xfff6e8, size: 1.3, sizeAttenuation: true, fog: false, transparent: true, opacity: 0.85 }));
    stars.renderOrder = -1; this.root.add(stars);
  }

  // Coralline: rippling light from the sea above, added to every opaque surface of the map in world space.
  addCaustics(root, k) {
    const uTime = { value: 0 }, done = new Map();
    const patch = (sh) => {
      sh.uniforms.uCausT = uTime;
      sh.vertexShader = sh.vertexShader.replace('#include <common>', '#include <common>\nvarying vec3 vCausW;')
        .replace('#include <begin_vertex>', '#include <begin_vertex>\nvCausW = (modelMatrix * vec4(transformed, 1.0)).xyz;');
      sh.fragmentShader = sh.fragmentShader.replace('#include <common>', `#include <common>
        varying vec3 vCausW; uniform float uCausT;
        float causL(vec2 p, float t) {
          vec2 q = p + 0.55 * vec2(sin(p.y * 1.3 + t * 0.7), sin(p.x * 1.1 - t * 0.6));
          return pow(1.0 - abs(sin(q.x * 2.1 + t) * sin(q.y * 2.3 - t * 0.8)), 7.0);
        }`).replace('#include <emissivemap_fragment>', `#include <emissivemap_fragment>
        { vec2 cp = vCausW.xz * 0.55 + vec2(vCausW.y * 0.35);
          float c = causL(cp, uCausT) * 0.6 + causL(cp * 1.7 + 3.1, uCausT * 1.3) * 0.5;
          totalEmissiveRadiance += diffuseColor.rgb * vec3(0.7, 1.0, 0.95) * c * ${k.toFixed(3)}; }`);
    };
    root.traverse((o) => {
      if (!o.isMesh || !o.material?.isMeshStandardMaterial || o.material.transparent) return;
      if (o.material.emissiveIntensity > 0 && o.material.emissive?.getHex()) return;   // lamps glow on their own
      if (!done.has(o.material)) { const m = o.material.clone(); m.onBeforeCompile = patch; m.customProgramCacheKey = () => 'caustics'; done.set(o.material, m); }
      o.material = done.get(o.material);
    });
    this.fx.push((t) => { uTime.value = t; });
  }

  // Coralline's current tubes: bubbles stream up each one, so the fast route reads from across the atrium.
  addTubeBubbles(h) {
    const tubes = this.pads.filter((p) => p.kind === 'JumpPad'), per = 46, n = tubes.length * per;
    if (!n) return;
    const P = new Float32Array(n * 3), seed = Array.from({ length: n }, () => [Math.random(), Math.random() * 6.28, 0.25 + Math.random() * 0.7]);
    const g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.BufferAttribute(P, 3));
    const pts = new THREE.Points(g, new THREE.PointsMaterial({ color: 0xe6fff4, size: 0.11, transparent: true, opacity: 0.75, depthWrite: false }));
    pts.frustumCulled = false; this.root.add(pts);
    this.fx.push((t) => {
      for (let i = 0; i < n; i++) {
        const p = tubes[(i / per) | 0].pos, [o, a, r] = seed[i], f = (o + t * (0.55 + 0.4 * r)) % 1;
        P[i * 3] = p.x + Math.cos(a + t * 2 * r) * r * 0.8; P[i * 3 + 1] = p.y + f * h; P[i * 3 + 2] = p.z + Math.sin(a + t * 2 * r) * r * 0.8;
      }
      g.attributes.position.needsUpdate = true;
    });
  }

  // Kosmograd: light snow drifting down over the whole campus (looks only; loops in a box over the map).
  addSnow(n) {
    const [w, d] = this.size, h = 16, P = new Float32Array(n * 3);
    const seed = Array.from({ length: n }, () => [Math.random() * w - w / 2, Math.random() * h, Math.random() * d - d / 2, Math.random() * 6.28, 0.6 + Math.random() * 0.6]);
    const g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.BufferAttribute(P, 3));
    const pts = new THREE.Points(g, new THREE.PointsMaterial({ color: 0xf4f7fa, size: 0.07, transparent: true, opacity: 0.85, depthWrite: false }));
    pts.frustumCulled = false; this.root.add(pts);
    this.fx.push((t) => {
      for (let i = 0; i < n; i++) {
        const [x, y, z, a, v] = seed[i];
        P[i * 3] = x + Math.sin(a + t * 0.5) * 0.6; P[i * 3 + 1] = ((y - t * v) % h + h) % h - 1; P[i * 3 + 2] = z + Math.cos(a * 1.3 + t * 0.4) * 0.6;
      }
      g.attributes.position.needsUpdate = true;
    });
  }

  // Kosmograd's engine test. Every `every` seconds of match time a siren warns for `warn` seconds, then the engine fires
  // and smoke fills the trench box for `lasts` seconds: 1 when thick, 0 when clear. Smoke blocks sight (see sight()),
  // not bullets or blasts, so you can still spray into it.
  smokeAt(t) {
    const S = this.look.smoke; if (!S) return 0;
    const ph = t % S.every, start = S.every - S.lasts;
    if (ph < start) return 0;
    const k = ph - start;
    return Math.min(1, k / 1.5, (S.lasts - k) / 2.5);
  }
  sirenAt(t) { const S = this.look.smoke; if (!S) return false; const ph = t % S.every; return ph > S.every - S.lasts - S.warn && ph < S.every - S.lasts; }

  addSmoke(S) {
    const c = document.createElement('canvas'); c.width = c.height = 64;
    const x = c.getContext('2d'), gr = x.createRadialGradient(32, 32, 0, 32, 32, 32);
    gr.addColorStop(0, 'rgba(255,255,255,1)'); gr.addColorStop(0.5, 'rgba(255,255,255,0.55)'); gr.addColorStop(1, 'rgba(255,255,255,0)');
    x.fillStyle = gr; x.fillRect(0, 0, 64, 64);
    const n = 150, P = new Float32Array(n * 3);
    const seed = Array.from({ length: n }, () => [Math.random(), Math.random(), Math.random(), Math.random() * 6.28]);
    const g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.BufferAttribute(P, 3));
    const mat = new THREE.PointsMaterial({ color: 0xe4e2dc, size: 5.5, map: new THREE.CanvasTexture(c), transparent: true, opacity: 0, depthWrite: false });
    const pts = new THREE.Points(g, mat); pts.frustumCulled = false; pts.visible = false; this.root.add(pts);
    const [x0, y0, z0] = S.min, [x1, y1, z1] = S.max;
    this.fx.push(() => {
      const t = this.clock, d = this.smokeAt(t);
      pts.visible = d > 0.01; if (!pts.visible) return;
      mat.opacity = 0.9 * d;
      const age = (t % S.every) - (S.every - S.lasts);
      for (let i = 0; i < n; i++) {
        const [u, v, w, a] = seed[i];
        // the cloud rolls south from the engine at the north end and fills the trench
        const reach = Math.min(1, age / 2.2);
        P[i * 3] = x0 + 0.5 + u * (x1 - x0 - 1) + Math.sin(a + t * 0.6) * 0.6;
        P[i * 3 + 1] = y0 + 0.6 + v * (y1 - y0) * Math.min(1, 0.4 + age / 3) + Math.sin(a * 2 + t * 0.4) * 0.3;
        P[i * 3 + 2] = z0 + w * (z1 - z0) * reach;
      }
      g.attributes.position.needsUpdate = true;
    });
  }

  // Gunmetal's speed lanes: on for `on` seconds, off for `off`, on match time. Returns the lane under p while it runs.
  lanesOn(t) { const L = this.look.lanes; return !!L && t % (L.on + L.off) < L.on; }
  laneAt(p) {
    const L = this.look.lanes;
    if (!L || !this.lanesOn(this.clock)) return null;
    for (const l of L.list) {
      if (p.x > l.min[0] && p.x < l.max[0] && p.y > l.min[1] && p.y < l.max[1] && p.z > l.min[2] && p.z < l.max[2]) return l;
    }
    return null;
  }
  // Lumen's orrery: where planet i is at match time t. x, z: centre; y: top of the ring you stand on.
  orreryAt(i, t, out) {
    const O = this.look.orrery, P = O.planets[i], a = P.phase + (t / O.period) * Math.PI * 2;
    return out.set(Math.cos(a) * O.radius, P.mid + P.amp * Math.cos(2 * a), Math.sin(a) * O.radius);
  }
  addOrrery(O) {
    const grey = new THREE.MeshStandardMaterial({ color: 0xb88a2e, roughness: 0.35, metalness: 0.7 });
    O.planets.forEach((P, i) => {
      const box = new THREE.Box3(); box.mover = true;
      const m = { i, box, cur: new THREE.Vector3(), prev: new THREE.Vector3() };
      this.boxes.push(box); this.movers.push(m);
      // greybox look: a flat brass ring to stand on with the planet hanging under it
      const g = new THREE.Group();
      const ring = new THREE.Mesh(new THREE.CylinderGeometry(O.half * 1.15, O.half * 1.15, O.thick, 24), grey); ring.position.y = -O.thick / 2;
      const ball = new THREE.Mesh(new THREE.SphereGeometry(O.half * 0.8, 20, 14), new THREE.MeshStandardMaterial({ color: P.color, roughness: 0.4 }));
      ball.position.y = -O.thick - O.half * 0.75;
      g.add(ring, ball); this.root.add(g); m.mesh = g;
    });
    if (O.sun) {
      const [x, y, z, r] = O.sun;
      const sun = new THREE.Mesh(new THREE.SphereGeometry(r, 24, 16), new THREE.MeshStandardMaterial({ color: 0xf6c531, emissive: 0xf6a531, emissiveIntensity: 0.8 }));
      sun.position.set(x, y, z); this.root.add(sun);
    }
    this.setMovers(0);
    this.fx.push(() => { for (const m of this.movers) m.mesh.position.copy(this.orreryAt(m.i, this.clock, m.cur)); });
  }
  // Move every planet's collision box to match time t. Called once per tick by the game, before anything moves.
  setMovers(t) {
    if (this.shutters) this.setShutters(t);
    const O = this.look.orrery; if (!O) return;
    for (const m of this.movers) {
      const c = this.orreryAt(m.i, t, m.cur);
      m.box.min.set(c.x - O.half, c.y - O.thick, c.z - O.half); m.box.max.set(c.x + O.half, c.y, c.z + O.half);
    }
  }
  // Ride a planet: how far the one under p moved in the last dt seconds (null when p isn't standing on one).
  // Also lifts anyone a planet has swung into onto its top, or shoves them out sideways when it hits them low.
  carry(p, r, h, t, dt, out) {
    const O = this.look.orrery; if (!O) return null;
    for (const m of this.movers) {
      const prev = this.orreryAt(m.i, t - dt, m.prev), cur = this.orreryAt(m.i, t, m.cur);
      const inside = (c) => Math.abs(p.x - c.x) < O.half + r && Math.abs(p.z - c.z) < O.half + r;
      if (inside(prev) && Math.abs(p.y - prev.y) < 0.12) return out.subVectors(cur, prev);
      if (inside(cur) && p.y < cur.y && p.y + h > cur.y - O.thick) {
        if (p.y > cur.y - O.thick - 0.6) return out.set(0, cur.y - p.y, 0);
        const dx = p.x - cur.x, dz = p.z - cur.z;   // under it: push out the short way
        if (Math.abs(dx) > Math.abs(dz)) return out.set(Math.sign(dx) * (O.half + r + 0.01) - dx, 0, 0);
        return out.set(0, 0, Math.sign(dz) * (O.half + r + 0.01) - dz);
      }
    }
    return null;
  }

  // Whirligig's fill cycle: the top of the goo at match time t, or null while the vat is dry. klaxonAt: the warning.
  gooLevel(t) {
    const G = this.look.goo; if (!G) return null;
    const ph = t % G.every, start = G.every - G.lasts;
    if (ph < start) return null;
    const k = ph - start, f = Math.min(1, k / G.rise, (G.lasts - k) / G.fall);
    return f <= 0 ? null : G.min[1] + (G.max[1] - G.min[1]) * f;
  }
  klaxonAt(t) { const G = this.look.goo; if (!G) return false; const ph = t % G.every; return ph > G.every - G.lasts - G.warn && ph < G.every - G.lasts; }
  inVat(p) { const G = this.look.goo; return !!G && p.x > G.min[0] && p.x < G.max[0] && p.z > G.min[2] && p.z < G.max[2] && p.y < G.max[1] + 0.5; }
  // Are p's feet under the goo right now?
  inGoo(p) { const h = this.gooLevel(this.clock); return h !== null && this.inVat(p) && p.y < h - 0.05; }
  // Bots: the vat is a bad place from the klaxon until the goo drains.
  gooDanger() { return !!this.look.goo && (this.klaxonAt(this.clock) || this.gooLevel(this.clock) !== null); }
  addGoo(G) {
    const [x0, y0, z0] = G.min, [x1, , z1] = G.max, w = x1 - x0, d = z1 - z0;
    const mat = this.gooMaterial();
    const goo = new THREE.Mesh(new THREE.BoxGeometry(w - 0.02, 1, d - 0.02), mat); goo.visible = false; this.root.add(goo);
    const glow = new THREE.PointLight(0xff7ac8, 0, 18, 1.4); glow.position.set((x0 + x1) / 2, y0 + 1, (z0 + z1) / 2); this.root.add(glow);
    // bubbles that pop up through the surface while it is flooded
    const n = 60, P = new Float32Array(n * 3), seed = Array.from({ length: n }, () => [Math.random(), Math.random(), Math.random()]);
    const g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.BufferAttribute(P, 3));
    const bub = new THREE.Points(g, new THREE.PointsMaterial({ color: 0xffffff, size: 0.35, transparent: true, opacity: 0.9 }));
    bub.frustumCulled = false; this.root.add(bub);
    this.fx.push((t) => {
      const h = this.gooLevel(this.clock);
      mat.uniforms.t.value = t;
      goo.visible = bub.visible = h !== null; glow.intensity = h === null ? 0 : 40;
      if (h === null) return;
      const th = Math.max(0.05, h - y0); goo.scale.y = th; goo.position.set((x0 + x1) / 2, y0 + th / 2, (z0 + z1) / 2);
      for (let i = 0; i < n; i++) {
        const [u, v, r] = seed[i], f = (r + t * (0.5 + r)) % 1;
        P[i * 3] = x0 + 0.3 + u * (w - 0.6); P[i * 3 + 1] = y0 + f * (th + 0.15); P[i * 3 + 2] = z0 + 0.3 + v * (d - 0.6);
      }
      g.attributes.position.needsUpdate = true;
    });
  }
  // The goo: opaque and loud on purpose, so nobody mistakes it for water. Dense wavy bands in red, yellow, sky blue,
  // cream and black (90s magic-picture-poster style), warped so they swirl and slide over time, with a rainbow sheen
  // that shifts with the view angle and a field of twinkling glitter on top. World-space coords, so the box's scale
  // as it fills doesn't stretch the pattern. Unlit (it glows), with fog.
  gooMaterial() {
    return new THREE.ShaderMaterial({
      side: THREE.DoubleSide, fog: true,
      uniforms: THREE.UniformsUtils.merge([THREE.UniformsLib.fog, { t: { value: 0 } }]),
      vertexShader: `varying vec3 vW; varying vec3 vN;
        #include <common>
        #include <fog_pars_vertex>
        void main() {
          vec4 w = modelMatrix * vec4(position, 1.0); vW = w.xyz; vN = normalize(mat3(modelMatrix) * normal);
          vec4 mvPosition = viewMatrix * w; gl_Position = projectionMatrix * mvPosition;
          #include <fog_vertex>
        }`,
      fragmentShader: `uniform float t; varying vec3 vW; varying vec3 vN;
        #include <common>
        #include <fog_pars_fragment>
        float h21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
        vec3 band(float x) {   // red, yellow, sky, cream, black, red, navy, yellow: hard-edged stripes
          float i = floor(fract(x) * 8.0);
          if (i < 1.0) return vec3(0.92, 0.12, 0.10); if (i < 2.0) return vec3(1.0, 0.82, 0.10);
          if (i < 3.0) return vec3(0.45, 0.80, 0.98); if (i < 4.0) return vec3(1.0, 0.95, 0.85);
          if (i < 5.0) return vec3(0.04, 0.03, 0.06); if (i < 6.0) return vec3(0.95, 0.30, 0.15);
          if (i < 7.0) return vec3(0.10, 0.20, 0.55); return vec3(1.0, 0.70, 0.05);
        }
        void main() {
          // top uses x/z, the walls use their own along-wall axis and height
          vec2 p = abs(vN.y) > 0.5 ? vW.xz : vec2(abs(vN.x) > 0.5 ? vW.z : vW.x, vW.y * 2.0);
          p *= 0.55;
          // domain warp: tall chevron lobes that bulge and drift, like the bands are being stirred
          float s = sin(p.y * 1.3 + t * 0.6) * 1.1 + sin(p.y * 2.9 - t * 0.9 + p.x * 0.7) * 0.45;
          float lobe = abs(fract(p.x * 0.35 + 0.5 * sin(t * 0.15)) - 0.5) * 4.0;   // mirrored columns
          float v = lobe + s * 0.6 + sin(length(p - vec2(sin(t * 0.3) * 3.0, 0.0)) * 1.7 - t * 1.4) * 0.35;
          vec3 c = band(v * 1.4 - t * 0.25);
          // stripes look printed: a fine dither of neighbouring band colour at the edges
          float n = h21(floor(vW.xz * 40.0) + floor(t * 8.0));
          c = mix(c, band(v * 1.4 - t * 0.25 + 0.06), step(0.82, n) * 0.6);
          // iridescent sheen: hue rotates with the viewing angle
          vec3 V = normalize(cameraPosition - vW);
          float f = pow(1.0 - abs(dot(V, normalize(vN))), 2.0);
          vec3 iri = 0.5 + 0.5 * cos(6.2832 * (f * 1.5 + t * 0.1 + vec3(0.0, 0.33, 0.67)));
          c = mix(c, iri, 0.1 + 0.3 * f);
          // glitter: one sparkle per cell, each twinkling at its own pace
          vec2 g = vW.xz * 9.0 + vW.y * 3.0; vec2 cell = floor(g); float r = h21(cell);
          float tw = pow(max(0.0, sin(t * (2.0 + r * 5.0) + r * 40.0)), 12.0);
          float d = length(fract(g) - 0.5 - (vec2(h21(cell + 7.1), h21(cell + 3.3)) - 0.5) * 0.6);
          c += vec3(1.0, 0.95, 1.0) * tw * smoothstep(0.12, 0.0, d) * step(0.55, r) * 1.6;
          gl_FragColor = vec4(pow(c, vec3(2.2)), 1.0);   // the palette is sRGB; the renderer converts back
          #include <colorspace_fragment>
          #include <fog_fragment>
        }`,
    });
  }

  // Greybox stand-ins for the factory's moving parts: flat cogs turning on the outer walls and the hypno wheel over the
  // vat, which spins up while the goo is in.
  addCogs() {
    const cogShape = (R, teeth) => {
      const sh = new THREE.Shape(), n = teeth * 4;
      for (let i = 0; i <= n; i++) {
        const a = (i / n) * Math.PI * 2, r = (i % 4 < 2) ? R : R * 0.82;
        if (i === 0) sh.moveTo(Math.cos(a) * r, Math.sin(a) * r); else sh.lineTo(Math.cos(a) * r, Math.sin(a) * r);
      }
      const hole = new THREE.Path(); hole.absarc(0, 0, R * 0.25, 0, Math.PI * 2, true); sh.holes.push(hole);
      return new THREE.ExtrudeGeometry(sh, { depth: 0.3, bevelEnabled: false }).translate(0, 0, -0.15);
    };
    const grey = new THREE.MeshStandardMaterial({ color: 0x1b2a5c, roughness: 0.6, metalness: 0.3 });
    // loud primaries, one per cog in turn, each with a cream hub and navy ink
    const paint = [0xffc51a, 0xe8332a, 0x2f6fe0, 0xff7ab8, 0x4ad08a].map((c) => new THREE.MeshStandardMaterial({ color: c, roughness: 0.55 }));
    const hub = new THREE.MeshStandardMaterial({ color: 0xfff1d0, roughness: 0.6 });
    (this.look.cogs || []).forEach(([x, y, z, R, spin], i) => {
      const m = new THREE.Mesh(cogShape(R, Math.round(R * 6)), paint[i % paint.length]);
      m.position.set(x, y, z); if (Math.abs(x) > Math.abs(z)) m.rotation.y = Math.PI / 2;
      const cap = new THREE.Mesh(new THREE.CylinderGeometry(R * 0.32, R * 0.32, 0.5, 20).rotateX(Math.PI / 2), hub); m.add(cap);
      for (let k = 0; k < 3; k++) {   // three spokes so you can see it turn
        const sp = new THREE.Mesh(new THREE.BoxGeometry(R * 1.3, R * 0.12, 0.42), grey); sp.rotation.z = (k * Math.PI) / 3; m.add(sp);
      }
      this.root.add(m);
      if (this.look.outline) { this.addOutline(m); this.addOutline(cap); }
      this.fx.push((t) => { m.rotation.z = t * 0.4 * spin / R; });
    });
    if (this.look.hypno) {
      const [x, y, z, R] = this.look.hypno, c = document.createElement('canvas'); c.width = c.height = 256;
      const g = c.getContext('2d'); g.fillStyle = '#fff6dc'; g.fillRect(0, 0, 256, 256);
      g.strokeStyle = '#7a4ad0'; g.lineWidth = 16; g.beginPath();
      for (let a = 0; a < Math.PI * 12; a += 0.05) { const r = a * 3.3; g.lineTo(128 + Math.cos(a) * r, 128 + Math.sin(a) * r); }
      g.stroke();
      const tex = new THREE.CanvasTexture(c); tex.colorSpace = THREE.SRGBColorSpace;
      const wheel = new THREE.Mesh(new THREE.CylinderGeometry(R, R, 0.3, 48).rotateX(Math.PI / 2),
        [new THREE.MeshStandardMaterial({ color: 0x7a4ad0 }), new THREE.MeshStandardMaterial({ map: tex, roughness: 0.5 }), new THREE.MeshStandardMaterial({ map: tex, roughness: 0.5 })]);
      wheel.position.set(x, y, z); wheel.rotation.y = Math.PI / 2; this.root.add(wheel);
      const axle = new THREE.Mesh(new THREE.CylinderGeometry(0.15, 0.15, 4.5, 8), grey); axle.position.set(x, y + 2.25, z); this.root.add(axle);
      if (this.look.outline) this.addOutline(wheel);
      let ang = 0, last = 0;
      this.fx.push((t) => {
        const dt = Math.min(0.1, Math.max(0, t - last)); last = t;
        ang += dt * (this.gooDanger() ? 6 : 0.6); wheel.rotation.x = ang;
      });
    }
  }
  // Whirligig's cartoon ink: an inverted hull, the mesh drawn again back faces only and pushed out along smoothed
  // normals, so a navy line shows round every prop's silhouette. Smoothing (normals averaged over vertices that share
  // a position) keeps box corners closed. The push grows a little with distance so far lines don't vanish.
  addOutline(mesh) {
    const O = this.look.outline, mat = mesh.material;
    if (!O || (Array.isArray(mat) ? mat : [mat]).some((m) => m.transparent)) return;
    const g = mesh.geometry;
    if (!g.userData.inkN) {
      const P = g.attributes.position.array, N = g.attributes.normal?.array; if (!N) return;
      const sum = new Map(), key = (i) => `${Math.round(P[i] * 500)},${Math.round(P[i + 1] * 500)},${Math.round(P[i + 2] * 500)}`;
      for (let i = 0; i < P.length; i += 3) {
        const k = key(i), v = sum.get(k) || [0, 0, 0]; v[0] += N[i]; v[1] += N[i + 1]; v[2] += N[i + 2]; sum.set(k, v);
      }
      const out = new Float32Array(P.length);
      for (let i = 0; i < P.length; i += 3) {
        const v = sum.get(key(i)), l = Math.hypot(...v) || 1; out[i] = v[0] / l; out[i + 1] = v[1] / l; out[i + 2] = v[2] / l;
      }
      g.setAttribute('inkN', new THREE.BufferAttribute(out, 3)); g.userData.inkN = true;
    }
    if (!this._ink) {
      this._ink = new THREE.ShaderMaterial({
        side: THREE.BackSide, fog: true,
        uniforms: THREE.UniformsUtils.merge([THREE.UniformsLib.fog, { col: { value: new THREE.Color(O.color) }, w: { value: O.width } }]),
        vertexShader: `attribute vec3 inkN; uniform float w;
          #include <common>
          #include <fog_pars_vertex>
          void main() {
            vec4 mvPosition = modelViewMatrix * vec4(position, 1.0);
            float k = w * clamp(-mvPosition.z * 0.05, 1.0, 4.0);
            mvPosition = modelViewMatrix * vec4(position + inkN * k, 1.0);
            gl_Position = projectionMatrix * mvPosition;
            #include <fog_vertex>
          }`,
        fragmentShader: `uniform vec3 col;
          #include <common>
          #include <fog_pars_fragment>
          void main() { gl_FragColor = vec4(col, 1.0);
            #include <colorspace_fragment>
            #include <fog_fragment>
          }`,
      });
    }
    const ink = new THREE.Mesh(g, this._ink); ink.castShadow = false; ink.receiveShadow = false; ink.name = 'ink';
    mesh.add(ink);
  }

  // Palmside's shop grates. How far up set k's grates are at match time t: 1 open, 0 down. Set 0 is up for the first
  // `every` s, set 1 for the next, and so on; each swap rolls one set down while the other rolls up, over `roll` s.
  shutterOpen(k, t) {
    const S = this.look.shutters; if (!S) return 1;
    const cyc = S.every * 2, ph = ((t % cyc) + cyc) % cyc;
    const up = k === 0 ? ph < S.every : ph >= S.every;        // the state it is heading for
    const since = k === 0 ? (ph < S.every ? ph : ph - S.every) : (ph >= S.every ? ph - S.every : ph);
    const f = Math.min(1, since / S.roll);
    return up ? f : 1 - f;
  }
  // A grate counts as down (it stops bodies) once it is more than half way down.
  shutterShut(k, t) { return !!this.look.shutters && this.shutterOpen(k, t) < 0.5; }
  // The chime: `warn` s before each swap.
  shutterChimeAt(t) { const S = this.look.shutters; if (!S) return false; const ph = ((t % S.every) + S.every) % S.every; return ph > S.every - S.warn; }
  addShutters(S) {
    this.shutters = [];
    const tex = (() => {   // greybox grate: horizontal slats with gaps you can see (and shoot) through
      const c = document.createElement('canvas'); c.width = 16; c.height = 64; const g = c.getContext('2d');
      for (let y = 0; y < 64; y += 8) { g.fillStyle = '#c8c6d4'; g.fillRect(0, y, 16, 5); g.fillStyle = '#8a8698'; g.fillRect(0, y + 4, 16, 1); }
      const t = new THREE.CanvasTexture(c); t.wrapS = t.wrapT = THREE.RepeatWrapping; t.colorSpace = THREE.SRGBColorSpace; return t;
    })();
    for (const [x0, z0, x1, z1, h, k] of S.list) {
      const box = new THREE.Box3(new THREE.Vector3(x0, 0, z0), new THREE.Vector3(x1, h, z1)); box.rail = 'Shutter';
      this.rails.push(box);
      const w = x1 - x0, d = z1 - z0, alongX = w >= d;
      const t = tex.clone(); t.needsUpdate = true; t.repeat.set((alongX ? w : d) / 0.5, h / 1.0);
      const mat = new THREE.MeshStandardMaterial({ map: t, alphaTest: 0.5, transparent: false, metalness: 0.6, roughness: 0.4, side: THREE.DoubleSide });
      const gh = h - 0.2;   // the grate rolls up under the set's colour band at the top of the doorway
      const mesh = new THREE.Mesh(new THREE.BoxGeometry(alongX ? w : 0.06, gh, alongX ? 0.06 : d), mat);
      mesh.position.set((x0 + x1) / 2, gh / 2, (z0 + z1) / 2);
      // the set's colour as a lit band over the doorway, so players can learn which grates move together
      const band = new THREE.Mesh(new THREE.BoxGeometry(alongX ? w : 0.3, 0.2, alongX ? 0.3 : d),
        new THREE.MeshStandardMaterial({ color: S.colors[k], emissive: S.colors[k], emissiveIntensity: 1.6 }));
      band.position.set((x0 + x1) / 2, h - 0.1, (z0 + z1) / 2);
      this.root.add(mesh, band);
      this.shutters.push({ box, k, h, gh, x0, z0, x1, z1, mesh, shut: null });
    }
    // bots: a nav link that walks through a grate's doorway is tagged with the grate's set, and findPath leaves it out
    // while that set is down (or about to come down)
    for (const a of this.nodes) for (const l of a.links) {
      const b = this.nodes[l.to];
      for (const g of this.shutters) if (Math.min(a.y, b.y) < g.h - 0.5 && this._crosses(g.box, a.x, a.z, b.x, b.z)) l.gate = g.k;
    }
    this.setShutters(0);
    this.fx.push(() => {
      for (const g of this.shutters) {
        const o = this.shutterOpen(g.k, this.clock);
        g.mesh.scale.y = Math.max(0.02, 1 - o); g.mesh.position.y = g.gh - (g.gh * (1 - o)) / 2;   // rolls up into the top
        g.mesh.visible = o < 0.99;
      }
    });
  }
  // Move each grate's collision box: in the doorway while it is down, far away while it is up.
  setShutters(t) {
    for (const g of this.shutters) {
      const shut = this.shutterShut(g.k, t);
      if (shut === g.shut) continue;
      g.shut = shut;
      if (shut) { g.box.min.set(g.x0, 0, g.z0); g.box.max.set(g.x1, g.h, g.z1); }
      else { g.box.min.set(g.x0, -100, g.z0); g.box.max.set(g.x1, -99, g.z1); }
    }
  }
  // For findPath: is grate set k down now, or coming down within the next few seconds?
  gateClosed(k) { return this.shutterShut(k, this.clock) || this.shutterShut(k, this.clock + 4); }

  // One chevron (pointing +u) on a transparent tile, shared by every lane belt.
  chevronTex() {
    if (this._chev) return this._chev;
    const c = document.createElement('canvas'); c.width = c.height = 128; const g = c.getContext('2d');
    g.lineJoin = 'miter'; g.lineCap = 'butt';
    const path = () => { g.beginPath(); g.moveTo(30, 12); g.lineTo(88, 64); g.lineTo(30, 116); };
    g.strokeStyle = 'rgba(20,14,0,0.85)'; g.lineWidth = 34; path(); g.stroke();
    g.strokeStyle = '#ffffff'; g.lineWidth = 22; path(); g.stroke();
    const tex = new THREE.CanvasTexture(c); tex.wrapS = THREE.RepeatWrapping; tex.wrapT = THREE.ClampToEdgeWrapping;
    tex.colorSpace = THREE.SRGBColorSpace; tex.anisotropy = 4;
    return (this._chev = tex);
  }

  addLanes(L) {
    const mats = [];
    for (const l of L.list) {
      const w = l.max[0] - l.min[0], d = l.max[2] - l.min[2], y = l.min[1] + 0.32;
      const strip = (sx, sz, ox, oz, col) => {
        const m = new THREE.MeshBasicMaterial({ color: col, transparent: true, opacity: 0.9, depthWrite: false });
        const mesh = new THREE.Mesh(new THREE.PlaneGeometry(sx, sz).rotateX(-Math.PI / 2), m);
        mesh.position.set(l.min[0] + w / 2 + ox, y, l.min[2] + d / 2 + oz); this.root.add(mesh); mats.push(m); return m;
      };
      const alongX = l.dir[0] !== 0;
      for (const side of [-1, 1]) strip(alongX ? w : 0.12, alongX ? 0.12 : d, alongX ? 0 : side * (w / 2 - 0.1), alongX ? side * (d / 2 - 0.1) : 0, 0xffc21a);
      // a full-length belt of bold chevrons that scrolls in the push direction while the lane is on, and sits dim and still when off
      const len = alongX ? w : d, wid = (alongX ? d : w) - 0.3, dirv = alongX ? l.dir[0] : l.dir[1], period = 1.1;
      const tex = this.chevronTex().clone(); tex.needsUpdate = true; tex.repeat.set(len / period, 1);
      const belt = new THREE.MeshBasicMaterial({ map: tex, transparent: true, depthWrite: false, color: 0xffe066 });
      const mesh = new THREE.Mesh(new THREE.PlaneGeometry(len, wid).rotateX(-Math.PI / 2), belt);
      mesh.position.set(l.min[0] + w / 2, y + 0.01, l.min[2] + d / 2);
      mesh.rotation.y = alongX ? (dirv > 0 ? 0 : Math.PI) : (dirv > 0 ? -Math.PI / 2 : Math.PI / 2);
      this.root.add(mesh);
      let last = 0, off = 0;
      this.fx.push((t) => {
        const on = this.lanesOn(this.clock), dt = Math.min(0.1, Math.max(0, t - last)); last = t;
        if (on) off -= dt * 4.5 / period;          // pattern moves at 4.5 m/s
        tex.offset.x = off;
        belt.opacity = on ? 0.75 + 0.25 * Math.sin(t * 9) : 0.12;
        belt.color.setHex(on ? 0xffe066 : 0x707070);
      });
    }
    this.fx.push(() => { const on = this.lanesOn(this.clock); for (const m of mats) if (m.color.getHex() === 0xffc21a) m.opacity = on ? 0.95 : 0.18; });
  }

  // Can a pair of eyes at a see b? Walls block it, and so does thick smoke.
  sight(a, b) {
    if (!this.los(a, b)) return false;
    const S = this.look.smoke;
    if (!S || this.smokeAt(this.clock) < 0.5) return true;
    const box = this._smokeBox || (this._smokeBox = new THREE.Box3(new THREE.Vector3(...S.min), new THREE.Vector3(...S.max)));
    const ray = this._ray, d = a.distanceTo(b), hit = this._hp;
    ray.origin.copy(a); ray.direction.subVectors(b, a).normalize();
    // inside the cloud you see a couple of metres; through it, nothing
    if (box.containsPoint(a) || box.containsPoint(b)) return d < 2.5;
    return !(ray.intersectBox(box, hit) && hit.distanceTo(a) < d);
  }

  // The maps come textured from Blender (art/textures). Any grey material without a texture falls back to a tiled panel.
  dressVisual(root) {
    const tex = panelTexture('#ffffff', '#8c8c96', { div: 2, noise: 14 });
    const done = new Map();
    root.traverse((o) => {
      if (!o.isMesh) return;
      const name = o.material.name || '';
      o.castShadow = !/Rails|Lifts|PickupPads|TeamTrim|Water|Glass|Frosted|Dome|Roof|Skylight|Neon|Signs|ShopWindows|FountainJet/.test(o.parent?.name || '');
      o.receiveShadow = true;
      // These trims sit exactly on the faces of the decks, cover, floors and ceilings they decorate, which makes the
      // two surfaces flicker through each other (z-fighting) as you move. Nudge the trim forward in depth.
      if (/M_Team_|M_Grey_Metal|M_Glass|M_Grey_Ramp/.test(name) && !o.material.polygonOffset) {
        o.material.polygonOffset = true; o.material.polygonOffsetFactor = -1; o.material.polygonOffsetUnits = -4;
      }
      if (/Grey|Prop/.test(name) && !o.material.map) {
        if (!done.has(o.material)) { const m = o.material.clone(); m.map = tex; done.set(o.material, m); }
        o.material = done.get(o.material);
        const g = o.geometry;
        if (!g.attributes.uv) {
          const P = g.attributes.position.array, N = g.attributes.normal.array, uv = new Float32Array((P.length / 3) * 2);
          for (let i = 0, j = 0; i < P.length; i += 3, j += 2) {
            const ax = Math.abs(N[i]), ay = Math.abs(N[i + 1]), az = Math.abs(N[i + 2]);
            if (ay >= ax && ay >= az) { uv[j] = P[i] / TEX; uv[j + 1] = P[i + 2] / TEX; }
            else if (ax >= az) { uv[j] = P[i + 2] / TEX; uv[j + 1] = P[i + 1] / TEX; }
            else { uv[j] = P[i] / TEX; uv[j + 1] = P[i + 1] / TEX; }
          }
          g.setAttribute('uv', new THREE.BufferAttribute(uv, 2));
        }
      }
    });
  }

  // A collision slab: flat ones become one box, sloped ones (ramps) become 0.2 m stairs, like the old arena.
  addSlab(c) {
    const [t0, t1, t2, t3] = c.tops; // corners (x0,z0) (x1,z0) (x1,z1) (x0,z1)
    const hi = Math.max(t0, t1, t2, t3), lo = Math.min(t0, t1, t2, t3);
    if (hi - lo < 0.01) {
      this.boxes.push(new THREE.Box3(new THREE.Vector3(c.x0, c.b, c.z0), new THREE.Vector3(c.x1, hi, c.z1)));
      return;
    }
    const alongX = Math.abs(t1 - t0) > 0.01;
    const a0 = alongX ? c.x0 : c.z0, a1 = alongX ? c.x1 : c.z1;
    const h0 = alongX ? t0 : t0, h1 = alongX ? t1 : t3; // height at a0 and at a1
    const n = Math.max(1, Math.ceil((hi - lo) / 0.2));
    // Movement collides with the true slope (see query), so walking a ramp is smooth instead of 0.2 m steps that
    // jolt the camera and gun. The steps below stay for shots, sight lines and bot navigation.
    const ramp = { min: new THREE.Vector3(c.x0, c.b, c.z0), max: new THREE.Vector3(c.x1, hi, c.z1), alongX, a0, a1, h0, h1 };
    this.ramps.push(ramp);
    for (let k = 0; k < n; k++) {
      const s0 = a0 + ((a1 - a0) * k) / n, s1 = a0 + ((a1 - a0) * (k + 1)) / n;
      const top = h0 + ((h1 - h0) * (k + 0.5)) / n;
      const min = alongX ? new THREE.Vector3(s0, c.b, c.z0) : new THREE.Vector3(c.x0, c.b, s0);
      const max = alongX ? new THREE.Vector3(s1, top, c.z1) : new THREE.Vector3(c.x1, top, s1);
      const box = new THREE.Box3(min, max); box.ramp = ramp;
      this.boxes.push(box);
    }
  }

  // A body (feet at p, height h, radius r) coming down on a railing's top bar slides off to the side its middle is on.
  // Returns false if there is no room there (a wall right behind the rail): then it stands on the bar after all.
  slideOffRail(p, h, rail, r) {
    const alongX = rail.max.x - rail.min.x >= rail.max.z - rail.min.z, ax = alongX ? 'z' : 'x';
    const mid = (rail.min[ax] + rail.max[ax]) / 2, old = p[ax];
    p[ax] = p[ax] >= mid ? rail.max[ax] + r + 0.002 : rail.min[ax] - r - 0.002;
    if (!this.query(p.x - r, p.y + 0.001, p.z - r, p.x + r, p.y + h, p.z + r, true).length) return true;
    p[ax] = old; return false;
  }

  // An invisible fence over the outer walls (their inner faces, up to 60 m): a blast can throw you high, but never out
  // of the arena, and nobody stands on top of an outer wall.
  // Like a railing it stops bodies only (shots and thrown things fly on and are cleaned up as before).
  addBounds(level) {
    const [w, d] = this.size, hw = w / 2, hd = d / 2, y0 = -3, y1 = 60, t = 3;
    for (const [x0, z0, x1, z1] of [[-hw - t, -hd - t, hw + t, -hd], [-hw - t, hd, hw + t, hd + t], [-hw - t, -hd, -hw, hd], [hw, -hd, hw + t, hd]]) {
      const box = new THREE.Box3(new THREE.Vector3(x0, y0, z0), new THREE.Vector3(x1, y1, z1)); box.rail = 'Boundary'; box.bound = true;
      this.rails.push(box);
    }
  }

  addRail(c) {
    const top = Math.max(...c.tops);
    const box = new THREE.Box3(new THREE.Vector3(c.x0, c.b, c.z0), new THREE.Vector3(c.x1, top, c.z1)); box.rail = c.part;
    this.rails.push(box);
  }

  // Nav: move a point standing at height h out to 0.45 m from any railing next to it, onto the side that still has
  // floor at that height (the side it was on, if both do). Null if there is no floor there.
  offRail(x, h, z) {
    const floorAt = (px, pz) => this.boxes.some((b) => Math.abs(b.max.y - h) < 0.001 && px + 0.013 > b.min.x && px + 0.013 < b.max.x && pz + 0.017 > b.min.z && pz + 0.017 < b.max.z);
    let px = x, pz = z;
    for (const r of this.rails) {
      if (r.bound || r.max.y <= h + 0.56 || r.min.y >= h + 1.75) continue;
      const alongX = r.max.x - r.min.x >= r.max.z - r.min.z, ax = alongX ? 'z' : 'x', lx = alongX ? 'x' : 'z';
      const u = alongX ? px : pz, v = alongX ? pz : px, mid = (r.min[ax] + r.max[ax]) / 2;
      if (u < r.min[lx] - 0.3 || u > r.max[lx] + 0.3 || Math.abs(v - mid) >= 0.45) continue;
      const pref = v + 0.017 >= mid ? 1 : -1;
      let moved = false;
      for (const side of [pref, -pref]) {
        const nv = mid + side * 0.45, qx = alongX ? px : nv, qz = alongX ? nv : pz;
        if (floorAt(qx, qz)) { px = qx; pz = qz; moved = true; break; }
      }
      if (!moved) return null;
    }
    return floorAt(px, pz) ? [px, pz] : null;
  }

  // Does walking from (ax, az) to (bx, bz) with feet at y run into a railing too tall to step over?
  hitsRail(ax, az, bx, bz, y, step) {
    for (const r of this.rails) {
      if (r.max.y <= y + step + 0.001 || r.min.y >= y + 1.75) continue;
      if (this._crosses(r, ax, az, bx, bz)) return true;
    }
    return false;
  }
  // Does the step cross the rail's centre line within its length (plus a body radius at each end cap)?
  _crosses(r, ax, az, bx, bz) {
    const alongX = r.max.x - r.min.x >= r.max.z - r.min.z;
    if (alongX) {
      const mid = (r.min.z + r.max.z) / 2;
      if (Math.sign(az - mid) === Math.sign(bz - mid)) return false;
      const x = ax + ((bx - ax) * (mid - az)) / (bz - az);
      return x > r.min.x - 0.3 && x < r.max.x + 0.3;
    }
    const mid = (r.min.x + r.max.x) / 2;
    if (Math.sign(ax - mid) === Math.sign(bx - mid)) return false;
    const z = az + ((bz - az) * (mid - ax)) / (bx - ax);
    return z > r.min.z - 0.3 && z < r.max.z + 0.3;
  }

  inZone(name, p) {
    for (const z of this.zones) {
      if (z.name === name && p.x > z.min[0] && p.x < z.max[0] && p.y > z.min[1] - 0.2 && p.y < z.max[1] && p.z > z.min[2] && p.z < z.max[2]) return true;
    }
    return false;
  }
  gravityScale(p) { return this.inZone('LowGravity', p) ? 0.38 : 1; }
  inWater(p) { return this.inZone('Water', p); }

  // Lifts throw you straight up; jump pads throw you up and onto the catwalk they sit beside.
  padAt(p) {
    for (const pad of this.pads) {
      if (Math.abs(p.y - pad.pos.y) < 0.35 && Math.hypot(p.x - pad.pos.x, p.z - pad.pos.z) < 0.9) return pad;
    }
    return null;
  }

  // ---------- collision queries
  // A ramp answers as a box whose top is the slope's height under the middle of the query, so anything standing
  // on it (players, grenades, ragdolls) rises and falls smoothly with the slope.
  // bodies: also railings (players, bots, ragdolls and nav; shots and thrown things pass them).
  query(minx, miny, minz, maxx, maxy, maxz, bodies = false) {
    const out = this._q; out.length = 0;
    for (const b of this.boxes) {
      if (b.ramp) continue;
      if (b.max.x > minx && b.min.x < maxx && b.max.y > miny && b.min.y < maxy && b.max.z > minz && b.min.z < maxz) out.push(b);
    }
    if (bodies) {
      for (const b of this.rails) {
        if (b.max.x > minx && b.min.x < maxx && b.max.y > miny && b.min.y < maxy && b.max.z > minz && b.min.z < maxz) out.push(b);
      }
    }
    let used = 0;
    for (const r of this.ramps) {
      if (!(r.max.x > minx && r.min.x < maxx && r.max.y > miny && r.min.y < maxy && r.max.z > minz && r.min.z < maxz)) continue;
      const a = r.alongX ? (minx + maxx) / 2 : (minz + maxz) / 2;
      const t = Math.min(1, Math.max(0, (a - r.a0) / (r.a1 - r.a0)));
      const top = r.h0 + (r.h1 - r.h0) * t;
      if (top <= miny || r.min.y >= maxy) continue;
      const box = this._rampBoxes[used] || (this._rampBoxes[used] = new THREE.Box3());
      used++;
      box.min.copy(r.min); box.max.set(r.max.x, top, r.max.z);
      out.push(box);
    }
    return out;
  }

  // nearest box hit along a ray, or Infinity
  raycast(ray, maxT) {
    let best = maxT; const hit = this._hp || (this._hp = new THREE.Vector3());
    let normal = null;
    for (const b of this.boxes) {
      if (ray.intersectBox(b, hit)) {
        const t = hit.distanceTo(ray.origin);
        if (t < best) { best = t; normal = b; }
      }
    }
    return { t: best, box: normal };
  }

  los(a, b) {
    const ray = this._ray || (this._ray = new THREE.Ray());
    const d = a.distanceTo(b);
    ray.origin.copy(a); ray.direction.subVectors(b, a).normalize();
    return this.raycast(ray, d).t >= d - 0.05;
  }

  // ---------- navigation
  // Railings count with a smaller radius: a node or step right beside a railing on a narrow catwalk is fine (walkable()
  // stops paths that cross one), it just must not stand inside it.
  occupied(x, h, z, r) {
    if (this.query(x - r, h + 0.56, z - r, x + r, h + 1.75, z + r).length) return true;
    const q = Math.min(r, 0.12);
    for (const b of this.rails) if (b.max.x > x - q && b.min.x < x + q && b.max.y > h + 0.56 && b.min.y < h + 1.75 && b.max.z > z - q && b.min.z < z + q) return true;
    return false;
  }

  groundAt(x, z, ymax, r) {
    let best = -Infinity;
    for (const b of this.boxes) {
      if (x > b.min.x && x < b.max.x && z > b.min.z && z < b.max.z && b.max.y <= ymax + 0.001 && b.max.y > best) {
        if (!this.occupied(x, b.max.y, z, r)) best = b.max.y;
      }
    }
    return best;
  }

  walkable(a, b, maxStep) {
    const dist = Math.hypot(b.x - a.x, b.z - a.z);
    const n = Math.ceil(dist / 0.35);
    // railings: at the start height (dropping off a railed edge), the end height (climbing onto one) and on the way
    if (this.rails.length && (this.hitsRail(a.x, a.z, b.x, b.z, a.y, maxStep) || this.hitsRail(a.x, a.z, b.x, b.z, b.y, maxStep))) return false;
    let y = a.y, px = a.x, pz = a.z;
    for (let i = 1; i <= n; i++) {
      const t = i / n, qx = a.x + (b.x - a.x) * t, qz = a.z + (b.z - a.z) * t;
      if (this.rails.length && this.hitsRail(px, pz, qx, qz, y, maxStep)) return false;   // no walking (or dropping) through a railing
      px = qx; pz = qz;
      const g = this.groundAt(a.x + (b.x - a.x) * t + 0.013, a.z + (b.z - a.z) * t + 0.017, y + maxStep, 0.33); // off-edge, as in buildNav
      if (g === -Infinity) return false;
      y = g;
    }
    return Math.abs(y - b.y) < 0.25;
  }

  // Can you hop from node a up onto node b (rise 0.5 to 1.5 m), or step off a ledge from a down to b (up to 4.5 m)?
  // The walk test can't answer these: right at the foot of a ledge the body already overlaps it, so it reads as
  // blocked. Instead check that the ground between the two never drops into a hole, that nothing taller than the
  // higher node stands in the way, and (going up) that there is room overhead to jump.
  hoppable(a, b) {
    const rise = b.y - a.y, dist = Math.hypot(b.x - a.x, b.z - a.z), hi = Math.max(a.y, b.y), lo = Math.min(a.y, b.y);
    if (rise > 1.5 || rise < -4.5 || Math.abs(rise) < 0.5 || dist > 3) return false;
    if (rise > 0 && this.query(a.x - 0.3, a.y + 1.8, a.z - 0.3, a.x + 0.3, b.y + 1.9, a.z + 0.3).length) return false; // low ceiling
    if (rise < 0 && this.query(b.x - 0.05, b.y + 1.8, b.z - 0.05, b.x + 0.05, a.y + 0.05, b.z + 0.05).length) return false; // b is under the ledge (a gallery over the street): no dropping onto it
    if (this.rails.length && this.hitsRail(a.x, a.z, b.x, b.z, hi, 0.05)) return false;   // over a railing: no hop or drop
    const n = Math.ceil(dist / 0.25);
    for (let i = 1; i < n; i++) {
      const t = i / n, x = a.x + (b.x - a.x) * t + 0.013, z = a.z + (b.z - a.z) * t + 0.017;
      let g = -Infinity;
      for (const box of this.boxes) if (x > box.min.x && x < box.max.x && z > box.min.z && z < box.max.z && box.max.y <= hi + 0.05 && box.max.y > g) g = box.max.y;
      if (g < lo - 0.3) return false;                                                       // a gap: not a simple hop
      if (this.query(x - 0.05, hi + 0.05, z - 0.05, x + 0.05, hi + 1.75, z + 0.05, true).length) return false; // a wall or railing
    }
    return true;
  }

  buildNav() {
    const cell = 2, nodes = [], grid = new Map();
    const key = (i, j) => i * 1000 + j;
    const hx = this.size[0] / 2 - 1, hz = this.size[1] / 2 - 1;
    for (let i = 0, x = -hx; x <= hx; x += cell, i++) {
      for (let j = 0, z = -hz; z <= hz; z += cell, j++) {
        const tops = new Set();
        // sample just off the grid point: plans often put box edges on even metres, and a point exactly on an edge
        // is inside neither box, which used to drop whole lines of nodes and cut the graph in two
        const sx = x + 0.013, sz = z + 0.017;
        for (const b of this.boxes) if (sx > b.min.x && sx < b.max.x && sz > b.min.z && sz < b.max.z) tops.add(b.max.y);
        for (const h of tops) {
          if (h > 6.6) continue;
          // a grid point on or right beside a railing (catwalk edges often sit on even metres) moves onto the walkway
          const at = this.offRail(x, h, z);
          if (!at || this.occupied(at[0], h, at[1], 0.42)) continue;
          const node = { id: nodes.length, x: at[0], y: h, z: at[1], i, j, links: [] };
          node.water = this.inWater(node); // slow going: routes avoid wading when there's a dry way round
          nodes.push(node);
          const k = key(i, j); if (!grid.has(k)) grid.set(k, []); grid.get(k).push(node);
        }
      }
    }
    const wade = 1 / Math.max(0.3, this.waterSpeed);
    for (const a of nodes) {
      for (let di = -1; di <= 1; di++) for (let dj = -1; dj <= 1; dj++) {
        if (!di && !dj) continue;
        const list = grid.get(key(a.i + di, a.j + dj)); if (!list) continue;
        for (const b of list) {
          const d = Math.hypot(b.x - a.x, b.y - a.y, b.z - a.z) * (a.water || b.water ? wade : 1);
          if (this.walkable(a, b, 0.6)) a.links.push({ to: b.id, cost: d });
          else if (this.hoppable(a, b)) a.links.push(b.y > a.y ? { to: b.id, cost: d + 1.5, jump: true } : { to: b.id, cost: d + 0.5, drop: true });
        }
      }
    }
    this.nodes = nodes;
    this.addPadLinks();
  }

  // Lifts and jump pads: give each one its own node right on the pad, then fly a test body off it (steering a few
  // ways, as a bot would) and link the pad to wherever it lands. Bots then route over pads like over any step.
  addPadLinks() {
    const nodes = this.nodes;
    for (const pad of this.pads) {
      const pn = { id: nodes.length, x: pad.pos.x, y: pad.pos.y, z: pad.pos.z, links: [], pad };
      // walk on from the ground around it (both ways, so the pad is also somewhere you can step off)
      for (const n of nodes) {
        if (Math.hypot(n.x - pn.x, n.z - pn.z) > 2.9 || Math.abs(n.y - pn.y) > 0.7) continue;
        if (this.walkable(n, pn, 0.6)) n.links.push({ to: pn.id, cost: Math.hypot(n.x - pn.x, n.z - pn.z) });
        if (this.walkable(pn, n, 0.6)) pn.links.push({ to: n.id, cost: Math.hypot(n.x - pn.x, n.z - pn.z) });
      }
      if (!nodes.some((n) => n.links.some((l) => l.to === pn.id))) continue; // nobody can walk onto it
      nodes.push(pn);
      const seen = new Set();
      for (let k = -1; k < 16; k++) {
        const steer = k < 0 ? null : [Math.sin((k / 16) * Math.PI * 2), Math.cos((k / 16) * Math.PI * 2)];
        const land = this.flyFrom(pad, steer);
        if (!land) continue;
        const n = this.nearestNode(land.pos);
        if (!n || n === pn || n.pad || seen.has(n.id) || Math.hypot(n.x - land.pos.x, n.z - land.pos.z) > 1.5 || Math.abs(n.y - land.pos.y) > 0.3) continue;
        if (n.y < pad.pos.y + 0.6 && Math.hypot(n.x - pn.x, n.z - pn.z) < 4) continue; // fell back down next to it: no use
        seen.add(n.id);
        pn.links.push({ to: n.id, cost: land.t * T.walkSpeed + 1, pad: true, steer });
      }
    }
  }

  // A rough copy of the game's movement for a body launched off a pad, steering (or not) with air control.
  // Returns where and when it lands, or null if it never does.
  flyFrom(pad, steer) {
    // launch speeds as in game.js padStep
    const up = pad.rise ? Math.sqrt(2 * T.gravity * (pad.rise + 1.2)) : pad.kind === 'Lift' ? 12.2 : 11.2;
    const R = T.radius, H = T.height, dt = 1 / 60, p = pad.pos.clone(), v = new THREE.Vector3(0, up, 0);
    let push = pad.push ? pad.pos.y + (pad.rise ?? 3.0) : null;
    for (let i = 0; i < 360; i++) {
      if (push !== null && p.y > push) { v.x = pad.push[0] * 3.6; v.z = pad.push[1] * 3.6; push = null; }
      if (steer && i > 3) {
        const tx = steer[0] * T.walkSpeed, tz = steer[1] * T.walkSpeed, dx = tx - v.x, dz = tz - v.z, dl = Math.hypot(dx, dz), step = T.airAccel * dt;
        if (dl > step) { v.x += (dx / dl) * step; v.z += (dz / dl) * step; } else { v.x = tx; v.z = tz; }
      }
      for (const axis of ['x', 'z']) {
        const old = p[axis]; p[axis] += v[axis] * dt;
        const hits = this.query(p.x - R, p.y + 0.001, p.z - R, p.x + R, p.y + H, p.z + R, true);
        if (!hits.length) continue;
        let top = -Infinity, rail = false; for (const b of hits) if (b.max.y > top) { top = b.max.y; rail = !!b.rail; }
        if (v.y <= 0 && top - p.y <= 0.3 && !rail) { p.y = top; continue; }
        p[axis] = old; v[axis] = 0;
      }
      v.y -= T.gravity * this.gravityScale(p) * dt;
      p.y += v.y * dt;
      const hits = this.query(p.x - R, p.y + 0.001, p.z - R, p.x + R, p.y + H, p.z + R, true);
      if (hits.length) {
        if (v.y <= 0) {
          let top = -Infinity, rail = null; for (const b of hits) if (b.max.y > top) { top = b.max.y; rail = b.rail ? b : null; }
          if (rail && this.slideOffRail(p, H, rail, R)) continue;   // as in game.js: nobody lands on a top bar
          p.y = top; return i > 5 ? { pos: p, t: i * dt } : null;
        }
        let bot = Infinity; for (const b of hits) bot = Math.min(bot, b.min.y); p.y = bot - H - 0.002; v.y = 0;
      }
      if (p.y < pad.pos.y - 20) return null;
    }
    return null;
  }

  nearestNode(p) {
    let best = null, bd = Infinity;
    for (const n of this.nodes) {
      const dy = n.y - p.y;
      if (dy > 1.0 || dy < -2.5) continue;
      const d = (n.x - p.x) ** 2 + (n.z - p.z) ** 2 + dy * dy * 4;
      if (d < bd) { bd = d; best = n; }
    }
    return best;
  }

  findPath(start, goal) {
    if (!start || !goal) return null;
    const N = this.nodes, g = new Map([[start.id, 0]]), came = new Map(), closed = new Set();
    const h = (n) => Math.hypot(n.x - goal.x, n.y - goal.y, n.z - goal.z);
    const open = [{ id: start.id, f: h(start) }];
    while (open.length) {
      let bi = 0;
      for (let i = 1; i < open.length; i++) if (open[i].f < open[bi].f) bi = i;
      const cur = open.splice(bi, 1)[0];
      if (cur.id === goal.id) {
        const path = [cur.id]; let c = cur.id;
        while (came.has(c)) { c = came.get(c); path.push(c); }
        return path.reverse();
      }
      if (closed.has(cur.id)) continue;
      closed.add(cur.id);
      const gc = g.get(cur.id);
      for (const l of N[cur.id].links) {
        if (closed.has(l.to)) continue;
        if (l.gate !== undefined && this.gateClosed(l.gate)) continue;   // Palmside: that shop's grates are down
        const ng = gc + l.cost + (this.look.goo && this.gooDanger() && this.inVat(N[l.to]) ? 60 : 0);
        if (ng < (g.get(l.to) ?? Infinity)) {
          g.set(l.to, ng); came.set(l.to, cur.id);
          open.push({ id: l.to, f: ng + h(N[l.to]) });
        }
      }
    }
    return null;
  }
}
