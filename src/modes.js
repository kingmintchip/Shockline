// Objective modes: Hill Hop and Live Wire, free-for-all or team. Slayer needs nothing from here.
// The host (or a solo game) runs the rules in updateObjective; party clients only draw what the snapshots say.
//   Hill Hop  - a zone sits somewhere on the map and hops to a new spot every MODES.hill.moveEvery seconds.
//               Stand in it with no enemies inside to score.
//   Live Wire - one charged core. Hold it to score. The carrier swings it instead of shooting.
import * as THREE from '../vendor/three.module.js';
import { MODES } from './config.js';

const V3 = THREE.Vector3;
const HILL = MODES.hill, WIRE = MODES.wire;

// game.js hands us { G, scene, world: () => world, foes, dropPos, teamColors, authority: () => bool }
let ctx = null;
export function initModes(c) { ctx = c; }

// Everything about the current objective. kind: 'slayer' | 'hill' | 'wire'.
export const O = {
  kind: 'slayer', pos: new V3(), home: new V3(), spots: [], idx: 0, moveAt: 0,
  owner: -1,        // hill: id of the scoring player (FFA) or team number (team), -1 nobody, -2 contested
  carrier: null,    // wire: entity holding the core
  returnAt: 0,      // wire: when a dropped core goes back home
  meshes: [],
};

export const isObjective = () => O.kind !== 'slayer';
export const carrying = (e) => O.kind === 'wire' && !!e && O.carrier === e;
export const limit = (team) => (O.kind === 'slayer' ? null : team ? MODES[O.kind].teamLimit : MODES[O.kind].ffaLimit);
export const modeTitle = (kind, team) => (kind === 'slayer' ? (team ? 'Team Slayer' : 'Free-for-all') : `${team ? 'Team ' : ''}${MODES[kind].name}`);

export function clearObjective() {
  for (const m of O.meshes) ctx.scene.remove(m);
  O.meshes = []; O.kind = 'slayer'; O.carrier = null; O.owner = -1; O.spots = []; O.hill = O.core = null;
}

// Called once a match's map and entities exist, on the host and on clients.
export function setupObjective(kind) {
  clearObjective();
  O.kind = MODES[kind] && kind !== 'slayer' ? kind : 'slayer';
  if (O.kind === 'slayer') return;
  const world = ctx.world();
  if (O.kind === 'hill') {
    O.spots = hillSpots(world);
    O.idx = Math.floor(Math.random() * O.spots.length);
    O.pos.copy(O.spots[O.idx]); O.moveAt = ctx.G.time + HILL.moveEvery; O.owner = -1;
    O.hill = hillMesh(); O.meshes.push(O.hill);
  } else {
    O.home.copy(coreHome(world)); O.pos.copy(O.home); O.carrier = null; O.returnAt = Infinity;
    O.core = coreMesh(); O.meshes.push(O.core);
  }
  for (const m of O.meshes) ctx.scene.add(m);
}

// Hill spots: the map's pickup spots (they sit in the places people fight over), spread out.
function hillSpots(world) {
  const pts = world.pickupSpots.map((s) => ctx.dropPos(s.pos));
  if (!pts.length) pts.push(...world.spawns.map((s) => ctx.dropPos(s.pos)));
  const out = [];
  for (const p of pts) if (!out.some((q) => q.distanceTo(p) < 6)) out.push(p);
  return out;
}
// The core starts at the pickup spot nearest the middle of all the spawns.
function coreHome(world) {
  const c = new V3();
  for (const s of world.spawns) c.add(s.pos);
  c.multiplyScalar(1 / Math.max(1, world.spawns.length));
  let best = null, bd = Infinity;
  for (const s of world.pickupSpots) { const d = s.pos.distanceTo(c); if (d < bd) { bd = d; best = s.pos; } }
  return ctx.dropPos(best || c);
}

const inHill = (e) => {
  const dx = e.pos.x - O.pos.x, dz = e.pos.z - O.pos.z, dy = e.pos.y - O.pos.y;
  return dx * dx + dz * dz <= HILL.radius * HILL.radius && dy > -1 && dy < HILL.height;
};

// Host rules, once per sim step. Returns true when someone has won.
export function updateObjective(dt) {
  const G = ctx.G, team = G.mode === 'team';
  if (O.kind === 'hill') {
    if (G.time >= O.moveAt) hopHill();
    const inside = G.entities.filter((e) => e.alive && inHill(e));
    const sides = new Set(inside.map((e) => (team ? e.team : e.id)));
    O.owner = sides.size === 1 ? [...sides][0] : sides.size ? -2 : -1;
    if (O.owner >= 0) {
      for (const e of inside) e.score += dt;
      if (team) G.teamScore[O.owner] += dt;
    }
  } else if (O.kind === 'wire') {
    const c = O.carrier;
    if (c && (!c.alive || !G.entities.includes(c))) dropCore(c);
    if (O.carrier) {
      O.carrier.score += dt;
      if (team) G.teamScore[O.carrier.team] += dt;
      O.pos.copy(O.carrier.pos);
    } else {
      if (G.time >= O.returnAt) { O.pos.copy(O.home); O.returnAt = Infinity; ctx.announce('The Live Wire reset'); }
      for (const e of G.entities) {
        if (!e.alive) continue;
        const dx = e.pos.x - O.pos.x, dz = e.pos.z - O.pos.z, dy = O.pos.y - e.pos.y;
        if (dx * dx + dz * dz <= WIRE.reach * WIRE.reach && dy > -0.8 && dy < 2) { takeCore(e); break; }
      }
    }
  } else return false;
  const lim = limit(team);
  return team ? G.teamScore.some((x) => x >= lim) : G.entities.some((e) => e.score >= lim);
}

function hopHill() {
  const G = ctx.G, from = O.spots[O.idx];
  const far = O.spots.map((p, i) => i).filter((i) => i !== O.idx && O.spots[i].distanceTo(from) >= HILL.minHop);
  const pool = far.length ? far : O.spots.map((p, i) => i).filter((i) => i !== O.idx);
  if (pool.length) O.idx = pool[Math.floor(Math.random() * pool.length)];
  O.pos.copy(O.spots[O.idx]); O.moveAt = G.time + HILL.moveEvery;
  ctx.announce('The hill moved');
}
function takeCore(e) {
  O.carrier = e; O.returnAt = Infinity;
  e.reloading = false; e.burstLeft = 0;
  ctx.announce(`${e.name} has the Live Wire`, e);
}
function dropCore(e) {
  O.carrier = null;
  O.pos.copy(ctx.dropPos(e.pos));
  O.returnAt = ctx.G.time + WIRE.returnAfter;
}

// ---------------------------------------------------------------- network
export function objSnap() {
  if (O.kind === 'slayer') return null;
  const r = (v) => Math.round(v * 100) / 100;
  return [r(O.pos.x), r(O.pos.y), r(O.pos.z), O.kind === 'hill' ? O.owner : O.carrier ? O.carrier.id : -1, O.kind === 'hill' ? Math.round(O.moveAt - ctx.G.time) : 0];
}
export function applyObjSnap(s) {
  if (!s || O.kind === 'slayer') return;
  O.pos.set(s[0], s[1], s[2]);
  if (O.kind === 'hill') { O.owner = s[3]; O.moveAt = ctx.G.time + s[4]; }
  else O.carrier = s[3] >= 0 ? ctx.G.entities.find((e) => e.id === s[3]) || null : null;
}

// ---------------------------------------------------------------- bots
// Where a bot should head for the objective, or null to play its normal game.
export function objectiveGoal(b) {
  if (O.kind === 'hill') return O.pos;
  if (O.kind === 'wire') {
    if (O.carrier === b) return null;     // got it: roam and stay alive
    if (O.carrier && !ctx.foes(b, O.carrier)) return O.carrier.pos; // escort a teammate
    return O.pos;                          // grab it, or hunt whoever has it
  }
  return null;
}
// True when the bot is already where the objective wants it.
export const atObjective = (b) => (O.kind === 'hill' ? inHill(b) : O.kind === 'wire' ? O.carrier === b : true);

// ---------------------------------------------------------------- visuals
function hillMesh() {
  const g = new THREE.Group();
  const wall = new THREE.Mesh(new THREE.CylinderGeometry(HILL.radius, HILL.radius, HILL.height, 40, 1, true),
    new THREE.MeshBasicMaterial({ color: HILL.color, transparent: true, opacity: 0.16, side: THREE.DoubleSide, depthWrite: false, blending: THREE.AdditiveBlending }));
  wall.position.y = HILL.height / 2;
  const ring = new THREE.Mesh(new THREE.RingGeometry(HILL.radius - 0.18, HILL.radius, 48),
    new THREE.MeshBasicMaterial({ color: HILL.color, transparent: true, opacity: 0.9, side: THREE.DoubleSide, depthWrite: false }));
  ring.rotation.x = -Math.PI / 2; ring.position.y = 0.04;
  const beam = new THREE.Mesh(new THREE.CylinderGeometry(0.12, 0.12, 40, 8, 1, true),
    new THREE.MeshBasicMaterial({ color: HILL.color, transparent: true, opacity: 0.35, depthWrite: false, blending: THREE.AdditiveBlending }));
  beam.position.y = 20;
  g.add(wall, ring, beam); g.userData = { wall, ring, beam };
  return g;
}
// The Live Wire itself: a hot ball in a spinning cage with little bolts crawling over it.
// Used for the core on the floor, in a carrier's hand and as your first-person view model.
export function coreModel(scale = 1, light = true) {
  const g = new THREE.Group();
  const ball = new THREE.Mesh(new THREE.IcosahedronGeometry(0.32, 3), new THREE.MeshBasicMaterial({ color: WIRE.color }));
  const shell = new THREE.Mesh(new THREE.IcosahedronGeometry(0.5, 1), new THREE.MeshBasicMaterial({ color: WIRE.color, wireframe: true, transparent: true, opacity: 0.6 }));
  const halo = new THREE.Mesh(new THREE.SphereGeometry(0.62, 16, 12), new THREE.MeshBasicMaterial({ color: WIRE.color, transparent: true, opacity: 0.12, blending: THREE.AdditiveBlending, depthWrite: false }));
  const N = 5, SEG = 6; // crawling sparks: N little bolts, rebuilt every frame
  const sparks = new THREE.LineSegments(new THREE.BufferGeometry().setAttribute('position', new THREE.BufferAttribute(new Float32Array(N * SEG * 2 * 3), 3)),
    new THREE.LineBasicMaterial({ color: 0xffffff, transparent: true, opacity: 0.9, blending: THREE.AdditiveBlending, depthWrite: false }));
  sparks.frustumCulled = false;
  g.add(ball, shell, halo, sparks);
  if (light) { const glow = new THREE.PointLight(WIRE.color, 6, 7, 1.6); g.add(glow); g.userData.glow = glow; }
  g.scale.setScalar(scale);
  Object.assign(g.userData, { ball, shell, halo, sparks, N, SEG });
  return g;
}
// Spin the cage and re-draw the sparks. charge 0..1: idle crackle up to a full flare when swinging.
export function animateCore(g, dt, t, charge = 0.3) {
  const u = g.userData;
  u.shell.rotation.y += dt * (2 + charge * 10); u.shell.rotation.x += dt * (1.3 + charge * 6);
  u.halo.material.opacity = 0.1 + charge * 0.35 + Math.sin(t * 23) * 0.03;
  u.ball.scale.setScalar(1 + charge * 0.25 + Math.sin(t * 31) * 0.04);
  if (u.glow) u.glow.intensity = 5 + charge * 14;
  const pos = u.sparks.geometry.attributes.position, a = pos.array;
  const reach = 0.5 + charge * 0.6;
  let k = 0;
  for (let n = 0; n < u.N; n++) {
    let x = 0, y = 0, z = 0;
    const dx = Math.random() * 2 - 1, dy = Math.random() * 2 - 1, dz = Math.random() * 2 - 1, l = Math.hypot(dx, dy, dz) || 1;
    for (let i = 0; i < u.SEG; i++) {
      const r = (reach * (i + 1)) / u.SEG;
      const nx = (dx / l) * r + (Math.random() - 0.5) * 0.18, ny = (dy / l) * r + (Math.random() - 0.5) * 0.18, nz = (dz / l) * r + (Math.random() - 0.5) * 0.18;
      a[k++] = x; a[k++] = y; a[k++] = z; a[k++] = nx; a[k++] = ny; a[k++] = nz;
      x = nx; y = ny; z = nz;
    }
  }
  pos.needsUpdate = true;
  u.sparks.visible = Math.random() < 0.55 + charge * 0.45; // flicker
}
function coreMesh() {
  const g = coreModel(1, true);
  const beam = new THREE.Mesh(new THREE.CylinderGeometry(0.06, 0.06, 30, 6, 1, true),
    new THREE.MeshBasicMaterial({ color: WIRE.color, transparent: true, opacity: 0.3, depthWrite: false, blending: THREE.AdditiveBlending }));
  beam.position.y = 15;
  g.add(beam); g.userData.beam = beam;
  return g;
}
// The colour that tells you how the objective is going for you.
function stateColor(focus) {
  const G = ctx.G, team = G.mode === 'team';
  const ownerIsMe = (o) => (team ? focus && o === focus.team : focus && o === focus.id);
  if (O.kind === 'hill') {
    if (O.owner === -1) return HILL.color;
    if (O.owner === -2) return (G.time * 4) % 2 < 1 ? 0xffffff : 0xff4f6a;
    if (team) return ctx.teamColors[O.owner];
    return ownerIsMe(O.owner) ? 0x6dff8a : 0xff4f6a;
  }
  if (!O.carrier) return WIRE.color;
  if (team) return ctx.teamColors[O.carrier.team];
  return O.carrier === focus ? 0x6dff8a : 0xff4f6a;
}
// Every rendered frame, host and clients.
export function updateObjectiveVisuals(dt, focus) {
  const G = ctx.G;
  if (O.kind === 'hill' && O.hill) {
    const u = O.hill.userData, c = stateColor(focus);
    O.hill.position.copy(O.pos);
    for (const m of [u.wall, u.ring, u.beam]) m.material.color.setHex(c);
    u.wall.material.opacity = 0.12 + 0.06 * Math.sin(G.time * 3);
    u.ring.rotation.z += dt * 0.4;
  } else if (O.kind === 'wire' && O.core) {
    const u = O.core.userData, c = O.carrier;
    const held = !!c; // a carrier holds the core in hand (drawn by game.js); only the locator beam stays here
    for (const m of [u.ball, u.shell, u.halo, u.sparks]) m.visible = !held;
    if (u.glow) u.glow.visible = !held;
    if (c) {
      const m = c.mesh;
      O.core.position.set(m.position.x, m.position.y + c.height + 0.2, m.position.z);
      O.core.visible = c !== focus;
    } else {
      O.core.position.set(O.pos.x, O.pos.y + 0.6 + Math.sin(G.time * 2.5) * 0.12, O.pos.z);
      O.core.visible = true;
      animateCore(O.core, dt, G.time, 0.3);
    }
    const col = stateColor(focus);
    u.shell.material.color.setHex(col); u.beam.material.color.setHex(col);
  }
}
// For the HUD: where to put the waypoint and what it says.
export function objectiveMarker(focus) {
  if (O.kind === 'hill') {
    const left = Math.max(0, Math.ceil(O.moveAt - ctx.G.time));
    return { pos: O.pos, up: HILL.height + 0.6, color: stateColor(focus), label: focus && inHill(focus) ? '' : 'HILL', sub: left <= 10 ? `moves in ${left}` : '' };
  }
  if (O.kind === 'wire') {
    if (O.carrier === focus) return null;
    const c = O.carrier;
    return { pos: c ? c.mesh.position : O.pos, up: c ? c.height + 1 : 1.4, color: stateColor(focus), label: c ? (ctx.foes(focus, c) ? 'KILL' : 'ESCORT') : 'GRAB', sub: '' };
  }
  return null;
}
export function objectiveStatus(focus) {
  const G = ctx.G;
  if (O.kind === 'hill') {
    if (!focus?.alive || !inHill(focus)) return '';
    return O.owner === -2 ? 'Contested' : 'Holding the hill';
  }
  if (O.kind === 'wire' && O.carrier === focus) return 'You have the Live Wire · Fire to swing it';
  return '';
}
