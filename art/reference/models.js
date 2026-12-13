// SHOCKLINE (working title) - character and weapon models, design pass v0.2.
// Procedural Three.js stand-ins for the art direction. They are meant to be rebuilt
// in Blender for Godot, but they are game-ready enough to drop into the feel test.
// Convention: +y up, the model faces -z, feet at y = 0, total height ~1.8 m (matches the hitbox).
import * as THREE from '../vendor/three.module.js';

// ---------------------------------------------------------------- palette
export const PALETTE = {
  ceramic: 0xeee3cc,   // main shell, slightly warm off-white
  ceramicShade: 0xc9bc9f,
  suit: 0x2a2731,      // ribbed rubber undersuit
  metal: 0x8d93a0,
  chrome: 0xd0d8e0,
  shield: 0x3ff6ff,    // shield energy is always cyan, for every team (readability rule)
  broken: 0xff3f5a,
  glass: 0x0d1a24,
};
// GUESS: two team colors picked to stay distinct for the common kinds of colour blindness.
export const TEAMS = {
  ember: { name: 'Ember', color: 0xe8642a },
  tide: { name: 'Tide', color: 0x2f7fd6 },
};
export const COSMETIC_PAINTS = {
  ember: 0xe8642a, tide: 0x2f7fd6, olive: 0x7d8f3a, violet: 0x8b5cd6, gold: 0xd8a83a, rose: 0xe86fa8, graphite: 0x50535c, snow: 0xf4f4f0,
};

const _mats = new Map();
export function mat(color, { emissive = 0, metal = 0.1, rough = 0.5, opacity = 1 } = {}) {
  const k = `${color}|${emissive}|${metal}|${rough}|${opacity}`;
  if (!_mats.has(k)) {
    const m = new THREE.MeshStandardMaterial({ color: emissive ? 0x000000 : color, metalness: metal, roughness: rough,
      emissive: emissive ? color : 0x000000, emissiveIntensity: emissive || 1 });
    if (opacity < 1) { m.transparent = true; m.opacity = opacity; m.depthWrite = false; }
    _mats.set(k, m);
  }
  return _mats.get(k);
}

// Rounded box: a segmented box whose vertices are pushed onto a rounded shell.
const _geos = new Map();
export function roundedBoxGeo(w, h, d, r = 0.04, seg = 3) {
  const k = `rb|${w}|${h}|${d}|${r}|${seg}`;
  if (_geos.has(k)) return _geos.get(k);
  r = Math.min(r, w / 2, h / 2, d / 2);
  const geo = new THREE.BoxGeometry(w, h, d, seg * 2, seg * 2, seg * 2);
  const pos = geo.attributes.position, nor = geo.attributes.normal;
  const hx = w / 2 - r, hy = h / 2 - r, hz = d / 2 - r;
  const v = new THREE.Vector3(), inner = new THREE.Vector3(), n = new THREE.Vector3();
  for (let i = 0; i < pos.count; i++) {
    v.fromBufferAttribute(pos, i);
    inner.set(THREE.MathUtils.clamp(v.x, -hx, hx), THREE.MathUtils.clamp(v.y, -hy, hy), THREE.MathUtils.clamp(v.z, -hz, hz));
    n.subVectors(v, inner);
    if (n.lengthSq() < 1e-10) n.fromBufferAttribute(nor, i); else n.normalize();
    v.copy(inner).addScaledVector(n, r);
    pos.setXYZ(i, v.x, v.y, v.z); nor.setXYZ(i, n.x, n.y, n.z);
  }
  _geos.set(k, geo);
  return geo;
}

function add(g, geo, m, x = 0, y = 0, z = 0, rx = 0, ry = 0, rz = 0) {
  const mesh = new THREE.Mesh(geo, m);
  mesh.position.set(x, y, z); mesh.rotation.set(rx, ry, rz);
  mesh.castShadow = true; mesh.receiveShadow = true;
  g.add(mesh); return mesh;
}
const rbox = (g, w, h, d, r, m, x, y, z, rx, ry, rz) => add(g, roundedBoxGeo(w, h, d, r), m, x, y, z, rx, ry, rz);
const box = (g, w, h, d, m, x, y, z, rx, ry, rz) => add(g, roundedBoxGeo(w, h, d, 0.004, 1), m, x, y, z, rx, ry, rz);
const sph = (g, r, m, x, y, z, sx = 1, sy = 1, sz = 1) => { const s = add(g, new THREE.SphereGeometry(r, 20, 14), m, x, y, z); s.scale.set(sx, sy, sz); return s; };
const cylY = (g, r1, r2, h, m, x, y, z, rx = 0, ry = 0, rz = 0, seg = 16) => add(g, new THREE.CylinderGeometry(r1, r2, h, seg), m, x, y, z, rx, ry, rz);
const cylZ = (g, r, len, m, x, y, z, seg = 16) => add(g, new THREE.CylinderGeometry(r, r, len, seg), m, x, y, z, Math.PI / 2, 0, 0);
const cylX = (g, r, len, m, x, y, z, seg = 16) => add(g, new THREE.CylinderGeometry(r, r, len, seg), m, x, y, z, 0, 0, Math.PI / 2);
const torus = (g, R, t, m, x, y, z, rx = 0, ry = 0, rz = 0, arc = Math.PI * 2) => add(g, new THREE.TorusGeometry(R, t, 10, 32, arc), m, x, y, z, rx, ry, rz);
const capsule = (g, r, len, m, x, y, z) => add(g, new THREE.CapsuleGeometry(r, len, 6, 12), m, x, y, z);

// ---------------------------------------------------------------- helmets
// Each helmet builds into a group whose origin is the top of the neck. Front is -z.
// Every helmet keeps the same head volume (~0.42 m cube) so the head hitbox never changes with cosmetics.
export const HELMETS = {
  slot: { name: 'Slot (default)', note: 'Welder-mask slot visor. The default issue helmet.' },
  dome: { name: 'Dome', note: 'Pilot bubble over a cream collar.' },
  porthole: { name: 'Porthole', note: 'Deep-sea diver with brass ring.' },
  mast: { name: 'Mast', note: 'Scout helmet with a tall antenna and dish ear.' },
  bulwark: { name: 'Bulwark', note: 'Flat-top heavy with a roll cage.' },
  hare: { name: 'Hare', note: 'Comms fins that read like ears.' },
};

function buildHelmet(kind, M) {
  const h = new THREE.Group();
  const visorGlow = M.visor;
  switch (kind) {
    case 'slot': {
      rbox(h, 0.4, 0.38, 0.42, 0.11, M.shell, 0, 0.2, 0);
      rbox(h, 0.42, 0.1, 0.3, 0.04, M.shell2, 0, 0.36, 0.04);                 // brow ridge
      rbox(h, 0.1, 0.03, 0.44, 0.012, M.team, 0, 0.395, 0.0);                  // racing stripe
      rbox(h, 0.32, 0.1, 0.06, 0.03, M.dark, 0, 0.22, -0.2);                   // slot recess
      rbox(h, 0.27, 0.045, 0.02, 0.015, visorGlow, 0, 0.22, -0.228);            // glowing slit
      rbox(h, 0.2, 0.09, 0.05, 0.03, M.dark, 0, 0.07, -0.2);                   // breather
      for (const x of [-0.05, 0, 0.05]) box(h, 0.018, 0.05, 0.01, M.metal, x, 0.07, -0.228);
      for (const s of [-1, 1]) { cylX(h, 0.06, 0.05, M.dark, s * 0.215, 0.18, 0.02); cylX(h, 0.035, 0.06, M.metal, s * 0.225, 0.18, 0.02); }
      break;
    }
    case 'dome': {
      rbox(h, 0.38, 0.12, 0.38, 0.05, M.shell, 0, 0.06, 0);
      sph(h, 0.12, M.dark, 0, 0.24, 0.01);                                     // the head inside
      rbox(h, 0.16, 0.035, 0.02, 0.012, visorGlow, 0, 0.25, -0.115);            // goggles glow through the glass
      sph(h, 0.215, M.glass, 0, 0.24, 0);
      torus(h, 0.2, 0.025, M.metal, 0, 0.11, 0, Math.PI / 2);
      for (const s of [-1, 1]) cylX(h, 0.04, 0.05, M.shell2, s * 0.2, 0.12, 0.02);
      break;
    }
    case 'porthole': {
      sph(h, 0.22, M.shell, 0, 0.21, 0, 1, 0.95, 1);
      torus(h, 0.115, 0.03, M.brass, 0, 0.21, -0.19);
      add(h, new THREE.CircleGeometry(0.11, 24), M.glass, 0, 0.21, -0.195, 0, Math.PI, 0);
      rbox(h, 0.15, 0.04, 0.02, 0.015, visorGlow, 0, 0.21, -0.2);
      for (const s of [-1, 1]) { torus(h, 0.055, 0.018, M.brass, s * 0.205, 0.22, 0, 0, Math.PI / 2); }
      for (let i = 0; i < 6; i++) { const a = (i / 6) * Math.PI * 2; sph(h, 0.016, M.brass, Math.cos(a) * 0.145, 0.21 + Math.sin(a) * 0.145, -0.17); }
      cylY(h, 0.06, 0.07, 0.04, M.brass, 0, 0.43, 0);
      break;
    }
    case 'mast': {
      rbox(h, 0.38, 0.36, 0.42, 0.13, M.shell, 0, 0.2, 0);
      rbox(h, 0.34, 0.12, 0.08, 0.05, M.dark, 0, 0.21, -0.18);
      rbox(h, 0.3, 0.07, 0.02, 0.03, visorGlow, 0, 0.21, -0.222);
      rbox(h, 0.12, 0.08, 0.06, 0.03, M.dark, 0, 0.07, -0.2);
      cylY(h, 0.008, 0.012, 0.55, M.metal, 0.13, 0.62, 0.08);
      sph(h, 0.02, M.accentGlow, 0.13, 0.9, 0.08);
      cylY(h, 0.03, 0.03, 0.06, M.dark, 0.13, 0.37, 0.08);
      const dish = add(h, new THREE.SphereGeometry(0.08, 16, 8, 0, Math.PI * 2, 0, Math.PI / 2.4), M.shell2, -0.23, 0.22, 0.02, 0, 0, Math.PI / 2);
      dish.material = M.shell2;
      break;
    }
    case 'bulwark': {
      rbox(h, 0.46, 0.36, 0.44, 0.06, M.shell, 0, 0.19, 0);
      rbox(h, 0.48, 0.05, 0.46, 0.02, M.shell2, 0, 0.38, 0);
      rbox(h, 0.34, 0.06, 0.05, 0.02, M.dark, 0, 0.23, -0.21);
      rbox(h, 0.3, 0.03, 0.02, 0.01, visorGlow, 0, 0.23, -0.236);
      for (const s of [-1, 1]) { rbox(h, 0.08, 0.22, 0.3, 0.03, M.shell2, s * 0.25, 0.14, -0.02); }
      for (const s of [-1, 1]) { cylY(h, 0.014, 0.014, 0.1, M.metal, s * 0.17, 0.45, -0.15); cylY(h, 0.014, 0.014, 0.1, M.metal, s * 0.17, 0.45, 0.15); }
      for (const s of [-1, 1]) cylZ(h, 0.014, 0.32, M.metal, s * 0.17, 0.5, 0);
      cylX(h, 0.014, 0.34, M.metal, 0, 0.5, -0.15); cylX(h, 0.014, 0.34, M.metal, 0, 0.5, 0.15);
      break;
    }
    case 'hare': {
      rbox(h, 0.4, 0.38, 0.42, 0.14, M.shell, 0, 0.2, 0);
      rbox(h, 0.1, 0.06, 0.43, 0.03, M.accent, 0, 0.385, 0);                    // crest stripe
      rbox(h, 0.33, 0.14, 0.06, 0.06, M.glass, 0, 0.22, -0.195);
      rbox(h, 0.26, 0.04, 0.02, 0.02, visorGlow, 0, 0.22, -0.226);
      for (const s of [-1, 1]) {
        cylX(h, 0.07, 0.05, M.dark, s * 0.215, 0.2, 0.02);
        const fin = rbox(h, 0.05, 0.26, 0.11, 0.025, M.shell2, s * 0.17, 0.48, 0.05, 0, 0, -s * 0.22);
        rbox(h, 0.052, 0.12, 0.06, 0.02, M.accent, s * 0.18, 0.54, 0.05, 0, 0, -s * 0.22);
        fin.castShadow = true;
      }
      break;
    }
  }
  return h;
}

// ---------------------------------------------------------------- the spaceman
const ARM_L1 = 0.31, ARM_L2 = 0.31;
const _up = new THREE.Vector3(0, -1, 0);
// Two-bone IK in torso space: points the upper arm and forearm so the glove lands on target.
export function poseArm(arm, target, side) {
  const S = arm.position, d = target.clone().sub(S);
  const dist = THREE.MathUtils.clamp(d.length(), 0.15, ARM_L1 + ARM_L2 - 0.005);
  d.normalize();
  const pole = new THREE.Vector3(side * 0.8, -1, 0.25);
  pole.addScaledVector(d, -pole.dot(d)).normalize();
  const a = Math.acos(THREE.MathUtils.clamp((ARM_L1 ** 2 + dist ** 2 - ARM_L2 ** 2) / (2 * ARM_L1 * dist), -1, 1));
  const u = d.clone().multiplyScalar(Math.cos(a)).addScaledVector(pole, Math.sin(a));
  const elbow = S.clone().addScaledVector(u, ARM_L1);
  const hand = S.clone().addScaledVector(d, dist);
  const w = hand.sub(elbow).normalize();
  const qUpper = new THREE.Quaternion().setFromUnitVectors(_up, u);
  const qFore = new THREE.Quaternion().setFromUnitVectors(_up, w);
  arm.quaternion.copy(qUpper);
  arm.userData.fore.quaternion.copy(qUpper.clone().invert().multiply(qFore));
}

// opts: team color (number), helmet (key of HELMETS), shields (0..1), visor (number), paint2 (secondary colour)
export function spacemanModel(opts = {}) {
  const team = opts.team ?? TEAMS.tide.color;
  const shields = opts.shields ?? 1;
  const glowI = 0.35 + 0.95 * shields; // kept low so tone mapping keeps the colour instead of washing to white
  const M = {
    shell: mat(PALETTE.ceramic, { rough: 0.42, metal: 0.05 }),
    shell2: mat(PALETTE.ceramicShade, { rough: 0.5, metal: 0.05 }),
    dark: mat(PALETTE.suit, { rough: 0.8 }),
    rib: mat(0x1c1a22, { rough: 0.9 }),
    metal: mat(PALETTE.metal, { metal: 0.85, rough: 0.3 }),
    brass: mat(0xc9a050, { metal: 0.9, rough: 0.3 }),
    glass: mat(0x9fe8ff, { metal: 0.2, rough: 0.05, opacity: 0.35 }),
    team: mat(team, { rough: 0.45, metal: 0.1 }),
    accent: mat(opts.paint2 ?? team, { rough: 0.45, metal: 0.1 }),
    accentGlow: mat(team, { emissive: 1.4 }),
    visor: mat(opts.visor ?? PALETTE.shield, { emissive: shields > 0 ? 1.5 : 0.8 }),
    // per-model material so the game can change it live as shields drain and break
    shieldGlow: new THREE.MeshStandardMaterial({ color: 0x000000, emissive: shields > 0 ? PALETTE.shield : PALETTE.broken, emissiveIntensity: shields > 0 ? glowI : 1.3 }),
    packOff: mat(0x1c1a22, { rough: 0.9 }),
  };
  const g = new THREE.Group();

  // legs (pivot at the hip)
  const legs = [];
  for (const s of [-1, 1]) {
    const leg = new THREE.Group(); leg.position.set(s * 0.13, 0.84, 0); g.add(leg); legs.push(leg);
    capsule(leg, 0.085, 0.28, M.dark, 0, -0.2, 0);                              // thigh
    rbox(leg, 0.2, 0.24, 0.2, 0.07, M.shell, 0, -0.17, -0.02);                   // thigh plate
    for (let i = 0; i < 3; i++) torus(leg, 0.083, 0.012, M.rib, 0, -0.38 - i * 0.03, 0, Math.PI / 2);
    sph(leg, 0.08, M.shell2, 0, -0.44, -0.05);                                  // knee
    capsule(leg, 0.075, 0.22, M.dark, 0, -0.6, 0);                              // shin
    rbox(leg, 0.19, 0.26, 0.17, 0.07, M.shell, 0, -0.57, -0.035);                // shin guard
    rbox(leg, 0.25, 0.17, 0.36, 0.07, M.shell, 0, -0.76, -0.04);                 // chunky boot
    rbox(leg, 0.26, 0.05, 0.37, 0.02, M.dark, 0, -0.82, -0.04);                  // sole
    rbox(leg, 0.255, 0.04, 0.2, 0.02, M.team, 0, -0.72, 0.03);                   // boot band
  }

  // torso (pivot at the waist)
  const torso = new THREE.Group(); torso.position.y = 0.86; g.add(torso);
  rbox(torso, 0.46, 0.16, 0.3, 0.06, M.dark, 0, 0.02, 0);                      // hips
  rbox(torso, 0.48, 0.05, 0.31, 0.02, M.metal, 0, 0.09, 0);                    // belt
  rbox(torso, 0.08, 0.06, 0.02, 0.015, M.shieldGlow, 0, 0.09, -0.16);          // buckle light
  capsule(torso, 0.17, 0.08, M.dark, 0, 0.2, 0);                               // abdomen
  for (let i = 0; i < 3; i++) torus(torso, 0.172, 0.014, M.rib, 0, 0.14 + i * 0.045, 0, Math.PI / 2);
  rbox(torso, 0.58, 0.42, 0.38, 0.12, M.shell, 0, 0.45, 0);                    // chest shell
  rbox(torso, 0.6, 0.12, 0.4, 0.05, M.team, 0, 0.46, 0);                       // team band (reads at range)
  rbox(torso, 0.2, 0.08, 0.03, 0.02, M.shell2, 0, 0.6, -0.19);                 // sternum plate
  rbox(torso, 0.07, 0.07, 0.02, 0.02, M.shieldGlow, -0.15, 0.6, -0.195);       // chest shield node
  // neck + shield collar
  cylY(torso, 0.09, 0.11, 0.08, M.dark, 0, 0.67, 0);
  const collar = torus(torso, 0.2, 0.038, M.shieldGlow, 0, 0.665, 0, Math.PI / 2);
  torus(torso, 0.23, 0.022, M.metal, 0, 0.64, 0, Math.PI / 2);

  // backpack: life support, with a 3-light shield charge meter facing whoever is behind you
  const pack = new THREE.Group(); pack.position.set(0, 0.45, 0.27); torso.add(pack);
  rbox(pack, 0.42, 0.46, 0.2, 0.08, M.shell, 0, 0, 0.02);
  rbox(pack, 0.44, 0.08, 0.21, 0.03, M.team, 0, 0.16, 0.02);
  for (const s of [-1, 1]) { cylY(pack, 0.06, 0.07, 0.1, M.dark, s * 0.11, -0.27, 0.04); torus(pack, 0.058, 0.012, M.shieldGlow, s * 0.11, -0.32, 0.04, Math.PI / 2); }
  const packLights = [];
  for (let i = 0; i < 3; i++) {
    const lit = shields > i / 3 + 0.01;
    packLights.push(rbox(pack, 0.08, 0.06, 0.02, 0.012, lit ? M.shieldGlow : M.packOff, -0.1 + i * 0.1, 0.04, 0.125));
  }
  rbox(pack, 0.12, 0.08, 0.03, 0.02, M.dark, 0, -0.08, 0.12);
  cylY(pack, 0.007, 0.01, 0.34, M.metal, 0.15, 0.38, 0.0);
  sph(pack, 0.016, M.accentGlow, 0.15, 0.55, 0.0);

  // shoulders: pauldrons sit on the torso so they stay put when the arms aim
  for (const s of [-1, 1]) {
    rbox(torso, 0.25, 0.17, 0.3, 0.08, M.team, s * 0.38, 0.62, 0, 0, 0, -s * 0.28);
    rbox(torso, 0.07, 0.035, 0.09, 0.015, M.shieldGlow, s * 0.42, 0.715, 0, 0, 0, -s * 0.28);
  }
  // arms (pivot at the shoulder)
  const arms = [];
  for (const s of [-1, 1]) {
    const arm = new THREE.Group(); arm.position.set(s * 0.36, 0.56, 0); torso.add(arm); arms.push(arm);
    capsule(arm, 0.07, 0.18, M.dark, 0, -0.17, 0);
    for (let i = 0; i < 2; i++) torus(arm, 0.07, 0.01, M.rib, 0, -0.26 - i * 0.025, 0, Math.PI / 2);
    const fore = new THREE.Group(); fore.position.set(0, -ARM_L1, 0); arm.add(fore); arm.userData.fore = fore;
    sph(fore, 0.065, M.shell2, 0, 0, 0);
    rbox(fore, 0.15, 0.22, 0.16, 0.06, M.shell, 0, -0.13, 0);
    rbox(fore, 0.155, 0.04, 0.165, 0.015, M.team, 0, -0.06, 0);
    rbox(fore, 0.13, 0.12, 0.15, 0.05, M.dark, 0, -ARM_L2, 0);                 // big glove
  }

  // head
  const head = new THREE.Group(); head.position.y = 0.68; torso.add(head);
  head.add(buildHelmet(opts.helmet || 'slot', M));

  // two-handed carry: the gun hangs off gunHold, and both hands reach for it with simple two-bone IK
  const gunHold = new THREE.Group(); gunHold.position.set(0.13, 0.44, -0.27); torso.add(gunHold);
  poseArm(arms[1], new THREE.Vector3(0.13, 0.38, -0.25), 1);       // trigger hand
  poseArm(arms[0], new THREE.Vector3(0.06, 0.41, -0.5), -1);       // support hand

  // shield shell (flashes on hit in game)
  const shell = new THREE.Mesh(new THREE.SphereGeometry(0.62, 18, 12),
    new THREE.MeshBasicMaterial({ color: 0x8ff8ff, transparent: true, opacity: 0, blending: THREE.AdditiveBlending, depthWrite: false }));
  shell.scale.set(0.85, 1.6, 0.85); shell.position.y = 0.95; g.add(shell);

  // fit the 1.8 m hitbox: the helmet top would otherwise sit at ~1.94 m
  const fit = new THREE.Group(); fit.scale.setScalar(0.93);
  while (g.children.length) fit.add(g.children[0]);
  g.add(fit);

  // Live shield read-out: frac is 0..1. Cyan and brighter when full, pack lights drain, red flicker when broken.
  let lastKey = '';
  const setShield = (frac, time = 0) => {
    const broken = frac <= 0;
    const key = broken ? `b${Math.floor(time * 8) % 2}` : `s${Math.round(frac * 20)}`;
    if (key === lastKey) return; lastKey = key;
    M.shieldGlow.emissive.setHex(broken ? PALETTE.broken : PALETTE.shield);
    M.shieldGlow.emissiveIntensity = broken ? (key === 'b0' ? 1.4 : 0.5) : 0.35 + 0.95 * frac;
    packLights.forEach((l, i) => { l.material = frac > i / 3 + 0.01 ? M.shieldGlow : M.packOff; });
  };
  g.userData = { legL: legs[0], legR: legs[1], torso, head, gunHold, shell, collar, arms, setShield };
  return g;
}

// ---------------------------------------------------------------- weapons
// Guns point down -z, the grip sits at the origin. Lengths are in metres.
export const WEAPON_INFO = {
  carbine: { name: 'VK-3 Carbine', role: 'Starting primary. 3-round burst, mid range workhorse.', read: 'Boxy body, carry handle loop on top.' },
  pistol: { name: 'Mag Pistol', role: 'Starting secondary. Precise semi-auto, fast draw.', read: 'Short, with a ring magazine under the barrel.' },
  arc: { name: 'Arc Repeater', role: 'Field weapon. Close range, strips shields fast.', read: 'Glowing coil stack at the muzzle.' },
  marksman: { name: 'Coil Marksman (new)', role: 'Field weapon. Semi-auto, 3x zoom, rewards precision at range.', read: 'Long single barrel wrapped in three copper coils.' },
  scatter: { name: 'Scatter Cannon', role: 'Power weapon. One or two shot kills up close.', read: 'Wide double-bore muzzle and a pump grip.' },
  rail: { name: 'Longshot Rail', role: 'Power weapon. Headshot kills from anywhere.', read: 'Very long, twin open rails glowing magenta.' },
  orb: { name: 'Bounce Orb Launcher (new)', role: 'Power weapon. Lobs a plasma ball that bounces and bursts near enemies.', read: 'Big glass sphere chamber with two handles.' },
};

export function gunModel(id) {
  const g = new THREE.Group();
  const C = mat(PALETTE.ceramic, { rough: 0.42 }), C2 = mat(PALETTE.ceramicShade, { rough: 0.5 });
  const D = mat(0x2b2833, { rough: 0.6, metal: 0.4 }), K = mat(PALETTE.chrome, { metal: 0.95, rough: 0.2 });
  const O = mat(0xff8a2a, { emissive: 1.4 }), Cy = mat(0x3ff6ff, { emissive: 1.4 }), Mg = mat(0xff4fd8, { emissive: 1.6 });
  const Or = mat(0xe8742a, { rough: 0.45 }), Cu = mat(0xc87a3a, { metal: 0.9, rough: 0.3 });
  switch (id) {
    case 'carbine': {
      rbox(g, 0.075, 0.12, 0.42, 0.025, C, 0, 0.04, -0.12);
      rbox(g, 0.077, 0.02, 0.2, 0.008, Or, 0, 0.075, -0.06);
      box(g, 0.012, 0.075, 0.012, D, 0, 0.13, -0.24); box(g, 0.012, 0.075, 0.012, D, 0, 0.13, 0.0);
      rbox(g, 0.024, 0.02, 0.27, 0.008, D, 0, 0.17, -0.12);                    // carry handle loop
      cylZ(g, 0.03, 0.2, D, 0, 0.03, -0.42); cylZ(g, 0.02, 0.08, K, 0, 0.03, -0.55);
      rbox(g, 0.05, 0.16, 0.07, 0.015, D, 0, -0.08, -0.17, 0.2);               // magazine
      rbox(g, 0.045, 0.13, 0.06, 0.015, D, 0, -0.07, 0.02, -0.25);             // grip
      rbox(g, 0.06, 0.1, 0.18, 0.025, C, 0, 0.03, 0.17);                        // stock
      rbox(g, 0.062, 0.03, 0.08, 0.01, D, 0, 0.0, 0.19);
      rbox(g, 0.079, 0.02, 0.05, 0.006, Cy, 0, 0.06, -0.2);                     // ammo counter
      break;
    }
    case 'pistol': {
      rbox(g, 0.06, 0.08, 0.22, 0.02, C, 0, 0.05, -0.07);
      rbox(g, 0.062, 0.015, 0.12, 0.006, Or, 0, 0.07, -0.03);
      cylZ(g, 0.014, 0.05, K, 0, 0.065, -0.2); cylZ(g, 0.014, 0.05, K, 0, 0.03, -0.2);
      torus(g, 0.045, 0.014, D, 0, -0.03, -0.12, 0, Math.PI / 2);               // ring magazine
      rbox(g, 0.045, 0.12, 0.055, 0.015, D, 0, -0.04, 0.01, -0.25);
      rbox(g, 0.063, 0.015, 0.03, 0.006, Cy, 0, 0.09, -0.05);
      break;
    }
    case 'arc': {
      rbox(g, 0.085, 0.11, 0.3, 0.025, C, 0, 0.04, -0.05);
      cylZ(g, 0.045, 0.06, D, 0, 0.04, -0.23);
      for (let i = 0; i < 5; i++) torus(g, 0.04, 0.012, Cy, 0, 0.04, -0.27 - i * 0.028);
      cylZ(g, 0.025, 0.2, D, 0, 0.04, -0.32);
      cylZ(g, 0.05, 0.05, D, 0, 0.04, -0.43); for (let i = 0; i < 4; i++) box(g, 0.102, 0.008, 0.01, K, 0, 0.04, -0.415 - i * 0.012);
      rbox(g, 0.04, 0.14, 0.05, 0.012, D, 0, -0.08, -0.12, 0.1);
      rbox(g, 0.045, 0.12, 0.055, 0.015, D, 0, -0.06, 0.05, -0.25);
      rbox(g, 0.05, 0.08, 0.14, 0.02, C2, 0, 0.03, 0.17);
      box(g, 0.01, 0.04, 0.01, D, 0, 0.11, -0.15); box(g, 0.01, 0.04, 0.01, D, 0, 0.11, 0.05); box(g, 0.012, 0.012, 0.21, D, 0, 0.13, -0.05);
      break;
    }
    case 'marksman': {
      rbox(g, 0.07, 0.11, 0.36, 0.02, C, 0, 0.04, -0.06);
      cylZ(g, 0.016, 0.5, K, 0, 0.05, -0.48);
      for (let i = 0; i < 3; i++) torus(g, 0.03, 0.012, Cu, 0, 0.05, -0.3 - i * 0.13);
      for (let i = 0; i < 3; i++) torus(g, 0.022, 0.006, O, 0, 0.05, -0.3 - i * 0.13);
      cylZ(g, 0.025, 0.14, D, 0, 0.14, -0.06); torus(g, 0.026, 0.006, Cy, 0, 0.14, -0.13);
      box(g, 0.015, 0.04, 0.015, D, 0, 0.11, -0.06);
      rbox(g, 0.045, 0.12, 0.06, 0.015, D, 0, -0.06, 0.03, -0.25);
      rbox(g, 0.05, 0.11, 0.06, 0.015, D, 0, -0.06, -0.12, 0.15);
      rbox(g, 0.055, 0.11, 0.2, 0.025, Or, 0, 0.02, 0.2);
      break;
    }
    case 'scatter': {
      rbox(g, 0.11, 0.13, 0.36, 0.03, C, 0, 0.04, -0.12);
      rbox(g, 0.112, 0.022, 0.2, 0.008, Or, 0, 0.08, -0.1);
      cylZ(g, 0.035, 0.18, D, -0.03, 0.04, -0.37); cylZ(g, 0.035, 0.18, D, 0.03, 0.04, -0.37);
      rbox(g, 0.15, 0.1, 0.07, 0.025, D, 0, 0.04, -0.44);                        // wide muzzle block
      for (const x of [-0.035, 0.035]) add(g, new THREE.CircleGeometry(0.028, 16), mat(0x050505), x, 0.04, -0.476, 0, Math.PI, 0);
      rbox(g, 0.09, 0.07, 0.14, 0.025, C2, 0, -0.05, -0.28);                     // pump
      for (let i = 0; i < 3; i++) cylZ(g, 0.013, 0.05, O, 0.06, 0.05 - i * 0.03, 0.0);
      rbox(g, 0.05, 0.13, 0.06, 0.015, D, 0, -0.06, 0.07, -0.25);
      rbox(g, 0.07, 0.11, 0.2, 0.025, C, 0, 0.03, 0.14);
      break;
    }
    case 'rail': {
      rbox(g, 0.075, 0.12, 0.42, 0.02, C, 0, 0.04, 0.0);
      for (const y of [0.075, 0.005]) rbox(g, 0.05, 0.025, 0.62, 0.008, C2, 0, y, -0.5);
      rbox(g, 0.01, 0.04, 0.6, 0.004, Mg, 0, 0.04, -0.5);                       // glowing gap between the rails
      for (let i = 0; i < 4; i++) rbox(g, 0.06, 0.1, 0.02, 0.006, D, 0, 0.04, -0.28 - i * 0.14);
      cylZ(g, 0.03, 0.2, D, 0, 0.15, -0.03); torus(g, 0.031, 0.007, Mg, 0, 0.15, -0.13); torus(g, 0.031, 0.007, Mg, 0, 0.15, 0.07);
      box(g, 0.015, 0.04, 0.015, D, 0, 0.115, -0.03);
      rbox(g, 0.045, 0.12, 0.06, 0.015, D, 0, -0.07, 0.07, -0.25);
      rbox(g, 0.05, 0.13, 0.06, 0.015, D, 0, -0.06, -0.1, 0.1);
      rbox(g, 0.06, 0.13, 0.22, 0.03, C, 0, 0.02, 0.3); rbox(g, 0.062, 0.04, 0.1, 0.01, D, 0, -0.02, 0.32);
      break;
    }
    case 'orb': {
      sph(g, 0.15, C, 0, 0.06, -0.12);
      sph(g, 0.1, mat(0x3ff6ff, { emissive: 1.8 }), 0, 0.06, -0.12);
      for (const s of [-1, 1]) add(g, new THREE.CircleGeometry(0.07, 20), mat(0x9ff8ff, { emissive: 1.2 }), s * 0.151, 0.06, -0.12, 0, s * Math.PI / 2, 0);
      torus(g, 0.15, 0.02, Or, 0, 0.06, -0.12, 0, Math.PI / 2);
      cylZ(g, 0.1, 0.1, D, 0, 0.06, -0.3); torus(g, 0.09, 0.014, Cy, 0, 0.06, -0.355);
      add(g, new THREE.CircleGeometry(0.085, 20), mat(0x9ff8ff, { emissive: 2.5 }), 0, 0.06, -0.351, 0, Math.PI, 0);
      cylZ(g, 0.07, 0.16, C2, 0, 0.06, 0.08);
      torus(g, 0.08, 0.014, D, 0, 0.23, -0.12, 0, Math.PI / 2, 0, Math.PI);       // top handle
      rbox(g, 0.05, 0.13, 0.06, 0.015, D, 0, -0.1, 0.0, -0.25);
      rbox(g, 0.05, 0.12, 0.06, 0.015, D, 0, -0.09, -0.27, 0.1);
      break;
    }
  }
  return g;
}
