// Spaceman Mk2, the seven guns and the grenades, built from the Blender glTF exports
// (export/godot/*.glb, embedded in assets_data.js). Same API as models.js, so game.js barely changes.
import * as THREE from '../vendor/three.module.js';
import { loadGLB, instance } from './glb.js';
export { HELMETS, TEAMS, WEAPON_INFO } from './models.js';

const SHIELD = 0x3ff6ff, BROKEN = 0xff3f5a;
const FLIP = new THREE.Matrix4().makeRotationY(Math.PI); // glTF exports face +Z (Godot); the game faces -Z
const V = (x, y, z) => new THREE.Vector3(x, y, z);

// ---------------------------------------------------------------- body parts, split by bone (built once)
let BODY = null;
function body() {
  if (BODY) return BODY;
  const A = loadGLB('spaceman_mk2'), J = A.json;
  const skin = J.skins[0];
  const boneName = skin.joints.map((n) => J.nodes[n].name);
  const pos = {};
  skin.joints.forEach((n, j) => { pos[boneName[j]] = new THREE.Vector3().setFromMatrixPosition(A.world[n]).applyMatrix4(FLIP); });
  const bodyNode = J.nodes.findIndex((n) => n.skin !== undefined);
  const parts = {}; // bone -> [{geometry, material}]
  for (const p of A.meshes[J.nodes[bodyNode].mesh]) {
    const g = p.geometry, P = g.attributes.position.array, N = g.attributes.normal.array, I = g.index.array, jt = g.userData.joints;
    const byBone = new Map();
    for (let t = 0; t < I.length; t += 3) {
      const b = jt[I[t] * 4];
      if (!byBone.has(b)) byBone.set(b, []);
      byBone.get(b).push(I[t], I[t + 1], I[t + 2]);
    }
    for (const [b, idx] of byBone) {
      const remap = new Map(), pp = [], nn = [], ii = [];
      for (const v of idx) {
        if (!remap.has(v)) { remap.set(v, pp.length / 3); pp.push(-P[v * 3], P[v * 3 + 1], -P[v * 3 + 2]); nn.push(-N[v * 3], N[v * 3 + 1], -N[v * 3 + 2]); }
        ii.push(remap.get(v));
      }
      const geo = new THREE.BufferGeometry();
      geo.setAttribute('position', new THREE.Float32BufferAttribute(pp, 3));
      geo.setAttribute('normal', new THREE.Float32BufferAttribute(nn, 3));
      geo.setIndex(ii);
      (parts[boneName[b]] ||= []).push({ geometry: geo, material: p.material });
    }
  }
  // the default Slot helmet ships on the head bone; other helmets are separate files in the same head space
  BODY = { parts, pos };
  return BODY;
}

const helmetCache = new Map();
function helmetParts(key) {
  if (helmetCache.has(key)) return helmetCache.get(key);
  const A = loadGLB(`helmet_${key}`);
  const out = [];
  for (const p of A.meshes[A.json.nodes.find((n) => n.mesh !== undefined).mesh]) {
    const geo = p.geometry.clone().applyMatrix4(FLIP);
    out.push({ geometry: geo, material: p.material });
  }
  helmetCache.set(key, out);
  return out;
}

// per-instance copies of the materials that carry team colour or the live shield read-out
const LIVE = new Set(['M_Team', 'M_Accent', 'M_AccentGlow', 'M_ShieldGlow', 'M_PackLight1', 'M_PackLight2', 'M_PackLight3', 'M_Visor']);
function addParts(group, list, offset, mats, rot) {
  for (const { geometry, material } of list) {
    let mat = material;
    if (LIVE.has(material.name)) { if (!mats[material.name]) mats[material.name] = material.clone(); mat = mats[material.name]; }
    const m = new THREE.Mesh(geometry, mat);
    m.castShadow = true;
    m.position.copy(offset).negate();
    if (rot) { m.position.applyQuaternion(rot); m.quaternion.copy(rot); }
    group.add(m);
  }
}

// Two-bone IK in torso space: points the upper arm and forearm so the wrist lands on target.
const _down = V(0, -1, 0);
function poseArm(arm, target, side) {
  const { L1, L2 } = arm.userData;
  const S = arm.position, d = target.clone().sub(S);
  const dist = THREE.MathUtils.clamp(d.length(), 0.12, L1 + L2 - 0.005);
  d.normalize();
  const pole = V(side * 0.8, -1, 0.25);
  pole.addScaledVector(d, -pole.dot(d)).normalize();
  const a = Math.acos(THREE.MathUtils.clamp((L1 ** 2 + dist ** 2 - L2 ** 2) / (2 * L1 * dist), -1, 1));
  const u = d.clone().multiplyScalar(Math.cos(a)).addScaledVector(pole, Math.sin(a));
  const elbow = S.clone().addScaledVector(u, L1);
  const w = S.clone().addScaledVector(d, dist).sub(elbow).normalize();
  const qU = new THREE.Quaternion().setFromUnitVectors(_down, u);
  const qF = new THREE.Quaternion().setFromUnitVectors(_down, w);
  arm.quaternion.copy(qU);
  arm.userData.fore.quaternion.copy(qU.clone().invert().multiply(qF));
}

// opts: team colour (number), helmet key
export function spacemanModel(opts = {}) {
  const { parts, pos } = body();
  const team = opts.team ?? 0x2f7fd6;
  const mats = {};
  const g = new THREE.Group();
  const P = (k) => pos[k];

  const legs = [];
  for (const s of ['L', 'R']) {
    const leg = new THREE.Group(); leg.position.copy(P(`thigh.${s}`)); g.add(leg); legs.push(leg);
    for (const b of ['thigh', 'shin', 'foot']) addParts(leg, parts[`${b}.${s}`] || [], P(`thigh.${s}`), mats);
  }
  const torso = new THREE.Group(); torso.position.copy(P('hips')); g.add(torso);
  for (const b of ['root', 'hips', 'spine', 'chest']) addParts(torso, parts[b] || [], P('hips'), mats);

  const head = new THREE.Group(); head.position.copy(P('head')).sub(P('hips')); torso.add(head);
  addParts(head, parts.head || [], P('head'), mats);
  addParts(head, helmetParts(opts.helmet || 'slot'), V(0, 0, 0), mats);

  const arms = [];
  for (const [s, side] of [['L', -1], ['R', 1]]) {
    const S = P(`upper_arm.${s}`), E = P(`forearm.${s}`), Wr = P(`hand.${s}`);
    const arm = new THREE.Group(); arm.position.copy(S).sub(P('hips')); torso.add(arm); arms.push(arm);
    const q0 = new THREE.Quaternion().setFromUnitVectors(E.clone().sub(S).normalize(), _down);
    addParts(arm, parts[`upper_arm.${s}`] || [], S, mats, q0);
    const L1 = E.distanceTo(S), L2 = Wr.distanceTo(E);
    const fore = new THREE.Group(); fore.position.set(0, -L1, 0); arm.add(fore);
    const q1 = new THREE.Quaternion().setFromUnitVectors(Wr.clone().sub(E).normalize(), _down);
    addParts(fore, parts[`forearm.${s}`] || [], E, mats, q1);
    // the glove gets its own group at the wrist, so Big Hands can scale it from there
    const hand = new THREE.Group(); hand.position.set(0, -L2, 0); fore.add(hand);
    addParts(hand, parts[`hand.${s}`] || [], Wr, mats, q1);
    arm.userData = { fore, hand, L1, L2, side };
  }

  const gunHold = new THREE.Group(); gunHold.position.copy(P('weapon_hold')).sub(P('hips')); gunHold.scale.setScalar(0.93); torso.add(gunHold);
  const F = 0.93; // the glb is the prototype model at 0.93 scale, so the old hand targets scale with it
  poseArm(arms[1], V(0.13, 0.38, -0.25).multiplyScalar(F), 1);
  poseArm(arms[0], V(0.06, 0.41, -0.5).multiplyScalar(F), -1);

  // team colour in all five places (chest band, pauldrons, forearm bands, boot bands, pack band) + helmet accents
  for (const k of ['M_Team', 'M_Accent']) if (mats[k]) mats[k].color.setHex(team);
  if (mats.M_AccentGlow) { mats.M_AccentGlow.emissive.setHex(team); }

  const shell = new THREE.Mesh(new THREE.SphereGeometry(0.62, 18, 12),
    new THREE.MeshBasicMaterial({ color: 0x8ff8ff, transparent: true, opacity: 0, blending: THREE.AdditiveBlending, depthWrite: false }));
  shell.scale.set(0.85 * F, 1.6 * F, 0.85 * F); shell.position.y = 0.95 * F; g.add(shell);

  const glow = mats.M_ShieldGlow, packs = ['M_PackLight1', 'M_PackLight2', 'M_PackLight3'].map((k) => mats[k]).filter(Boolean);
  const baseI = glow ? glow.emissiveIntensity : 1.4;
  let lastKey = '';
  const setShield = (frac, time = 0) => {
    const broken = frac <= 0;
    const key = broken ? `b${Math.floor(time * 8) % 2}` : `s${Math.round(frac * 20)}`;
    if (key === lastKey) return; lastKey = key;
    const col = broken ? BROKEN : SHIELD, I = broken ? (key === 'b0' ? baseI : baseI * 0.35) : baseI * (0.3 + 0.7 * frac);
    if (glow) { glow.emissive.setHex(col); glow.emissiveIntensity = I; }
    if (mats.M_Visor) mats.M_Visor.emissive.setHex(broken ? BROKEN : SHIELD);
    packs.forEach((m, i) => { m.emissive.setHex(col); m.emissiveIntensity = broken ? I : (frac > i / 3 + 0.01 ? I : 0); });
  };
  g.userData = { legL: legs[0], legR: legs[1], torso, head, gunHold, shell, arms, hands: arms.map((a) => a.userData.hand), setShield };
  return g;
}

// One glove on its own, centred on the wrist with the fingers pointing down -y (side 'L' or 'R'). Big Hands puts a
// pair of these in first person.
export function gloveModel(side = 'R', team = 0x2f7fd6) {
  const { parts, pos } = body();
  const mats = {}, g = new THREE.Group();
  const E = pos[`forearm.${side}`], Wr = pos[`hand.${side}`];
  const q = new THREE.Quaternion().setFromUnitVectors(Wr.clone().sub(E).normalize(), _down);
  addParts(g, parts[`hand.${side}`] || [], Wr, mats, q);
  // a team-coloured cuff band, so a giant fist in first person reads as a glove and not a dark blob
  const cuff = new THREE.Mesh(new THREE.TorusGeometry(0.052, 0.016, 8, 20), new THREE.MeshStandardMaterial({ color: team, roughness: 0.5 }));
  cuff.rotation.x = Math.PI / 2; cuff.position.y = -0.012; g.add(cuff);
  g.traverse((o) => { o.castShadow = false; });
  return g;
}

// ---------------------------------------------------------------- weapons
// Guns point down -z with the grip at the origin, like the prototype models.
const GUN_FILE = { carbine: 'carbine', pistol: 'pistol', arc: 'arc', marksman: 'marksman', scatter: 'scatter', rail: 'rail', orb: 'orb', blade: 'blade', rocket: 'rocket', saucer: 'saucer', chill: 'chill', swarm: 'swarm' };
export function gunModel(id) {
  const g = new THREE.Group();
  const inner = instance(GUN_FILE[id] || 'carbine');
  inner.rotation.y = Math.PI;
  g.add(inner);
  return g;
}

export function grenadeModel(kind = 'frag') {
  const g = new THREE.Group();
  const inner = instance(`grenade_${kind}`); inner.rotation.y = Math.PI; g.add(inner);
  return g;
}
