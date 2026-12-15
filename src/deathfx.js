// Special deaths for Spaceman Mk2, on top of the ragdoll. Cosmetic only, like the ragdoll: every screen runs its own,
// and the host only decides which kind of death it was (sent with the kill feed) so everyone sees the same thing.
//   explode: the suit blows apart into its body parts plus a handful of scrap, which tumble and bounce off the level.
//   melt:    the suit glows white-hot, sags and spreads into a glowing puddle that cools to slag.
import * as THREE from '../vendor/three.module.js';
import { collide, rest } from './ragdoll.js';

const V3 = THREE.Vector3;
const tA = new V3(), tB = new V3(), tQ = new THREE.Quaternion();
const rand = (a, b) => a + Math.random() * (b - a);

// ---------------------------------------------------------------- explode
const scrapGeo = [new THREE.BoxGeometry(0.12, 0.05, 0.09), new THREE.BoxGeometry(0.06, 0.06, 0.16), new THREE.CylinderGeometry(0.035, 0.035, 0.1, 6)];
const scrapMat = new THREE.MeshStandardMaterial({ color: 0x5c6066, metalness: 0.7, roughness: 0.45 });
const emberMat = new THREE.MeshBasicMaterial({ color: 0xff8a2a });

// mesh: the spaceman where they died. push: { dir, strength } from the killer, blasts: [{ from, strength, up, radius }]
// hooks.trail(pos): called while a piece flies, for a smoke or spark trail.
export function startExplode(mesh, scene, vel, push, blasts, hooks) {
  const u = mesh.userData;
  mesh.updateMatrixWorld(true);
  const center = new V3().setFromMatrixPosition(u.torso.matrixWorld);
  center.y += 0.25;
  // the blast comes from just behind the killer's side of the body, so pieces fly away from them
  const origin = center.clone();
  if (push?.dir) origin.addScaledVector(push.dir, -0.35);
  origin.y -= 0.2;
  const pieces = [];
  const add = (obj, r, speed) => {
    const out = tA.copy(obj.position).sub(origin);
    out.y = Math.max(out.y, 0.1);
    out.normalize();
    const v = vel.clone().multiplyScalar(0.5)
      .addScaledVector(out, speed * rand(0.7, 1.3))
      .add(tB.set(rand(-1, 1), rand(1.5, 3.2), rand(-1, 1)));
    if (push?.dir) v.addScaledVector(push.dir, push.strength * rand(0.4, 0.9));
    for (const b of blasts) {
      const d = obj.position.distanceTo(b.from), f = Math.max(0, 1 - d / b.radius);
      if (f > 0) v.addScaledVector(tB.subVectors(obj.position, b.from).normalize(), b.strength * f).setY(v.y + b.up * f);
    }
    const axis = new V3(rand(-1, 1), rand(-1, 1), rand(-1, 1)).normalize();
    pieces.push({ obj, vel: v, axis, spin: rand(6, 16), r, rest: 0, trail: Math.random() < 0.6 ? rand(0.5, 1.1) : 0 });
    scene.add(obj);
  };
  // each body group becomes its own chunk (only its own meshes: the head, arms and gun are separate groups)
  const groups = [[u.torso, 0.3], [u.head, 0.22], [u.legL, 0.18], [u.legR, 0.18]];
  for (const arm of u.arms) { groups.push([arm, 0.12], [arm.userData.fore, 0.12]); if (arm.userData.hand) groups.push([arm.userData.hand, 0.1]); }
  for (const [g, r] of groups) {
    const piece = new THREE.Group();
    for (const c of g.children) if (c.isMesh) piece.add(c.clone());
    g.matrixWorld.decompose(piece.position, piece.quaternion, piece.scale);
    // centre the piece on its own geometry so it spins about its middle, not its joint
    const box = new THREE.Box3().setFromObject(piece), mid = box.getCenter(new V3());
    const pivot = new THREE.Group();
    pivot.position.copy(mid);
    piece.position.sub(mid);
    pivot.add(piece);
    add(pivot, r, g === u.torso ? 1.5 : 5);
  }
  // scrap and glowing embers from the suit's insides
  for (let i = 0; i < 12; i++) {
    const hot = i < 4;
    const s = new THREE.Mesh(scrapGeo[i % scrapGeo.length], hot ? emberMat : scrapMat);
    s.castShadow = !hot;
    s.position.copy(center).add(tA.set(rand(-0.25, 0.25), rand(-0.4, 0.4), rand(-0.25, 0.25)));
    add(s, 0.05, rand(4, 8));
  }
  mesh.visible = false;
  return { kind: 'explode', pieces, scene, hooks, center: pieces[0].obj.position, asleep: false, t: 0 };
}

function stepExplode(rd, world, gravity, dt) {
  rd.t += dt;
  const h = Math.min(dt, 1 / 30);
  let awake = false;
  for (const p of rd.pieces) {
    if (p.rest > 0.5) continue;
    awake = true;
    const o = p.obj, q = o.position;
    const water = world.inWater(q);
    p.vel.y -= gravity * world.gravityScale(q) * h;
    if (water) p.vel.multiplyScalar(Math.exp(-3 * h));
    q.addScaledVector(p.vel, h);
    tQ.setFromAxisAngle(p.axis, p.spin * h);
    o.quaternion.premultiply(tQ);
    // bounce: reflect the part of the velocity going into whatever pushed us out
    tA.copy(q);
    collide(q, p.r, world);
    tA.subVectors(q, tA);
    if (tA.lengthSq() > 1e-10) {
      const n = tA.normalize(), vn = p.vel.dot(n);
      if (vn < 0) {
        p.vel.addScaledVector(n, -vn * 1.35);
        p.vel.multiplyScalar(0.72);
        p.spin *= 0.6;
      }
    }
    if (p.trail > 0 && rd.t < p.trail && rd.hooks?.trail) rd.hooks.trail(q, rd.t);
    p.rest = p.vel.lengthSq() < 0.15 ? p.rest + h : 0;
    if (q.y < -40) p.rest = 9;
  }
  rd.asleep = !awake;
}

// ---------------------------------------------------------------- melt
const HOT = new THREE.Color(0xffa040), GLOW = new THREE.Color(0xff5a10), SLAG = new THREE.Color(0x231814);
const puddleGeo = new THREE.CircleGeometry(1, 28).rotateX(-Math.PI / 2);

// Swap every part of the suit onto its own copy of its material (once per spaceman), so it can glow on its own.
function meltMaterials(mesh) {
  const u = mesh.userData;
  if (!u.melt) {
    u.melt = [];
    const copies = new Map();
    mesh.traverse((o) => {
      if (!o.isMesh || o === u.shell || !o.material?.isMeshStandardMaterial) return;
      let inGun = false;
      for (let a = o.parent; a; a = a.parent) if (a === u.gunHold) inGun = true;
      if (inGun) return;
      if (!copies.has(o.material)) copies.set(o.material, o.material.clone());
      u.melt.push([o, o.material, copies.get(o.material)]);
    });
    u.meltCopies = [...copies].map(([orig, copy]) => ({ orig, copy }));
  }
  for (const { orig, copy } of u.meltCopies) {
    copy.color.copy(orig.color); copy.emissive.copy(orig.emissive); copy.emissiveIntensity = orig.emissiveIntensity;
    copy.roughness = orig.roughness; copy.metalness = orig.metalness;
  }
  for (const [o, , copy] of u.melt) o.material = copy;
}

// The floor under a point: the highest box top within a short drop.
function floorBelow(world, pos) {
  let y = pos.y - 30;
  for (const b of world.query(pos.x - 0.15, pos.y - 30, pos.z - 0.15, pos.x + 0.15, pos.y + 0.3, pos.z + 0.15)) if (b.max.y <= pos.y + 0.3 && b.max.y > y) y = b.max.y;
  return y;
}

// hooks.drip(pos): a glowing drop falling off the body.
export function startMelt(mesh, scene, world, hooks) {
  const u = mesh.userData;
  rest(u);
  meltMaterials(mesh);
  u.gunHold.visible = false;
  const floor = floorBelow(world, mesh.position);
  const puddle = new THREE.Mesh(puddleGeo, new THREE.MeshStandardMaterial({
    color: 0x3a2014, emissive: GLOW, emissiveIntensity: 2, roughness: 0.25, metalness: 0.6,
    polygonOffset: true, polygonOffsetFactor: -2, polygonOffsetUnits: -2,
  }));
  puddle.receiveShadow = true;
  puddle.position.set(mesh.position.x, floor + 0.015, mesh.position.z);
  puddle.scale.setScalar(0.05);
  scene.add(puddle);
  const arms = u.arms.map((a) => [a, a.quaternion.clone(), a.userData.fore.quaternion.clone()]);
  const lean = new V3(rand(-1, 1), 0, rand(-1, 1)).normalize();
  return {
    kind: 'melt', scene, hooks, puddle, floor, arms, lean, vy: 0, t: 0, asleep: false,
    center: new V3().copy(mesh.position), headX: u.head.rotation.x,
  };
}

const ease = (x) => (x <= 0 ? 0 : x >= 1 ? 1 : x * x * (3 - 2 * x));
const DOWN_ARM = new THREE.Quaternion(); // identity: the arm parts are built hanging straight down

function stepMelt(rd, mesh, world, gravity, dt) {
  const u = mesh.userData, t = (rd.t += dt);
  // fall if they died in the air, then stay put
  if (mesh.position.y > rd.floor + 0.001) {
    rd.vy -= gravity * world.gravityScale(mesh.position) * dt;
    mesh.position.y = Math.max(rd.floor, mesh.position.y + rd.vy * dt);
  }
  const heat = ease(t / 0.3), slump = ease((t - 0.2) / 1.5), cool = ease((t - 1.4) / 1.8);
  // colour: base -> white-hot -> orange glow -> dark slag
  for (const { orig, copy } of u.meltCopies) {
    copy.color.copy(orig.color).lerp(GLOW, heat * 0.6).lerp(SLAG, cool);
    copy.emissive.copy(HOT).lerp(GLOW, slump);
    copy.emissiveIntensity = (heat * 1.1 + slump * 0.5) * (1 - cool * 0.93);
    copy.roughness = THREE.MathUtils.lerp(orig.roughness, 0.25, heat);
  }
  // shape: a shiver, then the suit sags down onto its boots and spreads out, leaning one way
  const shiver = (1 - slump) * heat * 0.02;
  const sy = 1 - slump * 0.9 - ease((t - 1.6) / 1.2) * 0.07, sxz = 1 + slump * 0.65;
  mesh.scale.set(sxz + Math.sin(t * 61) * shiver, sy, sxz + Math.cos(t * 53) * shiver);
  mesh.rotation.x = rd.lean.z * slump * 0.18; mesh.rotation.z = -rd.lean.x * slump * 0.18;
  u.head.rotation.x = rd.headX + slump * 0.6;
  for (const [arm, q0, f0] of rd.arms) {
    arm.quaternion.copy(q0).slerp(DOWN_ARM, ease(t / 0.6));
    arm.userData.fore.quaternion.copy(f0).slerp(DOWN_ARM, ease(t / 0.6));
  }
  // puddle spreads while it melts and cools after
  const pm = rd.puddle.material;
  rd.puddle.scale.setScalar(0.05 + ease((t - 0.15) / 1.7) * 0.95);
  pm.emissiveIntensity = (0.4 + heat * 1.8) * (1 - cool * 0.85);
  pm.emissive.copy(HOT).lerp(GLOW, slump);
  rd.center.set(mesh.position.x, mesh.position.y + 0.9 * sy, mesh.position.z);
  if (t > 0.15 && t < 2 && rd.hooks?.drip && Math.random() < dt * 14) {
    rd.hooks.drip(tA.set(mesh.position.x + rand(-0.35, 0.35) * sxz, mesh.position.y + rand(0.2, 1.4) * sy, mesh.position.z + rand(-0.35, 0.35) * sxz));
  }
  rd.asleep = t > 3.4;
}

// ---------------------------------------------------------------- shared
export function stepDeathFx(rd, mesh, world, gravity, dt) {
  if (rd.asleep) return;
  if (rd.kind === 'explode') stepExplode(rd, world, gravity, dt);
  else stepMelt(rd, mesh, world, gravity, dt);
}

// Clean up on respawn (or when the match ends): remove pieces and puddles, put the suit's own materials back.
export function endDeathFx(rd, mesh) {
  const u = mesh.userData;
  if (rd.kind === 'explode') for (const p of rd.pieces) rd.scene.remove(p.obj);
  if (rd.kind === 'melt') {
    rd.scene.remove(rd.puddle); rd.puddle.material.dispose();
    for (const [o, orig] of u.melt) o.material = orig;
    mesh.rotation.set(0, 0, 0);
  }
  mesh.scale.set(1, 1, 1);
}
