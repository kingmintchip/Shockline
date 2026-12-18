// SHOCKLINE - web build.
import * as THREE from '../vendor/three.module.js';
import { T, WEAPONS, DIFFICULTY, BOT_NAMES, BOT_COLORS, PLAYER_COLOR, GRAB_BAG, MODES, LOW_ORBIT, DEATH_FX, FUNHOUSE, FUN_KEYS } from './config.js';
import { initBots, updateBots, botHurt } from './bots.js';
import { World, makeSky, paintSky } from './world.js';
import { initModes, setupObjective, clearObjective, updateObjective, updateObjectiveVisuals, objectiveMarker, objectiveStatus, objSnap, applyObjSnap, carrying, coreModel, animateCore, isObjective, limit as objLimit, modeTitle, O as OBJ } from './modes.js';
import { spacemanModel, gunModel as gunModelMk2, grenadeModel, gloveModel, HELMETS, TEAMS } from './mk2.js';
import { FUN, setFun, parseFun, funString, funNames, headHit, reach, poseFun, resetFun, popHead, stepHead, removeHead, adoptHead, keepHead, updateHeads, clearHeads, initConfetti, confettiBurst, updateConfetti, clearConfetti } from './funhouse.js';
import { instance } from './glb.js';
import { startRagdoll, stepRagdoll, restorePose } from './ragdoll.js';
import { startExplode, startMelt, stepDeathFx, endDeathFx } from './deathfx.js';
import { LEVELS } from './assets_data.js';
import { Sfx } from './audio.js';
import { bladePose, makeTrail, updateTrail, swooshMesh, BLADE_COCK, BLADE_HIT, BLADE_END } from './blade.js';
import { HostNet, ClientNet, makeCode, cleanCode } from './net.js';

const V3 = THREE.Vector3;
const $ = (id) => document.getElementById(id);
const rand = (a, b) => a + Math.random() * (b - a);
const clamp = (v, a, b) => Math.max(a, Math.min(b, v));
const wrapAngle = (a) => { while (a > Math.PI) a -= 2 * Math.PI; while (a < -Math.PI) a += 2 * Math.PI; return a; };
const params = new URLSearchParams(location.search);
// ?qa: headless QA runs (tools/qa). The sim only advances through window.__step, nothing renders unless asked,
// and ?seed=N makes every random choice repeatable so a bug the bots find can be replayed exactly.
const QA = params.has('qa');
const DEMO = params.has('demo') || QA;
if (params.has('seed')) {
  let s = (Number(params.get('seed')) >>> 0) || 1; // mulberry32
  Math.random = () => { s = (s + 0x6D2B79F5) >>> 0; let t = Math.imul(s ^ (s >>> 15), s | 1); t ^= t + Math.imul(t ^ (t >>> 7), t | 61); return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
}
const WEAPONS_RULE = params.get('weapons'), GAME_RULE = params.get('game'), GRAVITY_RULE = params.get('gravity'); // ?game=hill|wire&gravity=low
const FUN_RULE = params.get('fun'); // ?fun=bighead,bighands,bobble,confetti turns on Funhouse toggles (any mix)
 // ?weapons=grabbag forces Grab Bag (QA and testing)
const GIVE = (params.get('give') || '').split(',').filter((id) => WEAPONS[id]);
const PARTY = cleanCode(params.get('party'));
// Team colours are the decided design: Ember orange vs Tide blue. Team 0 uses the maps' Ember spawns, team 1 the Tide spawns.
const TEAM_COLORS = [TEAMS.ember.color, TEAMS.tide.color], TEAM_NAMES = [TEAMS.ember.name, TEAMS.tide.name];
const TEAM_LIMIT = 30;     // GUESS: Team Slayer score to win (4v4, 10 minutes)
const SNAP_RATE = 30;      // host snapshots per second
const INTERP = 0.1;        // clients draw other players this many seconds in the past
const MAX_REWIND = 0.2;    // host lag compensation cap, seconds

// ---------------------------------------------------------------- settings
const DEFAULTS = { sens: 1, invertY: false, fov: 78, bots: 5, difficulty: 'normal', volume: 0.6, name: '', mode: 'ffa', game: 'slayer', gravity: 'normal', weapons: 'standard', fun: '', fill: true, map: 'relay', quality: 'auto' };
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
const hemi = new THREE.HemisphereLight(0xffd9c0, 0x4a3060, 1.3); scene.add(hemi);
const sun = new THREE.DirectionalLight(0xffc49a, 2.6);
sun.position.set(40, 30, -8);
sun.castShadow = true;
sun.shadow.mapSize.set(2048, 2048);
Object.assign(sun.shadow.camera, { left: -45, right: 45, top: 35, bottom: -35, near: 1, far: 120 });
sun.shadow.bias = -0.0005;
sun.shadow.normalBias = 0.03; // stops shadow acne (striped, crawling patterns) on ramps and slanted faces
scene.add(sun);

// ---------------------------------------------------------------- graphics quality
// Weak graphics (laptops, browsers without GPU acceleration) choke on full-resolution
// rendering with shadows. Auto drops the render resolution in steps, and shadows below 75%,
// until the game holds about 45 fps; it creeps back up when there is headroom.
const BASE_DPR = Math.min(devicePixelRatio, 2);
const Q = { scale: settings.quality === 'low' ? 0.5 : 1, acc: 0, n: 0, fast: 0, settled: false };
function applyQuality() {
  renderer.setPixelRatio(BASE_DPR * Q.scale);
  renderer.setSize(innerWidth, innerHeight);
  sun.castShadow = settings.quality !== 'low' && Q.scale >= 0.75;
}
function autoQuality(ms) {
  if (settings.quality !== 'auto' || document.hidden || ms > 1000) return; // skip tab switches and load hitches
  Q.acc += ms; Q.n++;
  if (Q.acc < 2000) return;
  const fps = Q.n * 1000 / Q.acc; Q.acc = 0; Q.n = 0;
  if (fps < 45 && Q.scale > 0.4) {
    if (Q.fast < 0) Q.settled = true; // dropped right after a step up: stop trying to climb
    Q.scale = Math.max(0.4, Math.round((Q.scale - 0.15) * 100) / 100); Q.fast = 0; applyQuality();
  } else if (fps > 57 && Q.scale < 1 && !Q.settled) {
    if (++Q.fast >= 5) { Q.scale = Math.min(1, Math.round((Q.scale + 0.1) * 100) / 100); Q.fast = -1; applyQuality(); }
  } else if (Q.fast > 0) Q.fast = 0;
}
applyQuality();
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
const vmTrail = makeTrail(); vmScene.add(vmTrail); // Ion Cleaver smear

addEventListener('resize', () => {
  renderer.setSize(innerWidth, innerHeight);
  camera.aspect = vmCamera.aspect = innerWidth / innerHeight;
  camera.updateProjectionMatrix(); vmCamera.updateProjectionMatrix();
});

let world = null;
const sfx = new Sfx(); window.__sfx = sfx; // debugging handle
sfx.setVolume(settings.volume);
// The arena: relay, spindle or cistern, all from the Blender greybox builds. Solo uses the menu choice (or ?map=);
// in a party the host picks it and clients load whatever the host's start message names.
function loadMap(name) {
  if (!LEVELS[name]) name = 'relay';
  if (world && world.name === name) return;
  if (world) world.dispose();
  world = new World(scene, LEVELS[name], instance(`map_${name}`));
  const L = world.look;
  hemi.intensity = L.hemi; sun.intensity = L.sun; scene.environmentIntensity = L.env ?? 0.7; // sunset reflections
  hemi.color.setHex(L.sky); hemi.groundColor.setHex(L.ground); sun.color.setHex(L.sunColor); paintSky(sky, L);
  scene.fog.color.setHex(L.fog[0]); scene.fog.near = L.fog[1]; scene.fog.far = L.fog[2];
  sfx.setMap(name);
  window.__world = world;
  warmGpu();
}
// Compile every shader and upload every texture up front. Otherwise the browser does it the first time each surface,
// gun or effect comes into view, and each one costs a visible hitch mid-match (worst on Windows, where Chrome
// translates shaders to Direct3D).
function warmGpu() {
  const seen = new Set();
  const up = (t) => {
    if (!t || seen.has(t)) return; seen.add(t);
    const img = t.image;
    if (img && img.complete === false) img.addEventListener('load', () => renderer.initTexture(t), { once: true });
    else renderer.initTexture(t);
  };
  for (const root of [scene, vmScene]) root.traverse((o) => {
    if (!o.material) return;
    for (const m of [].concat(o.material)) for (const k of ['map', 'normalMap', 'roughnessMap', 'metalnessMap', 'emissiveMap', 'aoMap']) up(m[k]);
  });
  try { renderer.compile(scene, camera); renderer.compile(vmScene, vmCamera); } catch (err) { console.warn('shader warm-up skipped', err); }
}
if (params.get('map')) settings.map = params.get('map');
if (DEMO && params.get('bots')) settings.bots = Number(params.get('bots'));
loadMap(settings.map);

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
    this.alive = false; this.kills = 0; this.deaths = 0; this.score = 0; this.respawnAt = 0;
    this.weapons = []; this.cur = 0; this.grenades = 0;
    this.shield = T.maxShield; this.health = T.maxHealth; this.lastDamage = -99; this.lastAttacker = null;
    this.fireCooldown = 0; this.burstLeft = 0; this.burstTimer = 0; this.reloadUntil = 0; this.reloading = false;
    this.meleeCooldown = 0; this.grenadeCooldown = 0; this.lastFired = -99; this.lungeT = 0; this.lungeTarget = null;
    this.viewOffset = 0; this.useHeld = 0; this.prevFire = false; this.shieldFlash = 0; this.charging = false;
    this.input = blankInput();
    this.id = 0; this.team = 0; this.remote = false; this.inQ = []; this.ack = 0; this.helmet = helmet;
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
function blankInput() { return { fx: 0, fz: 0, jump: false, fire: false, melee: false, grenade: false, reload: false, swap: false, use: false, crouch: false, zoom: false }; }
// Who can hurt whom: everyone in free-for-all, only the other team in Team Slayer.
const foes = (a, b) => a !== b && (G.mode !== 'team' || a.team !== b.team);
const makeWeapon = (id) => ({ def: WEAPONS[id], mag: WEAPONS[id].mag, reserve: WEAPONS[id].reserve });

// ---------------------------------------------------------------- game state
const G = {
  state: 'menu', time: 0, matchTime: 0, entities: [], player: null, focus: null,
  pickups: [], grenades: [], orbs: [], rockets: [], discs: [], fx: [], shake: 0, zoomed: false, feed: [], multi: { count: 0, until: 0 },
  usingPad: false, lastBeep: 0, blasts: [],
  // multiplayer: net = null (solo) or { role: 'host' | 'client', ... }
  net: null, smooth: new V3(), mode: 'ffa', teamScore: [0, 0], events: [], hist: [], nextObj: 1, rewindTo: null, cosmetic: false, replaying: false,
  kickP: 0, kickY: 0, kickRecover: 10, roll: 0, fovPunch: 0, vmKick: 0, vmRot: 0, pumpT: 9, meleeT: 9, hitStop: 0, bladeT: 9, bladeSide: -1, bladeHold: 0, bladeFreeze: 0, bladeBoost: 1,
};
window.__shockline = G; window.__W = WEAPONS; // handy for debugging in the console

const tA = new V3(), tB = new V3(), tC = new V3(), tD = new V3(), tE = new V3(); const tRide = new V3();
const ray = new THREE.Ray();
const R = T.radius;

// ---------------------------------------------------------------- physics
function moveEntity(e, dt) {
  const p = e.pos, h = e.height, wasGround = e.onGround;
  for (const axis of ['x', 'z']) {
    const d = e.vel[axis] * dt; if (!d) continue;
    const old = p[axis]; p[axis] += d;
    let hits = world.query(p.x - R, p.y + 0.001, p.z - R, p.x + R, p.y + h, p.z + R, true);
    if (!hits.length) continue;
    let top = -Infinity, face = d > 0 ? Infinity : -Infinity, rail = false;
    for (const b of hits) {
      if (b.max.y > top) { top = b.max.y; rail = !!b.rail; }
      face = d > 0 ? Math.min(face, b.min[axis]) : Math.max(face, b.max[axis]);
    }
    // Step up onto anything low. A falling player can also land on a low edge or a ramp mid-move instead of
    // losing all forward speed against it.
    if (!rail && (wasGround ? top - p.y <= T.stepHeight : e.vel.y <= 0 && top - p.y <= 0.3) && !world.query(p.x - R, top + 0.001, p.z - R, p.x + R, top + h, p.z + R, true).length) {
      e.viewOffset -= top - p.y; p.y = top; continue;
    }
    p[axis] = d > 0 ? face - R - 0.001 : face + R + 0.001;
    if ((d > 0 && p[axis] < old) || (d < 0 && p[axis] > old) || world.query(p.x - R, p.y + 0.001, p.z - R, p.x + R, p.y + h, p.z + R, true).length) p[axis] = old;
    e.vel[axis] = 0;
  }
  e.vel.y -= T.gravity * gravAt(p) * dt;
  if (world.inWater(p) && e.vel.y < -3) e.vel.y = -3; // coolant slows a fall
  const dy = e.vel.y * dt;
  p.y += dy;
  e.onGround = false;
  const hits = world.query(p.x - R, p.y + 0.001, p.z - R, p.x + R, p.y + h, p.z + R, true);
  if (hits.length) {
    if (dy <= 0) {
      let top = -Infinity, rail = null; for (const b of hits) if (b.max.y > top) { top = b.max.y; rail = b.rail ? b : null; }
      // Nobody stands on a railing's top bar: slide off to the side your middle is on, and keep falling.
      if (rail && world.slideOffRail(p, h, rail, R)) return finishMove(e, p, dt);
      if (!wasGround && e.vel.y < -6 && e === G.player && !G.replaying) sfx.play('land', 0.6);
      p.y = top; e.vel.y = 0; e.onGround = true;
    } else {
      let bot = Infinity; for (const b of hits) bot = Math.min(bot, b.min.y);
      p.y = bot - h - 0.002; e.vel.y = 0;
    }
  } else if (wasGround && e.vel.y <= 0) {
    const below = world.query(p.x - R, p.y - T.stepHeight, p.z - R, p.x + R, p.y + 0.001, p.z + R, true);
    if (below.length) {
      let top = -Infinity; for (const b of below) top = Math.max(top, b.max.y);
      e.viewOffset += p.y - top; p.y = top; e.vel.y = 0; e.onGround = true;
    }
  }
  finishMove(e, p, dt);
}
function finishMove(e, p, dt = 1 / 60) {
  bodyBlock(e);
  e.viewOffset = clamp(e.viewOffset * Math.exp(-14 * dt), -1, 1);
  if (p.y < -20 && !G.cosmetic) killEntity(e, null, 'fell');
}

// Players are solid to each other, like the console shooters: you can't run through someone, you bump them.
// Each body only moves itself out, so whoever walks into a standing player is the one that stops. Clients predict
// this against where they see everyone else, and the host corrects any small difference.
const BODY = T.radius * 1.8;
function bodyBlock(e) {
  const p = e.pos;
  for (const o of G.entities) {
    if (o === e || !o.alive) continue;
    if (o.pos.y >= p.y + e.height - 0.1 || p.y >= o.pos.y + o.height - 0.1) continue; // above or below them
    const dx = p.x - o.pos.x, dz = p.z - o.pos.z, d = Math.hypot(dx, dz);
    if (d >= BODY) continue;
    // at most 8 cm a step, so a shove can never carry a body through a thin wall
    const nx = d > 1e-4 ? dx / d : Math.cos(e.id || 0), nz = d > 1e-4 ? dz / d : Math.sin(e.id || 0), k = Math.min(0.08, BODY - d);
    const ox = p.x, oz = p.z; p.x += nx * k; p.z += nz * k;
    if (world.query(p.x - R, p.y + 0.001, p.z - R, p.x + R, p.y + e.height, p.z + R, true).length) { p.x = ox; p.z = oz; continue; } // pinned against a wall: let it be
    const vn = e.vel.x * nx + e.vel.z * nz;
    if (vn < 0) { e.vel.x -= vn * nx; e.vel.z -= vn * nz; } // stop pushing into them
  }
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
  const [hy, hr] = headHit(e.height); // Big Head and Bobblehead grow it
  const hc = tE.set(e.pos.x, e.pos.y + hy, e.pos.z);
  const sph = rayEntity.sph || (rayEntity.sph = new THREE.Sphere());
  sph.center.copy(hc); sph.radius = hr;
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
  const restore = G.rewindTo !== null ? rewindOthers(shooter, G.rewindTo) : null;
  for (const e of G.entities) {
    if (e === shooter || !e.alive) continue;
    const r = rayEntity(origin, dir, e, tD);
    if (r.t < res.t) res = { t: r.t, ent: e, head: r.head };
  }
  if (restore) restore();
  return res;
}

// Lag compensation (host only): put everyone back where a remote shooter saw them,
// check the shot, then put them back. The history holds about one second of frames.
function recordHistory() {
  G.hist.push({ t: G.time, p: G.entities.map((e) => [e, e.pos.x, e.pos.y, e.pos.z, e.height]) });
  while (G.hist.length && G.hist[0].t < G.time - 1) G.hist.shift();
}
function rewindOthers(shooter, t) {
  const H = G.hist; if (H.length < 2) return null;
  let i = H.length - 1; while (i > 0 && H[i - 1].t > t) i--;
  const a = H[Math.max(0, i - 1)], b = H[i], k = b.t > a.t ? clamp((t - a.t) / (b.t - a.t), 0, 1) : 1;
  const saved = [];
  for (const [e, x, y, z, h] of b.p) {
    if (e === shooter) continue;
    const pa = a.p.find((q) => q[0] === e) || [e, x, y, z, h];
    saved.push([e, e.pos.x, e.pos.y, e.pos.z, e.height]);
    e.pos.set(pa[1] + (x - pa[1]) * k, pa[2] + (y - pa[2]) * k, pa[3] + (z - pa[3]) * k); e.height = h;
  }
  return () => { for (const [e, x, y, z, h] of saved) { e.pos.set(x, y, z); e.height = h; } };
}

// Host -> clients effect events (sounds, tracers, hit markers, kill feed), sent with the next snapshot.
const isHost = () => G.net?.role === 'host';
const isClient = () => G.net?.role === 'client';
// Low Orbit lowers gravity everywhere; a map's own low-gravity zone stays as it is if that's lower still.
const orbit = () => (G.lowOrbit ? LOW_ORBIT.gravity : 1);
const gravAt = (p) => Math.min(world.gravityScale(p), orbit());
function emit(ev) { if (isHost()) G.events.push(ev); }
const v3a = (v) => [+v.x.toFixed(2), +v.y.toFixed(2), +v.z.toFixed(2)];

function spreadDir(dir, spread, out) {
  out.copy(dir);
  if (!spread) return out;
  const u = tB.set(0, 1, 0).cross(dir); if (u.lengthSq() < 1e-6) u.set(1, 0, 0); u.normalize();
  const v = tC.crossVectors(dir, u);
  const r = spread * Math.sqrt(Math.random()), a = Math.random() * Math.PI * 2;
  return out.addScaledVector(u, Math.cos(a) * r).addScaledVector(v, Math.sin(a) * r).normalize();
}

// ---------------------------------------------------------------- damage
// Damage multiplier at distance d from a [[metres, mult], ...] curve (linear between points).
function falloffMult(curve, d) {
  if (d <= curve[0][0]) return curve[0][1];
  for (let i = 1; i < curve.length; i++) {
    const [b, mb] = curve[i];
    if (d < b) { const [a, ma] = curve[i - 1]; return ma + (mb - ma) * (d - a) / (b - a); }
  }
  return curve[curve.length - 1][1];
}

function applyDamage(target, amount, o) {
  if (!target.alive) return;
  if (o.attacker && o.attacker !== target && !foes(o.attacker, target)) return; // no friendly fire
  const shieldWasDown = target.shield <= 0;
  target.lastDamage = G.time; target.lastAttacker = o.attacker; target.charging = false;
  let dmg = amount;
  if (target.shield > 0 && !o.instakill) {
    const sm = (o.shieldMult || 1) * (o.head && o.headMult ? T.headShieldMult : 1), sd = dmg * sm;
    if (sd >= target.shield) {
      const over = (sd - target.shield) / sm;
      target.shield = 0; target.shieldFlash = 1.5;
      burst(target.pos.x, target.pos.y + 1.2, target.pos.z, 0x8ff8ff, 22, 5);
      sfx.play('shieldPop', target === G.player ? 1 : volAt(target.pos) * 0.8);
      emit({ e: 'pop', p: v3a(target.pos), id: target.id });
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
  if (target.remote) emit({ e: 'dmg', to: target.id, sh: !shieldWasDown && dmg <= 0 ? 1 : 0 });
  if (o.attacker?.remote && o.attacker !== target) emit({ e: 'hit', to: o.attacker.id, head: o.head && target.shield <= 0 ? 1 : 0 });
  if (target.isBot || o.attacker?.isBot) botHurt(target, o.attacker, o);
  if (target.health <= 0) killEntity(target, o.attacker, o.weapon, o.head);
}

function killEntity(victim, attacker, weaponLabel, head) {
  if (!victim.alive) return;
  victim.alive = false; victim.deaths++; victim.respawnAt = G.time + T.respawnTime; victim.deathTime = G.time;
  victim.health = 0; victim.burstLeft = 0; victim.lungeT = 0; victim.lungeBlade = false; victim.bladeStrikeAt = 0;
  if (attacker && attacker !== victim) {
    attacker.kills++;
    if (G.mode === 'team' && G.game === 'slayer') G.teamScore[attacker.team]++;
    if (attacker === G.player) killConfirm(victim.name);
    if (attacker.remote) emit({ e: 'kill', to: attacker.id, v: victim.name });
  } else { victim.kills = Math.max(0, victim.kills - 1); }
  const killer = attacker && attacker !== victim ? attacker.name : null;
  addFeed(killer, victim.name, weaponLabel, head);
  const fx = rollDeathFx(weaponLabel);
  noteKill(victim, attacker !== victim ? attacker : null, weaponLabel, fx);
  emit({ e: 'feed', k: killer, v: victim.name, w: weaponLabel, h: head ? 1 : 0, p: v3a(victim.pos), id: victim.id, x: fx || undefined });
  sfx.play('death', victim === G.player ? 0.8 : volAt(victim.pos) * 0.6);
  // drop the weapon in hand with its ammo
  const w = victim.weapon;
  if (w && (w.mag + w.reserve) > 0) {
    spawnPickup({ kind: 'weapon', weapon: w.def.id, pos: dropPos(victim.pos), respawn: null }, { mag: w.mag, reserve: w.reserve });
  }
  if (victim === G.player) { G.zoomed = false; }
  if (G.game === 'slayer' && (G.mode === 'team' ? G.teamScore.some((x) => x >= TEAM_LIMIT) : attacker && attacker.kills >= T.scoreLimit)) endMatch();
}
// Remember who killed whom from where, so the ragdoll can fall away from the shot. Runs on the host and on clients.
const KICK = { 'Ion Cleaver': 5, 'Comet Launcher': 6, 'Swarm Pod': 3, 'Saucer Launcher': 2.5, 'Scatter Cannon': 5, 'Longshot Rail': 4.5, 'Coil Marksman': 2.5, Melee: 4, 'Melee (from behind)': 4 };
function noteKill(victim, attacker, label, fx) {
  if (!victim) return;
  victim.killKick = { time: G.time, from: attacker ? attacker.pos.clone() : null, strength: KICK[label] ?? 1.6, fx: fx || null };
}
// Host only: does this kill blow the body apart ('x'), melt it ('m') or just ragdoll (null)?
function rollDeathFx(label) {
  if (Math.random() < (DEATH_FX.melt[label] || 0)) return 'm';
  if (Math.random() < (DEATH_FX.explode[label] || 0)) return 'x';
  return null;
}
function killConfirm(victimName) {
  sfx.play('kill', 0.8);
  G.multi.count = G.time < G.multi.until ? G.multi.count + 1 : 1; G.multi.until = G.time + 4;
  centerMsg(G.multi.count > 1 ? `${G.multi.count}x KILL` : `Took down ${victimName}`);
}

// ---------------------------------------------------------------- weapons
function muzzlePos(e, out) {
  e.eyePos(out);
  const fwd = e.aimDir(tB), right = tC.set(Math.cos(e.yaw), 0, -Math.sin(e.yaw));
  return out.addScaledVector(fwd, 0.6).addScaledVector(right, 0.2).add(tB.set(0, -0.15, 0));
}

const SPARK_COLORS = [0xffd090, 0x8ff8ff, 0xff5050];
function fireShot(e) {
  const w = e.weapon, def = w.def;
  if (w.mag <= 0) { e.burstLeft = 0; return; }
  w.mag--; e.lastFired = G.time;
  sfx.play(def.sound, e === G.player ? 0.9 : volAt(e.pos), { spin: e.spin });
  const eye = e.eyePos(new V3()), aim = e.aimDir(new V3());
  let spread = def.spread * (e.crouch ? 0.7 : 1) * (e.onGround ? 1 : 1.6);
  if (def.scope && !e.input.zoom) spread = 0.03; // GUESS: rail is inaccurate unscoped (bots too: they scope in to snipe)
  if (e.isBot) spread += (DIFFICULTY[settings.difficulty] || DIFFICULTY.normal).spread;
  if (!e.isBot && e.input.pad) magnetize(e, eye, aim);
  const muzzle = muzzlePos(e, new V3());
  const ev = { e: 'fire', id: e.id, w: def.id, m: v3a(muzzle), ends: [], sp: +e.spin.toFixed(2) };
  if (def.projectile === 'rocket' || def.projectile === 'swarm' || def.projectile === 'saucer') {
    if (!G.cosmetic) (def.projectile === 'rocket' ? launchRocket : def.projectile === 'swarm' ? launchSwarm : launchDisc)(e, def, eye, aim);
    muzzleFlash(e, def, muzzle); if (e === G.player) applyFeel(def); emit(ev); return;
  }
  if (def.projectile === 'orb') {
    if (!G.cosmetic) launchOrb(e, def, eye, aim);
    muzzleFlash(e, def, muzzle); if (e === G.player) applyFeel(def); emit(ev); return;
  }
  const pellets = def.pellets || 1;
  const dir = new V3();
  for (let i = 0; i < pellets; i++) {
    spreadDir(aim, spread, dir);
    const range = def.range || 200;
    const hit = hitscan(eye, dir, range, e);
    const end = eye.clone().addScaledVector(dir, Math.min(hit.t, range));
    let c = hit.t < range ? 0 : -1;
    if (hit.ent) {
      c = hit.ent.shield > 0 ? 1 : 2;
      if (!G.cosmetic) {
        let dmg = def.damage;
        if (def.falloff) dmg *= falloffMult(def.falloff, hit.t);
        const inst = def.headInstakill && hit.head;
        if (def.chillPerHit) chillHit(hit.ent, def);
        applyDamage(hit.ent, dmg, { attacker: e, head: hit.head, headMult: def.headMult, shieldMult: def.shieldMult, healthMult: def.healthMult, bleed: def.bleed, instakill: inst, weapon: def.name });
      }
    }
    drawShot(def, muzzle, end, c);
    ev.ends.push([...v3a(end), c]);
  }
  muzzleFlash(e, def, muzzle);
  if (e === G.player) applyFeel(def);
  emit(ev);
}
// Tracer, beam or bolt for one pellet, plus sparks where it landed (c: -1 sky, 0 wall, 1 shield, 2 body).
function drawShot(def, muzzle, end, c) {
  if (c >= 0) sparks(end, SPARK_COLORS[c], c === 0 ? 3 : 4);
  const len = muzzle.distanceTo(end);
  if (def.id === 'arc') lightning(muzzle, end, def.tracer);
  else if (def.beam) { tracer(muzzle, end, def.tracer, 0.11, 0.05); if (c < 0) sparks(end, 0xd8f4ff, 1); }
  else if (def.id === 'rail') railBeam(muzzle, end, def.tracer);
  else if (def.id === 'scatter') tracer(muzzle, muzzle.clone().lerp(end, Math.min(1, 7 / Math.max(len, 0.1))), def.tracer, 0.07, 0.03);
  else tracer(muzzle, end, def.tracer, 0.06, def.id === 'pistol' ? 0.03 : 0.018);
}

// Gamepad aim assist: bend shots onto a target within ~2 degrees.
function magnetize(e, eye, aim) {
  let best = 0.035, bestDir = null;
  for (const o of G.entities) {
    if (!foes(e, o) || !o.alive) continue;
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
  const w = e.weapon; if (!w) return;
  if (e.reloading || w.mag >= w.def.mag || w.reserve <= 0) return;
  e.reloading = true; e.reloadUntil = G.time + w.def.reload; e.burstLeft = 0;
  if (e === G.player) { sfx.play('reload', 0.7); G.zoomed = false; }
}

function updateWeapon(e, dt) {
  const inp = e.input, w = e.weapon; if (!w) return;
  const def = w.def;
  e.fireCooldown -= dt; e.meleeCooldown -= dt; e.grenadeCooldown -= dt;
  const firePressed = inp.fire && !e.prevFire; e.prevFire = inp.fire;
  // Semi-auto click buffer: a click up to 0.15 s before the gun is ready still fires the moment it is,
  // so fast clicking on the pistol isn't eaten by the cooldown.
  if (firePressed) e.fireQueuedAt = G.time;
  const sinceClick = G.time - (e.fireQueuedAt ?? -9), fireQueued = firePressed || (sinceClick >= 0 && sinceClick < 0.15);
  if (def.projectile === 'swarm') updateLock(e, def, dt); else if (e.lockTarget) { e.lockT = 0; e.lockTarget = null; }
  if (carrying(e)) { // Live Wire carrier: no guns or grenades, fire swings the core
    e.reloading = false; e.burstLeft = 0; e.spin = 0;
    if (e.meleeStrikeAt && G.time >= e.meleeStrikeAt) { e.meleeStrikeAt = 0; meleeStrike(e); }
    if ((inp.fire || inp.melee) && e.meleeCooldown <= 0) { melee(e); e.meleeCooldown = MODES.wire.swingCooldown; }
    if (e === G.player) sfx.arc(false, 0, 0.9);
    return;
  }
  if (e.reloading && G.time >= e.reloadUntil) {
    const take = Math.min(def.mag - w.mag, w.reserve); w.mag += take; w.reserve -= take; e.reloading = false;
  }
  if (inp.swap && e.weapons.length > 1) {
    e.cur = 1 - e.cur; e.reloading = false; e.burstLeft = 0; e.fireCooldown = 0.45; e.swapAt = G.time;
    if (e === G.player) { sfx.play('swap', 0.8); G.zoomed = false; G.swapAnim = 1; }
  }
  if (e.burstLeft > 0) {
    e.burstTimer -= dt;
    if (e.burstTimer <= 0) { fireShot(e); e.burstLeft--; e.burstTimer = def.burstGap; if (e.burstLeft === 0) sfx.play('carbineTail', e === G.player ? 0.8 : volAt(e.pos) * 0.6); }
  }
  if (def.melee) { // Ion Cleaver: fire or melee slashes, no shooting and no reload
    if ((firePressed || inp.melee) && e.fireCooldown <= 0 && e.meleeCooldown <= 0) {
      if (w.mag > 0) bladeSlash(e, def);
      else if (e === G.player && firePressed) { sfx.play('empty', 0.6); e.fireCooldown = 0.25; }
      else if (inp.melee) melee(e);
    }
    if (e.meleeStrikeAt && G.time >= e.meleeStrikeAt) { e.meleeStrikeAt = 0; meleeStrike(e); }
    if (e.bladeStrikeAt && G.time >= e.bladeStrikeAt) bladeStrike(e);
    if (inp.grenade && e.grenades > 0 && e.grenadeCooldown <= 0) throwGrenade(e);
    return;
  }
  if ((def.auto ? inp.fire : fireQueued) && e.fireCooldown <= 0 && !e.reloading && e.burstLeft === 0) {
    e.fireQueuedAt = -9;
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
  e.meleeStrikeAt = G.cosmetic ? 0 : G.time + 0.08; // clients only animate; the host decides the hit
  if (e === G.player) { G.meleeT = 0; sfx.play('whoosh', 0.7); }
  if (carrying(e)) { e.swingAt = G.time; sfx.play('arc', e === G.player ? 0.6 : volAt(e.pos) * 0.5, { spin: 1 }); }
}
function meleeStrike(e) {
  const eye = e.eyePos(tA), aim = e.aimDir(tB);
  const R = reach(); // Big Hands
  let best = null, bd = T.lungeRange * R.lunge;
  for (const o of G.entities) {
    if (!foes(e, o) || !o.alive) continue;
    const c = tC.set(o.pos.x, o.pos.y + o.height * 0.6, o.pos.z);
    const d = c.distanceTo(eye);
    if (d > bd) continue;
    const toward = tD.subVectors(c, eye).normalize();
    if (toward.dot(aim) < 0.82) continue;
    if (!world.los(eye, c)) continue;
    best = o; bd = d;
  }
  if (!best) return;
  if (bd > T.meleeRange * R.reach) { e.lungeT = 0.22; e.lungeTarget = best; if (e === G.player) { sfx.play('lunge', 0.8); G.fovPunch += 6; } if (e.remote) emit({ e: 'lunge', to: e.id }); }
  else meleeHit(e, best);
}

function meleeHit(e, o) {
  e.lungeT = 0;
  const toAttacker = tA.subVectors(e.pos, o.pos).setY(0).normalize();
  const oFwd = tB.set(-Math.sin(o.yaw), 0, -Math.cos(o.yaw));
  const behind = oFwd.dot(toAttacker) < -0.45;
  meleeFx(e === G.player, o === G.player, behind, o.pos, o.shield > 0);
  emit({ e: 'melee', a: e.id, v: o.id, b: behind ? 1 : 0, p: v3a(o.pos), s: o.shield > 0 ? 1 : 0 });
  const swing = carrying(e);
  if (swing) { const a = e.eyePos(new V3()).addScaledVector(e.aimDir(new V3()), 0.6).setY(e.eyeY() - 0.25), b = new V3(o.pos.x, o.pos.y + o.height * 0.6, o.pos.z); zapFx(a, b, e === G.player, o === G.player); emit({ e: 'zap', a: v3a(a), b: v3a(b), id: e.id, v: o.id }); }
  applyDamage(o, swing ? MODES.wire.swingDamage : T.meleeDamage, { attacker: e, bleed: true, instakill: behind, weapon: swing ? 'Live Wire' : behind ? 'Melee (from behind)' : 'Melee' });
  const shove = reach().push, push = tC.subVectors(o.pos, e.pos).setY(0).normalize().multiplyScalar(5 * shove);
  o.vel.x += push.x; o.vel.z += push.z; o.vel.y = Math.max(o.vel.y, 2 * shove);
}
// Ion Cleaver. The lock: the nearest foe inside lungeRange, close to the crosshair and in sight.
// The same test turns the crosshair red, so what you see is what the slash will do.
function bladeTarget(e, def = WEAPONS.blade) {
  const eye = e.eyePos(tA), aim = e.aimDir(tB);
  let best = null, bd = def.lungeRange;
  for (const o of G.entities) {
    if (!foes(e, o) || !o.alive) continue;
    const c = tC.set(o.pos.x, o.pos.y + o.height * 0.6, o.pos.z);
    const d = c.distanceTo(eye);
    if (d > bd) continue;
    if (tD.subVectors(c, eye).normalize().dot(aim) < def.lockCone - (d < def.hitRange ? 0.15 : 0)) continue;
    if (!world.los(eye, c)) continue;
    best = o; bd = d;
  }
  return best;
}
// A slash cocks the blade for BLADE_COCK seconds, then cuts. In reach, the cut lands then; out of reach but
// locked, you lunge with the blade held cocked and the cut lands on contact.
function bladeSlash(e, def) {
  e.fireCooldown = def.cooldown; e.meleeCooldown = def.cooldown; e.lastFired = G.time;
  const t = bladeTarget(e, def); // clients run it too, but only to pick the animation
  const far = !!t && e.pos.distanceTo(t.pos) > def.hitRange;
  if (e === G.player) { applyFeel(def); bladeSwingStart(t ? (far ? def.lungeTime + 0.15 : 0.25) : 0); sfx.play('bladeWind', 0.9); }
  else sfx.play('blade', volAt(e.pos));
  bladeSwingFx(e, far);
  emit({ e: 'snd', s: 'blade', p: v3a(e.pos), id: e.id });
  if (G.cosmetic) return; // the host decides the hit
  e.weapon.mag--;
  if (!t) return;
  if (far) {
    e.lungeT = def.lungeTime; e.lungeTarget = t; e.lungeBlade = true;
    if (e === G.player) { sfx.play('lunge', 0.8); sfx.play('bladeCharge', 0.8); G.fovPunch += 8; }
    if (e.remote) emit({ e: 'lunge', to: e.id, bl: 1 });
  } else { e.bladeStrikeAt = G.time + BLADE_COCK; e.bladeStrikeTarget = t; }
}
// The cocked cut lands, if they are still there to be cut.
function bladeStrike(e) {
  const o = e.bladeStrikeTarget, def = WEAPONS.blade; e.bladeStrikeAt = 0; e.bladeStrikeTarget = null;
  if (o && o.alive && foes(e, o) && e.pos.distanceTo(o.pos) < def.hitRange * 1.4) bladeHit(e, o);
}
// What everyone else sees of a swing: the body whips round, and a whiff leaves a crescent of hard light.
function bladeSwingFx(e, far) {
  e.swingAt = G.time; e.swingSide = -(e.swingSide || 1); e.swingFar = far;
  if (e === G.focus || far) return; // a lunge shows its crescent at the cut instead
  const g = new THREE.Group(), roll = new THREE.Group(), flat = new THREE.Group(), m = swooshMesh(1.4, e.swingSide, 0xff7a2a, 2.4);
  m.rotation.z = Math.PI / 2; flat.rotation.x = -Math.PI / 2; roll.rotation.z = e.swingSide * 0.95; // a diagonal cut, so it never shows edge-on at eye level
  flat.add(m); roll.add(flat); g.add(roll);
  g.position.set(e.pos.x, e.pos.y + e.height * 0.62, e.pos.z); g.rotation.y = e.yaw;
  m.material.opacity = 0; scene.add(g);
  G.fx.push({ obj: g, mesh: m, life: 0.3, max: 0.3, kind: 'swoosh', delay: BLADE_COCK, spin: e.swingSide * 1.6 });
}
// The cut: a bigger crescent across the victim, facing whoever is watching.
function bladeCutFx(pos, side) {
  const g = new THREE.Group(), m = swooshMesh(0.95, side, 0xff8a3a, 2.9);
  g.add(m); g.position.set(pos.x, pos.y + 1.15, pos.z); g.lookAt(camera.position); m.rotation.z = side * 0.7 + Math.PI;
  scene.add(g);
  G.fx.push({ obj: g, mesh: m, life: 0.28, max: 0.28, kind: 'swoosh', delay: 0, spin: side * 0.8, grow: 0.5 });
}
function bladeHit(e, o) {
  e.lungeT = 0; e.lungeBlade = false;
  const def = WEAPONS.blade;
  meleeFx(e === G.player, o === G.player, true, o.pos, o.shield > 0, true);
  emit({ e: 'melee', a: e.id, v: o.id, b: 1, p: v3a(o.pos), s: o.shield > 0 ? 1 : 0, bl: 1 });
  const push = tC.subVectors(o.pos, e.pos).setY(0).normalize().multiplyScalar(6);
  o.vel.x += push.x; o.vel.z += push.z; o.vel.y = Math.max(o.vel.y, 2.5);
  e.vel.multiplyScalar(0.2); // stop where the cut lands instead of sailing past
  applyDamage(o, def.damage, { attacker: e, bleed: true, instakill: true, weapon: def.name });
}
function meleeFx(attackerIsMe, victimIsMe, behind, pos, shielded, blade = false) {
  const near = attackerIsMe || victimIsMe;
  sfx.play(behind ? 'meleeKill' : 'melee', near ? 1 : volAt(pos));
  burst(pos.x, pos.y + 1.2, pos.z, blade ? 0xff7a2a : shielded ? 0x8ff8ff : 0xffd090, blade ? 26 : 14, blade ? 6 : 4);
  if (blade) { sfx.play('bladeKill', near ? 1 : volAt(pos)); bladeCutFx(pos, attackerIsMe ? G.bladeSide : Math.random() < 0.5 ? 1 : -1); }
  if (blade && attackerIsMe) { bladeContact(); flash('vignette', 0.35); }
  if (near) G.hitStop = behind ? 0.12 : 0.07; // freeze-frame so contact lands (only your screen in multiplayer)
  if (attackerIsMe) { G.kickP -= 2.5 * DEG; G.roll += 4 * DEG; G.shake = Math.max(G.shake, 0.05); rumble(1, 1, 140); }
  if (victimIsMe) { G.shake = 0.15; G.roll -= 5 * DEG; rumble(1, 0.6, 200); }
}

function throwGrenade(e) {
  e.grenadeCooldown = 0.9;
  if (G.cosmetic) { sfx.play('throw', 0.8); return; } // the host throws the real one
  e.grenades--;
  const eye = e.eyePos(new V3());
  let pitch = e.pitch;
  if (e.isBot && e.target) pitch += clamp(e.pos.distanceTo(e.target.pos) * 0.012, 0.05, 0.35);
  const cp = Math.cos(pitch);
  const dir = new V3(-Math.sin(e.yaw) * cp, Math.sin(pitch), -Math.cos(e.yaw) * cp);
  const vel = dir.clone().multiplyScalar(T.grenadeSpeed).add(new V3(0, 3, 0)).addScaledVector(e.vel, 0.5);
  const mesh = grenadeMesh();
  G.grenades.push({ id: G.nextObj++, pos: eye.addScaledVector(dir, 0.5), vel, fuse: T.grenadeFuse, owner: e, mesh });
  sfx.play('throw', e === G.player ? 0.8 : volAt(e.pos));
  emit({ e: 'snd', s: 'throw', p: v3a(e.pos), id: e.id });
}

// Bounce Orb: a slow plasma ball that bounces a few times and bursts when an enemy is close.
function launchOrb(e, def, eye, aim) {
  const dir = aim.clone();
  if (e.isBot && e.target) dir.y += clamp(e.pos.distanceTo(e.target.pos) * 0.008, 0.02, 0.2);
  dir.normalize();
  const { mesh, halo } = orbMesh();
  G.orbs.push({ id: G.nextObj++, pos: eye.clone().addScaledVector(dir, 0.7), vel: dir.multiplyScalar(def.orbSpeed).addScaledVector(e.vel, 0.3), life: def.orbLife, bounces: def.orbBounces, owner: e, def, mesh, halo, arm: 0.25 });
}
function orbMesh() {
  const mesh = new THREE.Mesh(new THREE.SphereGeometry(0.2, 16, 12), new THREE.MeshBasicMaterial({ color: 0x9ff8ff }));
  const halo = new THREE.Mesh(new THREE.SphereGeometry(0.36, 16, 12), new THREE.MeshBasicMaterial({ color: 0x3ff6ff, transparent: true, opacity: 0.35, blending: THREE.AdditiveBlending, depthWrite: false }));
  mesh.add(halo); scene.add(mesh);
  return { mesh, halo };
}
function grenadeMesh() { // the Blender frag grenade
  const mesh = grenadeModel('frag'); mesh.scale.setScalar(1.4); scene.add(mesh);
  return mesh;
}
function updateOrbs(dt) {
  const r = 0.2;
  for (let i = G.orbs.length - 1; i >= 0; i--) {
    const o = G.orbs[i], d = o.def;
    o.life -= dt; o.arm -= dt;
    let burstNow = o.life <= 0;
    const sub = 4, h = dt / sub;
    for (let s = 0; s < sub && !burstNow; s++) {
      o.vel.y -= d.orbGravity * orbit() * h;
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
      if (!e.alive || !foes(o.owner, e)) continue;
      if (tA.set(e.pos.x, e.pos.y + e.height * 0.5, e.pos.z).distanceTo(o.pos) < d.orbTrigger) { burstNow = true; break; }
    }
    o.mesh.position.copy(o.pos);
    o.halo.scale.setScalar(1 + Math.sin(G.time * 30) * 0.15);
    if (burstNow) { orbBurst(o); scene.remove(o.mesh); G.orbs.splice(i, 1); }
  }
}
function orbBurst(o) {
  const c = o.pos, d = o.def;
  orbBurstFx(c); emit({ e: 'boom', k: 'orb', p: v3a(c) });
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
function orbBurstFx(c) {
  G.blasts.push({ from: c.clone(), time: G.time, strength: 4, up: 2, radius: 4.5 });
  sfx.play('explosion', volAt(c)); sfx.play('shieldPop', volAt(c) * 0.8);
  boomLight.position.copy(c); boomLight.color.setHex(0x3ff6ff); boomLight.intensity = 50;
  burst(c.x, c.y, c.z, 0x7ff6ff, 28, 8);
  const ball = new THREE.Mesh(new THREE.SphereGeometry(1, 16, 12), new THREE.MeshBasicMaterial({ color: 0x7ff6ff, transparent: true, opacity: 0.9, blending: THREE.AdditiveBlending, depthWrite: false }));
  ball.position.copy(c); scene.add(ball);
  G.fx.push({ obj: ball, life: 0.3, max: 0.3, kind: 'orbball' });
}

// Comet Launcher: a rocket that flies dead straight and bursts on whatever it touches.
function launchRocket(e, def, eye, aim) {
  const dir = aim.clone();
  if (e.isBot && e.target && e.target.onGround) { // bots aim at the feet, like people do with rockets
    const tgt = tA.set(e.target.pos.x, e.target.pos.y + 0.3, e.target.pos.z);
    const want = tB.subVectors(tgt, eye).normalize();
    if (want.dot(dir) > 0.97) dir.copy(want);
  }
  dir.normalize();
  const mesh = rocketMesh();
  const pos = eye.clone().addScaledVector(dir, 0.8).add(tC.set(Math.cos(e.yaw), 0, -Math.sin(e.yaw)).multiplyScalar(0.12));
  G.rockets.push({ id: G.nextObj++, pos, vel: dir.multiplyScalar(def.rocketSpeed), life: def.rocketLife, owner: e, def, mesh, puff: 0 });
}
// Swarm Pod: a fan of mini-rockets. With a lock they curve after the target; without one they fly straight.
function launchSwarm(e, def, eye, aim) {
  const target = e.lockT >= def.lockTime && e.lockTarget?.alive ? e.lockTarget : null;
  const right = tC.set(Math.cos(e.yaw), 0, -Math.sin(e.yaw)).clone();
  for (let i = 0; i < def.volley; i++) {
    const a = (i / (def.volley - 1) - 0.5) * 2; // -1 .. 1 across the fan
    const dir = aim.clone().addScaledVector(right, a * (target ? 0.35 : 0.05)).add(tB.set(0, target ? 0.12 + 0.06 * (i % 2) : 0, 0)).normalize();
    const pos = eye.clone().addScaledVector(aim, 0.7).addScaledVector(right, 0.15 + a * 0.05);
    G.rockets.push({ id: G.nextObj++, pos, vel: dir.multiplyScalar(def.rocketSpeed * (0.9 + 0.05 * i)), life: def.rocketLife, owner: e, def, mesh: rocketMesh('swarm'), puff: 0, target });
  }
  e.lockT = 0; e.lockTarget = null;
}
// Lock-on for the Swarm Pod: the foe nearest the crosshair inside a narrow cone, in sight. Holding it there fills the lock.
function swarmCandidate(e, def) {
  const eye = e.eyePos(tA), aim = e.aimDir(tB);
  let best = null, ba = def.lockCone;
  for (const o of G.entities) {
    if (!foes(e, o) || !o.alive) continue;
    const c = tC.set(o.pos.x, o.pos.y + o.height * 0.6, o.pos.z);
    const d = c.distanceTo(eye); if (d > def.lockRange) continue;
    const ang = Math.acos(clamp(tD.subVectors(c, eye).normalize().dot(aim), -1, 1)) - 0.4 / Math.max(d, 1);
    if (ang < ba && world.los(eye, c)) { ba = ang; best = o; }
  }
  return best;
}
function updateLock(e, def, dt) {
  const t = swarmCandidate(e, def);
  if (!t) { e.lockT = Math.max(0, (e.lockT || 0) - dt * 2); if (e.lockT === 0) e.lockTarget = null; return; }
  if (t !== e.lockTarget) { e.lockTarget = t; e.lockT = 0; }
  const was = e.lockT >= def.lockTime;
  e.lockT = Math.min(def.lockTime, (e.lockT || 0) + dt);
  if (!was && e.lockT >= def.lockTime && e === G.player) sfx.play('lock', 0.7);
}
function rocketMesh(kind = 'rocket') {
  const swarm = kind === 'swarm';
  const mesh = instance(swarm ? 'swarm_round' : 'rocket_round'); mesh.scale.setScalar(swarm ? 1.5 : 1.6);
  mesh.traverse((o) => (o.castShadow = false));
  const glow = new THREE.Sprite(new THREE.SpriteMaterial({ map: flashTex, color: 0xffb060, blending: THREE.AdditiveBlending, depthWrite: false, transparent: true }));
  glow.position.z = swarm ? -0.2 : -0.25; glow.scale.setScalar(swarm ? 0.35 : 0.55); mesh.add(glow);
  scene.add(mesh);
  return mesh;
}
// Smoke trail puffs behind a flying rocket (host and clients both draw their own).
const puffTex = (() => { // soft round smoke puff
  const c = document.createElement('canvas'); c.width = c.height = 64; const g = c.getContext('2d');
  const grd = g.createRadialGradient(32, 32, 0, 32, 32, 32);
  grd.addColorStop(0, 'rgba(255,255,255,0.9)'); grd.addColorStop(0.5, 'rgba(255,255,255,0.45)'); grd.addColorStop(1, 'rgba(255,255,255,0)');
  g.fillStyle = grd; g.fillRect(0, 0, 64, 64);
  const t = new THREE.CanvasTexture(c); t.colorSpace = THREE.SRGBColorSpace; return t;
})();
const puffMat = new THREE.SpriteMaterial({ map: puffTex, color: 0xd8ccc0, transparent: true, depthWrite: false, opacity: 0.5 });
function rocketPuff(pos, dir, size = 1) {
  const s = new THREE.Sprite(puffMat.clone()); s.material.rotation = Math.random() * Math.PI;
  s.position.copy(pos).addScaledVector(dir, -0.35); s.scale.setScalar(0.35 * size); scene.add(s);
  G.fx.push({ obj: s, life: 0.7, max: 0.7, kind: 'puff' });
}
function updateRockets(dt) {
  const r = 0.12;
  for (let i = G.rockets.length - 1; i >= 0; i--) {
    const k = G.rockets[i], d = k.def;
    k.life -= dt;
    let hit = k.life <= 0;
    if (k.target) { // homing: turn toward the target at a fixed rate, so strafing hard or ducking into cover beats it
      if (!k.target.alive) k.target = null;
      else {
        const want = tA.set(k.target.pos.x, k.target.pos.y + k.target.height * 0.55, k.target.pos.z).sub(k.pos).normalize();
        const spd = k.vel.length(), cur = tB.copy(k.vel).divideScalar(spd);
        const ang = Math.acos(clamp(cur.dot(want), -1, 1)), step = d.turn * dt;
        if (ang > 1e-3) cur.lerp(want, Math.min(1, step / ang)).normalize();
        k.vel.copy(cur).multiplyScalar(spd);
      }
    }
    const sub = 4, h = dt / sub;
    for (let s = 0; s < sub && !hit; s++) {
      k.pos.addScaledVector(k.vel, h);
      if (world.query(k.pos.x - r, k.pos.y - r, k.pos.z - r, k.pos.x + r, k.pos.y + r, k.pos.z + r).length) { k.pos.addScaledVector(k.vel, -h * 0.5); hit = true; break; }
      for (const e of G.entities) {
        if (!e.alive || e === k.owner) continue;
        const y = clamp(k.pos.y, e.pos.y, e.pos.y + e.height);
        if (Math.hypot(k.pos.x - e.pos.x, k.pos.z - e.pos.z) < T.radius + 0.15 && Math.abs(k.pos.y - y) < 0.15) { hit = true; break; }
      }
    }
    k.mesh.position.copy(k.pos); k.mesh.lookAt(tA.copy(k.pos).add(k.vel));
    k.puff -= dt; if (k.puff <= 0) { k.puff = k.def.id === 'swarm' ? 0.04 : 0.025; rocketPuff(k.pos, tB.copy(k.vel).normalize(), k.def.id === 'swarm' ? 0.6 : 1); }
    if (hit) { rocketBlast(k); scene.remove(k.mesh); G.rockets.splice(i, 1); }
  }
}
function rocketBlast(k) {
  const c = k.pos, d = k.def;
  explodeFx(c, d.rocketRadius, d.id === 'swarm'); emit({ e: 'boom', k: d.id, p: v3a(c) });
  for (const e of G.entities) {
    if (!e.alive) continue;
    const chest = tA.set(e.pos.x, e.pos.y + e.height * 0.5, e.pos.z);
    // nearest point of the body, so a rocket at the feet counts as close
    const near = tD.set(e.pos.x, clamp(c.y, e.pos.y, e.pos.y + e.height), e.pos.z);
    const dist = Math.max(0, near.distanceTo(c) - T.radius);
    if (dist > d.rocketRadius || !world.los(c, chest)) continue;
    const f = 1 - dist / d.rocketRadius;
    const push = tB.subVectors(chest, c).normalize().multiplyScalar(d.rocketPush * f);
    e.vel.add(push); e.vel.y += 4 * f;
    const self = e === k.owner ? d.selfMult ?? 0.6 : 1; // rocket jumps hurt, but don't always kill
    applyDamage(e, d.rocketDamage * (0.3 + 0.7 * f) * self, { attacker: k.owner, bleed: true, weapon: d.name });
  }
}

// Saucer Launcher: discs fly flat and fast, bounce off walls (a reflected angle, like a pool ball) and hit the
// first player they touch. After a bounce they can hit whoever fired them.
function launchDisc(e, def, eye, aim) {
  const dir = aim.clone().normalize();
  const pos = eye.clone().addScaledVector(dir, 0.6).add(tC.set(Math.cos(e.yaw), 0, -Math.sin(e.yaw)).multiplyScalar(0.12)).add(tB.set(0, -0.1, 0));
  G.discs.push({ id: G.nextObj++, pos, vel: dir.multiplyScalar(def.discSpeed), life: def.discLife, bounces: def.discBounces, bounced: false, owner: e, def, mesh: discMesh() });
}
function discMesh() {
  const mesh = new THREE.Group(), inner = instance('saucer_round'); inner.scale.setScalar(2); mesh.add(inner);
  inner.traverse((o) => (o.castShadow = false));
  const glow = new THREE.Sprite(new THREE.SpriteMaterial({ map: puffTex, color: 0xffa040, blending: THREE.AdditiveBlending, depthWrite: false, transparent: true, opacity: 0.7 }));
  glow.scale.setScalar(0.45); mesh.add(glow);
  scene.add(mesh);
  return mesh;
}
function updateDiscs(dt) {
  for (let i = G.discs.length - 1; i >= 0; i--) {
    const k = G.discs[i], d = k.def, r = d.discRadius;
    k.life -= dt;
    let done = k.life <= 0, hitEnt = null;
    const sub = 4, h = dt / sub;
    for (let s = 0; s < sub && !done && !hitEnt; s++) {
      for (const axis of ['x', 'y', 'z']) {
        const old = k.pos[axis]; k.pos[axis] += k.vel[axis] * h;
        const ry = r * 0.35; // a flat disc: thin vertically
        if (world.query(k.pos.x - r, k.pos.y - ry, k.pos.z - r, k.pos.x + r, k.pos.y + ry, k.pos.z + r).length) {
          k.pos[axis] = old; k.vel[axis] *= -1;
          if (--k.bounces < 0) { done = true; break; }
          k.bounced = true; sparks(k.pos, 0xffd090, 3); sfx.play('ricochet', volAt(k.pos));
        }
      }
      for (const e of G.entities) {
        if (!e.alive || (e === k.owner && !k.bounced)) continue;
        const y = clamp(k.pos.y, e.pos.y, e.pos.y + e.height);
        if (Math.hypot(k.pos.x - e.pos.x, k.pos.z - e.pos.z) < T.radius + r && Math.abs(k.pos.y - y) < 0.2) { hitEnt = e; break; }
      }
    }
    k.mesh.position.copy(k.pos); k.mesh.rotation.y += dt * 25;
    if (hitEnt) {
      sparks(k.pos, hitEnt.shield > 0 ? 0x8ff8ff : 0xff5050, 6);
      applyDamage(hitEnt, d.discDamage * (hitEnt === k.owner ? d.selfMult ?? 1 : 1), { attacker: k.owner, bleed: true, weapon: d.name });
      const push = tA.copy(k.vel).setY(0).normalize().multiplyScalar(2.5); hitEnt.vel.x += push.x; hitEnt.vel.z += push.z;
      emit({ e: 'snd', s: 'discHit', p: v3a(k.pos), id: -1 }); sfx.play('discHit', volAt(k.pos));
      done = true;
    }
    if (done) { if (!hitEnt) burst(k.pos.x, k.pos.y, k.pos.z, 0xffa040, 8, 3); scene.remove(k.mesh); G.discs.splice(i, 1); }
  }
}

// Chill Ray: each hit adds chill (0..1). Movement slows by chillSlow * chill; it thaws after a short pause.
function chillHit(o, def) {
  o.chill = Math.min(1, (o.chill || 0) + def.chillPerHit); o.chillAt = G.time;
  if (Math.random() < 0.4) sparks(tA.set(o.pos.x, o.pos.y + 1.1, o.pos.z), 0xd8f4ff, 2);
}

function updateGrenades(dt) {
  const r = 0.11;
  for (let i = G.grenades.length - 1; i >= 0; i--) {
    const g = G.grenades[i];
    g.fuse -= dt;
    const sub = 4, h = dt / sub;
    for (let s = 0; s < sub; s++) {
      g.vel.y -= T.gravity * orbit() * h;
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
  explodeFx(c); emit({ e: 'boom', k: 'frag', p: v3a(c) });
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
function explodeFx(c, radius = T.grenadeRadius, small = false) {
  G.blasts.push({ from: c.clone(), time: G.time, strength: small ? 3 : 6, up: small ? 1.5 : 3, radius: radius + 1 });
  if (small) { // Swarm Pod mini-rockets: a quick pop, not a full blast
    sfx.play('explosion', volAt(c) * 0.55);
    boomLight.position.copy(c); boomLight.color.setHex(0xffa040); boomLight.intensity = Math.max(boomLight.intensity, 25);
    burst(c.x, c.y, c.z, 0xffa040, 12, 6);
    const ball = new THREE.Mesh(new THREE.SphereGeometry(0.5, 12, 8), new THREE.MeshBasicMaterial({ color: 0xffb060, transparent: true, opacity: 0.9, blending: THREE.AdditiveBlending, depthWrite: false }));
    ball.position.copy(c); scene.add(ball); G.fx.push({ obj: ball, life: 0.25, max: 0.25, kind: 'orbball' });
    return;
  }
  sfx.play('explosion', volAt(c) * 1.2);
  boomLight.position.copy(c); boomLight.color.setHex(0xffa040); boomLight.intensity = 60;
  burst(c.x, c.y, c.z, 0xffa040, 30, 9);
  const ball = new THREE.Mesh(new THREE.SphereGeometry(1, 16, 12), new THREE.MeshBasicMaterial({ color: 0xffb060, transparent: true, opacity: 0.9, blending: THREE.AdditiveBlending, depthWrite: false }));
  ball.position.copy(c); scene.add(ball);
  G.fx.push({ obj: ball, life: 0.35, max: 0.35, kind: 'ball' });
  if (G.focus && G.focus.alive) G.shake = Math.max(G.shake, clamp(0.5 - c.distanceTo(G.focus.pos) / 25, 0, 0.5));
}

// ---------------------------------------------------------------- pickups
function spawnPickup(spot, ammo) {
  const p = { ...spot, id: G.nextObj++, available: true, respawnAt: 0, mesh: pickupModel(spot), base: spot.pos.clone(), dropped: spot.respawn === null };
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
      if (!p.available && G.time >= p.respawnAt) {
        if (p.rotation) { p.rot++; setPickupWeapon(p, p.rotation[p.rot % p.rotation.length]); } // power pads take turns
        p.available = true; p.mesh.visible = true; if (p.kind === 'weapon') p.ammo = { mag: WEAPONS[p.weapon].mag, reserve: WEAPONS[p.weapon].reserve };
      }
      p.mesh.position.set(p.base.x, p.base.y + 0.55 + Math.sin(G.time * 2 + p.base.x) * 0.08, p.base.z);
      p.mesh.rotation.y += dt * 1.2;
    }
  }
}

// Swap the gun shown on a pad (power weapon rotation). Clients follow the host's snapshot.
function setPickupWeapon(p, id) {
  if (p.weapon === id) return;
  p.weapon = id;
  const vis = p.mesh.visible, pos = p.mesh.position.clone();
  scene.remove(p.mesh); p.mesh = pickupModel(p); p.mesh.position.copy(pos); p.mesh.visible = vis; scene.add(p.mesh);
}
function consume(p) {
  p.taken = (p.taken || 0) + 1; // QA bots count how often each pickup gets used
  if (p.dropped) p.available = false;
  else { p.available = false; p.mesh.visible = false; p.respawnAt = G.time + p.respawn; }
}

// Pickup feedback for whoever grabbed it: played here for the host, sent to a remote player.
function gotPickup(e, msg, vol = 1) {
  if (e === G.player) { sfx.play('pickup', vol); if (msg) centerMsg(msg); }
  else if (e.remote) emit({ e: 'got', to: e.id, m: msg || '' });
}
// A weapon dropped mid-jump (or in the low-gravity atrium) used to hang in the air where the
// player was, out of reach of anyone standing below it. Drop it onto the floor underneath.
function dropPos(pos) {
  const g = world.groundAt(pos.x, pos.z, pos.y + 0.3, 0.05);
  return new V3(pos.x, (g > -Infinity ? g : pos.y) + 0.05, pos.z);
}
function inReach(p, e) {
  const dx = p.base.x - e.pos.x, dz = p.base.z - e.pos.z, dy = p.base.y - e.pos.y;
  return dx * dx + dz * dz <= T.pickupReach * T.pickupReach && dy <= 1.4 && dy >= -0.9;
}
// The weapon on the floor a player would swap for: the nearest one in reach that they don't carry.
// Host and clients both use this, so the prompt a client sees matches what the host will do.
function swapTarget(e) {
  if (e.weapons.length < 2) return null;
  let best = null, bestD = Infinity;
  for (const p of G.pickups) {
    if (!p.available || p.kind !== 'weapon' || e.weapons.some((w) => w.def.id === p.weapon) || !inReach(p, e)) continue;
    const d = (p.base.x - e.pos.x) ** 2 + (p.base.z - e.pos.z) ** 2;
    if (d < bestD) { bestD = d; best = p; }
  }
  return best;
}
// Hold-to-swap. After a swap the button has to be let go before it can swap again, so holding
// a little too long no longer swaps straight back to the gun you just dropped at your feet.
function holdUse(e, target, dt) {
  if (!e.input.use) { e.useLock = false; e.useHeld = 0; return false; }
  if (!target || e.useLock) { e.useHeld = 0; return false; }
  e.useHeld += dt;
  if (e.useHeld < T.swapHold) return false;
  e.useHeld = 0; e.useLock = true;
  return true;
}
function checkPickups(e, dt) {
  for (const p of G.pickups) {
    if (!p.available || !inReach(p, e)) continue;
    if (p.kind === 'health') {
      if (e.health < T.maxHealth) { e.health = T.maxHealth; consume(p); gotPickup(e, 'Health restored'); }
    } else if (p.kind === 'grenade') {
      if (e.grenades < T.grenadeMax) { e.grenades = Math.min(T.grenadeMax, e.grenades + 2); consume(p); gotPickup(e); }
    } else {
      const def = WEAPONS[p.weapon];
      const have = e.weapons.find((w) => w.def.id === p.weapon);
      if (have) {
        const room = def.melee ? def.mag - have.mag : def.reserve * 1.5 - have.reserve; // the cleaver recharges its battery
        if (room > 0 && (p.ammo.mag + p.ammo.reserve) > 0) {
          const take = Math.min(room, p.ammo.mag + p.ammo.reserve);
          if (def.melee) have.mag += take; else have.reserve += take;
          consume(p); gotPickup(e, null, 0.7);
        }
      } else if (e.weapons.length < 2) {
        e.weapons.push({ def, mag: p.ammo.mag, reserve: p.ammo.reserve }); consume(p);
        gotPickup(e);
      } else if (e.isBot) {
        const worst = e.weapons[0].def.priority <= e.weapons[1].def.priority ? 0 : 1;
        if (def.priority > e.weapons[worst].def.priority) swapFor(e, p, worst);
      }
    }
  }
  if (e.isBot) return;
  const target = swapTarget(e);
  if (holdUse(e, target, dt)) swapFor(e, target, e.cur);
  if (e === G.player) showSwapPrompt(e.useLock ? null : swapTarget(e), e.useHeld / T.swapHold);
}
// The prompt under the crosshair, with a ring around the button that closes as you hold it.
const PROMPT_C = 2 * Math.PI * 15;
function showSwapPrompt(p, k = 0) {
  G.swapPrompt = p;
  const el = $('prompt');
  if (!p) { if (el.style.opacity !== '0') el.style.opacity = 0; return; }
  const btn = G.usingPad ? 'X' : 'E', text = `Hold to swap for ${WEAPONS[p.weapon].name}`;
  if ($('prompt-btn').textContent !== btn) $('prompt-btn').textContent = btn;
  if ($('prompt-text').textContent !== text) $('prompt-text').textContent = text;
  $('prompt-arc').style.strokeDashoffset = (PROMPT_C * (1 - clamp(k, 0, 1))).toFixed(2);
  el.classList.toggle('holding', k > 0);
  el.style.opacity = 1;
}

function swapFor(e, p, slot) {
  const old = e.weapons[slot];
  if (old.mag + old.reserve > 0) spawnPickup({ kind: 'weapon', weapon: old.def.id, pos: dropPos(e.pos.clone().add(new V3(rand(-0.4, 0.4), 0, rand(-0.4, 0.4)))), respawn: null }, { mag: old.mag, reserve: old.reserve });
  e.weapons[slot] = { def: WEAPONS[p.weapon], mag: p.ammo.mag, reserve: p.ammo.reserve };
  e.cur = slot; e.reloading = false; e.burstLeft = 0; e.fireCooldown = 0.4;
  consume(p);
  if (e === G.player) { sfx.play('pickup'); G.zoomed = false; G.swapAnim = 1; }
  else if (e.remote) emit({ e: 'got', to: e.id, m: '', swap: 1 });
}

// ---------------------------------------------------------------- entity update
// Spawn choice: score every spawn point and take the safest, with a little randomness among near-equals.
// Enemies who are close or can see the point count heavily against it; anyone standing right on it, a point someone
// just used, or a live grenade nearby rule it out. In Team Slayer, being near (not on top of) teammates is a small plus.
const SPAWN = { danger: 11, sight: 35, crowd: 4, reuse: 5, tie: 5 };
function spawnScore(e, s, team) {
  const eye = tA.set(s.pos.x, s.pos.y + 1.5, s.pos.z);
  let nearest = 60, seen = 0, score = 0;
  for (const o of G.entities) {
    if (o === e || !o.alive) continue;
    const d = o.pos.distanceTo(s.pos);
    if (d < SPAWN.crowd) score -= 150; // never on top of anyone, friend or foe
    if (!foes(e, o)) { if (team && d < 14) score += 3; continue; }
    nearest = Math.min(nearest, d);
    if (d < SPAWN.sight && world.los(tB.set(o.pos.x, o.pos.y + 1.5, o.pos.z), eye)) seen += 1 - d / (SPAWN.sight * 1.3);
  }
  score += 2.5 * Math.min(nearest, 30);           // the further the closest enemy, the better
  if (nearest < SPAWN.danger) score -= 120;        // an enemy right there rules it out
  score -= 22 * Math.min(seen, 2.5);               // enemies who would see you appear
  for (const g of G.grenades) if (g.pos.distanceTo(s.pos) < T.grenadeRadius + 2) score -= 100;
  if (s.usedAt !== undefined && G.time >= s.usedAt && G.time - s.usedAt < SPAWN.reuse) score -= 60 * (1 - (G.time - s.usedAt) / SPAWN.reuse);
  return score;
}
function pickSpawn(e) {
  const team = G.mode === 'team';
  const side = TEAM_NAMES[e.team];
  const own = team ? world.spawns.filter((s) => s.team === side) : [];
  const rank = (list) => list.map((s) => ({ s, v: spawnScore(e, s, team) + rand(0, 3) })).sort((a, b) => b.v - a.v);
  let ranked = rank(own.length ? own : world.spawns);
  // in Team Slayer, if the enemy has pushed onto every one of our spawns, fall back to the whole map
  if (team && own.length && ranked[0].v < 0) {
    const all = rank(world.spawns);
    if (all[0].v > ranked[0].v + 20) ranked = all;
  }
  const near = ranked.filter((r) => r.v >= ranked[0].v - SPAWN.tie);
  const s = near[Math.floor(Math.random() * near.length)].s;
  s.usedAt = G.time;
  return s;
}
// Grab Bag: two different guns drawn by weight, extra spare ammo, a random handful of frags.
function grabBagLoadout(e) {
  const pool = Object.entries(GRAB_BAG.pool).filter(([id]) => WEAPONS[id]);
  const draw = () => {
    let r = Math.random() * pool.reduce((t, [, o]) => t + o.weight, 0);
    const i = pool.findIndex(([, o]) => (r -= o.weight) < 0);
    return pool.splice(i < 0 ? pool.length - 1 : i, 1)[0];
  };
  e.weapons = [draw(), draw()].map(([id, o]) => { const w = makeWeapon(id); w.reserve = Math.round(w.reserve * o.reserve); return w; });
  const [lo, hi] = GRAB_BAG.grenades;
  e.grenades = lo + Math.floor(Math.random() * (hi - lo + 1));
}
// Map pickups for this match: Grab Bag leaves the map's guns out.
function spawnMapPickups() {
  for (const s of world.pickupSpots) if (!(G.grabBag && !GRAB_BAG.mapWeapons && s.kind === 'weapon')) spawnPickup(s);
}
// Every rule of a match in one place, so solo, host and the start message agree.
function applyRules(r) {
  G.mode = r.mode === 'team' ? 'team' : 'ffa';
  G.game = MODES[r.game] ? r.game : 'slayer';
  G.grabBag = r.weapons === 'grabbag';
  G.lowOrbit = r.gravity === 'low';
  G.fun = funString(parseFun(r.fun)); setFun(G.fun);
}
const rulesMsg = () => ({ mode: G.mode, gm: G.game, gb: G.grabBag ? 1 : 0, lo: G.lowOrbit ? 1 : 0, fn: G.fun || undefined });
// Funhouse toggles go on the end: "Grab Bag Free-for-all + Big Head + Confetti Kills"
const modeName = (mode, game, gb, lo, fun) => [gb && GRAB_BAG.name, lo && LOW_ORBIT.name].filter(Boolean).join(' ') + (gb || lo ? ' ' : '') + modeTitle(game || 'slayer', mode === 'team')
  + funNames(fun).map((n) => ` + ${n}`).join('');
const curModeName = () => modeName(G.mode, G.game, G.grabBag, G.lowOrbit, G.fun);
const pointsOf = (e) => (G.game === 'slayer' ? e.kills : Math.floor(e.score));
function spawnEntity(e) {
  const s = pickSpawn(e);
  e.pos.copy(s.pos); e.vel.set(0, 0, 0); e.yaw = s.yaw; e.pitch = 0;
  e.alive = true; e.spawnTime = G.time; e.spawnPos = s.pos; e.shield = T.maxShield; e.health = T.maxHealth; e.charging = false;
  if (G.grabBag) grabBagLoadout(e);
  else { e.weapons = [makeWeapon('carbine'), makeWeapon('pistol')]; e.grenades = T.grenadeStart; }
  e.cur = 0;
  // Testing shortcut: ?give=orb,marksman spawns you (everyone in ?demo) with those guns.
  if (GIVE.length && (e === G.player || DEMO || e.remote)) GIVE.slice(0, 2).forEach((id, i) => { e.weapons[i] = makeWeapon(id); });
  e.height = T.height; e.crouch = false; e.reloading = false; e.burstLeft = 0; e.lungeT = 0; e.lungeBlade = false; e.bladeStrikeAt = 0; e.fireCooldown = 0.3; e.chill = 0; e.lockT = 0; e.lockTarget = null;
  e.target = null; e.path = null; e.lastSeenTime = -99; e.onGround = false; e.viewOffset = 0;
  e.mesh.rotation.set(0, 0, 0); e.mesh.visible = e !== G.focus;
  if (e === G.player) G.zoomed = false;
  if (e.remote) emit({ e: 'spawn', to: e.id, yaw: +e.yaw.toFixed(3) });
}

function updateEntity(e, dt) {
  if (!e.alive) {
    if (G.time >= e.respawnAt) spawnEntity(e);
    return;
  }
  const inp = e.input;
  if (e.chill > 0 && G.time - (e.chillAt || 0) > 0.35) e.chill = Math.max(0, e.chill - dt * 0.9); // thaw
  // movement
  if (e.lungeT > 0) {
    e.lungeT -= dt;
    const t = e.lungeTarget;
    if (!t || !t.alive) e.lungeT = 0;
    else {
      const d = tA.subVectors(t.pos, e.pos); const dist = Math.hypot(d.x, d.z);
      if (e.lungeBlade) { // the cleaver flies you at them in 3D, so it reaches up onto ledges and catches jumpers
        const B = WEAPONS.blade, d3 = Math.hypot(dist, d.y);
        if (d3 < B.hitRange * 0.75) bladeHit(e, t);
        else { e.vel.set((d.x / d3) * B.lungeSpeed, (d.y / d3) * B.lungeSpeed + 1.5, (d.z / d3) * B.lungeSpeed); }
        if (e.lungeT <= 0) e.lungeBlade = false;
      } else if (dist < T.meleeRange * reach().reach * 0.8) meleeHit(e, t);
      else { e.vel.x = (d.x / dist) * 13; e.vel.z = (d.z / dist) * 13; }
    }
    crouchStep(e, inp);
    moveEntity(e, dt);
  } else moveStep(e, inp, dt);
  if (!e.alive) { if (e === G.player) showSwapPrompt(null); return; }
  updateWeapon(e, dt);
  // Whirligig: the goo burns shield, then health (host / solo only; clients get the result in snapshots)
  if (world.inGoo?.(e.pos)) applyDamage(e, world.look.goo.dps * dt, { attacker: null, bleed: true, weapon: 'Goo' });
  if (!e.alive) return;
  // shields
  if (G.time - e.lastDamage > T.shieldDelay && e.shield < T.maxShield) {
    if (!e.charging) { e.charging = true; if (e === G.player) sfx.play('shieldCharge', 0.8); }
    e.shield = Math.min(T.maxShield, e.shield + T.shieldRate * dt);
  } else if (e.shield >= T.maxShield) e.charging = false;
  if (e === G.player && e.shield <= 0 && !e.charging && G.time - G.lastBeep > 0.5) { G.lastBeep = G.time; sfx.play('beep'); }
  e.shieldFlash = Math.max(0, e.shieldFlash - dt * 3);
  checkPickups(e, dt);
}

// One step of player movement from one input. Clients run this same code to predict
// their own movement, so it must not depend on anything only the host knows.
function crouchStep(e, inp) {
  if (inp.crouch) { e.crouch = true; e.height = T.crouchHeight; }
  else if (e.crouch && !world.query(e.pos.x - R, e.pos.y + 0.001, e.pos.z - R, e.pos.x + R, e.pos.y + T.height, e.pos.z + R, true).length) { e.crouch = false; e.height = T.height; }
}
function moveStep(e, inp, dt) {
  crouchStep(e, inp);
  let fx = inp.fx, fz = inp.fz; const m = Math.hypot(fx, fz); if (m > 1) { fx /= m; fz /= m; }
  const sy = Math.sin(e.yaw), cy = Math.cos(e.yaw);
  const speed = T.walkSpeed * (e.crouch ? T.crouchSpeedMult : 1) * (inp.zoom ? 0.85 : 1) * (world.inWater(e.pos) ? world.waterSpeed : 1)
    * (world.inGoo?.(e.pos) ? world.look.goo.slow : 1)   // Whirligig's goo
    * (1 - WEAPONS.chill.chillSlow * (e.chill || 0));
  const target = tA.set((cy * fx - sy * fz) * speed, 0, (-sy * fx - cy * fz) * speed);
  const lane = e.onGround ? world.laneAt(e.pos) : null;   // Gunmetal speed lane: a strong push along the lane
  if (lane) {   // Gunmetal speed lane or Whirligig conveyor (look.lanes.speed, default 0.95 x walk pace)
    const k = T.walkSpeed * (world.look.lanes.speed ?? 0.95);
    target.x += lane.dir[0] * k; target.z += lane.dir[1] * k;
  }
  if (e.onGround) moveTowards(e.vel, target, T.groundAccel * dt);
  else if (m > 0.05) moveTowards(e.vel, target, T.airAccel * dt);
  if (inp.jump && e.onGround) { e.vel.y = T.jumpVel * (G.lowOrbit ? LOW_ORBIT.jump : 1); e.onGround = false; }
  const ride = world.carry(e.pos, R, e.height, G.time, dt, tRide);   // Lumen: stand on an orrery planet and it carries you
  if (ride) { e.pos.add(ride); if (ride.y > 0 && e.vel.y < 0) e.vel.y = 0; }
  moveEntity(e, dt);
  padStep(e);
}
// Lifts throw you straight up; jump pads throw you up, then onto the catwalk beside them.
// Step off and back on to ride one again, so nobody bounces forever. Part of moveStep, so clients predict it.
function padStep(e) {
  if (!e.alive) return;
  if (e.onGround) {
    const pad = world.padAt(e.pos);
    if (pad && pad !== e.lastPad) {
      // pad.rise (Gunmetal): the platform is that far up, so throw 1.2 m higher than it
      const v = pad.rise ? Math.sqrt(2 * T.gravity * (pad.rise + 1.2)) : pad.kind === 'Lift' ? 12.2 : 11.2;
      e.vel.set(0, v * Math.sqrt(orbit()), 0); e.onGround = false; // same height in Low Orbit
      e.padPush = pad.push ? { push: pad.push, y: pad.pos.y + (pad.rise ?? 3.0) } : null;
      if (e === G.player && !G.replaying) sfx.play('land', 0.5);
    } else e.padPush = null;
    e.lastPad = pad;
  } else if (e.padPush && e.pos.y > e.padPush.y) { // clear of the catwalk edge: now drift over it
    e.vel.x = e.padPush.push[0] * 3.6 * Math.sqrt(orbit()); e.vel.z = e.padPush.push[1] * 3.6 * Math.sqrt(orbit()); e.padPush = null;
  }
}

// ---------------------------------------------------------------- bots
// The bot brain lives in bots.js.
initBots({ G, settings, world: () => world, foes, blankInput, scene });
initConfetti(scene);
initModes({ G, scene, world: () => world, foes, dropPos, teamColors: TEAM_COLORS, announce: (text) => { emit({ e: 'ann', t: text }); if (!G.cosmetic) centerMsg(text); } });

// ---------------------------------------------------------------- input
const keys = {}, pressed = new Set();
let mouseDX = 0, mouseDY = 0, mouseL = false;
const padPrev = [];
addEventListener('keydown', (e) => {
  if (!keys[e.code]) pressed.add(e.code);
  keys[e.code] = true;
  // Crouch is C or Shift, not Ctrl: browsers never let a page block Ctrl+W, so crouch-walking
  // with Ctrl closed the tab. Other Ctrl/Cmd shortcuts (save, bookmark, find...) are swallowed in play.
  if (G.state === 'playing' && (['Tab', 'Space'].includes(e.code) || e.ctrlKey || e.metaKey)) e.preventDefault();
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

function lockPointer() {
  try { const p = renderer.domElement.requestPointerLock(); if (p && p.catch) p.catch(() => {}); } catch {}
  // In fullscreen, Chrome and Edge let a game capture keys like Ctrl+W (Esc still exits).
  if (document.fullscreenElement && navigator.keyboard?.lock) navigator.keyboard.lock().catch(() => {});
}
// Last line of defence: closing or reloading the tab mid-match asks first.
addEventListener('beforeunload', (e) => { if (!DEMO && (G.state === 'playing' || G.state === 'paused')) { e.preventDefault(); e.returnValue = ''; } });
document.addEventListener('pointerlockchange', () => {
  if (!document.pointerLockElement && G.state === 'playing' && !G.usingPad) pause();
});

function readPlayerInput(dt) {
  const p = G.player, inp = p.input;
  Object.assign(inp, blankInput());
  inp.fx = (keys.KeyD ? 1 : 0) - (keys.KeyA ? 1 : 0);
  inp.fz = (keys.KeyW ? 1 : 0) - (keys.KeyS ? 1 : 0);
  inp.jump = !!keys.Space;
  inp.crouch = !!(keys.KeyC || keys.ShiftLeft);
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
  if (zoomToggle && p.alive && p.weapon?.def.zoom && !carrying(p)) G.zoomed = !G.zoomed;
  if (carrying(p)) G.zoomed = false; // no scope while holding the Live Wire
  inp.zoom = G.zoomed; inp.pad = G.usingPad;
  $('scoreboard').style.display = scoreboard ? 'block' : 'none';
  if (scoreboard) renderScoreboard();
  pressed.clear();
}
function nearSwapPickup() { return !!G.swapPrompt; }
function aimOverEnemy() {
  const p = G.player; if (!p.alive) return false;
  if (p.weapon?.def.melee) return p.weapon.mag > 0 && !!bladeTarget(p, p.weapon.def);
  if (p.weapon?.def.projectile === 'swarm') return p.lockT >= p.weapon.def.lockTime && !!p.lockTarget;
  const eye = p.eyePos(tA), aim = p.aimDir(tB);
  for (const o of G.entities) {
    if (!foes(p, o) || !o.alive) continue;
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
// Live Wire hit: a fistful of bolts from the core into the victim, a shower of sparks and a crackle.
function zapFx(a, b, mine, victim) {
  for (let i = 0; i < 4; i++) lightning(a, b, i % 2 ? 0xffffff : MODES.wire.color);
  burst(b.x, b.y, b.z, MODES.wire.color, 22, 6);
  sfx.play('arc', mine || victim ? 1 : volAt(b), { spin: 1 }); sfx.play('arcEnd', mine || victim ? 0.8 : volAt(b) * 0.7);
  boomLight.position.copy(b); boomLight.color.setHex(MODES.wire.color); boomLight.intensity = 25;
  if (victim) { flash('vignette', 0.9); G.shake = Math.max(G.shake, 0.12); }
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
    else if (f.kind === 'puff') { f.obj.scale.setScalar(0.35 + (1 - k) * 1.4); f.obj.material.opacity = k * 0.45; f.obj.position.y += dt * 0.4; }
    else if (f.kind === 'orbball') { f.obj.scale.setScalar(0.5 + (1 - k) * 3.2); f.obj.material.opacity = k * 0.9; }
    else if (f.kind === 'swoosh') { // waits out the wind-up, then sweeps, grows and fades
      if (f.delay > 0) { f.delay -= dt; f.life += dt; f.mesh.material.opacity = 0; }
      else { f.mesh.material.opacity = Math.min(1, k * 1.6); f.mesh.rotation.z += f.spin * dt; f.obj.scale.setScalar(1 + (1 - k) * (f.grow || 0.15)); }
    }
    else if (f.kind === 'ball') { f.obj.scale.setScalar(0.5 + (1 - k) * T.grenadeRadius * 0.7); f.obj.material.opacity = k * 0.9; }
    if (f.life <= 0 && f.kind === 'swoosh') { scene.remove(f.obj); f.mesh.geometry.dispose(); f.mesh.material.dispose(); G.fx.splice(i, 1); continue; }
    if (f.life <= 0) { scene.remove(f.obj); if (f.kind !== 'spark') { if (!f.obj.isSprite && !f.keepGeo) f.obj.geometry.dispose(); f.obj.material.dispose(); } G.fx.splice(i, 1); }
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
  const you = (n) => (n === G.player?.name ? `<b class="you">${esc(n)}</b>` : `<b>${esc(n)}</b>`);
  el.innerHTML = killer ? `${you(killer)} <span class="w">[${esc(weapon)}${head ? ' • head' : ''}]</span> ${you(victim)}` : `${you(victim)} <span class="w">[self-destructed]</span>`;
  $('killfeed').prepend(el);
  setTimeout(() => el.remove(), 5000);
  while ($('killfeed').children.length > 6) $('killfeed').lastChild.remove();
}
// Objective waypoint (projected onto the screen, pinned to the edge when off-screen) and status line.
const _mk = new V3();
function drawObjectiveHud() {
  const el = $('obj-marker'), st = $('obj-status');
  const mk = G.focus && objectiveMarker(G.focus);
  st.textContent = objectiveStatus(G.focus);
  if (!mk) { el.style.display = 'none'; return; }
  _mk.set(mk.pos.x, mk.pos.y + mk.up, mk.pos.z);
  const dist = Math.round(_mk.distanceTo(camera.position));
  _mk.project(camera);
  const behind = _mk.z > 1;
  let x = _mk.x, y = _mk.y;
  if (behind) { x = -x; y = -y; }
  const edge = behind || Math.abs(x) > 0.92 || Math.abs(y) > 0.85;
  if (edge) { const k = Math.max(Math.abs(x) / 0.92, Math.abs(y) / 0.85, 1e-6); x /= k; y /= k; if (behind) y = Math.min(y, -0.6); }
  el.style.display = 'block';
  el.style.left = `${(x * 0.5 + 0.5) * innerWidth}px`; el.style.top = `${(-y * 0.5 + 0.5) * innerHeight}px`;
  const col = `#${mk.color.toString(16).padStart(6, '0')}`;
  el.style.color = col; el.style.borderColor = col;
  el.innerHTML = `${mk.label ? `<b>${mk.label}</b>` : ''}<span>${dist} m</span>${mk.sub ? `<i>${mk.sub}</i>` : ''}`;
}
function renderScoreboard() {
  const obj = G.game !== 'slayer';
  const rows = [...G.entities].sort((a, b) => pointsOf(b) - pointsOf(a) || b.kills - a.kills || a.deaths - b.deaths);
  const tr = (e) => `<tr class="${e === G.player ? 'you' : ''}"><td><span class="swatch" style="background:#${e.color.toString(16).padStart(6, '0')}"></span>${esc(e.name)}</td>${obj ? `<td>${Math.floor(e.score)}</td>` : ''}<td>${e.kills}</td><td>${e.deaths}</td></tr>`;
  const head = `<tr><th>Player</th>${obj ? '<th>Points</th>' : ''}<th>Kills</th><th>Deaths</th></tr>`;
  const teamLim = obj ? objLimit(true) : TEAM_LIMIT, ffaLim = obj ? objLimit(false) : T.scoreLimit;
  if (G.mode === 'team') {
    $('scoreboard').innerHTML = `<h2>${curModeName()} · first to ${teamLim}</h2>` + [0, 1].map((t) =>
      `<h3 style="color:#${TEAM_COLORS[t].toString(16)}">${TEAM_NAMES[t]} · ${Math.floor(G.teamScore[t])}</h3><table>${head}${rows.filter((e) => e.team === t).map(tr).join('')}</table>`).join('');
  } else $('scoreboard').innerHTML = `<h2>${curModeName()} · first to ${ffaLim}</h2><table>${head}${rows.map(tr).join('')}</table>`;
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
    if (!foes(f, e) || !e.alive) continue;
    const moving = Math.hypot(e.vel.x, e.vel.z) > 2.5 && !e.crouch;
    if (!moving && G.time - e.lastFired > 0.6) continue;
    const dx = e.pos.x - f.pos.x, dz = e.pos.z - f.pos.z;
    if (dx * dx + dz * dz > range * range) continue;
    const lr = dx * cyw - dz * sy, lf = -dx * sy - dz * cyw;
    c.fillStyle = '#ff4f6a'; c.shadowColor = '#ff4f6a'; c.shadowBlur = 8;
    c.beginPath(); c.arc(cx + lr * sc, cy - lf * sc, Math.abs(e.pos.y - f.pos.y) > 2 ? 3.5 : 5, 0, Math.PI * 2); c.fill();
    c.shadowBlur = 0;
  }
  const mk = objectiveMarker(f); // the objective always shows, pinned to the rim when it's out of range
  if (mk) {
    const dx = mk.pos.x - f.pos.x, dz = mk.pos.z - f.pos.z;
    let lr = (dx * cyw - dz * sy) * sc, lf = (-dx * sy - dz * cyw) * sc;
    const d = Math.hypot(lr, lf), rim = S / 2 - 10; if (d > rim) { lr *= rim / d; lf *= rim / d; }
    const col = `#${mk.color.toString(16).padStart(6, '0')}`;
    c.fillStyle = col; c.shadowColor = col; c.shadowBlur = 10;
    c.beginPath(); c.moveTo(cx + lr, cy - lf - 7); c.lineTo(cx + lr + 6, cy - lf); c.lineTo(cx + lr, cy - lf + 7); c.lineTo(cx + lr - 6, cy - lf); c.fill();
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
  if (w && carrying(p)) { // guns are holstered while you hold the core
    $('w-name').textContent = 'Live Wire'; $('w-mag').textContent = ''; $('w-res').textContent = ''; $('w-alt').textContent = 'Fire: swing';
  } else if (w) {
    $('w-name').textContent = w.def.name;
    $('w-mag').textContent = p.reloading ? '--' : w.mag;
    $('w-res').textContent = ` / ${w.reserve}`;
    const alt = p.weapons[1 - p.cur];
    $('w-alt').textContent = alt ? `${G.usingPad ? 'Y' : 'Q'}: ${alt.def.name} (${alt.mag + alt.reserve})` : '';
  }
  $('nades').textContent = '◆'.repeat(p.grenades) + '◇'.repeat(Math.max(0, T.grenadeMax - p.grenades));
  const sorted = [...G.entities].sort((a, b) => pointsOf(b) - pointsOf(a));
  const leader = sorted[0];
  const left = Math.max(0, T.timeLimit - G.matchTime);
  const clock = `<div class="time">${Math.floor(left / 60)}:${String(Math.floor(left % 60)).padStart(2, '0')}</div>`;
  if (G.mode === 'team') {
    const mine = p.team, ts = G.teamScore;
    $('score').innerHTML = `<div><b style="color:#${TEAM_COLORS[mine].toString(16)}">${Math.floor(ts[mine])}</b> ${TEAM_NAMES[mine]} (you)</div><div class="lead">${TEAM_NAMES[1 - mine]} ${Math.floor(ts[1 - mine])}</div>${clock}`;
  } else $('score').innerHTML = `<div><b>${pointsOf(p)}</b> you</div><div class="lead">${leader === p ? 'You lead' : `${esc(leader.name)} ${pointsOf(leader)}`}</div>${clock}`;
  drawObjectiveHud();
  $('net-info').textContent = isHost() ? `Hosting party ${G.net.code} · ${G.net.net.links.size + 1} players` : isClient() ? `Party ${G.net.code} · ${G.net.net.ping} ms` : '';
  $('crosshair').classList.toggle('on-target', aimOverEnemy());
  $('crosshair').className = `${$('crosshair').classList.contains('on-target') ? 'on-target ' : ''}w-${w?.def.id || ''}`;
  { // Swarm Pod lock: the ring closes in on the crosshair while it locks, then goes red (on-target)
    const sw = w?.def.projectile === 'swarm', k = sw && G.player.lockTarget ? clamp(G.player.lockT / w.def.lockTime, 0, 1) : 0;
    $('crosshair').classList.toggle('locking', k > 0 && k < 1);
    $('crosshair').querySelector('.ring').style.transform = k > 0 && k < 1 ? `scale(${2.2 - 1.2 * k})` : '';
    $('frost').style.opacity = Math.min(0.85, (G.player.chill || 0) * 0.9); // Chill Ray: frost creeps in from the edges
  }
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
  const vmId = carrying(p) ? 'core' : w.def.id; // the Live Wire carrier holds the core instead of a gun
  if (vmGunId !== vmId && vmId === 'core') {
    if (vmGun) vmRoot.remove(vmGun);
    vmGun = coreModel(0.17, false); vmGun.position.set(0.0, 0.07, -0.2); vmGun.userData.halo.material.opacity = 0.05; vmRoot.add(vmGun); vmGunId = 'core';
  } else if (vmGunId !== vmId) {
    if (vmGun) vmRoot.remove(vmGun);
    vmGun = gunModelMk2(w.def.id); vmGun.traverse((o) => (o.castShadow = false)); if (w.def.id === 'orb') { vmGun.scale.setScalar(0.62); vmGun.position.set(0.06, -0.06, 0.04); }
    if (w.def.id === 'swarm') { vmGun.scale.setScalar(0.55); vmGun.position.set(0.0, 0.02, 0.04); }
    if (w.def.id === 'saucer') { vmGun.scale.setScalar(0.7); vmGun.position.set(0.05, -0.07, 0.0); }
    if (w.def.id === 'blade') { vmGun.rotation.set(0.5, 0.15, -0.5); vmGun.position.set(0.05, -0.08, 0.1); }
    if (w.def.id === 'rocket') { vmGun.scale.setScalar(0.5); vmGun.position.set(0.1, 0.0, 0.14); vmGun.rotation.set(0.05, 0.1, 0); } vmRoot.add(vmGun); vmGunId = w.def.id;
  }
  const rec = w.def.feel.recover;
  G.vmKick *= Math.exp(-rec * 0.8 * dt); G.vmRot *= Math.exp(-rec * 0.8 * dt);
  G.swapAnim = Math.max(0, (G.swapAnim || 0) - dt * 2.5);
  G.pumpT += dt; G.meleeT += dt;
  vmFlash.material.opacity = Math.max(0, vmFlash.material.opacity - dt * 22);
  muzzleLight.intensity *= Math.exp(-30 * dt);
  // melee keyframes: [time, x, y, z, rotX, rotY, rotZ] offsets
  const M = meleePose(G.meleeT);
  if (vmGunId === 'blade') { const B = updateBladeSwing(dt); for (let j = 0; j < 6; j++) M[j] += B[j]; } else vmTrail.visible = false;
  if (vmGunId === 'core') { // the core crackles in your hand and flares through a swing
    animateCore(vmGun, dt, G.time, G.meleeT < 0.35 ? 1 - G.meleeT / 0.35 * 0.7 : 0.3);
    M[2] -= Math.sin(Math.PI * clamp(G.meleeT / 0.3, 0, 1)) * 0.12; // shove it forward into them
  }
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
  updateGloves(M);
}
// Big Hands in first person: a giant glove on the grip and one under the barrel. On a melee the off hand throws a punch.
let vmGloves = null;
const GLOVE_AT = { // [right x, y, z, left x, y, z] in gun space; the default fits the rifles
  _: [0.1, -0.09, 0.06, -0.12, -0.08, -0.24],
  pistol: [0.1, -0.1, 0.08, -0.1, -0.12, 0.02], blade: [0.1, -0.09, 0.04, null], core: [0.1, -0.1, 0.06, null],
};
function updateGloves(M) {
  if (!FUN.bighands) { if (vmGloves) vmGloves.forEach((g) => (g.visible = false)); return; }
  if (!vmGloves || vmGloves.color !== G.player.color) { // in your own colours
    if (vmGloves) vmGloves.forEach((g) => vmRoot.remove(g));
    vmGloves = ['R', 'L'].map((side) => { const g = new THREE.Group(); g.add(gloveModel(side, G.player.color)); vmRoot.add(g); return g; });
    vmGloves.color = G.player.color;
  }
  const at = GLOVE_AT[vmGunId] || GLOVE_AT._, k = FUNHOUSE.bighands.scale * 0.6;
  const punch = Math.sin(Math.PI * clamp(G.meleeT / 0.3, 0, 1));
  const [R, L] = vmGloves;
  R.visible = true; R.scale.setScalar(k); R.position.set(at[0], at[1], at[2]); R.rotation.set(-1.1, 0.4, 0.5);
  L.visible = at[3] !== null;
  if (L.visible) { L.scale.setScalar(k); L.position.set(at[3] - punch * 0.08, at[4] + punch * 0.06, at[5] - punch * 0.35); L.rotation.set(-1.4 - punch * 0.3, 0, -0.5 + punch * 0.5); }
}

// Ion Cleaver swing, first person. Slashes alternate forehand and backhand. Every slash cocks the blade
// over the shoulder; a lunge holds it there while you fly in, and contact snaps the swing to mid-sweep and
// freezes it for a beat with the smear lit, so the cut lands on the frame you hit.
const VM_BASE = new V3(0.22, -0.22, -0.48), BLADE_ROOT = new V3(0, 0.01, -0.3), BLADE_TIP = new V3(0, 0.01, -0.8), bladeOut = [];
function bladeSwingStart(hold) {
  G.bladeT = 0; G.bladeSide = -G.bladeSide; G.bladeHold = hold; G.bladeFreeze = 0; G.bladeBoost = 1;
  G.roll -= G.bladeSide * 2 * DEG; G.kickP += 1.2 * DEG; // the shoulder winds up
}
function bladeContact() {
  G.bladeHold = 0; G.bladeFreeze = 0.11; G.bladeBoost = 1.8;
  if (G.bladeT < BLADE_HIT) G.bladeT = BLADE_HIT;
  G.kickY += G.bladeSide * 2.5 * DEG; G.roll += G.bladeSide * 6 * DEG;
}
function updateBladeSwing(dt) {
  let bdt = dt;
  if (G.bladeFreeze > 0) { G.bladeFreeze -= dt; bdt = 0; }
  const prev = G.bladeT;
  if (G.bladeHold > 0) { G.bladeHold -= dt; G.bladeT = Math.min(G.bladeT + bdt, BLADE_COCK); } else G.bladeT += bdt;
  if (prev < BLADE_COCK && G.bladeT >= BLADE_COCK && prev > 0) { // the strike: body and camera turn into the cut
    G.kickY += G.bladeSide * 1.5 * DEG; G.roll += G.bladeSide * 4 * DEG; G.kickP -= 1.5 * DEG; G.fovPunch += 3;
    sfx.play('bladeStrike', 0.9);
  }
  if (G.bladeBoost > 1 && G.bladeFreeze <= 0) G.bladeBoost = Math.max(1, G.bladeBoost - dt * 4);
  if (G.bladeHold > 0 && G.bladeT >= BLADE_COCK) { // cocked through a lunge: tremble with charge
    bladeOut.length = 6; bladePose(G.bladeT, G.bladeSide, bladeOut);
    bladeOut[0] += rand(-0.004, 0.004); bladeOut[1] += rand(-0.004, 0.004);
  } else bladePose(G.bladeT, G.bladeSide, bladeOut);
  vmGun.updateMatrix();
  updateTrail(vmTrail, G.bladeT, G.bladeSide, VM_BASE, vmGun.matrix, BLADE_ROOT, BLADE_TIP, G.bladeBoost);
  return bladeOut;
}

// ---------------------------------------------------------------- render
const tPose = [];
function updateMeshes(dt) {
  for (const e of G.entities) {
    const m = e.mesh, u = m.userData;
    if (!e.weapon) continue;
    if (!e.alive) {
      // on a client the kill feed (with the killer and the kind of death) can land a moment after the snapshot that
      // says they died: start over with it if it does
      const kk = e.killKick;
      if (e.rag && e.rag.kk !== kk && kk && kk.time >= e.deathTime - 0.1 && G.time - e.deathTime < 0.5) { endDeath(e); }
      if (!e.rag) e.rag = beginRagdoll(e);
      else if (e.rag.kind === 'rag') stepRagdoll(e.rag, m, world, T.gravity * orbit(), dt);
      else if (e.rag.kind !== 'confetti') stepDeathFx(e.rag, m, world, T.gravity * orbit(), dt);
      if (e.rag.head && stepHead(e.rag.head, world, T.gravity * orbit(), dt)) sfx.play('boing', e === G.focus ? 0.7 : volAt(e.rag.head.obj.position) * 0.8);
      const show = G.time - e.deathTime < T.respawnTime - 0.3;
      m.visible = show && e.rag.kind !== 'explode' && e.rag.kind !== 'confetti';
      if (e.rag.kind === 'explode') for (const p of e.rag.pieces) p.obj.visible = show;
      continue;
    }
    if (e.rag) endDeath(e);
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
    const holdId = carrying(e) ? 'core' : e.weapon?.def.id;
    if (e.heldGunId !== holdId) {
      if (e.heldGun) u.gunHold.remove(e.heldGun);
      e.heldGun = holdId === 'core' ? coreModel(0.55, true) : gunModelMk2(holdId); u.gunHold.add(e.heldGun); e.heldGunId = holdId;
    }
    if (holdId === 'core') animateCore(e.heldGun, dt, G.time, G.time - (e.swingAt || -9) < 0.35 ? 1 : 0.3);
    // Ion Cleaver in third person: the upper body winds up and whips through the cut
    const sw = holdId === 'blade' ? G.time - (e.swingAt || -9) : 9;
    if (sw < BLADE_END) { bladePose(sw, e.swingSide || 1, tPose); u.torso.rotation.y = tPose[4] * 0.55; u.torso.rotation.z = tPose[5] * 0.12; u.gunHold.rotation.x = tPose[3] * 0.8; }
    else if (u.torso.rotation.y !== 0) { u.torso.rotation.y = 0; u.torso.rotation.z = 0; u.gunHold.rotation.x = 0; }
    poseFun(e, u, dt); // Funhouse: head and glove sizes, the bobblehead spring
  }
}

// The body goes limp where it died, carrying its momentum, thrown by any blast from the last moment and
// knocked away from the killer. Cosmetic only: each screen runs its own.
// Power weapons sometimes blow the body apart instead, and the Ion Cleaver melts it (DEATH_FX in config.js).
function beginRagdoll(e) {
  const m = e.mesh;
  m.position.copy(e.pos); m.rotation.set(0, e.yaw, 0); m.scale.set(1, 1, 1);
  G.blasts = G.blasts.filter((b) => G.time - b.time < 0.6);
  const blasts = G.blasts.slice(), pushes = blasts.slice();
  const kk = e.killKick, fresh = kk && G.time - kk.time < 0.6 ? kk : null;
  let kick = null;
  if (fresh && kk.from) {
    const dir = new V3().subVectors(e.pos, kk.from).setY(0);
    if (dir.lengthSq() > 1e-4) { kick = { dir: dir.normalize().setY(0.25), strength: kk.strength }; pushes.push(kick); }
  }
  const vel = e.vel.clone();
  if (vel.lengthSq() > 900) vel.setLength(30);
  let rd;
  if (FUN.confetti) rd = confettiDeath(e, m, vel, kick); // Funhouse: confetti beats the ragdoll and the special deaths
  else if (fresh?.fx === 'x') rd = gibDeath(e, m, vel, kick, blasts);
  else if (fresh?.fx === 'm') rd = meltDeath(e, m);
  else { rd = startRagdoll(m, vel, pushes); rd.kind = 'rag'; }
  // Bobblehead and Big Head: the head springs off and stays on the map all match. An explosion already throws the
  // head as one of its pieces, so that piece becomes the kept head (with an extra hop).
  if (FUN.bobble || FUN.bighead) {
    if (rd.kind === 'explode') rd.head = adoptHead(rd.pieces.splice(1, 1)[0], scene);
    else rd.head = popHead(m, scene, vel, kick?.dir);
    sfx.play('boing', e === G.focus ? 1 : volAt(e.pos));
  }
  rd.kk = kk;
  return rd;
}
function endDeath(e) {
  if (e.rag.kind !== 'rag' && e.rag.kind !== 'confetti') endDeathFx(e.rag, e.mesh);
  if (e.rag.head) keepHead(e.rag.head); // it stays where it landed, for the rest of the match
  restorePose(e.mesh); resetFun(e, e.mesh.userData);
  e.rag = null;
}
const headBoing = (pos) => sfx.play('boing', volAt(pos) * 0.8);
// Confetti Kills: the suit pops like a pinata. The body is hidden until the respawn; the death cam watches the spot.
function confettiDeath(e, m, vel, kick) {
  const c = new V3(e.pos.x, e.pos.y + 0.95, e.pos.z);
  confettiBurst(c, kick?.dir, vel);
  sfx.play('partyHorn', e === G.focus ? 1 : volAt(e.pos));
  boomLight.position.copy(c); boomLight.color.setHex(0xffe14a); boomLight.intensity = Math.max(boomLight.intensity, 14);
  burst(c.x, c.y, c.z, 0xffffff, 10, 4);
  m.visible = false;
  return { kind: 'confetti', center: c };
}
const dripMat = new THREE.MeshBasicMaterial({ color: 0xff7a20, transparent: true, blending: THREE.AdditiveBlending, depthWrite: false });
const smokeMat = new THREE.MeshBasicMaterial({ color: 0x2a2624, transparent: true, opacity: 0.45, depthWrite: false });
const smokeGeo = new THREE.SphereGeometry(0.12, 6, 4);
const DEATH_HOOKS = {
  // a smoky, sparking trail behind each flying piece
  trail(pos, t) {
    if (Math.random() < 0.5) {
      const s = new THREE.Mesh(smokeGeo, smokeMat.clone()); s.position.copy(pos); scene.add(s);
      G.fx.push({ obj: s, life: 0.7, max: 0.7, kind: 'puff', keepGeo: true });
    }
    if (t < 0.4 && Math.random() < 0.5) {
      const s = new THREE.Mesh(sparkGeo, dripMat); s.position.copy(pos); scene.add(s);
      G.fx.push({ obj: s, life: 0.3, max: 0.3, kind: 'spark', vel: new V3(rand(-1, 1), rand(0, 1), rand(-1, 1)) });
    }
  },
  // molten drops sliding off a melting body
  drip(pos) {
    const s = new THREE.Mesh(sparkGeo, dripMat); s.position.copy(pos); scene.add(s);
    G.fx.push({ obj: s, life: 0.45, max: 0.45, kind: 'spark', vel: new V3(rand(-0.4, 0.4), rand(-0.5, 0.3), rand(-0.4, 0.4)) });
  },
};
function gibDeath(e, m, vel, kick, blasts) {
  const c = tA.copy(e.pos).setY(e.pos.y + 1);
  const near = volAt(e.pos);
  sfx.play('gib', e === G.focus ? 1 : near);
  boomLight.position.copy(c); boomLight.color.setHex(0xffa040); boomLight.intensity = Math.max(boomLight.intensity, 30);
  burst(c.x, c.y, c.z, 0xffa040, 18, 7);
  burst(c.x, c.y, c.z, 0x8ff8ff, 10, 5); // the shield cell pops with it
  return startExplode(m, scene, vel, kick, blasts, DEATH_HOOKS);
}
function meltDeath(e, m) {
  sfx.play('melt', e === G.focus ? 1 : volAt(e.pos));
  return startMelt(m, scene, world, DEATH_HOOKS);
}

function updateCamera(dt) {
  const f = G.focus;
  G.shake = Math.max(0, G.shake - dt * 0.8);
  G.kickP *= Math.exp(-G.kickRecover * dt); G.kickY *= Math.exp(-G.kickRecover * dt);
  G.roll *= Math.exp(-9 * dt); G.fovPunch *= Math.exp(-9 * dt);
  const sh = G.shake;
  if (f.alive) {
    camera.position.set(f.pos.x, f.eyeY() + f.viewOffset, f.pos.z);
    if (isClient() && f === G.player) camera.position.add(G.smooth);
    const isP = f === G.player;
    camera.rotation.set(f.pitch + (isP ? G.kickP : 0) + rand(-sh, sh) * 0.3, f.yaw + (isP ? G.kickY : 0) + rand(-sh, sh) * 0.3, isP ? G.roll : 0);
    const zoom = f === G.player && G.zoomed ? f.weapon.def.zoom : 1;
    const fov = settings.fov / zoom + (f === G.player ? G.fovPunch : 0);
    if (Math.abs(camera.fov - fov) > 0.01) { camera.fov = fov; camera.updateProjectionMatrix(); }
  } else {
    const k = clamp((G.time - f.deathTime) / 1.2, 0, 1);
    const c = f.rag ? f.rag.center : tA.copy(f.pos).setY(f.pos.y + 0.5); // follow the body as it falls
    camera.position.set(c.x + Math.sin(G.time * 0.3) * 4 * k, c.y + 1.1 + k * 3.5, c.z + Math.cos(G.time * 0.3) * 4 * k);
    camera.lookAt(c.x, c.y, c.z);
    if (camera.fov !== settings.fov) { camera.fov = settings.fov; camera.updateProjectionMatrix(); }
  }
  sfx.setMuffled(!!(world.underwater && f.alive && world.inWater(f.pos)));
}

// ---------------------------------------------------------------- match flow
function clearMatch() {
  for (const e of G.entities) { if (e.rag) endDeath(e); scene.remove(e.mesh); }
  for (const p of G.pickups) { scene.remove(p.mesh); if (p.ring) scene.remove(p.ring); }
  for (const g of G.grenades) scene.remove(g.mesh);
  for (const o of G.orbs) scene.remove(o.mesh);
  for (const k of G.rockets) scene.remove(k.mesh);
  for (const k of G.discs) scene.remove(k.mesh);
  for (const m of netMeshes.values()) scene.remove(m.mesh);
  netMeshes.clear();
  G.entities = []; G.pickups = []; G.grenades = []; G.orbs = []; G.rockets = []; G.discs = []; G.events = []; G.hist = [];
  G.time = 0; G.matchTime = 0; G.zoomed = false; G.teamScore = [0, 0]; G.hitStop = 0; G.bladeT = 9; G.bladeHold = 0; G.bladeFreeze = 0;
  G.player = null; G.focus = null; showSwapPrompt(null);
  clearObjective(); clearConfetti(); clearHeads();
}
function makeEntity(spec) {
  const e = new Entity(spec.n, spec.c, !!spec.b, spec.h || 'slot');
  e.id = spec.id; e.team = spec.tm || 0;
  return e;
}
function beginPlay() {
  $('killfeed').innerHTML = '';
  G.state = 'playing';
  for (const id of ['menu', 'results', 'lobby']) $(id).classList.add('hidden');
  $('hud').classList.remove('hidden');
  warmGpu(); // the players and their guns are in the scene now
}

function startMatch() { // solo against bots
  loadMap(settings.map);
  clearMatch(); // URL rules (?mode=team&game=hill&weapons=grabbag&gravity=low&fun=bighead) win over the menu, for QA and testing
  applyRules({ mode: params.get('mode') || settings.mode, game: GAME_RULE || settings.game, weapons: WEAPONS_RULE || settings.weapons, gravity: GRAVITY_RULE || settings.gravity, fun: FUN_RULE ?? settings.fun });
  const team = G.mode === 'team';
  const player = new Entity('You', team ? TEAM_COLORS[0] : PLAYER_COLOR, DEMO);
  G.player = player; G.focus = player;
  G.entities.push(player);
  const n = clamp(settings.bots | 0, 1, 7);
  const helms = Object.keys(HELMETS).filter((h) => h !== 'slot');
  for (let i = 0; i < n; i++) {
    const tm = team ? (i + 1) % 2 : 0;
    const b = new Entity(BOT_NAMES[i], team ? TEAM_COLORS[tm] : BOT_COLORS[i], true, helms[i % helms.length]); b.id = 100 + i; b.team = tm; G.entities.push(b);
  }
  spawnMapPickups();
  for (const e of G.entities) spawnEntity(e);
  setupObjective(G.game);
  beginPlay();
}

function pause() {
  if (G.state !== 'playing') return;
  G.state = 'paused';
  $('menu').classList.remove('hidden'); $('play').textContent = 'Resume';
  $('restart').style.display = G.net ? 'none' : 'inline-block';
  refreshMenu();
  if (document.pointerLockElement) document.exitPointerLock();
}
function resume() {
  G.state = 'playing'; $('menu').classList.add('hidden');
  if (!DEMO) lockPointer();
}

function resultRows() {
  return [...G.entities].sort((a, b) => pointsOf(b) - pointsOf(a) || b.kills - a.kills || a.deaths - b.deaths)
    .map((e) => ({ id: e.id, n: e.name, k: e.kills, d: e.deaths, sc: Math.floor(e.score), tm: e.team, c: e.color }));
}
function endMatch() {
  if (G.state !== 'playing' && G.state !== 'paused') return;
  G.state = 'over';
  const r = { ...rulesMsg(), ts: G.teamScore.map((x) => Math.floor(x)), rows: resultRows() };
  if (isHost()) G.net.net.broadcast('r', { ty: 'over', ...r });
  showResults(r);
}
function showResults(r) {
  const meId = G.player?.id;
  let title;
  if (r.mode === 'team') title = r.ts[0] === r.ts[1] ? 'Tie game' : `${TEAM_NAMES[r.ts[0] > r.ts[1] ? 0 : 1]} team wins`;
  else title = r.rows[0].id === meId ? 'You win' : `${esc(r.rows[0].n)} wins`;
  const sw = (c) => `<span class="swatch" style="background:#${c.toString(16).padStart(6, '0')}"></span>`;
  const obj = r.gm && r.gm !== 'slayer';
  const score = `<div class="subtitle">${modeName(r.mode, r.gm, r.gb, r.lo, r.fn)}${r.mode === 'team' ? ` · ${TEAM_NAMES[0]} ${r.ts[0]} · ${TEAM_NAMES[1]} ${r.ts[1]}` : ''}</div>`;
  let actions = '<button id="again">Play again</button>';
  if (isHost()) actions = '<button id="again">Back to lobby</button>';
  else if (isClient()) actions = '<div class="subtitle">Waiting for the host to start the next match</div><button id="leave2" class="secondary">Leave party</button>';
  $('results').innerHTML = `<h1>${title}</h1>${score}
    <table><tr><th>#</th><th>Player</th>${obj ? '<th>Points</th>' : ''}<th>Kills</th><th>Deaths</th></tr>${r.rows.map((e, i) => `<tr class="${e.id === meId ? 'you' : ''}"><td>${i + 1}</td><td>${sw(e.c)}${esc(e.n)}</td>${obj ? `<td>${e.sc}</td>` : ''}<td>${e.k}</td><td>${e.d}</td></tr>`).join('')}</table>
    <div>${actions}</div>`;
  $('results').classList.remove('hidden');
  $('hud').classList.add('hidden');
  if ($('again')) $('again').onclick = () => { if (isHost()) hostBackToLobby(); else { startMatch(); if (!DEMO) lockPointer(); } };
  if ($('leave2')) $('leave2').onclick = () => leaveParty();
  if (document.pointerLockElement) document.exitPointerLock();
}
const esc = (t) => String(t).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);

// ---------------------------------------------------------------- multiplayer: lobby
// The host keeps the party list (L). Everyone sees the same lobby; only the host can change it.
const L = { code: '', players: [] }; // players: { id, name, team, ping }
const netMeshes = new Map();         // client: grenade and orb meshes by host id
const humanName = () => (settings.name || '').replace(/[^\w .\-']/g, '').trim().slice(0, 16) || 'Player';
function urlWith(code) { // keep testing switches like ?peerhost= and ?lag= in links
  const q = new URLSearchParams(location.search);
  if (code) q.set('party', code); else q.delete('party');
  const t = q.toString(); return `${location.pathname}${t ? `?${t}` : ''}`;
}
const inviteLink = (code) => {
  const q = new URLSearchParams({ party: code }); const ph = params.get('peerhost'); if (ph) q.set('peerhost', ph);
  return `${location.origin}${location.pathname}?${q}`;
};

function showLobby() {
  G.state = 'lobby';
  for (const id of ['menu', 'results', 'hud']) $(id).classList.add('hidden');
  $('lobby').classList.remove('hidden');
  if (document.pointerLockElement) document.exitPointerLock();
  renderLobby();
}
function renderLobby() {
  const host = isHost(), team = (host ? settings.mode : L.mode) === 'team';
  $('lb-code').textContent = L.code;
  $('lb-link').value = inviteLink(L.code);
  $('lb-host').style.display = host ? 'grid' : 'none';
  $('lb-start').style.display = host ? 'inline-block' : 'none';
  const fill = host ? settings.fill : L.fill;
  const bots = fill ? Math.max(0, 8 - L.players.length) : 0;
  $('lb-status').textContent = host
    ? (L.players.length > 1 ? `${L.players.length} players. Start when everyone is in.` : 'Send the link to friends. They join from their browser, nothing to install.')
    : 'Waiting for the host to start the match.';
  const row = (p) => `<div class="lb-row${p.id === myId() ? ' you' : ''}${host && team ? ' clickable' : ''}" data-id="${p.id}">
      ${team ? `<span class="swatch" style="background:#${TEAM_COLORS[p.team].toString(16)}"></span>` : ''}${esc(p.name)}${p.id === 0 ? ' <i>host</i>' : ''}
      <span class="ping">${p.id === 0 ? '' : p.ping ? `${p.ping} ms` : ''}</span></div>`;
  const mapName = LEVELS[host ? settings.map : L.map]?.title || 'Relay';
  $('lb-players').innerHTML = `<h3>${(() => { const r = host ? settings : L; return modeName(r.mode, r.game, r.weapons === 'grabbag', r.gravity === 'low', r.fun); })()} · ${mapName} · ${L.players.length} of 8</h3>${L.players.map(row).join('')}`
    + (bots ? `<div class="lb-row bots">+ ${bots} bot${bots > 1 ? 's' : ''} to fill</div>` : '')
    + (host && team ? '<div class="lb-hint">Click a player to switch teams</div>' : '');
  if (host && team) for (const el of $('lb-players').querySelectorAll('.lb-row[data-id]')) {
    el.onclick = () => { const p = L.players.find((x) => x.id === +el.dataset.id); if (p) { p.team = 1 - p.team; broadcastLobby(); renderLobby(); } };
  }
}
const myId = () => (isHost() ? 0 : G.net?.myId);
function broadcastLobby() {
  if (!isHost()) return;
  G.net.net.broadcast('r', { ty: 'lobby', code: L.code, mode: settings.mode, game: settings.game, gravity: settings.gravity, weapons: settings.weapons, fun: settings.fun, fill: settings.fill, map: LEVELS[settings.map] ? settings.map : 'relay', players: L.players });
}
function smallerTeam(list) { const n = [0, 0]; for (const p of list) n[p.team]++; return n[0] <= n[1] ? 0 : 1; }
function uniqueName(name) {
  let n = name, i = 2;
  while (L.players.some((p) => p.name === n) || BOT_NAMES.includes(n)) n = `${name} ${i++}`;
  return n;
}

function hostParty() {
  sfx.init();
  if (G.net) leaveParty();
  const code = makeCode();
  L.code = code; L.players = [{ id: 0, name: humanName(), team: 0, ping: 0 }];
  const net = new HostNet(code, {
    onReady: () => { $('lb-status').textContent = 'Party is open. Send the link to friends.'; },
    onError: (err) => {
      if (err === 'taken') { leaveParty(); hostParty(); return; } // code collision: try another
      if (!net.ready) leaveParty(`Could not open the party (${err}). Check your connection and try again.`);
    },
    onJoin: hostOnJoin, onLeave: hostOnLeave, onMessage: hostOnMessage,
  });
  G.net = { role: 'host', net, code, snapAcc: 0 };
  G.net.lobbyTimer = setInterval(() => {
    for (const p of L.players) if (p.id) p.ping = net.links.get(p.id)?.ping || 0;
    if (G.state === 'lobby') { broadcastLobby(); renderLobby(); }
  }, 2000);
  history.replaceState(null, '', urlWith(code));
  showLobby();
}

function hostOnJoin(link) {
  if (L.players.length >= 8) { link.send('r', { ty: 'full' }); setTimeout(() => G.net?.net.drop(link), 500); return; }
  const p = { id: link.id, name: uniqueName((link.name || 'Player').replace(/[^\w .\-']/g, '').slice(0, 16) || 'Player'), team: smallerTeam(L.players), ping: 0 };
  L.players.push(p);
  broadcastLobby();
  if (G.state === 'lobby') { renderLobby(); return; }
  centerMsg(`${p.name} joined`);
  if (G.state === 'playing' || G.state === 'paused') { // drop in mid-match, replacing a bot if the match is full
    if (G.mode !== 'team') p.team = 0;
    if (G.entities.length >= 8) {
      const bot = G.entities.find((e) => e.isBot && e !== G.player && (G.mode !== 'team' || e.team === p.team)) || G.entities.find((e) => e.isBot && e !== G.player);
      if (bot) removeEntity(bot);
    }
    const spec = { id: p.id, n: p.name, tm: p.team, h: helmetFor(G.entities.length), b: 0, c: colorFor(p.team, G.entities.length) };
    const e = makeEntity(spec); e.remote = true; G.entities.push(e); spawnEntity(e);
    link.send('r', { ty: 'start', you: p.id, ...rulesMsg(), map: world.name, roster: roster() });
    G.net.net.broadcast('r', { ty: 'roster', roster: roster() });
  }
}
function hostOnLeave(link) {
  const p = L.players.find((x) => x.id === link.id);
  L.players = L.players.filter((x) => x.id !== link.id);
  const e = G.entities.find((x) => x.id === link.id && x.remote);
  if (e) { removeEntity(e); G.net.net.broadcast('r', { ty: 'roster', roster: roster() }); }
  if (p && G.state !== 'lobby') centerMsg(`${p.name} left`);
  broadcastLobby();
  if (G.state === 'lobby') renderLobby();
}
function removeEntity(e) {
  if (e.rag) endDeath(e);
  scene.remove(e.mesh);
  G.entities = G.entities.filter((x) => x !== e);
  for (const o of G.entities) { if (o.target === e) o.target = null; if (o.lungeTarget === e) o.lungeT = 0; if (o.bladeStrikeTarget === e) o.bladeStrikeAt = 0; if (o.lastAttacker === e) o.lastAttacker = null; }
}
function hostOnMessage(link, msg) {
  if (msg.ty === 'in') {
    const e = G.entities.find((x) => x.id === link.id && x.remote);
    if (e && msg.s > e.ack && e.inQ.length < 120) e.inQ.push(msg);
  }
}
const helmetFor = (i) => { const h = Object.keys(HELMETS); return h[i % h.length]; };
const colorFor = (team, i) => (G.mode === 'team' ? TEAM_COLORS[team] : i === 0 ? PLAYER_COLOR : BOT_COLORS[(i - 1) % BOT_COLORS.length]);
const roster = () => G.entities.map((e) => ({ id: e.id, n: e.name, c: e.color, tm: e.team, h: e.helmet, b: e.isBot ? 1 : 0 }));

function hostStartMatch() {
  loadMap(settings.map);
  clearMatch(); applyRules(settings);
  const humans = L.players.map((p) => ({ ...p, team: G.mode === 'team' ? p.team : 0 }));
  const specs = humans.map((p) => ({ id: p.id, n: p.name, tm: p.team, b: 0 }));
  if (settings.fill) {
    const teams = humans.map((p) => ({ team: p.team }));
    for (let i = 0; specs.length < 8; i++) {
      const tm = G.mode === 'team' ? smallerTeam(teams) : 0; teams.push({ team: tm });
      specs.push({ id: 100 + i, n: BOT_NAMES[i % BOT_NAMES.length], tm, b: 1 });
    }
  }
  specs.forEach((sp, i) => { sp.c = colorFor(sp.tm, i); sp.h = helmetFor(i); });
  for (const sp of specs) {
    const e = makeEntity(sp);
    if (sp.id === 0) { G.player = e; G.focus = e; } else if (!sp.b) e.remote = true;
    G.entities.push(e);
  }
  spawnMapPickups();
  for (const e of G.entities) spawnEntity(e);
  setupObjective(G.game);
  const r = roster();
  for (const link of G.net.net.links.values()) link.send('r', { ty: 'start', you: link.id, ...rulesMsg(), map: world.name, roster: r });
  beginPlay();
  lockPointer();
}
function hostBackToLobby() {
  G.net.net.broadcast('r', { ty: 'toLobby' });
  broadcastLobby();
  showLobby();
}

// ---------------------------------------------------------------- multiplayer: host match
function applyInputMsg(e, m) {
  const b = m.b | 0, inp = e.input;
  inp.fx = clamp(+m.fx || 0, -1, 1); inp.fz = clamp(+m.fz || 0, -1, 1);
  inp.jump = !!(b & 1); inp.fire = !!(b & 2); inp.melee = !!(b & 4); inp.grenade = !!(b & 8); inp.reload = !!(b & 16);
  inp.swap = !!(b & 32); inp.use = !!(b & 64); inp.crouch = !!(b & 128); inp.zoom = !!(b & 256); inp.pad = !!(b & 512);
  e.yaw = wrapAngle(+m.yw || 0); e.pitch = clamp(+m.p || 0, -1.5, 1.5);
}
// A remote player moves once per input they sent, with that input's frame time, exactly like
// their own browser predicted. Their shots are checked against where they saw everyone.
function updateRemote(e, dt) {
  const q = e.inQ;
  if (!e.alive) { if (q.length) { e.ack = Math.max(e.ack, ...q.map((m) => m.s)); q.length = 0; } updateEntity(e, dt); return; }
  q.sort((a, b) => a.s - b.s);
  let budget = 0.25; // seconds of input per host frame, so a flood can't speed anyone up much
  while (q.length && budget > 0) {
    const m = q.shift(); if (m.s <= e.ack) continue;
    const step = clamp(+m.dt || 0, 0, 0.05); budget -= step;
    applyInputMsg(e, m);
    G.rewindTo = clamp(+m.vt || G.time, G.time - MAX_REWIND, G.time);
    updateEntity(e, step);
    G.rewindTo = null; e.ack = m.s;
    if (!e.alive) break;
  }
}
const r2 = (v) => Math.round(v * 100) / 100;
function entState(e) {
  return {
    id: e.id, a: e.alive ? 1 : 0, x: r2(e.pos.x), y: r2(e.pos.y), z: r2(e.pos.z), vx: r2(e.vel.x), vy: r2(e.vel.y), vz: r2(e.vel.z),
    yw: Math.round(e.yaw * 1000) / 1000, p: Math.round(e.pitch * 1000) / 1000,
    f: (e.onGround ? 1 : 0) | (e.crouch ? 2 : 0) | (e.reloading ? 4 : 0) | (e.charging ? 8 : 0),
    sh: Math.round(e.shield), hp: Math.round(e.health), k: e.kills, sc: Math.floor(e.score), d: e.deaths, ra: r2(e.respawnAt), dt: r2(e.deathTime || -99),
    lf: r2(e.lastFired), sf: r2(e.shieldFlash), ch: r2(e.chill || 0), w: e.weapons.map((w) => [w.def.id, w.mag, w.reserve]), cu: e.cur, gr: e.grenades, sp: r2(e.spin),
  };
}
function hostSend(dt) {
  const n = G.net; n.snapAcc += dt;
  if (G.events.length) { n.net.broadcast('r', { ty: 'ev', l: G.events }); G.events = []; }
  if (n.snapAcc < 1 / SNAP_RATE) return;
  n.snapAcc = 0;
  const statics = G.pickups.filter((p) => !p.dropped);
  const base = {
    ty: 'snap', t: Math.round(G.time * 1000) / 1000, mt: Math.round(G.matchTime), ts: G.teamScore.map((x) => Math.floor(x)), oj: objSnap(), ents: G.entities.map(entState),
    gr: G.grenades.map((g) => [g.id, ...v3a(g.pos)]), ob: G.orbs.map((o) => [o.id, ...v3a(o.pos)]), rk: G.rockets.map((k) => [k.id, ...v3a(k.pos), ...v3a(k.vel), k.def.id === 'swarm' ? 1 : 0]), dc: G.discs.map((k) => [k.id, ...v3a(k.pos)]),
    pk: statics.map((p) => (p.available ? 1 : 0)).join(''),
    pw: statics.map((p) => (p.rotation ? p.weapon : '')).join(','),
    dp: G.pickups.filter((p) => p.dropped && p.available).map((p) => [p.id, p.weapon, ...v3a(p.base)]),
  };
  for (const link of n.net.links.values()) {
    const e = G.entities.find((x) => x.id === link.id && x.remote);
    link.send('u', { ...base, ack: e ? e.ack : 0 });
  }
}

// ---------------------------------------------------------------- multiplayer: client
function joinParty(code) {
  code = cleanCode(code);
  if (code.length < 4) { menuMsg('Enter the 4-letter party code from the invite link.'); return; }
  sfx.init();
  if (G.net) leaveParty();
  const net = new ClientNet(code, humanName(), {
    onOpen: () => menuMsg(`Connected to party ${code}. Waiting for the lobby...`),
    onMessage: clientOnMessage,
    onClose: (reason) => leaveParty(reason),
  });
  G.net = { role: 'client', net, code, seq: 0, pending: [], snaps: [], off: null, myId: null, latest: -1 };
  menuMsg(`Joining party ${code}...`);
}
function clientOnMessage(msg) {
  switch (msg.ty) {
    case 'lobby': Object.assign(L, { code: msg.code, mode: msg.mode, game: msg.game, gravity: msg.gravity, weapons: msg.weapons, fun: msg.fun || '', fill: msg.fill, map: msg.map, players: msg.players }); if (G.state === 'menu' || G.state === 'lobby') showLobby(); break;
    case 'full': leaveParty('That party is full (8 players).'); break;
    case 'start': clientStart(msg); break;
    case 'roster': syncRoster(msg.roster); break;
    case 'snap': clientSnap(msg); break;
    case 'ev': for (const ev of msg.l) clientEvent(ev); break;
    case 'over': G.state = 'over'; showResults(msg); break;
    case 'toLobby': showLobby(); break;
  }
}
function clientStart(msg) {
  loadMap(msg.map || 'relay'); // the host's arena, so pickups and spawns line up
  clearMatch(); applyRules({ mode: msg.mode, game: msg.gm, weapons: msg.gb ? 'grabbag' : 'standard', gravity: msg.lo ? 'low' : 'normal', fun: msg.fn });
  const n = G.net; n.myId = msg.you; n.pending = []; n.snaps = []; n.off = null; n.latest = -1;
  syncRoster(msg.roster);
  spawnMapPickups();
  setupObjective(G.game);
  beginPlay();
  centerMsg('Click to play');
}
function syncRoster(list) {
  const ids = new Set(list.map((s) => s.id));
  for (const e of [...G.entities]) if (!ids.has(e.id)) removeEntity(e);
  for (const s of list) {
    if (G.entities.some((e) => e.id === s.id)) continue;
    const e = makeEntity(s); e.alive = false; e.deathTime = -99; e.mesh.visible = false;
    e.weapons = [makeWeapon('carbine'), makeWeapon('pistol')];
    if (s.id === G.net.myId) { G.player = e; G.focus = e; }
    G.entities.push(e);
  }
}
const toWeapons = (w) => w.map(([id, mag, reserve]) => ({ def: WEAPONS[id], mag, reserve }));
function clientSnap(s) {
  const n = G.net;
  if (G.state !== 'playing' && G.state !== 'paused') return;
  const now = performance.now() / 1000, sample = s.t - now;
  if (n.off === null || Math.abs(sample - n.off) > 0.5) n.off = sample; else n.off += (sample - n.off) * 0.05;
  s.map = new Map(s.ents.map((x) => [x.id, x]));
  n.snaps.push(s); n.snaps.sort((a, b) => a.t - b.t);
  while (n.snaps.length > 2 && n.snaps[1].t < s.t - 1) n.snaps.shift();
  if (s.t <= n.latest) return; // arrived out of order: use it for smoothing only
  n.latest = s.t;
  G.matchTime = s.mt; G.teamScore = s.ts;
  for (const e of G.entities) { const st = s.map.get(e.id); if (st) { e.kills = st.k; e.deaths = st.d; e.score = st.sc || 0; e.chill = st.ch || 0; } }
  applyObjSnap(s.oj);
  // pickups
  const statics = G.pickups.filter((p) => !p.dropped);
  const pw = s.pw ? s.pw.split(',') : [];
  statics.forEach((p, i) => { if (pw[i]) setPickupWeapon(p, pw[i]); p.available = s.pk[i] === '1'; p.mesh.visible = p.available; });
  const keep = new Set(s.dp.map((d) => d[0]));
  for (const p of G.pickups.filter((x) => x.dropped && !keep.has(x.hostId))) { scene.remove(p.mesh); G.pickups.splice(G.pickups.indexOf(p), 1); }
  for (const [id, weapon, x, y, z] of s.dp) {
    if (G.pickups.some((p) => p.hostId === id)) continue;
    const p = spawnPickup({ kind: 'weapon', weapon, pos: new V3(x, y, z), respawn: null }); p.hostId = id; p.expireAt = Infinity;
  }
  reconcile(s);
}
// Your own player: jump to where the host says you were, then replay the inputs it hasn't seen yet.
function reconcile(s) {
  const n = G.net, p = G.player, me = s.map.get(n.myId);
  if (!p || !me) return;
  p.shield = me.sh; p.health = me.hp; p.grenades = me.gr; p.respawnAt = me.ra; p.shieldFlash = Math.max(p.shieldFlash, me.sf);
  p.charging = !!(me.f & 8);
  const ids = me.w.map((w) => w[0]).join(), mine = p.weapons.map((w) => w.def.id).join();
  if (ids !== mine || (G.time - p.lastFired > 0.6 && !p.reloading && p.burstLeft === 0 && G.time - (p.swapAt || -9) > 0.6)) { p.weapons = toWeapons(me.w); p.cur = me.cu; }
  if (!me.a) {
    if (p.alive) { p.alive = false; p.deathTime = me.dt; G.zoomed = false; }
    p.pos.set(me.x, me.y, me.z); n.pending = [];
    return;
  }
  const before = p.pos.clone(), wasAlive = p.alive;
  p.alive = true;
  p.pos.set(me.x, me.y, me.z); p.vel.set(me.vx, me.vy, me.vz);
  p.onGround = !!(me.f & 1); p.crouch = !!(me.f & 2); p.height = p.crouch ? T.crouchHeight : T.height;
  n.pending = n.pending.filter((i) => i.s > s.ack);
  const yaw = p.yaw;
  G.replaying = true; G.cosmetic = true;
  for (const i of n.pending) { p.yaw = i.yw; moveStep(p, i.inp, i.dt); }
  G.replaying = false; G.cosmetic = false; p.yaw = yaw;
  const err = before.sub(p.pos);
  if (wasAlive && err.lengthSq() < 4) G.smooth.add(err); // hide small corrections; snap big ones
}
function clientUpdate(dt) {
  const n = G.net, p = G.player, now = performance.now() / 1000;
  if (n.off === null || !p) { pressed.clear(); return; }
  G.time = now + n.off;
  world?.setMovers(G.time);
  if (G.state === 'playing') readPlayerInput(dt); else { pressed.clear(); Object.assign(p.input, blankInput()); mouseDX = mouseDY = 0; }
  const inp = p.input;
  const b = (inp.jump ? 1 : 0) | (inp.fire ? 2 : 0) | (inp.melee ? 4 : 0) | (inp.grenade ? 8 : 0) | (inp.reload ? 16 : 0)
    | (inp.swap ? 32 : 0) | (inp.use ? 64 : 0) | (inp.crouch ? 128 : 0) | (inp.zoom ? 256 : 0) | (inp.pad ? 512 : 0);
  const msg = { ty: 'in', s: ++n.seq, dt: Math.round(dt * 10000) / 10000, fx: r2(inp.fx), fz: r2(inp.fz), b, yw: Math.round(p.yaw * 10000) / 10000, p: Math.round(p.pitch * 10000) / 10000, vt: Math.round((G.time - INTERP) * 1000) / 1000 };
  n.net.send('u', msg);
  if (p.alive) {
    n.pending.push({ s: msg.s, dt: msg.dt, inp: { ...inp }, yw: msg.yw });
    if (n.pending.length > 180) n.pending.shift();
    G.cosmetic = true;
    moveStep(p, inp, msg.dt);
    updateWeapon(p, dt);
    G.cosmetic = false;
    p.shieldFlash = Math.max(0, p.shieldFlash - dt * 3);
    // The host does the actual swap; this only fills the ring with the same timing it uses.
    const target = swapTarget(p);
    holdUse(p, target, dt);
    showSwapPrompt(p.useLock ? null : target, p.useHeld / T.swapHold);
  } else showSwapPrompt(null);
  interpolate(G.time - INTERP);
  G.smooth.multiplyScalar(Math.exp(-12 * dt));
  for (const pk of G.pickups) {
    if (pk.dropped) { pk.mesh.position.set(pk.base.x, pk.base.y + 0.12, pk.base.z); pk.mesh.rotation.y += dt * 0.4; }
    else { pk.mesh.position.set(pk.base.x, pk.base.y + 0.55 + Math.sin(G.time * 2 + pk.base.x) * 0.08, pk.base.z); pk.mesh.rotation.y += dt * 1.2; }
  }
}
// Everyone else is drawn a little in the past, blended between the two snapshots around that time.
function interpolate(rt) {
  const S = G.net.snaps; if (!S.length) return;
  let b = S.findIndex((s) => s.t >= rt);
  if (b === -1) b = S.length - 1;
  const sb = S[b], sa = S[Math.max(0, b - 1)];
  const k = sb.t > sa.t ? clamp((rt - sa.t) / (sb.t - sa.t), 0, 1) : 1;
  for (const e of G.entities) {
    if (e === G.player) continue;
    const B = sb.map.get(e.id); if (!B) continue;
    const A = sa.map.get(e.id) || B, lerp = A.a && B.a;
    const wasAlive = e.alive;
    e.alive = !!B.a;
    if (lerp) {
      e.pos.set(A.x + (B.x - A.x) * k, A.y + (B.y - A.y) * k, A.z + (B.z - A.z) * k);
      e.yaw = A.yw + wrapAngle(B.yw - A.yw) * k; e.pitch = A.p + (B.p - A.p) * k;
    } else { e.pos.set(B.x, B.y, B.z); e.yaw = B.yw; e.pitch = B.p; }
    e.vel.set(B.vx, B.vy, B.vz); e.onGround = !!(B.f & 1); e.crouch = !!(B.f & 2); e.height = e.crouch ? T.crouchHeight : T.height;
    e.shield = B.sh; e.health = B.hp; e.shieldFlash = B.sf; e.lastFired = B.lf; e.spin = B.sp;
    if (!e.alive && wasAlive) e.deathTime = B.dt;
    if (e.alive && !wasAlive) e.mesh.rotation.set(0, 0, 0);
    if (e.alive) e.deathTime = B.dt;
    if (e._w !== B.w.join()) { e._w = B.w.join(); e.weapons = toWeapons(B.w); }
    e.cur = Math.min(B.cu, e.weapons.length - 1);
  }
  // grenades and orbs
  const seen = new Set();
  for (const [list, kind] of [[sb.gr, 'g'], [sb.ob, 'o'], [sb.rk || [], 'r'], [sb.dc || [], 'd']]) {
    for (const [id, x, y, z, vx, vy, vz, sw] of list) {
      seen.add(id);
      let m = netMeshes.get(id);
      if (!m) { m = kind === 'g' ? { mesh: grenadeMesh() } : kind === 'r' ? { mesh: rocketMesh(sw ? 'swarm' : 'rocket'), puff: 0, sw } : kind === 'd' ? { mesh: discMesh() } : orbMesh(); netMeshes.set(id, m); }
      const prev = (kind === 'g' ? sa.gr : kind === 'r' ? sa.rk || [] : kind === 'd' ? sa.dc || [] : sa.ob).find((q) => q[0] === id);
      if (prev) m.mesh.position.set(prev[1] + (x - prev[1]) * k, prev[2] + (y - prev[2]) * k, prev[3] + (z - prev[3]) * k);
      else m.mesh.position.set(x, y, z);
      if (m.halo) m.halo.scale.setScalar(1 + Math.sin(G.time * 30) * 0.15);
      if (kind === 'r') {
        const dir = tB.set(vx, vy, vz).normalize();
        m.mesh.lookAt(tA.copy(m.mesh.position).add(dir));
        m.puff -= 1 / 60; if (m.puff <= 0) { m.puff = m.sw ? 0.05 : 0.03; rocketPuff(m.mesh.position, dir, m.sw ? 0.6 : 1); }
      }
      if (kind === 'd') m.mesh.rotation.y += 0.4;
    }
  }
  for (const [id, m] of netMeshes) if (!seen.has(id)) { scene.remove(m.mesh); netMeshes.delete(id); }
}
function clientEvent(ev) {
  const me = G.net.myId, p = G.player;
  const at = (a) => new V3(a[0], a[1], a[2]);
  if (ev.to !== undefined && ev.to !== me) return;
  switch (ev.e) {
    case 'ann': centerMsg(ev.t); return;
    case 'fire': {
      if (ev.id === me) return; // you already saw your own shot
      const e = G.entities.find((x) => x.id === ev.id), def = WEAPONS[ev.w]; if (!e || !def) return;
      const m = at(ev.m);
      sfx.play(def.sound, volAt(m), { spin: ev.sp });
      muzzleFlash(e, def, m);
      for (const [x, y, z, c] of ev.ends) drawShot(def, m, new V3(x, y, z), c);
      break;
    }
    case 'hit': showHitmarker(!!ev.head); break;
    case 'dmg': flash(ev.sh ? 'shield-flash' : 'vignette', ev.sh ? 0.5 : 0.7); G.zoomed = false; G.shake = Math.max(G.shake, 0.06); break;
    case 'pop': { const c = at(ev.p); burst(c.x, c.y + 1.2, c.z, 0x8ff8ff, 22, 5); sfx.play('shieldPop', ev.id === me ? 1 : volAt(c) * 0.8); break; }
    case 'kill': killConfirm(ev.v); break;
    case 'feed': addFeed(ev.k, ev.v, ev.w, ev.h); noteKill(G.entities.find((x) => x.id === ev.id), ev.k ? G.entities.find((x) => x.name === ev.k) : null, ev.w, ev.x); sfx.play('death', ev.id === me ? 0.8 : volAt(at(ev.p)) * 0.6); if (ev.id === me) G.zoomed = false; break;
    case 'melee': meleeFx(ev.a === me, ev.v === me, !!ev.b, at(ev.p), !!ev.s, !!ev.bl); break;
    case 'lunge': sfx.play('lunge', 0.8); G.fovPunch += 6;
      if (ev.bl) { sfx.play('bladeCharge', 0.8); if (G.bladeT < BLADE_COCK + 0.02) G.bladeHold = WEAPONS.blade.lungeTime + 0.15; } // hold the cocked blade through the lunge
      break;
    case 'zap': zapFx(at(ev.a), at(ev.b), ev.id === me, ev.v === me); break;
    case 'boom': if (ev.k === 'orb') orbBurstFx(at(ev.p)); else explodeFx(at(ev.p), WEAPONS[ev.k]?.rocketRadius, ev.k === 'swarm'); break;
    case 'snd': if (ev.id !== me) {
      sfx.play(ev.s, volAt(at(ev.p)));
      const e = ev.s === 'blade' && G.entities.find((x) => x.id === ev.id);
      if (e) { const t = bladeTarget(e); bladeSwingFx(e, !!t && e.pos.distanceTo(t.pos) > WEAPONS.blade.hitRange); }
    } break;
    case 'got': sfx.play('pickup'); if (ev.m) centerMsg(ev.m); if (ev.swap) { G.zoomed = false; G.swapAnim = 1; } break;
    case 'spawn': if (p) { p.yaw = ev.yaw; p.pitch = 0; G.zoomed = false; G.net.pending = []; G.smooth.set(0, 0, 0); } break;
  }
}

function leaveParty(reason) {
  const n = G.net; if (!n) return;
  G.net = null;
  clearInterval(n.lobbyTimer);
  n.net.close();
  clearMatch();
  G.state = 'menu';
  for (const id of ['results', 'lobby', 'hud']) $(id).classList.add('hidden');
  $('menu').classList.remove('hidden'); $('play').textContent = 'Play solo'; $('restart').style.display = 'none';
  if (document.pointerLockElement) document.exitPointerLock();
  history.replaceState(null, '', urlWith(null));
  refreshMenu();
  menuMsg(reason || '');
}
function menuMsg(t) { $('menu-msg').textContent = t; }
function refreshMenu() {
  const inParty = !!G.net;
  $('party-row').style.display = inParty ? 'none' : 'flex';
  $('leave').style.display = inParty ? 'inline-block' : 'none';
  $('solo-opts').style.display = inParty ? 'none' : 'contents';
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
bindSetting('opt-quality', 'quality', (v) => v);
$('opt-quality').addEventListener('input', () => { Object.assign(Q, { scale: settings.quality === 'low' ? 0.5 : 1, acc: 0, n: 0, fast: 0, settled: false }); applyQuality(); });
bindSetting('opt-vol', 'volume', parseFloat, (v) => `${Math.round(v * 100)}%`);
bindSetting('opt-name', 'name', (v) => v);
bindSetting('lb-fill', 'fill');
// Match rules have a menu copy (solo) and a lobby copy (party host); keep the two in step.
for (const [key, name] of [['mode', 'mode'], ['game', 'game'], ['weapons', 'weapons'], ['gravity', 'gravity']]) {
  bindSetting(`opt-${name}`, key, (v) => v); bindSetting(`lb-${name}`, key, (v) => v);
  $(`opt-${name}`).addEventListener('input', () => { $(`lb-${name}`).value = settings[key]; });
  $(`lb-${name}`).addEventListener('input', () => { $(`opt-${name}`).value = settings[key]; });
}
// Funhouse toggles: a checkbox each, in the menu (solo) and the lobby (party host), both writing settings.fun.
function buildFunRow(id) {
  const row = $(id);
  row.innerHTML = FUN_KEYS.map((k) => `<label><input type="checkbox" data-fun="${k}">${FUNHOUSE[k].name}</label>`).join('');
  row.addEventListener('input', () => {
    settings.fun = funString(new Set([...row.querySelectorAll('input:checked')].map((el) => el.dataset.fun)));
    saveSettings(); showFun();
    if (id === 'lb-fun') { broadcastLobby(); renderLobby(); }
  });
}
function showFun() {
  const on = parseFun(settings.fun);
  for (const el of document.querySelectorAll('.fun-row input')) el.checked = on.has(el.dataset.fun);
}
buildFunRow('opt-fun'); buildFunRow('lb-fun'); showFun();
bindSetting('lb-diff', 'difficulty', (v) => v);
bindSetting('opt-map', 'map', (v) => v);
bindSetting('lb-map', 'map', (v) => v);
$('opt-map').addEventListener('input', () => { $('lb-map').value = settings.map; if (G.state === 'paused' && !G.net) { G.state = 'menu'; $('play').textContent = 'Play solo'; } });
$('lb-map').addEventListener('input', () => { $('opt-map').value = settings.map; });
for (const id of ['lb-mode', 'lb-game', 'lb-weapons', 'lb-gravity', 'lb-fill', 'lb-map']) $(id).addEventListener('input', () => { broadcastLobby(); renderLobby(); });
$('play').onclick = () => {
  sfx.init();
  if (G.state === 'paused') resume();
  else { startMatch(); if (!DEMO) lockPointer(); }
};
$('host').onclick = () => hostParty();
$('join').onclick = () => joinParty($('join-code').value);
$('join-code').addEventListener('keydown', (e) => { if (e.key === 'Enter') joinParty($('join-code').value); });
$('leave').onclick = () => leaveParty();
$('lb-leave').onclick = () => leaveParty();
$('lb-start').onclick = () => { sfx.init(); hostStartMatch(); };
$('lb-copy').onclick = () => {
  const t = $('lb-link'); t.select();
  (navigator.clipboard ? navigator.clipboard.writeText(t.value) : Promise.reject()).catch(() => document.execCommand('copy'));
  $('lb-copy').textContent = 'Copied'; setTimeout(() => ($('lb-copy').textContent = 'Copy link'), 1500);
};
addEventListener('pagehide', () => { if (G.net) G.net.net.close(); }); // tell the party right away when you close the tab
if (PARTY) {
  $('join-code').value = PARTY;
  menuMsg(`You're invited to party ${PARTY}. Pick a name and press Join.`);
  $('join').classList.remove('secondary');
}
refreshMenu();
$('restart').onclick = () => { sfx.init(); startMatch(); if (!DEMO) lockPointer(); };
addEventListener('keydown', (e) => { if (e.code === 'Escape' && G.state === 'playing' && !document.pointerLockElement) pause(); });

// Kosmograd: a siren and a warning before the engine test, then the roar as the smoke rolls down the trench.
let engineCue = 0;
function engineTestCues() {
  if (!world.look.smoke || (G.state !== 'playing' && G.state !== 'paused')) { engineCue = 0; return; }
  const cue = world.sirenAt(G.time) ? 1 : world.smokeAt(G.time) > 0 ? 2 : 0;
  if (cue === engineCue) return;
  engineCue = cue;
  if (cue === 1) { sfx.play('siren'); centerMsg('Engine test: clear the trench'); }
  if (cue === 2) sfx.play('engineTest');
}
// Gunmetal: a rising swell when the speed lanes switch on, a falling one when they switch off.
let laneCue = null;
function laneCues() {
  if (!world.look.lanes || (G.state !== 'playing' && G.state !== 'paused')) { laneCue = null; return; }
  const on = world.lanesOn(G.time);
  if (on === laneCue) return;
  if (laneCue !== null) sfx.play(on ? 'lanesOn' : 'lanesOff');
  laneCue = on;
}

// Whirligig: a klaxon before the vat floods, then a glugging rush as the goo pours in.
let gooCue = 0;
function gooCues() {
  if (!world.look.goo || (G.state !== 'playing' && G.state !== 'paused')) { gooCue = 0; return; }
  const cue = world.klaxonAt(G.time) ? 1 : world.gooLevel(G.time) !== null ? 2 : 0;
  if (cue === gooCue) return;
  gooCue = cue;
  if (cue === 1) { sfx.play('klaxon'); centerMsg('Goo fill: get out of the vat'); }
  if (cue === 2) sfx.play('gooFill');
}

// Palmside: a soft three-note mall chime before the shop grates swap, then the rattle of grates rolling.
let shutterCue = 0;
function shutterCues() {
  if (!world.look.shutters || (G.state !== 'playing' && G.state !== 'paused')) { shutterCue = 0; return; }
  const S = world.look.shutters, ph = ((G.time % S.every) + S.every) % S.every;
  const cue = world.shutterChimeAt(G.time) ? 1 : ph < S.roll ? 2 : 0;
  if (cue === shutterCue) return;
  const was = shutterCue; shutterCue = cue;
  if (cue === 1) { sfx.play('mallChime'); centerMsg('Closing time: shop grates swapping'); }
  if (cue === 2 && was === 1) sfx.play('shutterRoll');
}

// ---------------------------------------------------------------- main loop
let last = performance.now();
function update(dt) {
  G.time += dt; G.matchTime += dt;
  if (world) world.clock = G.time;   // map timers (Kosmograd's engine test) run on match time, so clients agree
  world?.setMovers(G.time);         // Lumen's orrery planets, Palmside's shop grates
  if (!DEMO && G.state === 'playing') readPlayerInput(dt);
  else { pressed.clear(); mouseDX = mouseDY = 0; if (G.player && !G.player.isBot) Object.assign(G.player.input, blankInput()); }
  updateBots(dt);
  for (const e of [...G.entities]) { if (e.remote) updateRemote(e, dt); else updateEntity(e, dt); }
  updateGrenades(dt);
  updateOrbs(dt);
  updateRockets(dt);
  updateDiscs(dt);
  updatePickups(dt);
  if (G.game !== 'slayer' && updateObjective(dt)) endMatch();
  if (G.matchTime >= T.timeLimit) endMatch();
  if (isHost()) { recordHistory(); hostSend(dt); }
}
function frame(now) {
  requestAnimationFrame(frame);
  if (QA) return; // tools/qa steps the sim itself and renders only for screenshots (window.__qaView)
  autoQuality(now - last);
  const dt = Math.min(1 / 30, (now - last) / 1000); last = now;
  const live = G.state === 'playing' || (G.net && G.state === 'paused'); // a party match keeps running behind the menu
  if (G.hitStop > 0) G.hitStop -= dt;
  if (G.hitStop > 0 && !G.net) { /* solo freeze-frame */ }
  else if (live && isClient()) clientUpdate(dt);
  else if (live) update(dt);
  updateFx(dt); updateConfetti(dt, world, T.gravity * orbit()); updateHeads(world, T.gravity * orbit(), dt, headBoing);
  if (G.focus && G.state !== 'lobby') {
    updateMeshes(dt); updateObjectiveVisuals(dt, G.focus); updateCamera(dt); updateViewModel(dt); updateHud();
  } else { // menu backdrop: slow orbit
    const a = now * 0.00005;
    camera.position.set(Math.sin(a) * 30, 14, Math.cos(a) * 22); camera.lookAt(0, 2, 0);
  }
  if (world) { world.clock = G.time; engineTestCues(); laneCues(); gooCues(); shutterCues(); }
  world?.animate(now / 1000);
  renderer.clear();
  renderer.render(scene, camera);
  if (G.focus && G.state !== 'menu' && G.state !== 'lobby' && vmRoot.visible) { renderer.clearDepth(); renderer.render(vmScene, vmCamera); }
}
requestAnimationFrame(frame);
// QA screenshot: draw the world from (x, y, z) looking at (tx, ty, tz) and return it as a JPEG data URL.
if (QA) window.__qaView = (x, y, z, tx, ty, tz) => {
  const seeded = Math.random; Math.random = () => 0.5; // drawing must not use up the seeded numbers, or replays drift
  if (G.focus?.alive) G.focus.mesh.visible = true;
  updateMeshes(1 / 60); camera.position.set(x, y, z); camera.lookAt(tx, ty, tz);
  Math.random = seeded;
  renderer.clear(); renderer.render(scene, camera);
  return renderer.domElement.toDataURL('image/jpeg', 0.8);
};
if (DEMO) { startMatch(); window.__step = (n) => { for (let i = 0; i < n && G.state === 'playing'; i++) { update(1 / 60); if (QA) { updateFx(1 / 60); updateConfetti(1 / 60, world, T.gravity * orbit()); updateHeads(world, T.gravity * orbit(), 1 / 60); } } }; }
window.__dbg = { hitscan: (...a) => hitscan(...a), kill: (...a) => killEntity(...a), DEATH_FX, get world() { return world; }, V3, G, camera, scene, renderer }; // console and test helpers
