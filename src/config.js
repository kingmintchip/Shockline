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

// headMult only applies to bullets that hit an unshielded head.
export const WEAPONS = {
  carbine: {
    feel: { kick: 0.9, kickYaw: 0.3, recover: 14, vmKick: 0.035, vmRot: 0.06, fov: 0, shake: 0, flash: [0xffa040, 0.22], rumble: [0.25, 0.4, 50], muzzle: -0.59 },
    id: 'carbine', name: 'VK-3 Carbine', mode: 'burst', burst: 3, burstGap: 0.065,
    cooldown: 0.46, damage: 7, headMult: 3, spread: 0.004, mag: 36, reserve: 108,
    reload: 1.9, zoom: 2, auto: true, priority: 3, botRange: [6, 45], sound: 'carbine', tracer: 0xffd27a,
  },
  pistol: {
    feel: { kick: 2.5, kickYaw: 0.4, recover: 11, vmKick: 0.07, vmRot: 0.32, fov: 1, shake: 0.01, flash: [0xfff0b0, 0.36], rumble: [0.5, 0.6, 80], muzzle: -0.23 },
    id: 'pistol', name: 'Mag Pistol', mode: 'semi', cooldown: 0.3, damage: 15, headMult: 3,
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
    bleed: true, spread: 0.075, falloff: [6, 16], mag: 6, reserve: 18, reload: 2.2, zoom: 0,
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
    id: 'marksman', name: 'Coil Marksman', mode: 'semi', cooldown: 0.42, damage: 16, headMult: 3,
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
};

export const DIFFICULTY = {
  easy:   { reaction: 0.7,  turnRate: 2.6, aimError: 0.07, headChance: 0.05, semiDelay: 0.4,  strafe: 0.6, grenadeChance: 0.15, jumpChance: 0.1,  fireCone: 0.12 },
  normal: { reaction: 0.42, turnRate: 4.2, aimError: 0.04, headChance: 0.2,  semiDelay: 0.18, strafe: 1.0, grenadeChance: 0.3,  jumpChance: 0.25, fireCone: 0.09 },
  hard:   { reaction: 0.25, turnRate: 6.5, aimError: 0.02, headChance: 0.45, semiDelay: 0.06, strafe: 1.0, grenadeChance: 0.45, jumpChance: 0.4,  fireCone: 0.06 },
};

export const BOT_NAMES = ['Bishop', 'Kestrel', 'Nomad', 'Rook', 'Talon', 'Vesper', 'Cinder'];
export const BOT_COLORS = [0xd94f3d, 0xe0a030, 0x8fbf3a, 0xb05cd6, 0xe86fa8, 0xd8d8d0, 0x5a8fd9];
export const PLAYER_COLOR = 0x2fc6c0;
