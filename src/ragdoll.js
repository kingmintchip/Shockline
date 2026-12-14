// Cosmetic ragdolls for Spaceman Mk2. Purely visual and run on every screen (host and clients alike), so it never
// touches game state or the network. A small Verlet skeleton (13 points held together by distance rules) falls under
// the map's gravity, collides with the level boxes, and drives the model's existing body groups (legs, torso, head, arms).
import * as THREE from '../vendor/three.module.js';

const V3 = THREE.Vector3;
const DOWN = new V3(0, -1, 0), UP = new V3(0, 1, 0);
const tA = new V3(), tB = new V3(), tC = new V3(), tM = new THREE.Matrix4(), tQ = new THREE.Quaternion(), tQi = new THREE.Quaternion();

// point names
const PELVIS = 0, NECK = 1, SL = 2, SR = 3, TL = 4, TR = 5, HEAD = 6, EL = 7, ER = 8, HL = 9, HR = 10, FL = 11, FR = 12;
const RADIUS = [0.16, 0.16, 0.12, 0.12, 0.12, 0.12, 0.16, 0.08, 0.08, 0.08, 0.08, 0.1, 0.1];

// Remember the standing pose of every group once, so a respawn puts the body back exactly.
export function rest(u) {
  if (u.rest) return u.rest;
  const groups = [u.torso, u.head, u.legL, u.legR, ...u.arms, ...u.arms.map((a) => a.userData.fore)];
  u.rest = groups.map((g) => [g, g.position.clone(), g.quaternion.clone()]);
  return u.rest;
}

export function restorePose(mesh) {
  const u = mesh.userData;
  if (!u.rest) return;
  for (const [g, p, q] of u.rest) { g.position.copy(p); g.quaternion.copy(q); }
  if (u.gunHold) u.gunHold.visible = true;
}

// mesh: the spaceman, already placed where the player died. vel: the player's velocity at death.
// pushes: [{ from: Vector3, strength, up, radius }] for blasts, and { dir, strength } style kicks for the killing shot.
export function startRagdoll(mesh, vel, pushes = []) {
  const u = mesh.userData;
  rest(u);
  mesh.updateMatrixWorld(true);
  const w = (obj, x = 0, y = 0, z = 0) => obj.localToWorld(new V3(x, y, z));
  const [armL, armR] = u.arms;
  const footY = -u.legL.position.y + 0.08;
  const p = [
    w(u.torso), w(u.head), w(armL), w(armR), w(u.legL), w(u.legR),
    w(u.head, 0, 0.3, 0),
    w(armL.userData.fore), w(armR.userData.fore),
    w(armL.userData.fore, 0, -armL.userData.L2, 0), w(armR.userData.fore, 0, -armR.userData.L2, 0),
    w(u.legL, 0, footY, 0), w(u.legR, 0, footY, 0),
  ];
  const prev = p.map((q) => q.clone());
  const rules = []; // [a, b, length, kind] kind 0 = exact, 1 = minimum only
  const link = (a, b, kind = 0, scale = 1) => rules.push([a, b, p[a].distanceTo(p[b]) * scale, kind]);
  const core = [PELVIS, NECK, SL, SR, TL, TR];
  for (let i = 0; i < core.length; i++) for (let j = i + 1; j < core.length; j++) link(core[i], core[j]); // rigid torso
  link(NECK, HEAD); link(SL, HEAD, 1, 0.9); link(SR, HEAD, 1, 0.9); link(PELVIS, HEAD, 1, 0.95);
  link(SL, EL); link(EL, HL); link(SR, ER); link(ER, HR);
  rules.push([SL, HL, (armL.userData.L1 + armL.userData.L2) * 0.55, 1], [SR, HR, (armR.userData.L1 + armR.userData.L2) * 0.55, 1]);
  link(TL, FL); link(TR, FR); link(PELVIS, FL, 1, 0.92); link(PELVIS, FR, 1, 0.92);
  link(NECK, FL, 1, 0.7); link(NECK, FR, 1, 0.7); link(FL, FR, 1, 0.5);
  link(HL, PELVIS, 1, 0.35); link(HR, PELVIS, 1, 0.35);

  // starting velocity: what the body was already doing, plus blasts and the killing shot
  const dt0 = 1 / 60;
  const v = p.map(() => vel.clone());
  for (const k of pushes) {
    if (k.from) {
      const center = tC.copy(p[PELVIS]);
      const d = center.distanceTo(k.from), f = Math.max(0, 1 - d / k.radius);
      if (f <= 0) continue;
      p.forEach((q, i) => {
        const dir = tA.subVectors(q, k.from); dir.y = Math.max(dir.y, 0.15); dir.normalize();
        const s = k.strength * f * (0.75 + Math.random() * 0.5);
        v[i].addScaledVector(dir, s); v[i].y += k.up * f;
      });
    } else if (k.dir) {
      // a shot or melee knocks the upper body more than the feet, so the body topples away from the killer
      p.forEach((q, i) => {
        const h = THREE.MathUtils.clamp((q.y - p[FL].y) / 1.6, 0, 1);
        v[i].addScaledVector(k.dir, k.strength * (0.3 + h));
      });
    }
  }
  p.forEach((q, i) => prev[i].copy(q).addScaledVector(v[i], -dt0));
  u.gunHold.visible = false;
  mesh.scale.set(1, 1, 1);
  return { p, prev, rules, touch: new Uint8Array(p.length), still: 0, asleep: false, center: p[PELVIS] };
}

export function collide(q, r, world) {
  const hits = world.query(q.x - r, q.y - r, q.z - r, q.x + r, q.y + r, q.z + r, true);
  let floor = false;
  for (const b of hits) {
    // push out along the shallowest axis
    const dx1 = b.max.x - (q.x - r), dx2 = (q.x + r) - b.min.x;
    const dy1 = b.max.y - (q.y - r), dy2 = (q.y + r) - b.min.y;
    const dz1 = b.max.z - (q.z - r), dz2 = (q.z + r) - b.min.z;
    const m = Math.min(dx1, dx2, dy1, dy2, dz1, dz2);
    if (m <= 0) continue;
    if (m === dy1) { q.y += dy1; floor = true; } else if (m === dy2) q.y -= dy2;
    else if (m === dx1) q.x += dx1; else if (m === dx2) q.x -= dx2;
    else if (m === dz1) q.z += dz1; else q.z -= dz2;
  }
  return floor;
}

// Advance the skeleton and pose the model. world: { query, gravityScale, inWater }
export function stepRagdoll(rd, mesh, world, gravity, dt) {
  if (!rd.asleep) {
    const sub = 2, h = Math.min(dt, 1 / 30) / sub;
    for (let s = 0; s < sub; s++) {
      let moved = 0;
      for (let i = 0; i < rd.p.length; i++) {
        const q = rd.p[i], o = rd.prev[i];
        const g = gravity * world.gravityScale(q) * h * h;
        const damp = world.inWater(q) ? 0.9 : 0.995;
        tA.subVectors(q, o).multiplyScalar(damp);
        o.copy(q);
        q.add(tA); q.y -= g;
        moved = Math.max(moved, tA.lengthSq());
      }
      for (let it = 0; it < 8; it++) {
        for (const [a, b, len, kind] of rd.rules) {
          const A = rd.p[a], B = rd.p[b];
          tA.subVectors(B, A);
          const d = tA.length() || 1e-6;
          if (kind === 1 && d >= len) continue;
          tA.multiplyScalar((d - len) / d * 0.5);
          A.add(tA); B.sub(tA);
        }
        for (let i = 0; i < rd.p.length; i++) if (collide(rd.p[i], RADIUS[i], world)) rd.touch[i] = 1;
      }
      // ground friction: a point resting on the floor keeps only part of its sliding speed
      for (let i = 0; i < rd.p.length; i++) {
        if (!rd.touch[i]) continue;
        rd.touch[i] = 0;
        const q = rd.p[i], o = rd.prev[i];
        o.x = q.x + (o.x - q.x) * 0.6; o.z = q.z + (o.z - q.z) * 0.6;
      }
      rd.still = moved < 4e-6 ? rd.still + h : 0;
    }
    if (rd.still > 0.6 || rd.p[PELVIS].y < -40) rd.asleep = true;
  }
  pose(rd, mesh);
}

function pose(rd, mesh) {
  const u = mesh.userData, P = rd.p;
  // torso frame from the rigid core
  const up = tA.subVectors(P[NECK], P[PELVIS]).normalize();
  const right = tB.subVectors(P[SR], P[SL]);
  right.addScaledVector(up, -right.dot(up)).normalize();
  const back = tC.crossVectors(right, up);
  tM.makeBasis(right, up, back);
  tQ.setFromRotationMatrix(tM);
  tQi.copy(tQ).invert();
  const restTorso = u.rest[0][1];
  mesh.quaternion.copy(tQ);
  mesh.position.copy(restTorso).applyQuaternion(tQ).negate().add(P[PELVIS]);
  u.torso.position.copy(restTorso); u.torso.quaternion.identity();
  const local = (a, b) => tA.subVectors(P[b], P[a]).applyQuaternion(tQi).normalize();
  u.head.quaternion.setFromUnitVectors(UP, local(NECK, HEAD));
  u.legL.quaternion.setFromUnitVectors(DOWN, local(TL, FL));
  u.legR.quaternion.setFromUnitVectors(DOWN, local(TR, FR));
  for (const [arm, s, e, hnd] of [[u.arms[0], SL, EL, HL], [u.arms[1], SR, ER, HR]]) {
    arm.quaternion.setFromUnitVectors(DOWN, local(s, e));
    const qF = new THREE.Quaternion().setFromUnitVectors(DOWN, local(e, hnd));
    arm.userData.fore.quaternion.copy(arm.quaternion).invert().multiply(qF);
  }
}
