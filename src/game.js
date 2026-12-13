// SHOCKLINE (working title) - web feel-test.
import * as THREE from '../vendor/three.module.js';
import { T, WEAPONS, DIFFICULTY, BOT_NAMES, BOT_COLORS, PLAYER_COLOR } from './config.js';
import { World, makeSky } from './world.js';
import { spacemanModel, gunModel as gunModelMk2, HELMETS } from './models.js';
import { Sfx } from './audio.js';

const V3 = THREE.Vector3;
const $ = (id) => document.getElementById(id);
const rand = (a, b) => a + Math.random() * (b - a);
const clamp = (v, a, b) => Math.max(a, Math.min(b, v));
const wrapAngle = (a) => { while (a > Math.PI) a -= 2 * Math.PI; while (a < -Math.PI) a += 2 * Math.PI; return a; };
const params = new URLSearchParams(location.search);
const DEMO = params.has('demo');
const GIVE = (params.get('give') || '').split(',').filter((id) => WEAPONS[id]);

// ---------------------------------------------------------------- settings
const DEFAULTS = { sens: 1, invertY: false, fov: 78, bots: 5, difficulty: 'normal', volume: 0.6 };
function safeParse(s) { try { return JSON.parse(s) || {}; } catch { return {}; } }
const settings = { ...DEFAULTS, ...safeParse(localStorage.getItem('shockline.settings')) };
const saveSettings = () => localStorage.setItem('shockline.settings', JSON.stringify(settings));

const MELEE_KEYS = [ // time, dx, dy, dz, rotX, rotY, rotZ
  [0, 0, 0, 0, 0, 0, 0],
  [0.08, 0.02, 0.03, 0.08, -0.3, -0.25, -0.1], // wind-up: pull back
  [0.2, -0.2, 0.02, -0.28, 0.1, 0.75, 0.5],    // strike: bash forward and across
  [0.5, 0, 0, 0, 0, 0, 0],                      // recovery
];
function meleePose(t) {
  if (t >= 0.5) return MELEE_KEYS[0].slice(1);
  let i = 0; while (MELEE_KEYS[i + 1][0] < t) i++;
  const a = MELEE_KEYS[i], b = MELEE_KEYS[i + 1], k = (t - a[0]) / (b[0] - a[0]);
  const e = i === 2 ? 1 - Math.pow(1 - k, 2) : k * k * (3 - 2 * k);
  return a.slice(1).map((v, j) => v + (b[j + 1] - v) * e);
}

// ---------------------------------------------------------------- renderer
const renderer = new THREE.WebGLRenderer({ antialias: true, powerPreference: 'high-performance' });
renderer.setPixelRatio(Math.min(devicePixelRatio, 2));
renderer.setSize(innerWidth, innerHeight);
renderer.shadowMap.enabled = true;
renderer.shadowMap.type = THREE.PCFShadowMap;
renderer.toneMapping = THREE.ACESFilmicToneMapping;
renderer.toneMappingExposure = 1.05;
renderer.autoClear = false;
$('game').appendChild(renderer.domElement);

const scene = new THREE.Scene();
scene.fog = new THREE.Fog(0x6a3a6e, 45, 160);
const sky = makeSky();
scene.add(sky);
{ // environment map from the sky so chrome reflects the sunset
  const pmrem = new THREE.PMREMGenerator(renderer);
  const envScene = new THREE.Scene(); envScene.add(makeSky(50));
  scene.environment = pmrem.fromScene(envScene, 0.02).texture;
  scene.environmentIntensity = 0.7;
}
const camera = new THREE.PerspectiveCamera(settings.fov, innerWidth / innerHeight, 0.05, 600);
camera.rotation.order = 'YXZ';
scene.add(camera);
scene.add(new THREE.HemisphereLight(0xffd9c0, 0x4a3060, 1.3));
const sun = new THREE.DirectionalLight(0xffc49a, 2.6);
sun.position.set(40, 30, -8);
sun.castShadow = true;
sun.shadow.mapSize.set(2048, 2048);
Object.assign(sun.shadow.camera, { left: -45, right: 45, top: 35, bottom: -35, near: 1, far: 120 });
sun.shadow.bias = -0.0005;
scene.add(sun);
const boomLight = new THREE.PointLight(0xffa040, 0, 18, 1.5);
const muzzleLight = new THREE.PointLight(0xffa040, 0, 9, 1.6);
scene.add(muzzleLight);
const flashTex = (() => { // star-shaped muzzle flash
  const c = document.createElement('canvas'); c.width = c.height = 128; const g = c.getContext('2d');
  const grd = g.createRadialGradient(64, 64, 0, 64, 64, 64);
  grd.addColorStop(0, 'rgba(255,255,255,1)'); grd.addColorStop(0.25, 'rgba(255,255,255,0.8)'); grd.addColorStop(1, 'rgba(255,255,255,0)');
  g.fillStyle = grd; g.fillRect(0, 0, 128, 128);
  g.globalCompositeOperation = 'lighter'; g.fillStyle = 'rgba(255,255,255,0.7)';
  for (let i = 0; i < 6; i++) { g.save(); g.translate(64, 64); g.rotate((i / 6) * Math.PI * 2 + 0.3); g.beginPath(); g.moveTo(0, -5); g.lineTo(60, 0); g.lineTo(0, 5); g.fill(); g.restore(); }
  const t = new THREE.CanvasTexture(c); t.colorSpace = THREE.SRGBColorSpace; return t;
})();
scene.add(boomLight);

// view model (drawn in its own pass so it never clips into walls)
const vmScene = new THREE.Scene();
const vmCamera = new THREE.PerspectiveCamera(56, innerWidth / innerHeight, 0.01, 10);
vmScene.add(new THREE.HemisphereLight(0xffe0d0, 0x403050, 2.0));
const vmSun = new THREE.DirectionalLight(0xffc49a, 2.0); vmSun.position.set(1, 2, 1); vmScene.add(vmSun);
vmScene.environment = scene.environment;
const vmRoot = new THREE.Group(); vmScene.add(vmRoot);
window.__vm = vmRoot;
const vmFlash = new THREE.Sprite(new THREE.SpriteMaterial({ map: flashTex, blending: THREE.AdditiveBlending, depthWrite: false, transparent: true, opacity: 0 }));
vmRoot.add(vmFlash);

addEventListener('resize', () => {
  renderer.setSize(innerWidth, innerHeight);
  camera.aspect = vmCamera.aspect = innerWidth / innerHeight;
  camera.updateProjectionMatrix(); vmCamera.updateProjectionMatrix();
});

const world = new World(scene);
const sfx = new Sfx();
sfx.setVolume(settings.volume);

// ---------------------------------------------------------------- models
const matCache = new Map();
function mat(color, emissive = 0, metal = 0.3, rough = 0.5) {
  const k = `${color}|${emissive}|${metal}|${rough}`;
  if (!matCache.has(k)) matCache.set(k, new THREE.MeshStandardMaterial({ color, metalness: metal, roughness: rough, emissive: emissive ? color : 0, emissiveIntensity: emissive }));
  return matCache.get(k);
}
const boxGeoCache = new Map();
function boxGeo(w, h, d) {
  const k = `${w}|${h}|${d}`;
  if (!boxGeoCache.has(k)) boxGeoCache.set(k, new THREE.BoxGeometry(w, h, d));
  return boxGeoCache.get(k);
}
function part(group, w, h, d, x, y, z, m) {
  const mesh = new THREE.Mesh(boxGeo(w, h, d), m);
  mesh.position.set(x, y, z); mesh.castShadow = true;
  group.add(mesh); return mesh;
}
function cyl(group, r, len, x, y, z, m) { // along z
  const mesh = new THREE.Mesh(new THREE.CylinderGeometry(r, r, len, 12), m);
  mesh.rotation.x = Math.PI / 2; mesh.position.set(x, y, z); mesh.castShadow = true;
  group.add(mesh); return mesh;
}

// Guns point down -z. Retro-future: cream bodies, chrome, glowing coils.
function gunModel(id) {
  const g = new THREE.Group();
  const cream = mat(0xe8dcc4, 0, 0.1, 0.5), dark = mat(0x2b2833, 0, 0.4, 0.6), chrome = mat(0xd0d8e0, 0, 0.95, 0.2);
  switch (id) {
    case 'carbine':
      part(g, 0.09, 0.11, 0.55, 0, 0, -0.1, cream); part(g, 0.07, 0.07, 0.24, 0, 0.09, -0.08, dark);
      cyl(g, 0.025, 0.25, 0, 0, -0.5, chrome); part(g, 0.05, 0.14, 0.06, 0, -0.11, 0.06, dark);
      part(g, 0.06, 0.12, 0.08, 0, -0.1, -0.14, dark); part(g, 0.092, 0.02, 0.3, 0, 0.03, -0.1, mat(0xff8a2a, 2));
      break;
    case 'pistol':
      part(g, 0.07, 0.09, 0.28, 0, 0, -0.06, chrome); part(g, 0.055, 0.14, 0.07, 0, -0.1, 0.04, dark);
      cyl(g, 0.02, 0.1, 0, 0.01, -0.24, dark); part(g, 0.072, 0.02, 0.12, 0, 0.05, -0.06, mat(0x3ff6ff, 2));
      break;
    case 'arc':
      part(g, 0.1, 0.12, 0.42, 0, 0, -0.05, cream); part(g, 0.05, 0.13, 0.06, 0, -0.12, 0.08, dark);
      for (let i = 0; i < 4; i++) cyl(g, 0.045, 0.03, 0, 0, -0.32 - i * 0.06, mat(0x3ff6ff, 2.5));
      cyl(g, 0.02, 0.3, 0, 0, -0.4, chrome);
      break;
    case 'scatter':
      part(g, 0.12, 0.13, 0.5, 0, 0, -0.1, dark); cyl(g, 0.045, 0.35, 0, 0.02, -0.5, chrome);
      part(g, 0.06, 0.14, 0.07, 0, -0.12, 0.06, cream); part(g, 0.1, 0.06, 0.18, 0, -0.07, -0.3, cream);
      part(g, 0.122, 0.02, 0.2, 0, 0.06, -0.05, mat(0xff8a2a, 2));
      break;
    case 'rail':
      part(g, 0.08, 0.1, 0.7, 0, 0, -0.2, cream); cyl(g, 0.022, 0.55, 0, 0, -0.8, chrome);
      cyl(g, 0.04, 0.22, 0, 0.1, -0.15, dark); part(g, 0.05, 0.14, 0.06, 0, -0.11, 0.08, dark);
      part(g, 0.082, 0.025, 0.6, 0, -0.035, -0.25, mat(0xff3fb4, 2.5));
      break;
  }
  return g;
}

// Blocky retro-future soldier with a glowing visor and a shield shell.
function soldierModel(color) {
  const g = new THREE.Group();
  const armor = mat(color, 0, 0.35, 0.45), under = mat(0x2b2833, 0, 0.3, 0.7), cream = mat(0xe8dcc4, 0, 0.1, 0.5);
  const legL = new THREE.Group(), legR = new THREE.Group();
  legL.position.set(-0.13, 0.82, 0); legR.position.set(0.13, 0.82, 0);
  part(legL, 0.2, 0.82, 0.24, 0, -0.41, 0, under); part(legR, 0.2, 0.82, 0.24, 0, -0.41, 0, under);
  part(legL, 0.22, 0.12, 0.3, 0, -0.76, -0.03, cream); part(legR, 0.22, 0.12, 0.3, 0, -0.76, -0.03, cream);
  g.add(legL, legR);
  const torso = new THREE.Group(); torso.position.y = 0.82; g.add(torso);
  part(torso, 0.62, 0.66, 0.38, 0, 0.36, 0, armor);
  part(torso, 0.36, 0.2, 0.4, 0, 0.5, -0.02, cream);
  part(torso, 0.18, 0.5, 0.22, -0.4, 0.38, -0.08, armor); part(torso, 0.18, 0.5, 0.22, 0.4, 0.38, -0.08, armor);
  const head = new THREE.Group(); head.position.y = 0.72; torso.add(head);
  part(head, 0.32, 0.32, 0.34, 0, 0.16, 0, cream);
  part(head, 0.26, 0.1, 0.05, 0, 0.17, -0.17, mat(0x3ff6ff, 2.2));
  part(head, 0.05, 0.14, 0.05, 0.12, 0.38, 0.06, under);
  const gunHold = new THREE.Group(); gunHold.position.set(0.22, 0.36, -0.35); torso.add(gunHold);
  const shell = new THREE.Mesh(new THREE.SphereGeometry(0.62, 16, 12),
    new THREE.MeshBasicMaterial({ color: 0x8ff8ff, transparent: true, opacity: 0, blending: THREE.AdditiveBlending, depthWrite: false }));
  shell.scale.set(0.85, 1.6, 0.85); shell.position.y = 0.95; g.add(shell);
  g.userData = { legL, legR, torso, head, gunHold, shell };
  return g;
}

function pickupModel(spot) {
  const g = new THREE.Group();
  if (spot.kind === 'weapon') { const m = gunModelMk2(spot.weapon); m.scale.setScalar(1.5); m.rotation.y = Math.PI / 2; g.add(m); }
  else if (spot.kind === 'grenade') {
    for (const x of [-0.12, 0.12]) { const s = new THREE.Mesh(new THREE.SphereGeometry(0.1, 12, 8), mat(0x5a5f6e, 0, 0.6, 0.3)); s.position.x = x; g.add(s); const b = part(g, 0.05, 0.05, 0.05, x, 0.1, 0, mat(0xff8a2a, 2)); b.castShadow = false; }
  } else {
    part(g, 0.4, 0.3, 0.3, 0, 0, 0, mat(0xe8dcc4, 0, 0.1, 0.5));
    part(g, 0.25, 0.07, 0.31, 0, 0, 0, mat(0xff3f5a, 2)); part(g, 0.07, 0.22, 0.31, 0, 0, 0, mat(0xff3f5a, 2));
  }
  return g;
}

// ---------------------------------------------------------------- entities
class Entity {
  constructor(name, color, isBot, helmet = 'slot') {
    this.name = name; this.color = color; this.isBot = isBot;
    this.pos = new V3(); this.vel = new V3();
    this.yaw = 0; this.pitch = 0; this.onGround = false; this.crouch = false; this.height = T.height;
    this.alive = false; this.kills = 0; this.deaths = 0; this.respawnAt = 0;
    this.weapons = []; this.cur = 0; this.grenades = 0;
    this.shield = T.maxShield; this.health = T.maxHealth; this.lastDamage = -99; this.lastAttacker = null;
    this.fireCooldown = 0; this.burstLeft = 0; this.burstTimer = 0; this.reloadUntil = 0; this.reloading = false;
    this.meleeCooldown = 0; this.grenadeCooldown = 0; this.lastFired = -99; this.lungeT = 0; this.lungeTarget = null;
    this.viewOffset = 0; this.useHeld = 0; this.prevFire = false; this.shieldFlash = 0; this.charging = false;
    this.input = blankInput();
    this.mesh = spacemanModel({ team: color, helmet }); this.mesh.visible = false; scene.add(this.mesh);
    this.heldGun = null; this.heldGunId = null; this.walkPhase = 0;
    // bot brain
    this.target = null; this.targetVisible = false; this.reactAt = 0; this.think = 0;
    this.lastSeenPos = new V3(); this.lastSeenTime = -99; this.path = null; this.pathIdx = 0; this.goalUntil = 0;
    this.errYaw = 0; this.errPitch = 0; this.errYawT = 0; this.errPitchT = 0; this.errTimer = 0;
    this.strafeDir = 1; this.strafeTimer = 0; this.nextSemi = 0; this.nextGrenade = 0; this.stuckT = 0; this.aimHead = false;
    this.nextSwapCheck = 0; this.spin = 0; this.arcWas = false; this.meleeStrikeAt = 0;
  }
  get weapon() { return this.weapons[this.cur]; }
  eyeY() { return this.pos.y + (this.crouch ? T.crouchEye : T.eye); }
  eyePos(out) { return out.set(this.pos.x, this.eyeY(), this.pos.z); }
  aimDir(out) { const cp = Math.cos(this.pitch); return out.set(-Math.sin(this.yaw) * cp, Math.sin(this.pitch), -Math.cos(this.yaw) * cp); }
}
function blankInput() { return { fx: 0, fz: 0, jump: false, fire: false, melee: false, grenade: false, reload: false, swap: false, use: false, crouch: false }; }
const makeWeapon = (id) => ({ def: WEAPONS[id], mag: WEAPONS[id].mag, reserve: WEAPONS[id].reserve });

// ---------------------------------------------------------------- game state
const G = {
  state: 'menu', time: 0, matchTime: 0, entities: [], player: null, focus: null,
  pickups: [], grenades: [], orbs: [], fx: [], shake: 0, zoomed: false, feed: [], multi: { count: 0, until: 0 },
  usingPad: false, lastBeep: 0,
  kickP: 0, kickY: 0, kickRecover: 10, roll: 0, fovPunch: 0, vmKick: 0, vmRot: 0, pumpT: 9, meleeT: 9, hitStop: 0,
};
window.__shockline = G; window.__W = WEAPONS; // handy for debugging in the console

const tA = new V3(), tB = new V3(), tC = new V3(), tD = new V3(), tE = new V3();
const ray = new THREE.Ray();
const R = T.radius;

// ---------------------------------------------------------------- physics
function moveEntity(e, dt) {
  const p = e.pos, h = e.height, wasGround = e.onGround;
  for (const axis of ['x', 'z']) {
    const d = e.vel[axis] * dt; if (!d) continue;
    const old = p[axis]; p[axis] += d;
    let hits = world.query(p.x - R, p.y + 0.001, p.z - R, p.x + R, p.y + h, p.z + R);
    if (!hits.length) continue;
    let top = -Infinity, face = d > 0 ? Infinity : -Infinity;
    for (const b of hits) {
      top = Math.max(top, b.max.y);
      face = d > 0 ? Math.min(face, b.min[axis]) : Math.max(face, b.max[axis]);
    }
    if (wasGround && top - p.y <= T.stepHeight && !world.query(p.x - R, top + 0.001, p.z - R, p.x + R, top + h, p.z + R).length) {
      e.viewOffset -= top - p.y; p.y = top; continue;
    }
    p[axis] = d > 0 ? face - R - 0.001 : face + R + 0.001;
    if ((d > 0 && p[axis] < old) || (d < 0 && p[axis] > old) || world.query(p.x - R, p.y + 0.001, p.z - R, p.x + R, p.y + h, p.z + R).length) p[axis] = old;
    e.vel[axis] = 0;
  }
  e.vel.y -= T.gravity * dt;
  const dy = e.vel.y * dt;
  p.y += dy;
  e.onGround = false;
  const hits = world.query(p.x - R, p.y + 0.001, p.z - R, p.x + R, p.y + h, p.z + R);
  if (hits.length) {
    if (dy <= 0) {
      let top = -Infinity; for (const b of hits) top = Math.max(top, b.max.y);
      if (!wasGround && e.vel.y < -6 && e === G.player) sfx.play('land', 0.6);
      p.y = top; e.vel.y = 0; e.onGround = true;
    } else {
      let bot = Infinity; for (const b of hits) bot = Math.min(bot, b.min.y);
      p.y = bot - h - 0.002; e.vel.y = 0;
    }
  } else if (wasGround && e.vel.y <= 0) {
    const below = world.query(p.x - R, p.y - T.stepHeight, p.z - R, p.x + R, p.y + 0.001, p.z + R);
    if (below.length) {
      let top = -Infinity; for (const b of below) top = Math.max(top, b.max.y);
      e.viewOffset += p.y - top; p.y = top; e.vel.y = 0; e.onGround = true;
    }
  }
  e.viewOffset = clamp(e.viewOffset * Math.exp(-14 * dt), -1, 1);
  if (p.y < -20) killEntity(e, null, 'fell');
}

function moveTowards(cur, target, maxDelta) {
  const dx = target.x - cur.x, dz = target.z - cur.z, d = Math.hypot(dx, dz);
  if (d <= maxDelta || d === 0) { cur.x = target.x; cur.z = target.z; }
  else { cur.x += (dx / d) * maxDelta; cur.z += (dz / d) * maxDelta; }
}

// ---------------------------------------------------------------- hitscan
function rayEntity(origin, dir, e, out) {
  ray.origin.copy(origin); ray.direction.copy(dir);
  let best = Infinity, head = false;
  const hc = tE.set(e.pos.x, e.pos.y + e.height - 0.2, e.pos.z);
  const sph = rayEntity.sph || (rayEntity.sph = new THREE.Sphere());
  sph.center.copy(hc); sph.radius = 0.24;
  if (ray.intersectSphere(sph, out)) { best = out.distanceTo(origin); head = true; }
  const box = rayEntity.box || (rayEntity.box = new THREE.Box3());
  box.min.set(e.pos.x - 0.38, e.pos.y, e.pos.z - 0.38); box.max.set(e.pos.x + 0.38, e.pos.y + e.height - 0.38, e.pos.z + 0.38);
  if (ray.intersectBox(box, out)) { const t = out.distanceTo(origin); if (t < best) { best = t; head = false; } }
  return { t: best, head };
}

function hitscan(origin, dir, maxT, shooter) {
  ray.origin.copy(origin); ray.direction.copy(dir);
  const w = world.raycast(ray, maxT);
  let res = { t: w.t, ent: null, head: false };
  for (const e of G.entities) {
    if (e === shooter || !e.alive) continue;
    const r = rayEntity(origin, dir, e, tD);
    if (r.t < res.t) res = { t: r.t, ent: e, head: r.head };
  }
  return res;
}

function spreadDir(dir, spread, out) {
  out.copy(dir);
  if (!spread) return out;
  const u = tB.set(0, 1, 0).cross(dir); if (u.lengthSq() < 1e-6) u.set(1, 0, 0); u.normalize();
  const v = tC.crossVectors(dir, u);
  const r = spread * Math.sqrt(Math.random()), a = Math.random() * Math.PI * 2;
  return out.addScaledVector(u, Math.cos(a) * r).addScaledVector(v, Math.sin(a) * r).normalize();
}

// ---------------------------------------------------------------- damage
function applyDamage(target, amount, o) {
  if (!target.alive) return;
  const shieldWasDown = target.shield <= 0;
  target.lastDamage = G.time; target.lastAttacker = o.attacker; target.charging = false;
  let dmg = amount;
  if (target.shield > 0 && !o.instakill) {
    const sm = o.shieldMult || 1, sd = dmg * sm;
    if (sd >= target.shield) {
      const over = (sd - target.shield) / sm;
      target.shield = 0; target.shieldFlash = 1.5;
      burst(target.pos.x, target.pos.y + 1.2, target.pos.z, 0x8ff8ff, 22, 5);
      sfx.play('shieldPop', target === G.player ? 1 : volAt(target.pos) * 0.8);
      dmg = o.bleed ? over : 0;
    } else { target.shield -= sd; target.shieldFlash = 1; dmg = 0; }
    if (target === G.player) flash('shield-flash', 0.5);
  }
  if (o.instakill) dmg = 999;
  if (dmg > 0) {
    let hd = dmg * (o.healthMult || 1);
    if (o.head && shieldWasDown && o.headMult) hd *= o.headMult;
    target.health -= hd;
    if (target === G.player) flash('vignette', 0.7);
  }
  if (target === G.player) { G.zoomed = false; G.shake = Math.max(G.shake, 0.06); }
  if (o.attacker === G.player && target !== G.player) showHitmarker(o.head && target.shield <= 0);
  if (target.isBot && o.attacker && o.attacker !== target) { target.lastSeenPos.copy(o.attacker.pos); target.lastSeenTime = G.time; }
  if (target.health <= 0) killEntity(target, o.attacker, o.weapon, o.head);
}

function killEntity(victim, attacker, weaponLabel, head) {
  if (!victim.alive) return;
  victim.alive = false; victim.deaths++; victim.respawnAt = G.time + T.respawnTime; victim.deathTime = G.time;
  victim.health = 0; victim.burstLeft = 0; victim.lungeT = 0;
  if (attacker && attacker !== victim) {
    attacker.kills++;
    if (attacker === G.player) {
      sfx.play('kill', 0.8);
      G.multi.count = G.time < G.multi.until ? G.multi.count + 1 : 1; G.multi.until = G.time + 4;
      centerMsg(G.multi.count > 1 ? `${G.multi.count}x KILL` : `Took down ${victim.name}`);
    }
  } else { victim.kills = Math.max(0, victim.kills - 1); }
  addFeed(attacker && attacker !== victim ? attacker.name : null, victim.name, weaponLabel, head);
  sfx.play('death', victim === G.player ? 0.8 : volAt(victim.pos) * 0.6);
  // drop the weapon in hand with its ammo
  const w = victim.weapon;
  if (w && (w.mag + w.reserve) > 0) {
    spawnPickup({ kind: 'weapon', weapon: w.def.id, pos: victim.pos.clone().setY(victim.pos.y + 0.05), respawn: null }, { mag: w.mag, reserve: w.reserve });
  }
  if (victim === G.player) { G.zoomed = false; }
  if (attacker && attacker.kills >= T.scoreLimit) endMatch();
}

// ---------------------------------------------------------------- weapons
function muzzlePos(e, out) {
  e.eyePos(out);
  const fwd = e.aimDir(tB), right = tC.set(Math.cos(e.yaw), 0, -Math.sin(e.yaw));
  return out.addScaledVector(fwd, 0.6).addScaledVector(right, 0.2).add(tB.set(0, -0.15, 0));
}

function fireShot(e) {
  const w = e.weapon, def = w.def;
  if (w.mag <= 0) { e.burstLeft = 0; return; }
  w.mag--; e.lastFired = G.time;
  sfx.play(def.sound, e === G.player ? 0.9 : volAt(e.pos), { spin: e.spin });
  const eye = e.eyePos(new V3()), aim = e.aimDir(new V3());
  let spread = def.spread * (e.crouch ? 0.7 : 1) * (e.onGround ? 1 : 1.6);
  if (def.scope && !(e === G.player && G.zoomed) && e !== G.player) spread = 0.004;
  if (def.scope && e === G.player && !G.zoomed) spread = 0.03; // GUESS: rail is inaccurate unscoped
  if (e.isBot) spread += DIFFICULTY[settings.difficulty].aimError * 0.35;
  if (e === G.player && G.usingPad) magnetize(e, eye, aim);
  const muzzle = muzzlePos(e, new V3());
  if (def.projectile === 'orb') { launchOrb(e, def, eye, aim); muzzleFlash(e, def, muzzle); if (e === G.player) applyFeel(def); return; }
  const pellets = def.pellets || 1;
  const dir = new V3();
  for (let i = 0; i < pellets; i++) {
    spreadDir(aim, spread, dir);
    const hit = hitscan(eye, dir, 200, e);
    const end = eye.clone().addScaledVector(dir, Math.min(hit.t, 200));
    if (hit.ent) {
      let dmg = def.damage;
      if (def.falloff) { const [a, b] = def.falloff; dmg *= hit.t <= a ? 1 : hit.t >= b ? 0.25 : 1 - 0.75 * (hit.t - a) / (b - a); }
      const inst = def.headInstakill && hit.head;
      applyDamage(hit.ent, dmg, { attacker: e, head: hit.head, headMult: def.headMult, shieldMult: def.shieldMult, healthMult: def.healthMult, bleed: def.bleed, instakill: inst, weapon: def.name });
      sparks(end, hit.ent.shield > 0 ? 0x8ff8ff : 0xff5050, 4);
    } else if (hit.t < 200) sparks(end, 0xffd090, 3);
    if (def.id === 'arc') lightning(muzzle, end, def.tracer);
    else if (def.id === 'rail') railBeam(muzzle, end, def.tracer);
    else if (def.id === 'scatter') tracer(muzzle, muzzle.clone().lerp(end, Math.min(1, 7 / Math.max(hit.t, 0.1))), def.tracer, 0.07, 0.03);
    else tracer(muzzle, end, def.tracer, 0.06, def.id === 'pistol' ? 0.03 : 0.018);
  }
  muzzleFlash(e, def, muzzle);
  if (e === G.player) applyFeel(def);
}

// Gamepad aim assist: bend shots onto a target within ~2 degrees.
function magnetize(e, eye, aim) {
  let best = 0.035, bestDir = null;
  for (const o of G.entities) {
    if (o === e || !o.alive) continue;
    for (const y of [o.height - 0.2, o.height * 0.6]) {
      const d = tA.set(o.pos.x, o.pos.y + y, o.pos.z).sub(eye);
      const dist = d.length(); d.divideScalar(dist);
      const ang = Math.acos(clamp(d.dot(aim), -1, 1));
      if (ang < best && world.los(eye, tB.copy(eye).addScaledVector(d, dist))) { best = ang; bestDir = d.clone(); }
    }
  }
  if (bestDir) aim.copy(bestDir);
}

const DEG = Math.PI / 180;
function applyFeel(def) {
  const f = def.feel;
  G.kickP += f.kick * DEG * rand(0.85, 1.15);
  G.kickY += f.kickYaw * DEG * rand(-1, 1);
  G.kickRecover = f.recover;
  G.vmKick = Math.min(0.25, G.vmKick + f.vmKick);
  G.vmRot = Math.min(0.8, G.vmRot + f.vmRot);
  G.fovPunch += f.fov;
  G.shake = Math.max(G.shake, f.shake);
  if (def.id === 'scatter') G.pumpT = 0;
  rumble(...f.rumble);
}
function rumble(strong, weak, ms) {
  if (!G.usingPad) return;
  const pad = [...(navigator.getGamepads ? navigator.getGamepads() : [])].find((x) => x && x.connected);
  try { pad?.vibrationActuator?.playEffect('dual-rumble', { duration: ms, strongMagnitude: strong, weakMagnitude: weak }); } catch {}
}
function muzzleFlash(e, def, muzzle) {
  const [color, size] = def.feel.flash;
  if (e === G.player) {
    vmFlash.material.color.setHex(color); vmFlash.material.opacity = 1; vmFlash.material.rotation = Math.random() * Math.PI;
    vmFlash.scale.setScalar(size * rand(0.8, 1.2)); vmFlash.position.set(0, 0.01, def.feel.muzzle);
    muzzleLight.color.setHex(color); muzzleLight.position.copy(muzzle); muzzleLight.intensity = 8 + size * 30;
  } else {
    const s = new THREE.Sprite(new THREE.SpriteMaterial({ map: flashTex, color, blending: THREE.AdditiveBlending, depthWrite: false, transparent: true }));
    s.position.copy(muzzle); s.scale.setScalar(size * 2); s.material.rotation = Math.random() * Math.PI; scene.add(s);
    G.fx.push({ obj: s, life: 0.05, max: 0.05, kind: 'fade' });
  }
}

function startReload(e) {
  const w = e.weapon;
  if (e.reloading || w.mag >= w.def.mag || w.reserve <= 0) return;
  e.reloading = true; e.reloadUntil = G.time + w.def.reload; e.burstLeft = 0;
  if (e === G.player) { sfx.play('reload', 0.7); G.zoomed = false; }
}

function updateWeapon(e, dt) {
  const inp = e.input, w = e.weapon; if (!w) return;
  const def = w.def;
  e.fireCooldown -= dt; e.meleeCooldown -= dt; e.grenadeCooldown -= dt;
  const firePressed = inp.fire && !e.prevFire; e.prevFire = inp.fire;
  if (e.reloading && G.time >= e.reloadUntil) {
    const take = Math.min(def.mag - w.mag, w.reserve); w.mag += take; w.reserve -= take; e.reloading = false;
  }
  if (inp.swap && e.weapons.length > 1) {
    e.cur = 1 - e.cur; e.reloading = false; e.burstLeft = 0; e.fireCooldown = 0.45;
    if (e === G.player) { sfx.play('swap', 0.8); G.zoomed = false; G.swapAnim = 1; }
  }
  if (e.burstLeft > 0) {
    e.burstTimer -= dt;
    if (e.burstTimer <= 0) { fireShot(e); e.burstLeft--; e.burstTimer = def.burstGap; if (e.burstLeft === 0) sfx.play('carbineTail', e === G.player ? 0.8 : volAt(e.pos) * 0.6); }
  }
  if (inp.fire && e.fireCooldown <= 0 && !e.reloading && e.burstLeft === 0 && (def.auto || firePressed)) {
    if (w.mag <= 0) {
      if (w.reserve > 0) startReload(e);
      else if (firePressed && e === G.player) sfx.play('empty', 0.6);
      e.fireCooldown = 0.25;
    } else if (def.mode === 'burst') {
      e.burstLeft = def.burst; e.burstTimer = 0; e.fireCooldown = def.cooldown;
    } else { fireShot(e); e.fireCooldown = def.spinCooldown ? def.cooldown + (def.spinCooldown - def.cooldown) * e.spin : def.cooldown; }
  }
  // Arc Repeater spin-up: faster and higher-pitched the longer you hold
  const arcOn = def.id === 'arc' && inp.fire && w.mag > 0 && !e.reloading;
  e.spin = arcOn ? Math.min(1, e.spin + dt / 1.5) : Math.max(0, e.spin - dt * 2);
  if (e === G.player) {
    sfx.arc(arcOn, e.spin, 0.9);
    if (e.arcWas && !arcOn) sfx.play('arcEnd', 0.8);
  }
  e.arcWas = arcOn;
  if (e.meleeStrikeAt && G.time >= e.meleeStrikeAt) { e.meleeStrikeAt = 0; meleeStrike(e); }
  if (inp.reload) startReload(e);
  if (inp.melee && e.meleeCooldown <= 0) melee(e);
  if (inp.grenade && e.grenades > 0 && e.grenadeCooldown <= 0) throwGrenade(e);
}

// Melee: wind-up (0.08 s), then the strike checks for a target.
function melee(e) {
  e.meleeCooldown = T.meleeCooldown; e.reloading = false; e.burstLeft = 0;
  e.meleeStrikeAt = G.time + 0.08;
  if (e === G.player) { G.meleeT = 0; sfx.play('whoosh', 0.7); }
}
function meleeStrike(e) {
  const eye = e.eyePos(tA), aim = e.aimDir(tB);
  let best = null, bd = T.lungeRange;
  for (const o of G.entities) {
    if (o === e || !o.alive) continue;
    const c = tC.set(o.pos.x, o.pos.y + o.height * 0.6, o.pos.z);
    const d = c.distanceTo(eye);
    if (d > bd) continue;
    const toward = tD.subVectors(c, eye).normalize();
    if (toward.dot(aim) < 0.82) continue;
    if (!world.los(eye, c)) continue;
    best = o; bd = d;
  }
  if (!best) return;
  if (bd > T.meleeRange) { e.lungeT = 0.22; e.lungeTarget = best; if (e === G.player) { sfx.play('lunge', 0.8); G.fovPunch += 6; } }
  else meleeHit(e, best);
}

function meleeHit(e, o) {
  e.lungeT = 0;
  const toAttacker = tA.subVectors(e.pos, o.pos).setY(0).normalize();
  const oFwd = tB.set(-Math.sin(o.yaw), 0, -Math.cos(o.yaw));
  const behind = oFwd.dot(toAttacker) < -0.45;
  const near = e === G.player || o === G.player;
  sfx.play(behind ? 'meleeKill' : 'melee', near ? 1 : volAt(o.pos));
  const c = tD.set(o.pos.x, o.pos.y + 1.2, o.pos.z);
  burst(c.x, c.y, c.z, o.shield > 0 ? 0x8ff8ff : 0xffd090, 14, 4);
  if (near) G.hitStop = behind ? 0.12 : 0.07; // freeze-frame so contact lands
  if (e === G.player) { G.kickP -= 2.5 * DEG; G.roll += 4 * DEG; G.shake = Math.max(G.shake, 0.05); rumble(1, 1, 140); }
  applyDamage(o, T.meleeDamage, { attacker: e, bleed: true, instakill: behind, weapon: behind ? 'Melee (from behind)' : 'Melee' });
  const push = tC.subVectors(o.pos, e.pos).setY(0).normalize().multiplyScalar(5);
  o.vel.x += push.x; o.vel.z += push.z; o.vel.y = Math.max(o.vel.y, 2);
  if (o === G.player) { G.shake = 0.15; G.roll -= 5 * DEG; rumble(1, 0.6, 200); }
}

function throwGrenade(e) {
  e.grenades--; e.grenadeCooldown = 0.9;
  const eye = e.eyePos(new V3());
  let pitch = e.pitch;
  if (e.isBot && e.target) pitch += clamp(e.pos.distanceTo(e.target.pos) * 0.012, 0.05, 0.35);
  const cp = Math.cos(pitch);
  const dir = new V3(-Math.sin(e.yaw) * cp, Math.sin(pitch), -Math.cos(e.yaw) * cp);
  const vel = dir.clone().multiplyScalar(T.grenadeSpeed).add(new V3(0, 3, 0)).addScaledVector(e.vel, 0.5);
  const mesh = new THREE.Mesh(new THREE.SphereGeometry(0.11, 10, 8), mat(0x5a5f6e, 0, 0.6, 0.3));
  const glow = new THREE.Mesh(new THREE.SphereGeometry(0.05, 6, 4), mat(0xff8a2a, 3)); glow.position.y = 0.09; mesh.add(glow);
  mesh.castShadow = true; scene.add(mesh);
  G.grenades.push({ pos: eye.addScaledVector(dir, 0.5), vel, fuse: T.grenadeFuse, owner: e, mesh });
  sfx.play('throw', e === G.player ? 0.8 : volAt(e.pos));
}

// Bounce Orb: a slow plasma ball that bounces a few times and bursts when an enemy is close.
function launchOrb(e, def, eye, aim) {
  const dir = aim.clone();
  if (e.isBot && e.target) dir.y += clamp(e.pos.distanceTo(e.target.pos) * 0.008, 0.02, 0.2);
  dir.normalize();
  const mesh = new THREE.Mesh(new THREE.SphereGeometry(0.2, 16, 12), new THREE.MeshBasicMaterial({ color: 0x9ff8ff }));
  const halo = new THREE.Mesh(new THREE.SphereGeometry(0.36, 16, 12), new THREE.MeshBasicMaterial({ color: 0x3ff6ff, transparent: true, opacity: 0.35, blending: THREE.AdditiveBlending, depthWrite: false }));
  mesh.add(halo); scene.add(mesh);
  G.orbs.push({ pos: eye.clone().addScaledVector(dir, 0.7), vel: dir.multiplyScalar(def.orbSpeed).addScaledVector(e.vel, 0.3), life: def.orbLife, bounces: def.orbBounces, owner: e, def, mesh, halo, arm: 0.25 });
}
function updateOrbs(dt) {
  const r = 0.2;
  for (let i = G.orbs.length - 1; i >= 0; i--) {
    const o = G.orbs[i], d = o.def;
    o.life -= dt; o.arm -= dt;
    let burstNow = o.life <= 0;
    const sub = 4, h = dt / sub;
    for (let s = 0; s < sub && !burstNow; s++) {
      o.vel.y -= d.orbGravity * h;
      for (const axis of ['x', 'y', 'z']) {
        const old = o.pos[axis]; o.pos[axis] += o.vel[axis] * h;
        if (world.query(o.pos.x - r, o.pos.y - r, o.pos.z - r, o.pos.x + r, o.pos.y + r, o.pos.z + r).length) {
          o.pos[axis] = old; o.vel[axis] *= -0.78;
          if (--o.bounces < 0) { burstNow = true; break; }
          sfx.play('orbBounce', volAt(o.pos));
        }
      }
    }
    if (!burstNow && o.arm <= 0) for (const e of G.entities) {
      if (!e.alive || e === o.owner) continue;
      if (tA.set(e.pos.x, e.pos.y + e.height * 0.5, e.pos.z).distanceTo(o.pos) < d.orbTrigger) { burstNow = true; break; }
    }
    o.mesh.position.copy(o.pos);
    o.halo.scale.setScalar(1 + Math.sin(G.time * 30) * 0.15);
    if (burstNow) { orbBurst(o); scene.remove(o.mesh); G.orbs.splice(i, 1); }
  }
}
function orbBurst(o) {
  const c = o.pos, d = o.def;
  sfx.play('explosion', volAt(c)); sfx.play('shieldPop', volAt(c) * 0.8);
  boomLight.position.copy(c); boomLight.color.setHex(0x3ff6ff); boomLight.intensity = 50;
  burst(c.x, c.y, c.z, 0x7ff6ff, 28, 8);
  const ball = new THREE.Mesh(new THREE.SphereGeometry(1, 16, 12), new THREE.MeshBasicMaterial({ color: 0x7ff6ff, transparent: true, opacity: 0.9, blending: THREE.AdditiveBlending, depthWrite: false }));
  ball.position.copy(c); scene.add(ball);
  G.fx.push({ obj: ball, life: 0.3, max: 0.3, kind: 'orbball' });
  for (const e of G.entities) {
    if (!e.alive) continue;
    const chest = tA.set(e.pos.x, e.pos.y + e.height * 0.5, e.pos.z);
    const dist = chest.distanceTo(c);
    if (dist > d.orbRadius || !world.los(c, chest)) continue;
    const f = 1 - dist / d.orbRadius;
    e.vel.add(tB.subVectors(chest, c).normalize().multiplyScalar(8 * f)); e.vel.y += 3 * f;
    applyDamage(e, d.orbDamage * (0.35 + 0.65 * f), { attacker: o.owner, bleed: true, weapon: d.name });
  }
}

function updateGrenades(dt) {
  const r = 0.11;
  for (let i = G.grenades.length - 1; i >= 0; i--) {
    const g = G.grenades[i];
    g.fuse -= dt;
    const sub = 4, h = dt / sub;
    for (let s = 0; s < sub; s++) {
      g.vel.y -= T.gravity * h;
      for (const axis of ['x', 'y', 'z']) {
        const old = g.pos[axis]; g.pos[axis] += g.vel[axis] * h;
        if (world.query(g.pos.x - r, g.pos.y - r, g.pos.z - r, g.pos.x + r, g.pos.y + r, g.pos.z + r).length) {
          g.pos[axis] = old;
          if (Math.abs(g.vel[axis]) > 2.5) sfx.play('bounce', volAt(g.pos) * 0.7);
          g.vel[axis] *= -0.42;
          if (axis === 'y') { g.vel.x *= 0.7; g.vel.z *= 0.7; }
        }
      }
    }
    g.mesh.position.copy(g.pos);
    if (g.fuse <= 0) { explode(g); scene.remove(g.mesh); G.grenades.splice(i, 1); }
  }
}

function explode(g) {
  const c = g.pos;
  sfx.play('explosion', volAt(c) * 1.2);
  boomLight.position.copy(c); boomLight.color.setHex(0xffa040); boomLight.intensity = 60;
  burst(c.x, c.y, c.z, 0xffa040, 30, 9);
  const ball = new THREE.Mesh(new THREE.SphereGeometry(1, 16, 12), new THREE.MeshBasicMaterial({ color: 0xffb060, transparent: true, opacity: 0.9, blending: THREE.AdditiveBlending, depthWrite: false }));
  ball.position.copy(c); scene.add(ball);
  G.fx.push({ obj: ball, life: 0.35, max: 0.35, kind: 'ball' });
  if (G.focus && G.focus.alive) G.shake = Math.max(G.shake, clamp(0.5 - c.distanceTo(G.focus.pos) / 25, 0, 0.5));
  for (const e of G.entities) {
    if (!e.alive) continue;
    const chest = tA.set(e.pos.x, e.pos.y + e.height * 0.5, e.pos.z);
    const d = chest.distanceTo(c);
    if (d > T.grenadeRadius || !world.los(c.clone().setY(c.y + 0.15), chest)) continue;
    const f = 1 - d / T.grenadeRadius;
    const push = tB.subVectors(chest, c).normalize().multiplyScalar(12 * f);
    e.vel.add(push); e.vel.y += 4 * f;
    applyDamage(e, T.grenadeDamage * f, { attacker: g.owner, bleed: true, weapon: 'Frag' });
  }
}

// ---------------------------------------------------------------- pickups
function spawnPickup(spot, ammo) {
  const p = { ...spot, available: true, respawnAt: 0, mesh: pickupModel(spot), base: spot.pos.clone(), dropped: spot.respawn === null };
  p.ammo = ammo || (spot.kind === 'weapon' ? { mag: WEAPONS[spot.weapon].mag, reserve: WEAPONS[spot.weapon].reserve } : null);
  if (p.dropped) p.expireAt = G.time + 30;
  else {
    const ring = new THREE.Mesh(new THREE.RingGeometry(0.45, 0.6, 24), new THREE.MeshBasicMaterial({ color: spot.kind === 'health' ? 0xff3f5a : spot.kind === 'grenade' ? 0xff8a2a : 0x3ff6ff, side: THREE.DoubleSide, transparent: true, opacity: 0.8 }));
    ring.rotation.x = -Math.PI / 2; ring.position.copy(spot.pos).setY(spot.pos.y + 0.02); scene.add(ring); p.ring = ring;
  }
  p.mesh.position.copy(p.base); scene.add(p.mesh);
  G.pickups.push(p);
  return p;
}

function updatePickups(dt) {
  for (let i = G.pickups.length - 1; i >= 0; i--) {
    const p = G.pickups[i];
    if (p.dropped) {
      if (G.time > p.expireAt || !p.available) { scene.remove(p.mesh); G.pickups.splice(i, 1); continue; }
      p.mesh.position.set(p.base.x, p.base.y + 0.12, p.base.z); p.mesh.rotation.y += dt * 0.4;
    } else {
      if (!p.available && G.time >= p.respawnAt) { p.available = true; p.mesh.visible = true; if (p.kind === 'weapon') p.ammo = { mag: WEAPONS[p.weapon].mag, reserve: WEAPONS[p.weapon].reserve }; }
      p.mesh.position.set(p.base.x, p.base.y + 0.55 + Math.sin(G.time * 2 + p.base.x) * 0.08, p.base.z);
      p.mesh.rotation.y += dt * 1.2;
    }
  }
}

function consume(p) {
  if (p.dropped) p.available = false;
  else { p.available = false; p.mesh.visible = false; p.respawnAt = G.time + p.respawn; }
}

function checkPickups(e) {
  let prompt = null;
  for (const p of G.pickups) {
    if (!p.available) continue;
    const dx = p.base.x - e.pos.x, dz = p.base.z - e.pos.z, dy = p.base.y - e.pos.y;
    if (dx * dx + dz * dz > 1.5 || dy > 1.4 || dy < -0.6) continue;
    if (p.kind === 'health') {
      if (e.health < T.maxHealth) { e.health = T.maxHealth; consume(p); if (e === G.player) { sfx.play('pickup'); centerMsg('Health restored'); } }
    } else if (p.kind === 'grenade') {
      if (e.grenades < T.grenadeMax) { e.grenades = Math.min(T.grenadeMax, e.grenades + 2); consume(p); if (e === G.player) sfx.play('pickup'); }
    } else {
      const def = WEAPONS[p.weapon];
      const have = e.weapons.find((w) => w.def.id === p.weapon);
      if (have) {
        const room = def.reserve * 1.5 - have.reserve;
        if (room > 0 && (p.ammo.mag + p.ammo.reserve) > 0) {
          const take = Math.min(room, p.ammo.mag + p.ammo.reserve);
          have.reserve += take; consume(p); if (e === G.player) sfx.play('pickup', 0.7);
        }
      } else if (e.weapons.length < 2) {
        e.weapons.push({ def, mag: p.ammo.mag, reserve: p.ammo.reserve }); consume(p);
        if (e === G.player) sfx.play('pickup');
      } else if (e.isBot) {
        const worst = e.weapons[0].def.priority <= e.weapons[1].def.priority ? 0 : 1;
        if (def.priority > e.weapons[worst].def.priority) swapFor(e, p, worst);
      } else {
        prompt = p;
      }
    }
  }
  if (e === G.player) {
    if (prompt) {
      $('prompt').textContent = `Hold ${G.usingPad ? 'X' : 'E'} to swap for ${WEAPONS[prompt.weapon].name}`;
      $('prompt').style.opacity = 1;
      if (e.input.use) { e.useHeld += 1 / 60; if (e.useHeld > 0.25) { swapFor(e, prompt, e.cur); e.useHeld = 0; } }
      else e.useHeld = 0;
    } else $('prompt').style.opacity = 0;
  }
}

function swapFor(e, p, slot) {
  const old = e.weapons[slot];
  if (old.mag + old.reserve > 0) spawnPickup({ kind: 'weapon', weapon: old.def.id, pos: e.pos.clone().setY(e.pos.y + 0.05).add(new V3(rand(-0.4, 0.4), 0, rand(-0.4, 0.4))), respawn: null }, { mag: old.mag, reserve: old.reserve });
  e.weapons[slot] = { def: WEAPONS[p.weapon], mag: p.ammo.mag, reserve: p.ammo.reserve };
  e.cur = slot; e.reloading = false; e.burstLeft = 0; e.fireCooldown = 0.4;
  consume(p);
  if (e === G.player) { sfx.play('pickup'); G.zoomed = false; G.swapAnim = 1; }
}

// ---------------------------------------------------------------- entity update
function spawnEntity(e) {
  let best = [], others = G.entities.filter((o) => o !== e && o.alive);
  for (const s of world.spawns) {
    let md = 999;
    for (const o of others) md = Math.min(md, o.pos.distanceTo(s.pos));
    best.push({ s, md });
  }
  best.sort((a, b) => b.md - a.md);
  const s = best[Math.floor(Math.random() * Math.min(3, best.length))].s;
  e.pos.copy(s.pos); e.vel.set(0, 0, 0); e.yaw = s.yaw; e.pitch = 0;
  e.alive = true; e.shield = T.maxShield; e.health = T.maxHealth; e.charging = false;
  e.weapons = [makeWeapon('carbine'), makeWeapon('pistol')]; e.cur = 0; e.grenades = T.grenadeStart;
  // Testing shortcut: ?give=orb,marksman spawns you (everyone in ?demo) with those guns.
  if (GIVE.length && (e === G.player || DEMO)) GIVE.slice(0, 2).forEach((id, i) => { e.weapons[i] = makeWeapon(id); });
  e.height = T.height; e.crouch = false; e.reloading = false; e.burstLeft = 0; e.lungeT = 0; e.fireCooldown = 0.3;
  e.target = null; e.path = null; e.lastSeenTime = -99; e.onGround = false; e.viewOffset = 0;
  e.mesh.rotation.set(0, 0, 0); e.mesh.visible = e !== G.focus;
  if (e === G.player) G.zoomed = false;
}

function updateEntity(e, dt) {
  if (!e.alive) {
    if (G.time >= e.respawnAt) spawnEntity(e);
    return;
  }
  const inp = e.input;
  // crouch
  if (inp.crouch) { e.crouch = true; e.height = T.crouchHeight; }
  else if (e.crouch && !world.query(e.pos.x - R, e.pos.y + 0.001, e.pos.z - R, e.pos.x + R, e.pos.y + T.height, e.pos.z + R).length) { e.crouch = false; e.height = T.height; }
  // movement
  if (e.lungeT > 0) {
    e.lungeT -= dt;
    const t = e.lungeTarget;
    if (!t || !t.alive) e.lungeT = 0;
    else {
      const d = tA.subVectors(t.pos, e.pos); const dist = Math.hypot(d.x, d.z);
      if (dist < T.meleeRange * 0.8) meleeHit(e, t);
      else { e.vel.x = (d.x / dist) * 13; e.vel.z = (d.z / dist) * 13; }
    }
  } else {
    let fx = inp.fx, fz = inp.fz; const m = Math.hypot(fx, fz); if (m > 1) { fx /= m; fz /= m; }
    const sy = Math.sin(e.yaw), cy = Math.cos(e.yaw);
    const speed = T.walkSpeed * (e.crouch ? T.crouchSpeedMult : 1) * (e === G.player && G.zoomed ? 0.85 : 1);
    const target = tA.set((cy * fx - sy * fz) * speed, 0, (-sy * fx - cy * fz) * speed);
    if (e.onGround) moveTowards(e.vel, target, T.groundAccel * dt);
    else if (m > 0.05) moveTowards(e.vel, target, T.airAccel * dt);
    if (inp.jump && e.onGround) { e.vel.y = T.jumpVel; e.onGround = false; }
  }
  moveEntity(e, dt);
  if (!e.alive) return;
  updateWeapon(e, dt);
  // shields
  if (G.time - e.lastDamage > T.shieldDelay && e.shield < T.maxShield) {
    if (!e.charging) { e.charging = true; if (e === G.player) sfx.play('shieldCharge', 0.8); }
    e.shield = Math.min(T.maxShield, e.shield + T.shieldRate * dt);
  } else if (e.shield >= T.maxShield) e.charging = false;
  if (e === G.player && e.shield <= 0 && !e.charging && G.time - G.lastBeep > 0.5) { G.lastBeep = G.time; sfx.play('beep'); }
  e.shieldFlash = Math.max(0, e.shieldFlash - dt * 3);
  checkPickups(e);
}

// ---------------------------------------------------------------- bots
function turnToward(e, yaw, pitch, rate, dt) {
  const dy = wrapAngle(yaw - e.yaw), dp = pitch - e.pitch;
  // ease in: fast when far off, slower when close (feels less robotic)
  const m = rate * dt * (0.35 + Math.min(1, Math.abs(dy) + Math.abs(dp)));
  e.yaw = wrapAngle(e.yaw + clamp(dy, -m, m));
  e.pitch += clamp(dp, -m, m);
}

function pickGoal(b) {
  let goal = null;
  if (G.time - b.lastSeenTime < 6) goal = b.lastSeenPos;
  else if (Math.random() < 0.65) {
    const minPri = Math.min(...b.weapons.map((w) => w.def.priority));
    let bd = Infinity;
    for (const p of G.pickups) {
      if (!p.available) continue;
      let want = false;
      if (p.kind === 'weapon') want = WEAPONS[p.weapon].priority > minPri && !b.weapons.some((w) => w.def.id === p.weapon);
      else if (p.kind === 'health') want = b.health < T.maxHealth * 0.7;
      else if (p.kind === 'grenade') want = b.grenades < 2;
      if (!want) continue;
      const d = p.base.distanceTo(b.pos);
      if (d < bd) { bd = d; goal = p.base; }
    }
  }
  if (!goal) { const n = world.nodes[Math.floor(Math.random() * world.nodes.length)]; goal = new V3(n.x, n.y, n.z); }
  b.path = world.findPath(world.nearestNode(b.pos), world.nearestNode(goal));
  b.pathIdx = 0; b.goalUntil = G.time + 14;
}

function updateBot(b, dt) {
  const D = DIFFICULTY[settings.difficulty];
  const inp = b.input; Object.assign(inp, blankInput());
  const eye = b.eyePos(new V3());
  b.think -= dt;
  if (b.think <= 0) {
    b.think = 0.12 + Math.random() * 0.06;
    let best = null, bestScore = Infinity;
    const aim = b.aimDir(tD);
    for (const o of G.entities) {
      if (o === b || !o.alive) continue;
      const chest = tB.set(o.pos.x, o.pos.y + o.height * 0.7, o.pos.z);
      const dist = eye.distanceTo(chest); if (dist > 80) continue;
      const toward = tC.subVectors(chest, eye).normalize();
      const aware = toward.dot(aim) > 0.3 || dist < 7 || (b.lastAttacker === o && G.time - b.lastDamage < 2) || (G.time - o.lastFired < 0.5 && dist < 35);
      if (!aware || !world.los(eye, chest)) continue;
      const score = dist - (o === b.target ? 10 : 0) - (o.shield <= 0 ? 5 : 0);
      if (score < bestScore) { bestScore = score; best = o; }
    }
    if (best !== b.target) { b.target = best; if (best) { b.reactAt = G.time + D.reaction * rand(0.7, 1.3); b.aimHead = Math.random() < D.headChance; } }
    b.targetVisible = !!best;
    if (best) { b.lastSeenPos.copy(best.pos); b.lastSeenTime = G.time; b.path = null; }
  }
  b.errTimer -= dt;
  if (b.errTimer <= 0) { b.errTimer = rand(0.3, 0.7); b.errYawT = rand(-1, 1) * D.aimError; b.errPitchT = rand(-1, 1) * D.aimError * 0.6; }
  b.errYaw += (b.errYawT - b.errYaw) * Math.min(1, dt * 4);
  b.errPitch += (b.errPitchT - b.errPitch) * Math.min(1, dt * 4);
  const w = b.weapon, def = w.def;

  const t = b.target;
  if (t && t.alive && b.targetVisible) {
    const ap = tB.set(t.pos.x, t.pos.y + (b.aimHead && t.shield <= 0 ? t.height - 0.2 : t.height * 0.62), t.pos.z);
    const dx = ap.x - eye.x, dy = ap.y - eye.y, dz = ap.z - eye.z, hd = Math.hypot(dx, dz), dist = Math.hypot(hd, dy);
    const wantYaw = Math.atan2(-dx, -dz) + b.errYaw, wantPitch = Math.atan2(dy, hd) + b.errPitch;
    turnToward(b, wantYaw, wantPitch, D.turnRate, dt);
    const err = Math.abs(wrapAngle(wantYaw - b.yaw)) + Math.abs(wantPitch - b.pitch);
    // switch to the better weapon for this range
    if (G.time > b.nextSwapCheck && b.weapons.length > 1) {
      b.nextSwapCheck = G.time + 2;
      const other = b.weapons[1 - b.cur], [lo, hi] = def.botRange, [olo, ohi] = other.def.botRange;
      const otherFits = dist >= olo && dist <= ohi && other.mag + other.reserve > 0;
      if ((w.mag + w.reserve === 0 && other.mag + other.reserve > 0) || ((dist < lo || dist > hi) && otherFits) || (otherFits && other.def.priority > def.priority)) inp.swap = true;
    }
    if (G.time > b.reactAt && err < D.fireCone && dist < def.botRange[1] * 1.4) {
      if (def.auto) inp.fire = true;
      else if (G.time >= b.nextSemi) { inp.fire = true; b.nextSemi = G.time + def.cooldown + rand(0, D.semiDelay); }
    }
    if (dist < T.meleeRange + 0.5 && G.time > b.reactAt) inp.melee = true;
    if (b.grenades > 0 && dist > 8 && dist < 24 && G.time > b.nextGrenade) {
      if (Math.random() < D.grenadeChance) inp.grenade = true;
      b.nextGrenade = G.time + rand(3, 6);
    }
    b.strafeTimer -= dt;
    if (b.strafeTimer <= 0) { b.strafeTimer = rand(0.4, 1.5); b.strafeDir = Math.random() < 0.5 ? -1 : 1; if (Math.random() < D.jumpChance) inp.jump = true; }
    const [lo, hi] = def.botRange;
    inp.fx = b.strafeDir * D.strafe;
    inp.fz = dist > hi ? 1 : dist < lo ? -1 : 0;
    if (Math.hypot(b.vel.x, b.vel.z) < 0.5 && b.onGround) b.strafeDir *= -1;
    if (w.mag === 0) inp.reload = true;
  } else {
    if (!b.path || b.pathIdx >= b.path.length || G.time > b.goalUntil) pickGoal(b);
    let wantYaw = b.yaw;
    if (b.path && b.pathIdx < b.path.length) {
      // skip ahead if close
      let n = world.nodes[b.path[b.pathIdx]];
      while (n && Math.hypot(n.x - b.pos.x, n.z - b.pos.z) < 0.9 && Math.abs(n.y - b.pos.y) < 1.2) {
        b.pathIdx++; n = b.pathIdx < b.path.length ? world.nodes[b.path[b.pathIdx]] : null;
      }
      if (n) {
        const dx = n.x - b.pos.x, dz = n.z - b.pos.z, hd = Math.hypot(dx, dz);
        wantYaw = Math.atan2(-dx, -dz);
        const off = Math.abs(wrapAngle(wantYaw - b.yaw));
        inp.fz = off < 0.9 ? 1 : 0.15;
        if (n.y > b.pos.y + 0.6 && hd < 2.2) inp.jump = true;
      }
    }
    if (b.lastAttacker && b.lastAttacker.alive && G.time - b.lastDamage < 1.5) {
      const a = b.lastAttacker.pos; wantYaw = Math.atan2(-(a.x - b.pos.x), -(a.z - b.pos.z));
    }
    turnToward(b, wantYaw, 0, D.turnRate * 0.8, dt);
    if (inp.fz > 0.5 && Math.hypot(b.vel.x, b.vel.z) < 0.8) {
      b.stuckT += dt;
      if (b.stuckT > 0.5) inp.jump = true;
      if (b.stuckT > 2) { b.path = null; b.stuckT = 0; }
    } else b.stuckT = 0;
    if (w.mag < def.mag * 0.5 && w.reserve > 0) inp.reload = true;
    if (b.weapons.length > 1 && b.weapons[1 - b.cur].def.priority > def.priority && G.time > b.nextSwapCheck) { inp.swap = true; b.nextSwapCheck = G.time + 3; }
  }
}

// ---------------------------------------------------------------- input
const keys = {}, pressed = new Set();
let mouseDX = 0, mouseDY = 0, mouseL = false;
const padPrev = [];
addEventListener('keydown', (e) => {
  if (!keys[e.code]) pressed.add(e.code);
  keys[e.code] = true;
  if (['Tab', 'Space', 'ControlLeft'].includes(e.code) && G.state === 'playing') e.preventDefault();
  G.usingPad = false;
});
addEventListener('keyup', (e) => { keys[e.code] = false; });
addEventListener('mousemove', (e) => { if (document.pointerLockElement) { mouseDX += e.movementX; mouseDY += e.movementY; G.usingPad = false; } });
addEventListener('mousedown', (e) => {
  if (G.state !== 'playing') return;
  if (!document.pointerLockElement && !DEMO) { lockPointer(); return; }
  if (e.button === 0) mouseL = true;
  if (e.button === 2) pressed.add('Mouse2');
});
addEventListener('mouseup', (e) => { if (e.button === 0) mouseL = false; });
addEventListener('contextmenu', (e) => e.preventDefault());
addEventListener('wheel', () => { if (G.state === 'playing') pressed.add('Wheel'); });

function lockPointer() { try { const p = renderer.domElement.requestPointerLock(); if (p && p.catch) p.catch(() => {}); } catch {} }
document.addEventListener('pointerlockchange', () => {
  if (!document.pointerLockElement && G.state === 'playing' && !G.usingPad) pause();
});

function readPlayerInput(dt) {
  const p = G.player, inp = p.input;
  Object.assign(inp, blankInput());
  inp.fx = (keys.KeyD ? 1 : 0) - (keys.KeyA ? 1 : 0);
  inp.fz = (keys.KeyW ? 1 : 0) - (keys.KeyS ? 1 : 0);
  inp.jump = !!keys.Space;
  inp.crouch = !!(keys.ControlLeft || keys.KeyC);
  inp.fire = mouseL;
  inp.melee = pressed.has('KeyF') || pressed.has('KeyV');
  inp.grenade = pressed.has('KeyG');
  inp.reload = pressed.has('KeyR');
  inp.use = !!keys.KeyE;
  inp.swap = pressed.has('KeyQ') || pressed.has('Wheel') || (pressed.has('Digit1') && p.cur !== 0) || (pressed.has('Digit2') && p.cur !== 1);
  let zoomToggle = pressed.has('Mouse2');
  const zoomMul = G.zoomed ? 1 / (p.weapon?.def.zoom || 1) : 1;
  const sens = 0.0022 * settings.sens * zoomMul;
  p.yaw = wrapAngle(p.yaw - mouseDX * sens);
  p.pitch = clamp(p.pitch - mouseDY * sens * (settings.invertY ? -1 : 1), -1.5, 1.5);
  mouseDX = mouseDY = 0;
  let scoreboard = !!keys.Tab;

  // gamepad (standard mapping)
  const pads = navigator.getGamepads ? navigator.getGamepads() : [];
  const pad = [...pads].find((x) => x && x.connected);
  if (pad) {
    const b = (i) => !!pad.buttons[i]?.pressed;
    const edge = (i) => b(i) && !padPrev[i];
    const dz = (v) => (Math.abs(v) < 0.15 ? 0 : (v - Math.sign(v) * 0.15) / 0.85);
    const lx = dz(pad.axes[0] || 0), ly = dz(pad.axes[1] || 0), rx = dz(pad.axes[2] || 0), ry = dz(pad.axes[3] || 0);
    if (lx || ly || rx || ry || pad.buttons.some((x) => x.pressed)) G.usingPad = true;
    if (G.usingPad) {
      if (lx || ly) { inp.fx = lx; inp.fz = -ly; }
      // aim slowdown over targets (gamepad only)
      const slow = aimOverEnemy() ? 0.55 : 1;
      const curve = (v) => Math.sign(v) * v * v;
      p.yaw = wrapAngle(p.yaw - curve(rx) * 3.0 * settings.sens * zoomMul * slow * dt);
      p.pitch = clamp(p.pitch - curve(ry) * 2.1 * settings.sens * zoomMul * slow * dt * (settings.invertY ? -1 : 1), -1.5, 1.5);
      inp.jump = inp.jump || b(0);
      inp.melee = inp.melee || edge(1);
      inp.use = inp.use || b(2);
      if (edge(2) && !nearSwapPickup()) inp.reload = true;
      inp.swap = inp.swap || edge(3);
      inp.grenade = inp.grenade || edge(6) || edge(4);
      inp.fire = inp.fire || (pad.buttons[7]?.value > 0.3);
      if (edge(10)) G.padCrouch = !G.padCrouch;
      inp.crouch = inp.crouch || !!G.padCrouch;
      if (edge(11)) zoomToggle = true;
      scoreboard = scoreboard || b(8);
      if (edge(9)) { pause(); }
    }
    pad.buttons.forEach((x, i) => (padPrev[i] = x.pressed));
  }
  if (zoomToggle && p.alive && p.weapon?.def.zoom) G.zoomed = !G.zoomed;
  $('scoreboard').style.display = scoreboard ? 'block' : 'none';
  if (scoreboard) renderScoreboard();
  pressed.clear();
}
function nearSwapPickup() { return $('prompt').style.opacity === '1'; }
function aimOverEnemy() {
  const p = G.player; if (!p.alive) return false;
  const eye = p.eyePos(tA), aim = p.aimDir(tB);
  for (const o of G.entities) {
    if (o === p || !o.alive) continue;
    const d = tC.set(o.pos.x, o.pos.y + o.height * 0.6, o.pos.z).sub(eye);
    const dist = d.length();
    if (dist < 80 && d.normalize().dot(aim) > Math.cos(0.06 + 0.5 / Math.max(dist, 1))) return true;
  }
  return false;
}

// ---------------------------------------------------------------- effects
function volAt(pos) { const f = G.focus || G.player; return f ? 1 / (1 + pos.distanceTo(f.pos) / 12) : 0.5; }
const sparkGeo = new THREE.BoxGeometry(0.06, 0.06, 0.06);
function sparks(pos, color, n) { burst(pos.x, pos.y, pos.z, color, n, 3); }
function burst(x, y, z, color, n, speed) {
  const m = new THREE.MeshBasicMaterial({ color, transparent: true, blending: THREE.AdditiveBlending, depthWrite: false });
  for (let i = 0; i < n; i++) {
    const s = new THREE.Mesh(sparkGeo, m);
    s.position.set(x, y, z); scene.add(s);
    G.fx.push({ obj: s, life: rand(0.2, 0.45), max: 0.45, kind: 'spark', vel: new V3(rand(-1, 1), rand(-0.2, 1.2), rand(-1, 1)).multiplyScalar(speed) });
  }
}
function tracer(a, b, color, life, width) {
  const len = a.distanceTo(b); if (len < 0.5) return;
  const m = new THREE.Mesh(new THREE.BoxGeometry(width, width, len), new THREE.MeshBasicMaterial({ color, transparent: true, opacity: 0.9, blending: THREE.AdditiveBlending, depthWrite: false }));
  m.position.lerpVectors(a, b, 0.5); m.lookAt(b); scene.add(m);
  G.fx.push({ obj: m, life, max: life, kind: 'fade' });
}
function lightning(a, b, color) { // crooked electric bolt
  const len = a.distanceTo(b); if (len < 0.5) return;
  const n = Math.max(3, Math.min(14, Math.floor(len / 1.5))), pts = [];
  for (let i = 0; i <= n; i++) {
    const p = a.clone().lerp(b, i / n);
    if (i > 0 && i < n) p.add(new V3(rand(-1, 1), rand(-1, 1), rand(-1, 1)).multiplyScalar(0.12 + len * 0.004));
    pts.push(p);
  }
  const line = new THREE.Line(new THREE.BufferGeometry().setFromPoints(pts), new THREE.LineBasicMaterial({ color, transparent: true, opacity: 1, blending: THREE.AdditiveBlending, depthWrite: false }));
  scene.add(line); G.fx.push({ obj: line, life: 0.07, max: 0.07, kind: 'fade' });
}
function railBeam(a, b, color) { // lingering beam with a spiral around it
  tracer(a, b, color, 0.8, 0.05);
  tracer(a, b, 0xffffff, 0.15, 0.02);
  const len = a.distanceTo(b); if (len < 0.5) return;
  const dir = b.clone().sub(a).normalize();
  const u = new V3(0, 1, 0).cross(dir); if (u.lengthSq() < 1e-6) u.set(1, 0, 0); u.normalize();
  const v = new V3().crossVectors(dir, u), pts = [], steps = Math.min(600, Math.floor(len * 12));
  for (let i = 0; i <= steps; i++) {
    const t = i / steps, ang = t * len * 4;
    pts.push(a.clone().addScaledVector(dir, t * len).addScaledVector(u, Math.cos(ang) * 0.09).addScaledVector(v, Math.sin(ang) * 0.09));
  }
  const line = new THREE.Line(new THREE.BufferGeometry().setFromPoints(pts), new THREE.LineBasicMaterial({ color, transparent: true, opacity: 0.9, blending: THREE.AdditiveBlending, depthWrite: false }));
  scene.add(line); G.fx.push({ obj: line, life: 0.9, max: 0.9, kind: 'fade' });
}
function updateFx(dt) {
  for (let i = G.fx.length - 1; i >= 0; i--) {
    const f = G.fx[i]; f.life -= dt;
    const k = Math.max(0, f.life / f.max);
    if (f.kind === 'spark') { f.vel.y -= 9 * dt; f.obj.position.addScaledVector(f.vel, dt); f.obj.scale.setScalar(k + 0.2); }
    else if (f.kind === 'fade') f.obj.material.opacity = k * 0.9;
    else if (f.kind === 'orbball') { f.obj.scale.setScalar(0.5 + (1 - k) * 3.2); f.obj.material.opacity = k * 0.9; }
    else if (f.kind === 'ball') { f.obj.scale.setScalar(0.5 + (1 - k) * T.grenadeRadius * 0.7); f.obj.material.opacity = k * 0.9; }
    if (f.life <= 0) { scene.remove(f.obj); if (f.kind !== 'spark') { if (!f.obj.isSprite) f.obj.geometry.dispose(); f.obj.material.dispose(); } G.fx.splice(i, 1); }
  }
  boomLight.intensity *= Math.exp(-10 * dt);
}

// ---------------------------------------------------------------- HUD
const flashTimers = {};
function flash(id, amount) { const el = $(id); el.style.transition = 'none'; el.style.opacity = amount; clearTimeout(flashTimers[id]); flashTimers[id] = setTimeout(() => { el.style.transition = 'opacity 0.5s'; el.style.opacity = 0; }, 60); }
function showHitmarker(head) { const el = $('hitmarker'); el.classList.toggle('head', !!head); flash('hitmarker', 1); sfx.play(head ? 'head' : 'hit', 0.7); }
let centerTimer;
function centerMsg(text) { const el = $('center-msg'); el.textContent = text; el.style.opacity = 1; clearTimeout(centerTimer); centerTimer = setTimeout(() => (el.style.opacity = 0), 1800); }
function addFeed(killer, victim, weapon, head) {
  const el = document.createElement('div');
  el.className = 'feed-item';
  const you = (n) => (n === G.player?.name ? `<b class="you">${n}</b>` : `<b>${n}</b>`);
  el.innerHTML = killer ? `${you(killer)} <span class="w">[${weapon}${head ? ' • head' : ''}]</span> ${you(victim)}` : `${you(victim)} <span class="w">[self-destructed]</span>`;
  $('killfeed').prepend(el);
  setTimeout(() => el.remove(), 5000);
  while ($('killfeed').children.length > 6) $('killfeed').lastChild.remove();
}
function renderScoreboard() {
  const rows = [...G.entities].sort((a, b) => b.kills - a.kills || a.deaths - b.deaths);
  $('scoreboard').innerHTML = `<h2>Free-for-all · first to ${T.scoreLimit}</h2><table><tr><th>Player</th><th>Kills</th><th>Deaths</th></tr>${rows.map((e) => `<tr class="${e === G.player ? 'you' : ''}"><td><span class="swatch" style="background:#${e.color.toString(16).padStart(6, '0')}"></span>${e.name}</td><td>${e.kills}</td><td>${e.deaths}</td></tr>`).join('')}</table>`;
}

const sensorCtx = $('sensor').getContext('2d');
function drawSensor() {
  const c = sensorCtx, S = 170, cx = S / 2, cy = S / 2, range = 25, sc = (S / 2 - 8) / range;
  c.clearRect(0, 0, S, S);
  c.fillStyle = 'rgba(20,10,35,0.55)'; c.beginPath(); c.arc(cx, cy, S / 2 - 2, 0, Math.PI * 2); c.fill();
  c.strokeStyle = 'rgba(63,246,255,0.35)'; c.lineWidth = 1;
  for (const r of [0.33, 0.66, 1]) { c.beginPath(); c.arc(cx, cy, (S / 2 - 8) * r, 0, Math.PI * 2); c.stroke(); }
  c.beginPath(); c.moveTo(cx, 8); c.lineTo(cx, S - 8); c.moveTo(8, cy); c.lineTo(S - 8, cy); c.stroke();
  const f = G.focus; if (!f) return;
  const sy = Math.sin(f.yaw), cyw = Math.cos(f.yaw);
  for (const e of G.entities) {
    if (e === f || !e.alive) continue;
    const moving = Math.hypot(e.vel.x, e.vel.z) > 2.5 && !e.crouch;
    if (!moving && G.time - e.lastFired > 0.6) continue;
    const dx = e.pos.x - f.pos.x, dz = e.pos.z - f.pos.z;
    if (dx * dx + dz * dz > range * range) continue;
    const lr = dx * cyw - dz * sy, lf = -dx * sy - dz * cyw;
    c.fillStyle = '#ff4f6a'; c.shadowColor = '#ff4f6a'; c.shadowBlur = 8;
    c.beginPath(); c.arc(cx + lr * sc, cy - lf * sc, Math.abs(e.pos.y - f.pos.y) > 2 ? 3.5 : 5, 0, Math.PI * 2); c.fill();
    c.shadowBlur = 0;
  }
  c.fillStyle = '#3ff6ff'; c.beginPath(); c.moveTo(cx, cy - 6); c.lineTo(cx - 4, cy + 4); c.lineTo(cx + 4, cy + 4); c.fill();
}

function updateHud() {
  const p = G.player;
  $('shield-fill').style.width = `${(p.shield / T.maxShield) * 100}%`;
  $('shield-bar').classList.toggle('empty', p.shield <= 0);
  $('health-fill').style.width = `${(Math.max(0, p.health) / T.maxHealth) * 100}%`;
  $('health-bar').classList.toggle('low', p.health < T.maxHealth * 0.4);
  const w = p.weapon;
  if (w) {
    $('w-name').textContent = w.def.name;
    $('w-mag').textContent = p.reloading ? '--' : w.mag;
    $('w-res').textContent = ` / ${w.reserve}`;
    const alt = p.weapons[1 - p.cur];
    $('w-alt').textContent = alt ? `${G.usingPad ? 'Y' : 'Q'}: ${alt.def.name} (${alt.mag + alt.reserve})` : '';
  }
  $('nades').textContent = '◆'.repeat(p.grenades) + '◇'.repeat(Math.max(0, T.grenadeMax - p.grenades));
  const sorted = [...G.entities].sort((a, b) => b.kills - a.kills);
  const leader = sorted[0];
  const left = Math.max(0, T.timeLimit - G.matchTime);
  $('score').innerHTML = `<div><b>${p.kills}</b> you</div><div class="lead">${leader === p ? 'You lead' : `${leader.name} ${leader.kills}`}</div><div class="time">${Math.floor(left / 60)}:${String(Math.floor(left % 60)).padStart(2, '0')}</div>`;
  $('crosshair').classList.toggle('on-target', aimOverEnemy());
  $('crosshair').className = `${$('crosshair').classList.contains('on-target') ? 'on-target ' : ''}w-${w?.def.id || ''}`;
  $('crosshair').style.display = G.zoomed && w?.def.scope ? 'none' : 'block';
  $('scope').style.display = G.zoomed && w?.def.scope ? 'block' : 'none';
  $('respawn').style.display = p.alive ? 'none' : 'block';
  if (!p.alive) $('respawn').textContent = `Respawning in ${Math.max(0, Math.ceil(p.respawnAt - G.time))}`;
  drawSensor();
}

// ---------------------------------------------------------------- view model
let vmGunId = null, vmGun = null;
function updateViewModel(dt) {
  const p = G.player, w = p.weapon;
  if (!w) return;
  if (vmGunId !== w.def.id) {
    if (vmGun) vmRoot.remove(vmGun);
    vmGun = gunModelMk2(w.def.id); vmGun.traverse((o) => (o.castShadow = false)); if (w.def.id === 'orb') { vmGun.scale.setScalar(0.62); vmGun.position.set(0.06, -0.06, 0.04); } vmRoot.add(vmGun); vmGunId = w.def.id;
  }
  const rec = w.def.feel.recover;
  G.vmKick *= Math.exp(-rec * 0.8 * dt); G.vmRot *= Math.exp(-rec * 0.8 * dt);
  G.swapAnim = Math.max(0, (G.swapAnim || 0) - dt * 2.5);
  G.pumpT += dt; G.meleeT += dt;
  vmFlash.material.opacity = Math.max(0, vmFlash.material.opacity - dt * 22);
  muzzleLight.intensity *= Math.exp(-30 * dt);
  // melee keyframes: [time, x, y, z, rotX, rotY, rotZ] offsets
  const M = meleePose(G.meleeT);
  // scatter pump: rack the gun between 0.36 and 0.62 s after the shot
  const pump = w.def.id === 'scatter' ? Math.sin(Math.PI * clamp((G.pumpT - 0.34) / 0.28, 0, 1)) : 0;
  // arc jitter while spun up
  const jit = w.def.id === 'arc' ? p.spin * 0.004 : 0;
  const speed = Math.hypot(p.vel.x, p.vel.z);
  p.walkPhase += dt * speed * 1.6 * (p.onGround ? 1 : 0.2);
  const bob = Math.min(1, speed / T.walkSpeed);
  const reloadDip = p.reloading ? Math.sin(Math.PI * clamp(1 - (p.reloadUntil - G.time) / w.def.reload, 0, 1)) : 0;
  vmRoot.position.set(
    0.22 + Math.cos(p.walkPhase) * 0.012 * bob + M[0] + rand(-jit, jit),
    -0.22 + Math.abs(Math.sin(p.walkPhase)) * 0.012 * bob - G.swapAnim * 0.3 - reloadDip * 0.12 - p.viewOffset * 0.3 + M[1] - pump * 0.04 + rand(-jit, jit),
    -0.48 + G.vmKick + M[2] + pump * 0.05);
  vmRoot.rotation.set(G.vmRot + reloadDip * 0.6 + M[3] + pump * 0.15, M[4] + pump * 0.1, reloadDip * 0.3 + M[5] + pump * 0.35);
  vmRoot.visible = p.alive && !G.zoomed;
}

// ---------------------------------------------------------------- render
function updateMeshes(dt) {
  for (const e of G.entities) {
    const m = e.mesh, u = m.userData;
    if (!e.alive) {
      const k = clamp((G.time - (e.deathTime || 0)) / 0.5, 0, 1);
      m.rotation.x = k * -Math.PI / 2; m.position.y = e.pos.y + k * 0.2;
      m.visible = G.time - e.deathTime < T.respawnTime - 0.3;
      continue;
    }
    m.visible = e !== G.focus;
    m.position.copy(e.pos); m.rotation.set(0, e.yaw, 0);
    m.scale.y = e.crouch ? 0.7 : 1;
    const speed = Math.hypot(e.vel.x, e.vel.z);
    e.walkPhase += dt * speed * 1.7;
    const swing = Math.sin(e.walkPhase) * Math.min(1, speed / 4) * 0.7 * (e.onGround ? 1 : 0.3);
    u.legL.rotation.x = swing; u.legR.rotation.x = -swing;
    u.head.rotation.x = e.pitch * 0.6; u.torso.rotation.x = e.pitch * 0.25;
    u.shell.material.opacity = Math.min(0.6, e.shieldFlash * 0.45);
    u.shell.material.color.setHex(e.shield > 0 ? 0x8ff8ff : 0xff8040);
    u.setShield(e.shield / T.maxShield, G.time);
    if (e.heldGunId !== e.weapon?.def.id) {
      if (e.heldGun) u.gunHold.remove(e.heldGun);
      e.heldGun = gunModelMk2(e.weapon.def.id); u.gunHold.add(e.heldGun); e.heldGunId = e.weapon.def.id;
    }
  }
}

function updateCamera(dt) {
  const f = G.focus;
  G.shake = Math.max(0, G.shake - dt * 0.8);
  G.kickP *= Math.exp(-G.kickRecover * dt); G.kickY *= Math.exp(-G.kickRecover * dt);
  G.roll *= Math.exp(-9 * dt); G.fovPunch *= Math.exp(-9 * dt);
  const sh = G.shake;
  if (f.alive) {
    camera.position.set(f.pos.x, f.eyeY() + f.viewOffset, f.pos.z);
    const isP = f === G.player;
    camera.rotation.set(f.pitch + (isP ? G.kickP : 0) + rand(-sh, sh) * 0.3, f.yaw + (isP ? G.kickY : 0) + rand(-sh, sh) * 0.3, isP ? G.roll : 0);
    const zoom = f === G.player && G.zoomed ? f.weapon.def.zoom : 1;
    const fov = settings.fov / zoom + (f === G.player ? G.fovPunch : 0);
    if (Math.abs(camera.fov - fov) > 0.01) { camera.fov = fov; camera.updateProjectionMatrix(); }
  } else {
    const k = clamp((G.time - f.deathTime) / 1.2, 0, 1);
    camera.position.set(f.pos.x + Math.sin(G.time * 0.3) * 4 * k, f.pos.y + 1.6 + k * 3.5, f.pos.z + Math.cos(G.time * 0.3) * 4 * k);
    camera.lookAt(f.pos.x, f.pos.y + 0.5, f.pos.z);
    if (camera.fov !== settings.fov) { camera.fov = settings.fov; camera.updateProjectionMatrix(); }
  }
}

// ---------------------------------------------------------------- match flow
function startMatch() {
  for (const e of G.entities) scene.remove(e.mesh);
  for (const p of G.pickups) { scene.remove(p.mesh); if (p.ring) scene.remove(p.ring); }
  for (const g of G.grenades) scene.remove(g.mesh);
  for (const o of G.orbs) scene.remove(o.mesh);
  G.entities = []; G.pickups = []; G.grenades = []; G.orbs = [];
  G.time = 0; G.matchTime = 0; G.zoomed = false;
  const player = new Entity('You', PLAYER_COLOR, DEMO);
  G.player = player; G.focus = player;
  G.entities.push(player);
  const n = clamp(settings.bots | 0, 1, 7);
  const helms = Object.keys(HELMETS).filter((h) => h !== 'slot');
  for (let i = 0; i < n; i++) G.entities.push(new Entity(BOT_NAMES[i], BOT_COLORS[i], true, helms[i % helms.length]));
  for (const s of world.pickupSpots) spawnPickup(s);
  for (const e of G.entities) spawnEntity(e);
  $('killfeed').innerHTML = '';
  G.state = 'playing';
  $('menu').classList.add('hidden'); $('results').classList.add('hidden'); $('hud').classList.remove('hidden');
}

function pause() {
  if (G.state !== 'playing') return;
  G.state = 'paused';
  $('menu').classList.remove('hidden'); $('play').textContent = 'Resume'; $('restart').style.display = 'inline-block';
  if (document.pointerLockElement) document.exitPointerLock();
}
function resume() {
  G.state = 'playing'; $('menu').classList.add('hidden');
  if (!DEMO) lockPointer();
}

function endMatch() {
  if (G.state !== 'playing') return;
  G.state = 'over';
  const rows = [...G.entities].sort((a, b) => b.kills - a.kills || a.deaths - b.deaths);
  const winner = rows[0];
  $('results').innerHTML = `<h1>${winner === G.player ? 'You win' : `${winner.name} wins`}</h1>
    <table><tr><th>#</th><th>Player</th><th>Kills</th><th>Deaths</th></tr>${rows.map((e, i) => `<tr class="${e === G.player ? 'you' : ''}"><td>${i + 1}</td><td>${e.name}</td><td>${e.kills}</td><td>${e.deaths}</td></tr>`).join('')}</table>
    <button id="again">Play again</button>`;
  $('results').classList.remove('hidden');
  $('again').onclick = () => { startMatch(); if (!DEMO) lockPointer(); };
  if (document.pointerLockElement) document.exitPointerLock();
}

// ---------------------------------------------------------------- menu wiring
function bindSetting(id, key, parse, fmt) {
  const el = $(id), out = $(`${id}-val`);
  if (el.type === 'checkbox') el.checked = !!settings[key]; else el.value = settings[key];
  const show = () => out && (out.textContent = fmt ? fmt(settings[key]) : settings[key]);
  show();
  el.addEventListener('input', () => {
    settings[key] = el.type === 'checkbox' ? el.checked : parse(el.value);
    show(); saveSettings();
    if (key === 'volume') sfx.setVolume(settings.volume);
  });
}
bindSetting('opt-sens', 'sens', parseFloat, (v) => v.toFixed(2));
bindSetting('opt-fov', 'fov', parseFloat);
bindSetting('opt-bots', 'bots', (v) => parseInt(v, 10));
bindSetting('opt-diff', 'difficulty', (v) => v);
bindSetting('opt-invert', 'invertY');
bindSetting('opt-vol', 'volume', parseFloat, (v) => `${Math.round(v * 100)}%`);
$('play').onclick = () => {
  sfx.init();
  if (G.state === 'paused') resume();
  else { startMatch(); if (!DEMO) lockPointer(); }
};
$('restart').onclick = () => { sfx.init(); startMatch(); if (!DEMO) lockPointer(); };
addEventListener('keydown', (e) => { if (e.code === 'Escape' && G.state === 'playing' && !document.pointerLockElement) pause(); });

// ---------------------------------------------------------------- main loop
let last = performance.now();
function update(dt) {
  G.time += dt; G.matchTime += dt;
  if (!DEMO) readPlayerInput(dt); else pressed.clear();
  for (const e of G.entities) if (e.isBot && e.alive) updateBot(e, dt);
  for (const e of G.entities) updateEntity(e, dt);
  updateGrenades(dt);
  updateOrbs(dt);
  updatePickups(dt);
  if (G.matchTime >= T.timeLimit) endMatch();
}
function frame(now) {
  requestAnimationFrame(frame);
  const dt = Math.min(1 / 30, (now - last) / 1000); last = now;
  if (G.hitStop > 0) G.hitStop -= dt;
  else if (G.state === 'playing') update(dt);
  updateFx(dt);
  if (G.focus) {
    updateMeshes(dt); updateCamera(dt); updateViewModel(dt); updateHud();
  } else { // menu backdrop: slow orbit
    const a = now * 0.00005;
    camera.position.set(Math.sin(a) * 30, 14, Math.cos(a) * 22); camera.lookAt(0, 2, 0);
  }
  renderer.clear();
  renderer.render(scene, camera);
  if (G.focus && G.state !== 'menu' && vmRoot.visible) { renderer.clearDepth(); renderer.render(vmScene, vmCamera); }
}
requestAnimationFrame(frame);
if (DEMO) { startMatch(); window.__step = (n) => { for (let i = 0; i < n && G.state === 'playing'; i++) update(1 / 60); }; }
