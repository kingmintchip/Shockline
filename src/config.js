// SHOCKLINE (working title) - tuning values.
// GUESS: every number here is a first-pass guess, meant to be tuned by feel.
// Aim: slower than modern shooters, floaty high jumps, shields + health,
// long-ish time-to-kill so fights are about tracking and positioning.

export const T = {
  gravity: 15,          // m/s^2 (real is 9.8; console-era jumps felt floaty but fast-falling)
  jumpVel: 7.6,         // apex ~1.9 m
  walkSpeed: 6.0,       // m/s. Modern twitch shooters run ~7-8
  crouchSpeedMult: 0.5,
  groundAccel: 50,
  airAccel: 16,         // decent air control
  stepHeight: 0.55,
  radius: 0.4,
  height: 1.8,
  crouchHeight: 1.2,
  eye: 1.62,
  crouchEye: 1.05,

  maxShield: 70,
  maxHealth: 45,        // health does NOT regenerate; grab health packs (GUESS)
  shieldDelay: 4.5,     // seconds after last hit before shields recharge
  shieldRate: 35,       // per second (2 s from empty to full)
  headShieldMult: 1.1,  // precision weapons (ones with headMult) do +10% to shields on a head hit

  meleeDamage: 72,      // bleeds through shields; from behind = instant kill
  meleeRange: 2.3,
  lungeRange: 4.2,
  meleeCooldown: 0.9,

  grenadeStart: 2,
  grenadeMax: 4,
  grenadeFuse: 2.2,
  grenadeRadius: 6,
  grenadeDamage: 125,
  grenadeSpeed: 17,

  swapHold: 0.35,       // seconds to hold use (E / X) to swap for a weapon on the floor
  pickupReach: 1.25,    // m, how close you have to stand to a pickup

  respawnTime: 3.5,
  scoreLimit: 15,
  timeLimit: 600,
};

// headMult only applies to bullets that hit an unshielded head (the "finisher").
// While shields are up, a head hit from a headMult weapon does T.headShieldMult instead.
// falloff: [[metres, damage multiplier], ...] - a curve, flat before the first point and after the last.
export const WEAPONS = {
  carbine: {
    feel: { kick: 0.9, kickYaw: 0.3, recover: 14, vmKick: 0.035, vmRot: 0.06, fov: 0, shake: 0, flash: [0xffa040, 0.22], rumble: [0.25, 0.4, 50], muzzle: -0.59 },
    id: 'carbine', name: 'VK-3 Carbine', mode: 'burst', burst: 3, burstGap: 0.065,
    cooldown: 0.46, damage: 7, headMult: 3.3, spread: 0.004, mag: 36, reserve: 108,
    reload: 1.9, zoom: 2, auto: true, priority: 3, botRange: [6, 45], sound: 'carbine', tracer: 0xffd27a,
  },
  pistol: {
    feel: { kick: 2.5, kickYaw: 0.4, recover: 11, vmKick: 0.07, vmRot: 0.32, fov: 1, shake: 0.01, flash: [0xfff0b0, 0.36], rumble: [0.5, 0.6, 80], muzzle: -0.23 },
    // v0.14: cooldown 0.3 -> 0.2 so it keeps up with a quick trigger finger (a perfect 6-shot kill is 1.0 s, was 1.5 s).
    id: 'pistol', name: 'Mag Pistol', mode: 'semi', cooldown: 0.2, damage: 15, headMult: 3.3,
    spread: 0.008, mag: 12, reserve: 48, reload: 1.4, zoom: 2, auto: false, priority: 2,
    botRange: [3, 32], sound: 'pistol', tracer: 0xffe9b0,
  },
  arc: {
    feel: { kick: 0.25, kickYaw: 0.35, recover: 20, vmKick: 0.015, vmRot: 0.02, fov: 0, shake: 0.004, flash: [0x3ff6ff, 0.18], rumble: [0.1, 0.5, 60], muzzle: -0.46 },
    id: 'arc', name: 'Arc Repeater', mode: 'auto', cooldown: 0.085, spinCooldown: 0.06, damage: 4.2, shieldMult: 1.6,
    healthMult: 0.9, spread: 0.035, mag: 50, reserve: 150, reload: 1.8, zoom: 0, auto: true,
    priority: 3, botRange: [0, 16], sound: 'arc', tracer: 0x7ff6ff,
  },
  scatter: {
    feel: { kick: 6, kickYaw: 1.0, recover: 7, vmKick: 0.16, vmRot: 0.45, fov: 4, shake: 0.06, flash: [0xff8a2a, 0.6], rumble: [1.0, 0.8, 220], muzzle: -0.48 },
    id: 'scatter', name: 'Scatter Cannon', mode: 'semi', pellets: 9, cooldown: 0.9, damage: 13,
    bleed: true, spread: 0.075,
    // Point blank (<= 2.5 m) is a one-shot: 9 x 13 x 1.6 = 187 vs 115 shield+health, so ~6 of 9 pellets kill.
    // Then a steep drop: full 117 at 5 m, about half by 9 m, chip damage past 13 m.
    falloff: [[2.5, 1.6], [5, 1], [13, 0.2]], mag: 6, reserve: 18, reload: 2.2, zoom: 0,
    auto: true, priority: 4, botRange: [0, 8], sound: 'scatter', tracer: 0xffb36b,
  },
  rail: {
    feel: { kick: 4.5, kickYaw: 0.5, recover: 5, vmKick: 0.13, vmRot: 0.3, fov: 3, shake: 0.03, flash: [0xff3fb4, 0.5], rumble: [0.9, 0.5, 300], muzzle: -0.81 },
    id: 'rail', name: 'Longshot Rail', mode: 'semi', cooldown: 0.9, damage: 85, headInstakill: true,
    spread: 0, mag: 4, reserve: 8, reload: 2.6, zoom: 5, auto: false, priority: 5,
    botRange: [10, 120], sound: 'rail', tracer: 0xff4fd8, scope: true,
  },
  // v0.3 design pass: two new weapons. GUESS: all numbers.
  marksman: {
    feel: { kick: 3.2, kickYaw: 0.35, recover: 9, vmKick: 0.08, vmRot: 0.22, fov: 1.5, shake: 0.012, flash: [0xff9a40, 0.4], rumble: [0.6, 0.5, 110], muzzle: -0.73 },
    id: 'marksman', name: 'Coil Marksman', mode: 'semi', cooldown: 0.42, damage: 16, headMult: 3.3,
    spread: 0.002, mag: 10, reserve: 30, reload: 2.0, zoom: 3, auto: false, priority: 3,
    botRange: [12, 70], sound: 'marksman', tracer: 0xffa860,
  },
  orb: {
    feel: { kick: 3.5, kickYaw: 0.4, recover: 6, vmKick: 0.12, vmRot: 0.3, fov: 2, shake: 0.02, flash: [0x3ff6ff, 0.5], rumble: [0.7, 0.6, 160], muzzle: -0.2 },
    id: 'orb', name: 'Bounce Orb', mode: 'semi', projectile: 'orb', cooldown: 1.1, damage: 0,
    orbSpeed: 19, orbGravity: 7, orbBounces: 3, orbLife: 3.2, orbTrigger: 2.6, orbRadius: 4, orbDamage: 150,
    spread: 0, mag: 1, reserve: 2, reload: 1.6, zoom: 0, auto: false, priority: 5,
    botRange: [5, 26], sound: 'orb', tracer: 0x3ff6ff,
  },
  // v0.12: two more power weapons. GUESS: all numbers, tune by feel.
  // Ion Cleaver: fire (or melee) slashes. An enemy inside lungeRange in front of you turns the crosshair red,
  // and a slash then launches you at them. Every hit kills, shields or not. mag = battery charges, no reload.
  blade: {
    feel: { kick: 0, kickYaw: 0, recover: 8, vmKick: 0, vmRot: 0, fov: 5, shake: 0.02, flash: [0xff7a2a, 0], rumble: [0.8, 0.8, 140], muzzle: -0.2 },
    id: 'blade', name: 'Ion Cleaver', mode: 'melee', melee: true, cooldown: 0.55, damage: 250,
    lungeRange: 6, lungeSpeed: 17, lungeTime: 0.4, hitRange: 2.4, lockCone: 0.9,
    spread: 0, mag: 10, reserve: 0, reload: 0, zoom: 0, auto: false, priority: 5,
    botRange: [0, 6], sound: 'blade', tracer: 0xff7a2a,
  },
  // Comet Launcher: a straight-flying rocket (no drop) with a big blast that hurts you too.
  rocket: {
    feel: { kick: 5, kickYaw: 0.8, recover: 5, vmKick: 0.18, vmRot: 0.25, fov: 4, shake: 0.05, flash: [0xffb060, 0.7], rumble: [1.0, 0.7, 240], muzzle: -0.7 },
    id: 'rocket', name: 'Comet Launcher', mode: 'semi', projectile: 'rocket', cooldown: 0.85, damage: 0,
    rocketSpeed: 30, rocketLife: 4, rocketRadius: 5, rocketDamage: 150, rocketPush: 14,
    spread: 0, mag: 2, reserve: 4, reload: 2.4, zoom: 2, auto: false, priority: 5,
    botRange: [7, 40], sound: 'rocket', tracer: 0xffb060,
  },
  // v0.13: three more. GUESS: all numbers, tune by feel.
  // Saucer Launcher (field): little flying-saucer discs that ricochet off walls, so you can bank shots round corners.
  // v0.14 rework: the discs are spinning blades, so they bleed through shields. Two hits kill a full-shield player
  // (58 takes the shield to 12, the next pops it and the 46 left over takes all 45 health). Before, 40 damage with no
  // bleed wasted the overflow and took FOUR hits. Discs fly faster with a wider hit, so they're easier to land; a disc
  // that bounces back into you does half damage. Slower cycle (0.5 s) keeps the 2-hit kill fair.
  saucer: {
    feel: { kick: 2.6, kickYaw: 0.5, recover: 9, vmKick: 0.08, vmRot: 0.15, fov: 1.5, shake: 0.015, flash: [0xffa040, 0.4], rumble: [0.5, 0.5, 100], muzzle: -0.43 },
    id: 'saucer', name: 'Saucer Launcher', mode: 'semi', projectile: 'saucer', cooldown: 0.5, damage: 0,
    discSpeed: 34, discLife: 2.0, discBounces: 2, discDamage: 58, discRadius: 0.3, selfMult: 0.5,
    spread: 0, mag: 6, reserve: 18, reload: 2.0, zoom: 0, auto: true, priority: 3,
    botRange: [4, 26], sound: 'saucer', tracer: 0xffa040,
  },
  // Chill Ray (field): a short icy beam. Light damage, but every hit chills: the target slows by up to 55%
  // while you hold the beam on them, and thaws a moment after you let go.
  chill: {
    feel: { kick: 0.1, kickYaw: 0.15, recover: 20, vmKick: 0.008, vmRot: 0.01, fov: 0, shake: 0.002, flash: [0x9fe8ff, 0.16], rumble: [0.05, 0.3, 50], muzzle: -0.36 },
    id: 'chill', name: 'Chill Ray', mode: 'auto', beam: true, cooldown: 0.1, damage: 4, range: 15,
    chillPerHit: 0.14, chillSlow: 0.55, spread: 0.012, mag: 60, reserve: 120, reload: 1.9, zoom: 0, auto: true,
    priority: 3, botRange: [0, 13], sound: 'chill', tracer: 0x9fe8ff,
  },
  // Swarm Pod (power): hold the crosshair on an enemy to lock on (the ring fills, then turns red), then a volley
  // of four mini-rockets curves after them. Without a lock it dumb-fires them straight. Cover beats it.
  swarm: {
    feel: { kick: 3, kickYaw: 0.8, recover: 6, vmKick: 0.12, vmRot: 0.2, fov: 2, shake: 0.03, flash: [0xffb060, 0.5], rumble: [0.8, 0.6, 200], muzzle: -0.37 },
    id: 'swarm', name: 'Swarm Pod', mode: 'semi', projectile: 'swarm', cooldown: 1.1, damage: 0,
    volley: 4, lockTime: 0.7, lockRange: 45, lockCone: 0.07, turn: 3.2,
    rocketSpeed: 22, rocketLife: 3.5, rocketRadius: 2.5, rocketDamage: 38, rocketPush: 6, selfMult: 0.6,
    spread: 0, mag: 2, reserve: 4, reload: 2.2, zoom: 0, auto: false, priority: 5,
    botRange: [8, 40], sound: 'swarm', tracer: 0xffb060,
  },
};

// Grab Bag: a weapons rule that works on top of Free-for-all or Team Slayer.
// Everyone spawns with two different random guns and there are no guns on the map, so you
// fight with what you're dealt or scavenge what others drop. weight = how often a gun comes up
// (power weapons rarer: Rail, Orb, Cleaver, Comet); reserve multiplies its spare ammo. GUESS: all numbers, tune by feel.
export const GRAB_BAG = {
  name: 'Grab Bag',
  pool: {
    carbine:  { weight: 1.0, reserve: 1.5 },
    pistol:   { weight: 0.8, reserve: 1.5 },
    arc:      { weight: 1.0, reserve: 1.5 },
    marksman: { weight: 1.0, reserve: 1.5 },
    scatter:  { weight: 0.7, reserve: 1.5 },
    rail:     { weight: 0.45, reserve: 1.5 },
    orb:      { weight: 0.45, reserve: 2 },
    blade:    { weight: 0.45, reserve: 1 },   // Ion Cleaver (power weapon)
    rocket:   { weight: 0.45, reserve: 1.5 }, // Comet Launcher (power weapon)
    saucer:   { weight: 0.9, reserve: 1.5 },  // Saucer Launcher (field weapon)
    chill:    { weight: 0.9, reserve: 1.5 },  // Chill Ray (field weapon)
    swarm:    { weight: 0.45, reserve: 1.5 }, // Swarm Pod (power weapon)
  },
  grenades: [1, 3],   // random frag count on spawn (inclusive)
  mapWeapons: false,  // weapon pickups on the map stay out; health and grenade pickups stay in
};

// Objective modes. Each one has a free-for-all and a team version. Points tick up once a second.
// GUESS: all numbers, tune by feel.
export const MODES = {
  slayer: { name: 'Slayer' },
  // Hill Hop: stand in the zone alone (or with only teammates) to score. The zone hops to a new spot every so often.
  hill: { name: 'Hill Hop', radius: 3.6, height: 3.2, moveEvery: 60, minHop: 14, ffaLimit: 60, teamLimit: 100, color: 0x3ff6ff },
  // Live Wire: grab the charged core and hold it to score. The carrier can't shoot or throw grenades; fire swings the
  // core instead (a hard hit). Dropped on death; goes back home if nobody touches it for returnAfter seconds.
  wire: { name: 'Live Wire', ffaLimit: 60, teamLimit: 100, returnAfter: 15, reach: 1.4, swingDamage: 120, swingCooldown: 0.75, color: 0xfff04a },
};
// Low Orbit: a gravity rule that works with every mode. Lower gravity, slightly softer jump, so jumps go higher and hang.
export const LOW_ORBIT = { name: 'Low Orbit', gravity: 0.45, jump: 0.85 };

// Funhouse: silly toggles that stack on top of any mode, map and rule (?fun=bighead,bighands,bobble,confetti).
// Each one is independent. GUESS: all numbers, tune by feel.
export const FUNHOUSE = {
  // helmets grow from the neck; the head hit sphere grows with them, so headshots get easier
  bighead: { name: 'Big Head', scale: 3, hitScale: 2.6 },
  // giant gloves on the body and in first person; melee reaches further, lunges further and shoves harder
  bighands: { name: 'Big Hands', scale: 2.6, reach: 1.5, lunge: 1.3, push: 1.8 },
  // heads sit on a spring and wobble when you run, jump or turn, then pop off when you die
  bobble: { name: 'Bobblehead', scale: 1.35, spring: 140, damp: 7, drive: 0.02, pop: 8.5 },
  // every death bursts into confetti with a party horn, instead of a ragdoll, an explosion or a melt. The confetti stays
  // on the floor all match (pool of 30000 scraps, about 136 deaths' worth, then the oldest make way). maxAir: seconds
  // a scrap may flutter before it is frozen where it is.
  confetti: { name: 'Confetti Kills', pieces: 220, speed: 6.5, maxAir: 12 },
};
export const FUN_KEYS = Object.keys(FUNHOUSE);

// Bot skill tiers. Bots are limited like a person rather than by dice rolls on accuracy:
// they see the world a beat late, re-react when you change direction, and aim with a springy
// "hand" that overshoots and settles. Angles in radians unless noted. GUESS: all numbers, tune by feel.
export const DIFFICULTY = {
  easy: {
    perceive: 0.30,          // seconds behind real time that a bot sees other players
    react: [0.8, 1.1],       // first reaction to a newly spotted enemy (s)
    surprise: 0.35,          // re-reaction when the target reverses, jumps or launches (s)
    aimFreq: 9, aimDamp: 0.48, aimMaxSpeed: 7, // aim spring: stiffness (rad/s), damping ratio (lower = bigger overshoot: ~15% easy, 10% normal, 5% hard), top turn speed
    tremor: 0.07,            // hand wobble while tracking (~4 deg)
    fireCone: 0.14,          // starts shooting once the aim is this close (~8 deg)
    vision: 1.57,            // forward field of view (~90 deg)
    headChance: 0.05, lead: 0, spread: 0.025, semiDelay: 0.4,
    // jumpChance: hop when starting a strafe run (more on a direction change); fightHop: hops per second in a fight
    // (several times more just after being hit); routeHop: bunny hops per second on a long straight run
    strafe: 0.25, stopToFire: 1.0, jumpChance: 0.04, fightHop: 0.1, routeHop: 0.01, grenadeChance: 0.12, memory: 3, swapDelay: [4, 7],
  },
  normal: {
    perceive: 0.22, react: [0.5, 0.7], surprise: 0.22,
    aimFreq: 13, aimDamp: 0.53, aimMaxSpeed: 10, tremor: 0.04, fireCone: 0.105, vision: 1.75,
    headChance: 0.12, lead: 0.3, spread: 0.012, semiDelay: 0.2,
    strafe: 0.5, stopToFire: 0.75, jumpChance: 0.08, fightHop: 0.15, routeHop: 0.02, grenadeChance: 0.25, memory: 4, swapDelay: [3, 5],
  },
  hard: {
    perceive: 0.15, react: [0.3, 0.45], surprise: 0.12,
    aimFreq: 18, aimDamp: 0.62, aimMaxSpeed: 14, tremor: 0.02, fireCone: 0.07, vision: 2.1,
    headChance: 0.25, lead: 0.6, spread: 0.005, semiDelay: 0.08,
    strafe: 0.7, stopToFire: 0.45, jumpChance: 0.12, fightHop: 0.35, routeHop: 0.03, grenadeChance: 0.4, memory: 6, swapDelay: [2, 3.5],
  },
};

// Each named bot plays a little differently on top of its tier (the Quake III / UT2004 approach).
// aggression: pushes in and hunts vs holds back; strafe/react/aim scale the tier numbers
// (aim > 1 = shakier hand, overshoot > 1 = bigger flicks); range scales the distance it likes to fight at;
// camper: chance to hold an angle after reaching a spot; fav: weapon it goes out of its way for.
export const BOT_PROFILES = {
  Bishop:  { aggression: 0.5,  strafe: 1.0, react: 1.0,  aim: 0.9, overshoot: 0.8, range: 1.0, camper: 0.2,  fav: 'marksman' },
  Kestrel: { aggression: 0.75, strafe: 1.4, react: 0.9,  aim: 1.1, overshoot: 1.2, range: 0.8, camper: 0.05, fav: 'arc' },
  Nomad:   { aggression: 0.4,  strafe: 0.8, react: 1.1,  aim: 1.0, overshoot: 1.0, range: 1.1, camper: 0.25, fav: 'carbine' },
  Rook:    { aggression: 0.25, strafe: 0.5, react: 1.05, aim: 0.8, overshoot: 0.7, range: 1.4, camper: 0.6,  fav: 'rail' },
  Talon:   { aggression: 0.95, strafe: 1.3, react: 0.95, aim: 1.2, overshoot: 1.3, range: 0.6, camper: 0,    fav: 'scatter' },
  Vesper:  { aggression: 0.55, strafe: 1.1, react: 1.0,  aim: 1.0, overshoot: 1.0, range: 1.0, camper: 0.15, fav: 'orb' },
  Cinder:  { aggression: 0.7,  strafe: 0.9, react: 1.15, aim: 1.15, overshoot: 1.1, range: 0.9, camper: 0.1, fav: 'pistol' },
};
export const DEFAULT_PROFILE = { aggression: 0.5, strafe: 1, react: 1, aim: 1, overshoot: 1, range: 1, camper: 0.15, fav: null };

export const BOT_NAMES = ['Bishop', 'Kestrel', 'Nomad', 'Rook', 'Talon', 'Vesper', 'Cinder'];
export const BOT_COLORS = [0xd94f3d, 0xe0a030, 0x8fbf3a, 0xb05cd6, 0xe86fa8, 0xd8d8d0, 0x5a8fd9];
export const PLAYER_COLOR = 0x2fc6c0;

// Railings (standing rule for every map): a railing you can see must stop you, or it must not be there. Map parts whose
// name matches this get body-only collision in world.js and are checked by tools/qa/rails.mjs.
export const RAILING = /Rail|Balustrade|Banister|Fence|Guard/i;

// Special deaths, by kill-feed weapon name: the chance a kill blows the body apart or melts it instead of the
// usual ragdoll. The host rolls once per kill and sends the result, so every screen sees the same death.
// GUESS: all chances, tune by feel.
export const DEATH_FX = {
  explode: { 'Comet Launcher': 0.75, 'Swarm Pod': 0.6, 'Bounce Orb': 0.5, 'Scatter Cannon': 0.4, 'Longshot Rail': 0.35 },
  melt: { 'Ion Cleaver': 1 },
};
