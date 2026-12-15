// Funhouse: silly toggles that stack on top of any mode (tuning in FUNHOUSE, config.js).
//   Big Head       - helmets 3x from the neck, and a head hit sphere to match.
//   Big Hands      - giant gloves on the body and in first person; melee reaches further (game.js reads reach()).
//   Bobblehead     - heads ride a spring and wobble with every step, jump and turn, then pop off on death.
//   Confetti Kills - deaths burst into confetti with a party horn, in place of the ragdoll or the special deaths.
// The host and every client apply the same toggles (they travel with the match rules), but everything drawn here is
// cosmetic and runs on each screen by itself, like the ragdolls. Only the hit sphere and melee reach change the game.
import * as THREE from '../vendor/three.module.js';
import { FUNHOUSE, FUN_KEYS } from './config.js';
import { collide } from './ragdoll.js';

const V3 = THREE.Vector3;
const tA = new V3(), tB = new V3(), tQ = new THREE.Quaternion();
const rand = (a, b) => a + Math.random() * (b - a);

// ---------------------------------------------------------------- the toggles
export const FUN = Object.fromEntries(FUN_KEYS.map((k) => [k, false]));
// 'bighead,confetti' <-> { bighead: true, confetti: true }. Unknown words are ignored, order doesn't matter.
export const parseFun = (str) => new Set(String(str || '').split(/[,+ ]/).filter((k) => FUNHOUSE[k]));
export const funString = (set) => FUN_KEYS.filter((k) => set.has(k)).join(',');
export function setFun(str) { const s = parseFun(str); for (const k of FUN_KEYS) FUN[k] = s.has(k); }
export const funNames = (str) => FUN_KEYS.filter((k) => parseFun(str).has(k)).map((k) => FUNHOUSE[k].name);
export const anyFun = () => FUN_KEYS.some((k) => FUN[k]);

// ---------------------------------------------------------------- sizes and reach
const HEAD_R = 0.21; // the Mk2 helmet's radius; it sits on the neck, so growing it lifts its centre by (scale - 1) * HEAD_R
export const headScale = () => (FUN.bighead ? FUNHOUSE.bighead.scale : FUN.bobble ? FUNHOUSE.bobble.scale : 1);
export const handScale = () => (FUN.bighands ? FUNHOUSE.bighands.scale : 1);
// Head hit sphere for a player of this height: [centre height above their feet, radius]. Stock is (h - 0.2, 0.24).
export function headHit(h) {
  const s = headScale();
  if (s === 1) return [h - 0.2, 0.24];
  return [h - 0.2 + (s - 1) * HEAD_R, 0.24 * (FUN.bighead ? FUNHOUSE.bighead.hitScale : s)];
}
// Melee: [strike range, lunge range, shove] multipliers.
export const reach = () => (FUN.bighands ? FUNHOUSE.bighands : { reach: 1, lunge: 1, push: 1 });

// ---------------------------------------------------------------- posing a live spaceman
// Called every frame for each living player after game.js has posed them. Bobblehead: the head is a damped spring
// pushed around by the body's acceleration (measured from how the model moves, so it works for interpolated
// players on clients too) and by each footfall.
export function poseFun(e, u, dt) {
  const hs = headScale(), ks = handScale();
  if (u.head.scale.x !== hs) u.head.scale.setScalar(hs);
  if (u.hands) for (const h of u.hands) if (h.scale.x !== ks) h.scale.setScalar(ks);
  if (!FUN.bobble || dt <= 0) return;
  const B = FUNHOUSE.bobble;
  const b = e.bobble || (e.bobble = { x: 0, z: 0, vx: 0, vz: 0, px: e.pos.x, py: e.pos.y, pz: e.pos.z, ux: 0, uy: 0, uz: 0, yaw: e.yaw, step: 0 });
  // velocity from the frame-to-frame motion, then acceleration from that, both in the player's own frame
  const ux = (e.pos.x - b.px) / dt, uy = (e.pos.y - b.py) / dt, uz = (e.pos.z - b.pz) / dt;
  const teleport = Math.abs(ux) + Math.abs(uy) + Math.abs(uz) > 60;
  const ax = teleport ? 0 : (ux - b.ux) / dt, ay = teleport ? 0 : (uy - b.uy) / dt, az = teleport ? 0 : (uz - b.uz) / dt;
  b.px = e.pos.x; b.py = e.pos.y; b.pz = e.pos.z; b.ux = ux; b.uy = uy; b.uz = uz;
  // smooth the acceleration a little: positions on a client arrive in 30 Hz steps
  const k = Math.min(1, dt * 14);
  b.ax = (b.ax || 0) + (ax - (b.ax || 0)) * k; b.ay = (b.ay || 0) + (ay - (b.ay || 0)) * k; b.az = (b.az || 0) + (az - (b.az || 0)) * k;
  const c = Math.cos(e.yaw), s = Math.sin(e.yaw);
  const fwd = -b.ax * s - b.az * c, side = b.ax * c - b.az * s; // forward is -z at yaw 0
  let turn = e.yaw - b.yaw; while (turn > Math.PI) turn -= 2 * Math.PI; while (turn < -Math.PI) turn += 2 * Math.PI;
  b.yaw = e.yaw;
  // the head lags behind: speed up and it tips back, stop and it nods forward, strafe and it leans out, land and it squashes forward
  const tx = lean(-fwd * B.drive + b.ay * B.drive * 0.5), tz = lean(side * B.drive);
  b.vz += lean(turn * 3) * 3; // a quick turn flings it sideways
  const speed = Math.hypot(ux, uz), step = Math.floor((e.walkPhase || 0) / Math.PI);
  if (step !== b.step && speed > 1.5) { b.vz += (step % 2 ? 1 : -1) * 1.6; b.vx += 0.9; } // a kick every footfall
  b.step = step;
  // integrate in small steps: the spring is stiff
  const n = Math.ceil(dt / (1 / 120)), h = dt / n;
  for (let i = 0; i < n; i++) {
    b.vx += (B.spring * (tx - b.x) - B.damp * b.vx) * h; b.x += b.vx * h;
    b.vz += (B.spring * (tz - b.z) - B.damp * b.vz) * h; b.z += b.vz * h;
  }
  b.x = THREE.MathUtils.clamp(b.x, -0.9, 0.9); b.z = THREE.MathUtils.clamp(b.z, -0.9, 0.9);
  u.head.rotation.x += b.x; u.head.rotation.z = b.z;
}
const lean = (v) => THREE.MathUtils.clamp(v, -0.6, 0.6);
export function resetFun(e, u) {
  e.bobble = null;
  u.head.visible = true; u.head.rotation.z = 0;
}

// ---------------------------------------------------------------- a head popping off
// A copy of the head leaves the body with a spring-loaded hop and bounces round the level until the respawn.
export function popHead(mesh, scene, vel, dir) {
  const u = mesh.userData;
  mesh.updateMatrixWorld(true);
  const piece = new THREE.Group();
  for (const c of u.head.children) if (c.isMesh) piece.add(c.clone());
  u.head.matrixWorld.decompose(piece.position, piece.quaternion, piece.scale);
  const box = new THREE.Box3().setFromObject(piece), mid = box.getCenter(new V3());
  const pivot = new THREE.Group(); pivot.position.copy(mid); piece.position.sub(mid); pivot.add(piece);
  scene.add(pivot);
  u.head.visible = false;
  const v = vel.clone().multiplyScalar(0.4).add(tA.set(rand(-1.2, 1.2), FUNHOUSE.bobble.pop * rand(0.85, 1.15), rand(-1.2, 1.2)));
  if (dir) v.addScaledVector(dir, 2.5);
  const r = HEAD_R * headScale();
  return { obj: pivot, vel: v, axis: new V3(rand(-1, 1), rand(-0.3, 0.3), rand(-1, 1)).normalize(), spin: rand(8, 14), r, rest: 0, bounces: 0, scene };
}
// Returns true on a bounce hard enough to boing.
export function stepHead(p, world, gravity, dt) {
  if (p.rest > 0.5) return false;
  const h = Math.min(dt, 1 / 30), q = p.obj.position;
  p.vel.y -= gravity * world.gravityScale(q) * h;
  if (world.inWater(q)) p.vel.multiplyScalar(Math.exp(-3 * h));
  q.addScaledVector(p.vel, h);
  tQ.setFromAxisAngle(p.axis, p.spin * h); p.obj.quaternion.premultiply(tQ);
  tA.copy(q); collide(q, p.r, world); tA.subVectors(q, tA);
  let boing = false;
  if (tA.lengthSq() > 1e-10) {
    const nrm = tA.normalize(), vn = p.vel.dot(nrm);
    if (vn < 0) {
      boing = vn < -2.5 && p.bounces < 6; p.bounces++;
      p.vel.addScaledVector(nrm, -vn * 1.75); // rubbery: keeps most of its bounce
      p.vel.multiplyScalar(0.8); p.spin *= 0.75;
    }
  }
  p.rest = p.vel.lengthSq() < 0.2 ? p.rest + h : 0;
  if (q.y < -40) p.rest = 9;
  return boing;
}
export function removeHead(p) { p.scene.remove(p.obj); }
// An explosion already throws the head as one of its pieces: take that piece over, so it bounces and stays like a popped one.
export function adoptHead(piece, scene) {
  piece.vel.y += FUNHOUSE.bobble.pop * 0.6;
  return { obj: piece.obj, vel: piece.vel, axis: piece.axis, spin: piece.spin, r: piece.r, rest: 0, bounces: 0, scene };
}

// Heads stay on the map for the rest of the match once their owner respawns: they keep bouncing until they settle,
// then they're baked. A settled head's parts are copied into a few shared meshes (one per material look), so a floor
// covered in heads costs a handful of draw calls rather than six per head. Past MAX_HEADS the oldest one goes.
const MAX_HEADS = 200;
let heads = [], pile = [], pileScene = null, dirty = false, sinceBuild = 0;
export const pileStats = { builds: 0, ms: 0 }; // for tests
const looks = new Map(); // material look -> a frozen copy, so a dead head's visor stops following its owner's shield
function lookOf(m) {
  const key = [m.name, m.color?.getHex(), m.emissive?.getHex(), m.emissiveIntensity, m.opacity].join('|');
  if (!looks.has(key)) { const c = m.clone(); looks.set(key, c); }
  return looks.get(key);
}
export function keepHead(p) {
  heads.push(p);
  while (heads.length > MAX_HEADS) { const old = heads.shift(); if (old.baked) dirty = true; else removeHead(old); }
}
function bake(p) {
  p.obj.updateMatrixWorld(true);
  p.baked = [];
  p.obj.traverse((o) => { if (o.isMesh) p.baked.push({ mat: lookOf(o.material), geo: o.geometry.clone().applyMatrix4(o.matrixWorld) }); });
  pileScene = p.scene; removeHead(p); dirty = true;
}
function rebuildPile() {
  dirty = false;
  for (const m of pile) { pileScene.remove(m); m.geometry.dispose(); }
  pile = [];
  const byMat = new Map();
  for (const p of heads) if (p.baked) for (const b of p.baked) { if (!byMat.has(b.mat)) byMat.set(b.mat, []); byMat.get(b.mat).push(b.geo); }
  for (const [mat, geos] of byMat) {
    let nv = 0, ni = 0;
    for (const g of geos) { nv += g.attributes.position.count; ni += g.index ? g.index.count : g.attributes.position.count; }
    const P = new Float32Array(nv * 3), N = new Float32Array(nv * 3), I = new Uint32Array(ni);
    let v = 0, k = 0;
    for (const g of geos) {
      P.set(g.attributes.position.array, v * 3); N.set(g.attributes.normal.array, v * 3);
      const n = g.attributes.position.count;
      if (g.index) for (const x of g.index.array) I[k++] = x + v; else for (let j = 0; j < n; j++) I[k++] = v + j;
      v += n;
    }
    const geo = new THREE.BufferGeometry();
    geo.setAttribute('position', new THREE.BufferAttribute(P, 3)); geo.setAttribute('normal', new THREE.BufferAttribute(N, 3)); geo.setIndex(new THREE.BufferAttribute(I, 1));
    geo.computeBoundingSphere();
    const mesh = new THREE.Mesh(geo, mat); mesh.receiveShadow = true;
    pileScene.add(mesh); pile.push(mesh);
    pileStats.meshes = pile.length;
  }
}
// onBoing(pos) for a hard bounce
export function updateHeads(world, gravity, dt, onBoing) {
  for (const p of heads) {
    if (p.baked) continue;
    if (p.rest > 0.5 && sinceBuild >= 1) bake(p); // settled (bakes go in batches, at most one rebuild a second)
    if (p.rest <= 0.5 && stepHead(p, world, gravity, dt) && onBoing) onBoing(p.obj.position);
  }
  sinceBuild += dt;
  if (dirty && pileScene && sinceBuild >= 1) { const t = performance.now(); rebuildPile(); sinceBuild = 0; pileStats.builds++; pileStats.ms = Math.max(pileStats.ms, performance.now() - t); }
}
export function clearHeads() {
  for (const p of heads) if (!p.baked) removeHead(p);
  heads = [];
  if (pileScene) for (const m of pile) { pileScene.remove(m); m.geometry.dispose(); }
  pile = []; dirty = false; sinceBuild = 0;
}
export const headCount = () => heads.length;

// ---------------------------------------------------------------- confetti
// One instanced mesh holds every scrap of confetti in the match. Scraps flutter down (light drag, a little side-to-side
// wobble) and land flat on whatever they hit, and there they stay for the rest of the match, so the floor fills up as
// the kills pile up. Slots are a ring: once all MAX are used, the oldest scraps on the floor make way for new ones.
// Only flying scraps are simulated; a landed scrap is written into the instance buffer once and never touched again,
// and only the slots that changed are uploaded each frame. One draw call however many there are.
const MAX = 30000;
const COLORS = [0xff3d8b, 0x3ff6ff, 0xffe14a, 0x7dff6a, 0xff8a2a, 0xb47bff, 0xffffff];
let mesh = null, flying = [], seq = 0, lo = Infinity, hi = -1; // lo..hi: sequence numbers written since the last upload
const tM = new THREE.Matrix4(), tS = new V3(1, 1, 1), tC = new THREE.Color(), ZERO = new THREE.Matrix4().makeScale(0, 0, 0);
const FLAT = new THREE.Quaternion().setFromAxisAngle(new V3(1, 0, 0), -Math.PI / 2);
export function initConfetti(scene) {
  if (mesh) return;
  const geo = new THREE.PlaneGeometry(0.1, 0.06);
  const mat = new THREE.MeshBasicMaterial({ side: THREE.DoubleSide, toneMapped: false });
  mesh = new THREE.InstancedMesh(geo, mat, MAX);
  mesh.instanceMatrix.setUsage(THREE.DynamicDrawUsage);
  mesh.frustumCulled = false; mesh.count = 0;
  for (let i = 0; i < MAX; i++) mesh.setColorAt(i, tC.setHex(COLORS[i % COLORS.length]));
  scene.add(mesh);
}
export const confettiCount = () => Math.min(seq, MAX);
// center: where the body was. dir: the killing blow's direction (optional), so the burst leans away from the killer.
export function confettiBurst(center, dir, vel) {
  if (!mesh) return;
  const C = FUNHOUSE.confetti;
  for (let i = 0; i < C.pieces; i++) {
    const out = tA.set(rand(-1, 1), rand(-0.2, 1), rand(-1, 1)).normalize();
    const v = out.multiplyScalar(C.speed * rand(0.35, 1)).add(tB.set(0, rand(1.5, 4.5), 0));
    if (dir) v.addScaledVector(dir, rand(0.5, 2.5));
    if (vel) v.addScaledVector(vel, 0.3);
    const s = {
      p: new V3(center.x + rand(-0.3, 0.3), center.y + rand(-0.7, 0.5), center.z + rand(-0.3, 0.3)), v: v.clone(),
      q: new THREE.Quaternion().setFromEuler(new THREE.Euler(rand(0, 6.3), rand(0, 6.3), rand(0, 6.3))),
      axis: new V3(rand(-1, 1), rand(-1, 1), rand(-1, 1)).normalize(), spin: rand(6, 18), phase: rand(0, 6.3),
      age: 0, seq: seq++,
    };
    flying.push(s); touch(s.seq, tM.compose(s.p, s.q, tS)); // drawn where it starts, before its first step
  }
  mesh.count = confettiCount();
}
export function updateConfetti(dt, world, gravity) {
  if (!mesh || (!flying.length && hi < 0)) return;
  const h = Math.min(dt, 1 / 30), maxAir = FUNHOUSE.confetti.maxAir;
  for (let i = flying.length - 1; i >= 0; i--) {
    const s = flying[i]; s.age += h;
    if (seq - s.seq > MAX) { flying.splice(i, 1); continue; } // its slot went to a newer scrap
    s.v.y -= gravity * world.gravityScale(s.p) * 0.55 * h;
    const drag = Math.exp(-(s.age < 0.25 ? 1.2 : 3.2) * h); // a sharp pop, then paper drag takes over
    s.v.multiplyScalar(drag);
    if (s.v.y < -1.6) s.v.y = -1.6; // paper falls slowly
    s.p.addScaledVector(s.v, h);
    s.p.x += Math.sin(s.age * 6 + s.phase) * 0.35 * h; s.p.z += Math.cos(s.age * 5 + s.phase) * 0.35 * h; // flutter
    tQ.setFromAxisAngle(s.axis, s.spin * h); s.q.premultiply(tQ);
    tA.copy(s.p);
    let done = false;
    if (collide(s.p, 0.02, world) && s.v.y <= 0) { // landed: lie flat, and stay
      s.p.y -= 0.016; s.q.copy(FLAT).multiply(tQ.setFromAxisAngle(tB.set(0, 0, 1), s.phase)); done = true;
    } else if (tA.distanceToSquared(s.p) > 1e-8) s.v.multiplyScalar(0.3);
    if (s.age > maxAir) done = true; // caught on something odd in mid-air: leave it hanging there
    const lost = s.p.y < -40; // fell out of the map
    touch(s.seq, lost ? ZERO : tM.compose(s.p, s.q, tS));
    if (done || lost) flying.splice(i, 1);
  }
  if (hi < 0) return;
  // upload only the slots that moved: one range, or two where the ring wraps
  const attr = mesh.instanceMatrix, a = lo % MAX, b = hi % MAX;
  attr.clearUpdateRanges();
  if (hi - lo + 1 >= MAX) attr.addUpdateRange(0, MAX * 16);
  else if (a <= b) attr.addUpdateRange(a * 16, (b - a + 1) * 16);
  else { attr.addUpdateRange(a * 16, (MAX - a) * 16); attr.addUpdateRange(0, (b + 1) * 16); }
  attr.needsUpdate = true;
  lo = Infinity; hi = -1;
}
function touch(n, m) { mesh.setMatrixAt(n % MAX, m); if (n < lo) lo = n; if (n > hi) hi = n; }
export function clearConfetti() {
  flying = []; seq = 0; lo = Infinity; hi = -1;
  if (mesh) { mesh.count = 0; mesh.instanceMatrix.clearUpdateRanges(); }
}
