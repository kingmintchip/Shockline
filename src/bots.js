// Bots that play like people. The old bots read everyone's live position every frame and aimed
// like a turret. These are built as a little pipeline that mirrors a player:
//   eyes   - they see other players as they were a beat ago (DIFFICULTY.perceive), in a forward cone,
//            and only hear roughly where gunfire came from
//   memory - they chase a guess of where you went, give up after a while, and hold grudges
//   hand   - aim is a springy "hand" that flicks, overshoots and settles, re-reacting when you
//            reverse or jump, so the first shots of a fight often miss
//   habits - they strafe in runs, stand still for precise shots, look around, and each named bot
//            has a personality (BOT_PROFILES)
// Add ?botdebug to the URL to see a dot where each bot thinks its target is, and hit-rate stats in
// window.__botStats.
import * as THREE from '../vendor/three.module.js';
import { T, WEAPONS, DIFFICULTY, BOT_PROFILES, DEFAULT_PROFILE, MODES } from './config.js';
import { objectiveGoal, atObjective, carrying, O as OBJ } from './modes.js';
import { headHit, reach } from './funhouse.js';

// Holding the Live Wire, a bot fights like it has a club: close in and swing (game.js turns fire into a swing).
const CORE_DEF = { id: 'core', name: 'Live Wire', botRange: [0, 2.5], mode: 'semi', auto: true, zoom: 0, cooldown: MODES.wire.swingCooldown, priority: 0, mag: 1 };

const V3 = THREE.Vector3;
const rand = (a, b) => a + Math.random() * (b - a);
const clamp = (v, a, b) => Math.max(a, Math.min(b, v));
const wrapAngle = (a) => { while (a > Math.PI) a -= 2 * Math.PI; while (a < -Math.PI) a += 2 * Math.PI; return a; };
const yawTo = (from, x, z) => Math.atan2(-(x - from.x), -(z - from.z));

const DEBUG = typeof location !== 'undefined' && new URLSearchParams(location.search).has('botdebug');
const stats = { shots: 0, hits: 0, byWeapon: {} };
if (typeof window !== 'undefined') window.__botStats = stats;

// game.js hands us what we need: { G, settings, world: () => world, foes, blankInput, scene }
let ctx = null;
export function initBots(c) { ctx = c; }
const tier = () => DIFFICULTY[ctx.settings.difficulty] || DIFFICULTY.normal;

const _eye = new V3(), _fwd = new V3(), _p = new V3(), _v = new V3(), _c = new V3(), _d = new V3(), _aim = new V3();

// ---------------------------------------------------------------- eyes: everyone's recent positions
const HISTORY = 0.7; // seconds kept, more than the slowest perception delay plus a velocity window
const tracks = new Map(); // entity -> [{ t, x, y, z, h }]
function record(G) {
  for (const e of G.entities) {
    let h = tracks.get(e);
    if (!h) tracks.set(e, (h = []));
    if (!e.alive) { h.length = 0; continue; }
    const last = h[h.length - 1];
    // a respawn (or anything that jumps more than a few metres in a frame) starts a fresh track
    if (last && Math.abs(last.x - e.pos.x) + Math.abs(last.y - e.pos.y) + Math.abs(last.z - e.pos.z) > 6) h.length = 0;
    h.push({ t: G.time, x: e.pos.x, y: e.pos.y, z: e.pos.z, h: e.height });
    while (h.length > 2 && G.time - h[1].t > HISTORY) h.shift();
  }
  for (const e of tracks.keys()) if (!G.entities.includes(e)) tracks.delete(e);
}

// Where `o` was `delay` seconds ago and how it was moving then. Returns its height then.
function perceive(o, delay, outPos, outVel) {
  const h = tracks.get(o);
  if (!h || !h.length) { outPos.copy(o.pos); outVel.set(0, 0, 0); return o.height; }
  const t = ctx.G.time - delay;
  let i = h.length - 1;
  while (i > 0 && h[i].t > t) i--;
  const a = h[i], b = h[Math.min(i + 1, h.length - 1)];
  const f = b.t > a.t ? clamp((t - a.t) / (b.t - a.t), 0, 1) : 0;
  outPos.set(a.x + (b.x - a.x) * f, a.y + (b.y - a.y) * f, a.z + (b.z - a.z) * f);
  let j = i;
  while (j > 0 && a.t - h[j].t < 0.1) j--;
  const c = h[j], dt = a.t - c.t;
  if (dt > 0.02) outVel.set((a.x - c.x) / dt, (a.y - c.y) / dt, (a.z - c.z) / dt); else outVel.set(0, 0, 0);
  return a.h;
}

// ---------------------------------------------------------------- per-bot state
function brainOf(b) {
  if (!b.brain) {
    const base = b.name.split(' ')[0];
    b.brain = { persona: { ...DEFAULT_PROFILE, ...(BOT_PROFILES[b.name] || BOT_PROFILES[base] || {}) }, grudge: null, grudgeUntil: 0, grudgePos: new V3(), grudgeUsed: true, lf: -99 };
  }
  return b.brain;
}
function resetBrain(b) {
  const m = brainOf(b);
  Object.assign(m, {
    yawVel: 0, pitchVel: 0, tremYaw: 0, tremPitch: 0, tremYawT: 0, tremPitchT: 0, tremT: 0,
    lastTarget: null, lostAt: -99, frozenUntil: 0, wasFrozen: false, freezePos: new V3(), freezeVel: new V3(), freezeT: 0,
    lastPos: new V3(), lastVel: new V3(), seenVel: new V3(),
    plan: 'strafe', planUntil: 0, planStart: 0, planDir: Math.random() < 0.5 ? -1 : 1, planSpeed: 1,
    burstUntil: 0, pauseUntil: 0, noise: new V3(), noiseT: -99, noiseUsed: true,
    glanceUntil: 0, glanceOff: 0, nextGlance: ctx.G.time + rand(1.5, 4),
    holdUntil: 0, lookUntil: 0, lookBase: 0, lookStart: 0, goalKind: 'wander', nextSwap: 0, lf: b.lastFired,
    aimPoint: new V3(), engaged: false, lastHopHit: -99, sideDir: 1, sideUntil: 0, anchor: b.pos.clone(), anchorT: ctx.G.time, padT: -99,
  });
  b.target = null; b.targetVisible = false; b.path = null; b.lastSeenTime = -99;
}

function onDeath(b) {
  const m = brainOf(b), k = b.lastAttacker;
  // grudge: people go looking for whoever just killed them, optimal or not
  if (k && k !== b && k.alive && ctx.foes(b, k) && G().time - b.lastDamage < 1) {
    m.grudge = k; m.grudgeUntil = G().time + 8 + 25 * m.persona.aggression;
    m.grudgePos.copy(k.pos); m.grudgeUsed = false;
  }
}
const G = () => ctx.G;

// Called from applyDamage after any hit.
export function botHurt(target, attacker, o) {
  if (attacker?.isBot && attacker !== target && 'head' in o) { // a gun hit: count it once per shot
    const m = brainOf(attacker);
    if (m.hitShot !== attacker.lastFired) {
      m.hitShot = attacker.lastFired; stats.hits++;
      const w = stats.byWeapon[o.weapon] || (stats.byWeapon[o.weapon] = { shots: 0, hits: 0 }); w.hits++;
    }
  }
  if (target.isBot && attacker && attacker !== target && target.brain) {
    // you know roughly which way it came from, not the exact spot
    const m = target.brain, d = target.pos.distanceTo(attacker.pos), err = 1 + d * 0.15;
    m.noise.set(attacker.pos.x + rand(-err, err), attacker.pos.y, attacker.pos.z + rand(-err, err));
    m.noiseT = G().time; m.noiseUsed = false;
    if (!target.targetVisible) { target.lastSeenPos.copy(m.noise); target.lastSeenTime = G().time; }
  }
}

function hear(m, pos, dist) {
  if (G().time - m.noiseT < 1.5) return;
  const err = 1.5 + dist * 0.25;
  m.noise.set(pos.x + rand(-err, err), pos.y, pos.z + rand(-err, err));
  m.noiseT = G().time; m.noiseUsed = false;
}

// ---------------------------------------------------------------- main entry, once per frame
export function updateBots(dt) {
  const g = G();
  record(g);
  for (const b of g.entities) {
    if (!b.isBot) continue;
    if (!b.alive) { if (b._wasAlive) onDeath(b); b._wasAlive = false; continue; }
    if (!b._wasAlive) { resetBrain(b); b._wasAlive = true; }
    updateBot(b, dt);
    const m = b.brain;
    if (b.lastFired !== m.lf) { // a shot left the gun since last frame
      m.lf = b.lastFired; stats.shots++;
      const name = b.weapon.def.name, w = stats.byWeapon[name] || (stats.byWeapon[name] = { shots: 0, hits: 0 }); w.shots++;
    }
  }
  if (DEBUG) drawDebug(g);
}

function updateBot(b, dt) {
  const g = G(), D = tier(), m = b.brain, P = m.persona;
  const inp = b.input; Object.assign(inp, ctx.blankInput());
  const eye = b.eyePos(_eye);
  b.think -= dt;
  if (b.think <= 0) { b.think = rand(0.12, 0.2); scan(b, D, m, eye); }

  // hand tremor: a slow wander around the aim point
  m.tremT -= dt;
  if (m.tremT <= 0) { m.tremT = rand(0.25, 0.6); m.tremYawT = rand(-1, 1) * D.tremor * P.aim; m.tremPitchT = rand(-1, 1) * D.tremor * P.aim * 0.6; }
  const tk = Math.min(1, dt * 5);
  m.tremYaw += (m.tremYawT - m.tremYaw) * tk; m.tremPitch += (m.tremPitchT - m.tremPitch) * tk;

  const t = b.target;
  // a bot that has spotted you but not reacted yet keeps doing whatever it was doing
  m.engaged = !!(t && t.alive && b.targetVisible && g.time >= b.reactAt);
  if (m.engaged) fight(b, t, D, m, P, eye, dt);
  else roam(b, D, m, P, eye, dt);
}

// ---------------------------------------------------------------- eyes: who can I see?
function scan(b, D, m, eye) {
  const g = G(), world = ctx.world();
  const fwd = b.aimDir(_fwd);
  const busy = b.target && b.targetVisible;
  let best = null, bestScore = Infinity;
  for (const o of g.entities) {
    if (!ctx.foes(b, o) || !o.alive) continue;
    const h = perceive(o, D.perceive, _p, _v);
    const chest = _c.set(_p.x, _p.y + h * 0.7, _p.z);
    const dist = eye.distanceTo(chest);
    if (dist > 80) continue;
    const cos = _d.subVectors(chest, eye).normalize().dot(fwd);
    const isTarget = o === b.target;
    // tunnel vision: keep tracking the one you are fighting, but others must be well inside your view
    const half = isTarget ? Math.min(Math.PI * 0.9, D.vision * 0.75) : busy ? D.vision * 0.25 : D.vision / 2;
    const hitBy = b.lastAttacker === o && g.time - b.lastDamage < 1.2;
    if (!(cos > Math.cos(half) || dist < 3 || hitBy)) {
      if (!busy && g.time - o.lastFired < 0.4 && dist < 35) hear(m, o.pos, dist);
      continue;
    }
    if (!world.sight(eye, chest)) continue;   // walls and Kosmograd's engine smoke
    const grudge = o === m.grudge && g.time < m.grudgeUntil;
    const score = dist - (isTarget ? 12 : 0) - (o.shield <= 0 ? 5 : 0) - (grudge ? 8 : 0) + (cos < 0.5 ? 6 : 0);
    if (score < bestScore) { bestScore = score; best = o; }
  }
  if (best !== b.target) {
    const regained = best && best === m.lastTarget && g.time - m.lostAt < 1.2; // ducked behind a pillar and back
    if (b.targetVisible && !best) m.lostAt = g.time;
    b.target = best;
    if (best) {
      b.reactAt = g.time + rand(D.react[0], D.react[1]) * m.persona.react * (regained ? 0.45 : 1);
      b.aimHead = Math.random() < D.headChance;
      m.burstUntil = 0; m.pauseUntil = 0; m.frozenUntil = 0; m.wasFrozen = false; m.lastTarget = best;
      perceive(best, D.perceive, m.lastPos, m.lastVel);
    }
  } else if (b.targetVisible && !best) m.lostAt = g.time;
  b.targetVisible = !!best;
  if (best) {
    perceive(best, D.perceive, _p, _v);
    b.lastSeenPos.copy(_p); m.seenVel.copy(_v); b.lastSeenTime = g.time;
    b.path = null; m.holdUntil = 0; m.lookUntil = 0;
  }
}

// ---------------------------------------------------------------- hand: springy aim
function aimSpring(b, m, wantYaw, wantPitch, D, P, dt, speedMul = 1) {
  const w = D.aimFreq * speedMul, z = clamp(D.aimDamp / P.overshoot, 0.35, 0.95), max = D.aimMaxSpeed * speedMul;
  const steps = Math.max(1, Math.ceil(dt * 120)), h = dt / steps; // fixed small steps: same feel at any frame rate
  for (let i = 0; i < steps; i++) {
    const ey = wrapAngle(wantYaw - b.yaw), ep = wantPitch - b.pitch;
    m.yawVel += (w * w * ey - 2 * z * w * m.yawVel) * h;
    m.pitchVel += (w * w * ep - 2 * z * w * m.pitchVel) * h;
    const s = Math.hypot(m.yawVel, m.pitchVel);
    if (s > max) { m.yawVel *= max / s; m.pitchVel *= max / s; }
    b.yaw = wrapAngle(b.yaw + m.yawVel * h);
    b.pitch = clamp(b.pitch + m.pitchVel * h, -1.4, 1.4);
  }
}

const isPrecise = (def) => !!def.scope || def.id === 'marksman';

// ---------------------------------------------------------------- fighting
function fight(b, t, D, m, P, eye, dt) {
  const g = G(), inp = b.input, w = b.weapon, def = carrying(b) ? CORE_DEF : w.def;
  const h = perceive(t, D.perceive, _p, _v);

  // Surprise: when the target reverses, stops, starts or jumps, keep aiming along the old line
  // for a moment before correcting. This is what lets a good strafe or jump beat a bot.
  if (g.time >= m.frozenUntil) {
    if (m.wasFrozen) { m.wasFrozen = false; m.lastVel.copy(_v); m.lastPos.copy(_p); }
    const sp = Math.hypot(_v.x, _v.z), lsp = Math.hypot(m.lastVel.x, m.lastVel.z);
    const reversed = sp > 2 && lsp > 2 && (_v.x * m.lastVel.x + _v.z * m.lastVel.z) / (sp * lsp) < 0.2;
    const startStop = (sp > 3 && lsp < 0.8) || (sp < 0.8 && lsp > 3);
    const hopped = _v.y - m.lastVel.y > 3.5;
    if (reversed || startStop || hopped) {
      m.frozenUntil = g.time + D.surprise * P.react * rand(0.8, 1.2); m.wasFrozen = true;
      m.freezePos.copy(m.lastPos); m.freezeVel.copy(m.lastVel); m.freezeT = g.time;
    } else { m.lastVel.copy(_v); m.lastPos.copy(_p); }
  }
  if (g.time < m.frozenUntil) {
    const k = g.time - m.freezeT;
    _aim.set(m.freezePos.x + m.freezeVel.x * k, m.freezePos.y, m.freezePos.z + m.freezeVel.z * k);
  } else {
    const lead = D.lead * D.perceive; // better players partly make up for their own reaction lag
    _aim.set(_p.x + _v.x * lead, _p.y, _p.z + _v.z * lead);
  }
  _aim.y += b.aimHead && t.shield <= 0 ? headHit(h)[0] : h * 0.62; // headHit: Big Head moves the head up
  m.aimPoint.copy(_aim);

  const dx = _aim.x - eye.x, dy = _aim.y - eye.y, dz = _aim.z - eye.z, hd = Math.hypot(dx, dz), dist = Math.hypot(hd, dy);
  const trueYaw = Math.atan2(-dx, -dz), truePitch = Math.atan2(dy, hd);
  aimSpring(b, m, trueYaw + m.tremYaw, truePitch + m.tremPitch, D, P, dt);
  const err = Math.hypot(wrapAngle(trueYaw - b.yaw), truePitch - b.pitch);

  // weapon choice: people swap late and only when the gun is clearly wrong
  if (g.time > m.nextSwap && b.weapons.length > 1) {
    m.nextSwap = g.time + rand(D.swapDelay[0], D.swapDelay[1]);
    const other = b.weapons[1 - b.cur], [lo, hi] = def.botRange, [olo, ohi] = other.def.botRange;
    const otherFits = dist >= olo && dist <= ohi && other.mag + other.reserve > 0;
    const empty = w.mag + w.reserve === 0 && other.mag + other.reserve > 0;
    if (empty || ((dist < lo * 0.7 || dist > hi * 1.3) && otherFits)) inp.swap = true;
  }

  // movement plan: strafe runs, standing shots, pushing in or backing off
  if (g.time > m.planUntil) newPlan(b, m, D, P, def);
  const [lo, hi] = def.botRange, pref = clamp(P.range, 0.5, 1.5);
  let fx = 0, fz = 0;
  if (m.plan === 'strafe') fx = m.planDir * m.planSpeed;
  else if (m.plan === 'push' && dist > Math.max(lo, 4) * 1.3) fz = 0.8;
  if (dist > hi * Math.min(1, pref)) fz = 1;
  else if (dist < lo * pref) fz = -1;
  if (b.health < T.maxHealth * 0.4 && b.shield <= 0 && P.aggression < 0.6) fz = -1; // hurt and cautious: back off
  for (const gr of g.grenades) { // a grenade at your feet: get away from it
    if (gr.owner === b || gr.pos.distanceTo(b.pos) > 5) continue;
    const side = (gr.pos.x - b.pos.x) * Math.cos(b.yaw) - (gr.pos.z - b.pos.z) * Math.sin(b.yaw); // + means it's on our right
    fz = -1; fx = side > 0 ? -1 : 1; break;
  }
  if (m.plan === 'strafe' && b.onGround && Math.hypot(b.vel.x, b.vel.z) < 0.5 && g.time - m.planStart > 0.25) m.planDir *= -1; // ran into a wall
  // Hill Hop / a loose Live Wire: keep fighting, but work your way onto the objective while you do
  if (((OBJ.kind === 'hill' && !atObjective(b)) || (OBJ.kind === 'wire' && !OBJ.carrier)) && P.aggression > 0.2) {
    const dx = OBJ.pos.x - b.pos.x, dz = OBJ.pos.z - b.pos.z, d = Math.hypot(dx, dz);
    if (d < 22 && d > 0.1) {
      const sy = Math.sin(b.yaw), cy = Math.cos(b.yaw), ux = dx / d, uz = dz / d;
      fx = clamp(fx * 0.4 + (cy * ux - sy * uz), -1, 1); fz = clamp(fz * 0.4 + (-sy * ux - cy * uz), -1, 1);
    }
  }
  // stuck in the coolant or a pit mid-fight: head for the nearest dry ground
  if (ctx.world().inWater(b.pos) && P.aggression < 0.9 && !(OBJ.kind === 'hill' && atObjective(b))) {
    const dry = dryWay(b);
    if (dry) {
      const sy = Math.sin(b.yaw), cy = Math.cos(b.yaw);
      fx = clamp(fx * 0.3 + (cy * dry.x - sy * dry.z), -1, 1); fz = clamp(fz * 0.3 + (-sy * dry.x - cy * dry.z), -1, 1);
    }
  }
  inp.fx = fx; inp.fz = fz;
  const standing = fx === 0 && fz === 0;
  fightHop(b, m, D, P, def, standing, dt);
  unstick(b, inp, dt);
  if (def.zoom >= 3 && dist > 15 && standing) inp.zoom = true;

  // shooting: start once the aim is close, not perfect, so the opening shots often miss
  // the Ion Cleaver only swings once a lunge can land; nobody fires a rocket at their own feet
  const holdFire = (def.melee && dist > def.lungeRange) || (def.projectile === 'rocket' && dist < 4)
    || (def.projectile === 'swarm' && (dist < 5 || b.lockT < def.lockTime)); // the Swarm Pod waits for its lock
  if (err < D.fireCone && dist < hi * 1.4 && g.time >= m.pauseUntil && !holdFire) {
    if (def.mode === 'auto' && dist > 10) { // tap-fire at range instead of holding the trigger
      if (!m.burstUntil) m.burstUntil = g.time + rand(0.35, 0.8);
      if (g.time < m.burstUntil) inp.fire = true;
      else { m.burstUntil = 0; m.pauseUntil = g.time + rand(0.15, 0.35); }
    } else if (def.auto) inp.fire = true;
    else if (g.time >= b.nextSemi) { inp.fire = true; b.nextSemi = g.time + def.cooldown + rand(0, D.semiDelay); }
  }
  if (dist < T.meleeRange * reach().reach + 0.5) inp.melee = true; // Big Hands reach further
  if (b.grenades > 0 && dist > 8 && dist < 24 && g.time > b.nextGrenade) {
    if (Math.random() < D.grenadeChance * (0.6 + P.aggression * 0.8)) inp.grenade = true;
    b.nextGrenade = g.time + rand(4, 8);
  }
  if (w.mag === 0) inp.reload = true;
}

// People hop in fights: when they get hit, when they change strafe direction, and now and then just because.
// Precise shooters standing still for a shot don't.
function fightHop(b, m, D, P, def, standing, dt) {
  const g = G(), inp = b.input;
  if (!b.onGround || (standing && isPrecise(def)) || inp.zoom) return;
  const hit = g.time - b.lastDamage < 0.5 && b.lastDamage > m.lastHopHit;
  let rate = D.fightHop * clamp(P.strafe, 0.4, 1.6);
  if (hit) rate *= 3;
  if (ctx.world().inWater(b.pos)) rate *= 3;
  if (Math.random() < rate * dt) { inp.jump = true; if (hit) m.lastHopHit = b.lastDamage; }
}

// Unit vector (x, z) toward the nearest dry navigation point, or null.
function dryWay(b) {
  const world = ctx.world();
  let best = null, bd = 64;
  for (const n of world.nodes) {
    if (n.water || n.pad) continue;
    const d = (n.x - b.pos.x) ** 2 + (n.z - b.pos.z) ** 2;
    if (d < bd && n.y - b.pos.y < 1.6) { bd = d; best = n; }
  }
  if (!best) return null;
  const l = Math.sqrt(bd) || 1;
  return { x: (best.x - b.pos.x) / l, z: (best.z - b.pos.z) / l };
}

function newPlan(b, m, D, P, def) {
  const g = G();
  m.planStart = g.time; m.planUntil = g.time + rand(0.8, 2.0);
  if (isPrecise(def) && Math.random() < D.stopToFire) { m.plan = 'stand'; return; }
  if (Math.random() < clamp(D.strafe * P.strafe, 0, 0.95)) {
    m.plan = 'strafe';
    const flip = Math.random() < 0.6;
    if (flip) m.planDir *= -1;
    m.planSpeed = rand(0.55, 1);
    if (Math.random() < D.jumpChance * (flip ? 2.5 : 1)) b.input.jump = true; // jump-strafe on a direction change
  } else m.plan = Math.random() < P.aggression ? 'push' : 'stand';
}

// ---------------------------------------------------------------- roaming, hunting, holding angles
function roam(b, D, m, P, eye, dt) {
  const g = G(), world = ctx.world(), inp = b.input, w = b.weapon, def = w.def;
  let wantYaw = b.yaw, wantPitch = 0, speed = 0.8;

  // heard something (or got shot from somewhere): turn that way after a beat, maybe go check it out
  const sinceNoise = g.time - m.noiseT;
  const noiseActive = sinceNoise > 0.3 && sinceNoise < 2.5 && !b.targetVisible;
  if (!m.noiseUsed && sinceNoise > 0.3 && !b.targetVisible) {
    m.noiseUsed = true;
    if (Math.random() < 0.3 + P.aggression * 0.6) { b.lastSeenPos.copy(m.noise); b.lastSeenTime = g.time; m.seenVel.set(0, 0, 0); b.path = null; m.holdUntil = 0; m.lookUntil = 0; }
  }

  if (g.time < m.holdUntil || g.time < m.lookUntil) {
    // holding an angle or checking a spot: sweep the view slowly
    const k = g.time - m.lookStart;
    wantYaw = m.lookBase + Math.sin(k * 1.3) * (g.time < m.holdUntil ? 0.7 : 1.4);
    wantPitch = Math.sin(k * 0.7) * 0.06;
    if (g.time < m.holdUntil && def.zoom >= 3) inp.zoom = true;
  } else if (finalApproach(b, m, g)) {
    // the nav graph ends near the objective, not on it: walk (or hop) the last few metres straight in
    const t = m.objPoint, rel = wrapAngle(yawTo(b.pos, t.x, t.z) - b.yaw);
    wantYaw = yawTo(b.pos, t.x, t.z);
    inp.fz = Math.cos(rel); inp.fx = -Math.sin(rel);
    if (t.y > b.pos.y + 0.6 && Math.hypot(t.x - b.pos.x, t.z - b.pos.z) < 3) inp.jump = true;
  } else {
    if (world.gooDanger?.() && world.inVat(b.pos) && m.goalKind !== 'flee') {
      // Whirligig: the klaxon is going or the vat is flooded: climb out by the nearest dry ground
      let best = null, bd = Infinity;
      for (const n of world.nodes) {
        if (world.inVat(n) || n.y < -0.5) continue;
        const d = (n.x - b.pos.x) ** 2 + (n.z - b.pos.z) ** 2; if (d < bd) { bd = d; best = n; }
      }
      b.path = world.findPath(world.nearestNode(b.pos), best); b.pathIdx = 0; b.goalUntil = g.time + 6; m.goalKind = 'flee';
    }
    if (!b.path || b.pathIdx >= b.path.length || g.time > b.goalUntil) {
      if (b.path && b.pathIdx >= b.path.length) arrived(b, m, P, def);
      if (g.time >= m.holdUntil && g.time >= m.lookUntil) pickGoal(b, D, m, P);
    }
    if (b.path && b.pathIdx < b.path.length) {
      let n = world.nodes[b.path[b.pathIdx]];
      // a lift or jump pad counts as passed once it has thrown us, not when we are merely near it
      while (n && (n.pad ? !b.onGround && b.vel.y > 4 : Math.hypot(n.x - b.pos.x, n.z - b.pos.z) < 0.9 && Math.abs(n.y - b.pos.y) < 1.2)) {
        if (n.pad) m.padT = g.time;
        b.pathIdx++; n = b.pathIdx < b.path.length ? world.nodes[b.path[b.pathIdx]] : null;
      }
      // knocked off the route (a blast, a fall, a shove): plan again from here rather than walk at a wall
      // (or dropped below it: a step too high to hop back up)
      if (n && b.onGround && !n.pad && (Math.hypot(n.x - b.pos.x, n.z - b.pos.z) > 4.5 || n.y - b.pos.y > 1.6)) { b.path = null; n = null; }
      if (n) {
        const hd = Math.hypot(n.x - b.pos.x, n.z - b.pos.z), moveYaw = yawTo(b.pos, n.x, n.z);
        // look a little further down the path than the next step, like someone walking a route
        const ahead = world.nodes[b.path[Math.min(b.path.length - 1, b.pathIdx + 2)]];
        wantYaw = ahead ? yawTo(b.pos, ahead.x, ahead.z) : moveYaw;
        // move toward the next step relative to where we are looking (so glances don't steer us)
        const rel = wrapAngle(moveYaw - b.yaw);
        inp.fz = Math.cos(rel); inp.fx = -Math.sin(rel);
        if (Math.abs(rel) > 1.2) { inp.fz *= 0.5; inp.fx *= 0.5; }
        if (n.y > b.pos.y + 0.6 && hd < 2.2 && !n.pad) inp.jump = true;   // hop up a ledge (a lift does the lifting itself)
        if (n.pad && hd < 1.5) { inp.fz *= 0.7; inp.fx *= 0.7; }               // ease onto a pad so we don't overrun it
        // bunny hop now and then on a long straight run, like people do
        if (b.onGround && !world.inWater(b.pos) && Math.abs(rel) < 0.3 && hd > 1.5 && Math.random() < D.routeHop * dt) inp.jump = true;
      }
    }
    // glance around now and then instead of staring down the path
    if (g.time > m.nextGlance) { m.glanceOff = rand(0.5, 1.1) * (Math.random() < 0.5 ? -1 : 1); m.glanceUntil = g.time + rand(0.4, 0.9); m.nextGlance = g.time + rand(2, 5); }
    if (g.time < m.glanceUntil) wantYaw += m.glanceOff;
  }
  if (noiseActive) { wantYaw = yawTo(b.pos, m.noise.x, m.noise.z); speed = 1; }
  if (b.targetVisible && b.target) speed = 0.6; // spotted something, still processing it
  aimSpring(b, m, wantYaw, wantPitch, D, P, dt, speed);

  unstick(b, inp, dt);
  if (w.mag < def.mag * 0.5 && w.reserve > 0 && g.time - b.lastSeenTime > 1.5) inp.reload = true;
  if (b.weapons.length > 1 && g.time > m.nextSwap) { // out of a fight: switch to the gun you like best
    m.nextSwap = g.time + 3;
    const other = b.weapons[1 - b.cur], score = (x) => x.def.priority + (x.def.id === P.fav ? 2 : 0) - (x.mag + x.reserve === 0 ? 10 : 0);
    if (score(other) > score(w)) inp.swap = true;
  }
}

// Pushing but going nowhere (a wall lip, a ledge, another player, the coolant's edge): hop, then try sideways,
// then give up on this route. Measured by ground covered, not speed, so hopping in place still counts as stuck.
// Wading is slow, so in water a bot hops for the edge much sooner.
function unstick(b, inp, dt) {
  const m = b.brain, g = G(), pushing = Math.abs(inp.fz) > 0.4 || Math.abs(inp.fx) > 0.4, wet = ctx.world().inWater(b.pos);
  const moved = Math.hypot(b.pos.x - m.anchor.x, b.pos.z - m.anchor.z) > 1;
  const running = m.engaged && Math.hypot(b.vel.x, b.vel.z) > 1.5; // a strafe run turning round isn't stuck
  if (!pushing || moved || running || g.time - m.padT < 1.8) { m.anchor.copy(b.pos); m.anchorT = g.time; } // (a lift or pad throwing us isn't stuck)
  const stuck = b.stuckT = g.time - m.anchorT;
  if (stuck > (wet ? 0.25 : 0.5)) inp.jump = true;
  if (stuck > 1.2) { // sidestep while hopping, in case it's a corner or a body in the way
    if (g.time > m.sideUntil) { m.sideDir = Math.random() < 0.5 ? -1 : 1; m.sideUntil = g.time + 0.7; }
    inp.fx = m.sideDir; inp.fz *= 0.3;
  }
  if (stuck > 2.5) { b.path = null; m.anchor.copy(b.pos); m.anchorT = g.time; }
}

// reached the end of a route
function arrived(b, m, P, def) {
  const g = G();
  m.lookStart = g.time; m.lookBase = b.yaw;
  if (m.goalKind === 'hunt' || m.goalKind === 'grudge') { // not here: look around, then give up
    m.lookUntil = g.time + rand(1.5, 3);
    b.lastSeenTime = -99;
  } else if (Math.random() < P.camper * (isPrecise(def) ? 1.6 : 0.7)) {
    m.holdUntil = g.time + rand(3, 7); // hold this angle for a bit
    m.lookBase = b.yaw + Math.PI; // face back the way we came: that's where people come from
  }
  b.path = null;
}

function finalApproach(b, m, g) {
  if (m.goalKind !== 'obj' || !m.objPoint || !b.path || b.pathIdx < b.path.length || g.time > b.goalUntil) return false;
  if (OBJ.kind === 'wire') { const live = objectiveGoal(b); if (!live) return false; m.objPoint.copy(live); }
  const d = Math.hypot(m.objPoint.x - b.pos.x, m.objPoint.z - b.pos.z);
  const escort = OBJ.kind === 'wire' && OBJ.carrier && !ctx.foes(b, OBJ.carrier); // walk with them, not into them
  return d > (escort ? 3 : 0.5) && d < 9 && !atObjective(b);
}

function pickGoal(b, D, m, P) {
  const g = G(), world = ctx.world();
  let goal = null;
  m.goalKind = 'wander';
  const obj = objectiveGoal(b);
  if (obj && Math.random() < (OBJ.kind === 'hill' ? 0.6 + P.aggression * 0.3 : 0.85)) {
    // play the objective: head for the hill (a random spot inside it once there), the core, or the carrier
    const r = OBJ.kind === 'hill' ? MODES.hill.radius * 0.6 : 0;
    goal = _c.set(obj.x + rand(-r, r), obj.y, obj.z + rand(-r, r)); m.goalKind = 'obj';
    (m.objPoint || (m.objPoint = new V3())).copy(goal);
  } else if (g.time - b.lastSeenTime < D.memory * (0.6 + P.aggression)) {
    // chase a guess of where they went, not their true position
    _d.set(m.seenVel.x, 0, m.seenVel.z).multiplyScalar(0.8);
    if (_d.length() > 6) _d.setLength(6);
    goal = _c.copy(b.lastSeenPos).add(_d); m.goalKind = 'hunt';
  } else if (!m.grudgeUsed && m.grudge?.alive && g.time < m.grudgeUntil && Math.random() < 0.25 + P.aggression * 0.5) {
    m.grudgeUsed = true; // go back to where they got me
    goal = _c.copy(m.grudgePos).add(_d.set(rand(-5, 5), 0, rand(-5, 5))); m.goalKind = 'grudge';
  } else if (Math.random() < 0.65) {
    const minPri = Math.min(...b.weapons.map((w) => w.def.priority));
    let bd = Infinity;
    for (const p of g.pickups) {
      if (!p.available) continue;
      let want = false, bonus = 0;
      if (p.kind === 'weapon') {
        const owned = b.weapons.some((w) => w.def.id === p.weapon);
        want = !owned && (WEAPONS[p.weapon].priority > minPri || p.weapon === P.fav);
        if (p.weapon === P.fav) bonus = 25;
      } else if (p.kind === 'health') want = b.health < T.maxHealth * 0.7;
      else if (p.kind === 'grenade') want = b.grenades < 2;
      if (!want) continue;
      const d = p.base.distanceTo(b.pos) - bonus;
      if (d < bd) { bd = d; goal = p.base; m.goalKind = 'pickup'; }
    }
  }
  if (!goal) { const n = world.nodes[Math.floor(Math.random() * world.nodes.length)]; goal = new V3(n.x, n.y, n.z); }
  b.path = world.findPath(world.nearestNode(b.pos), world.nearestNode(goal));
  if (!b.path && m.goalKind !== 'wander') { // can't get there from here: wander instead of standing still re-planning every frame
    const n = world.nodes[Math.floor(Math.random() * world.nodes.length)];
    b.path = world.findPath(world.nearestNode(b.pos), n); m.goalKind = 'wander';
  }
  b.pathIdx = 0; b.goalUntil = g.time + (m.goalKind === 'obj' ? (OBJ.kind === 'wire' ? 2.5 : 6) : 14); // moving targets: re-plan often
}

// ---------------------------------------------------------------- ?botdebug
const dots = new Map();
function drawDebug(g) {
  for (const b of g.entities) {
    if (!b.isBot) continue;
    let d = dots.get(b);
    if (!d) {
      d = new THREE.Mesh(new THREE.SphereGeometry(0.12, 8, 6), new THREE.MeshBasicMaterial({ color: b.color, depthTest: false }));
      d.renderOrder = 999; ctx.scene.add(d); dots.set(b, d);
    }
    d.visible = !!(b.alive && b.brain?.engaged);
    if (d.visible) d.position.copy(b.brain.aimPoint);
  }
  for (const [b, d] of dots) if (!g.entities.includes(b)) { ctx.scene.remove(d); dots.delete(b); }
}
