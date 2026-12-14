// Ion Cleaver swing: the first-person slash pose, its hard-light trail, and the swoosh other players see.
// The pose is a pure function of time, so the trail can sample the whole arc between two frames and
// draw a smooth smear at any frame rate.
import * as THREE from '../vendor/three.module.js';

// [time, dx, dy, dz, rotX, rotY, rotZ] offsets from the view model's rest pose, pivoting at the hand.
// Slashes alternate: a forehand (right to left, high to low) and a backhand (left to right). GUESS: tune by feel.
export const BLADE_COCK = 0.075; // end of the wind-up: the blade is cocked (and held here through a lunge)
export const BLADE_HIT = 0.12;   // the contact frame, mid-sweep: a hit snaps here and freezes
export const BLADE_END = 0.55;
const FORE = [
  [0, 0, 0, 0, 0, 0, 0],
  [BLADE_COCK, 0.1, 0.1, 0.06, 0.45, -0.35, -0.75],  // cocked up over the right shoulder
  [BLADE_HIT, -0.06, 0.02, -0.2, -0.15, 0.55, 0.65], // contact: driven through the middle of the screen
  [0.19, -0.2, -0.06, -0.12, -0.3, 1.0, 1.3],        // follow-through: carried low and across
  [0.27, -0.19, -0.07, -0.08, -0.28, 0.95, 1.25],    // settle
  [BLADE_END, 0, 0, 0, 0, 0, 0],                     // recover
];
const BACK = [
  [0, 0, 0, 0, 0, 0, 0],
  [BLADE_COCK, -0.2, 0.02, 0.04, 0.2, 0.45, 0.6],    // drawn across the body to the left
  [BLADE_HIT, 0.02, 0.04, -0.2, 0.0, -0.45, -0.5],   // contact
  [0.19, 0.12, -0.02, -0.1, -0.15, -0.75, -0.95],    // follow-through out to the right
  [0.27, 0.11, -0.03, -0.06, -0.12, -0.7, -0.9],
  [BLADE_END, 0, 0, 0, 0, 0, 0],
];
const EASE = [
  (k) => 1 - Math.pow(1 - k, 2),   // wind-up: snap back, slow into the cock
  (k) => k * k,                    // strike: accelerate into contact
  (k) => 1 - Math.pow(1 - k, 3),   // follow-through: all speed, bleeding off
  (k) => k,
  (k) => k * k * (3 - 2 * k),      // recover
];
export function bladePose(t, side, out = []) {
  if (t >= BLADE_END || t <= 0) { for (let j = 0; j < 6; j++) out[j] = 0; return out; }
  const K = side < 0 ? BACK : FORE;
  let i = 0; while (K[i + 1][0] < t) i++;
  const a = K[i], b = K[i + 1], e = EASE[i]((t - a[0]) / (b[0] - a[0]));
  for (let j = 0; j < 6; j++) out[j] = a[j + 1] + (b[j + 1] - a[j + 1]) * e;
  return out;
}

// ---- first-person trail: a ribbon along the blade, swept over the last slice of the swing
const N = 22, WINDOW = 0.075;
const _m = new THREE.Matrix4(), _q = new THREE.Quaternion(), _e = new THREE.Euler(), _p = new THREE.Vector3(), _one = new THREE.Vector3(1, 1, 1);
const _a = new THREE.Vector3(), _b = new THREE.Vector3(), pose = [];
export function makeTrail() {
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.BufferAttribute(new Float32Array(N * 2 * 3), 3));
  g.setAttribute('color', new THREE.BufferAttribute(new Float32Array(N * 2 * 3), 3));
  const idx = [];
  for (let i = 0; i < N - 1; i++) { const a = i * 2; idx.push(a, a + 1, a + 2, a + 1, a + 3, a + 2); }
  g.setIndex(idx);
  const m = new THREE.Mesh(g, new THREE.MeshBasicMaterial({ vertexColors: true, transparent: true, blending: THREE.AdditiveBlending, depthWrite: false, depthTest: false, side: THREE.DoubleSide }));
  m.frustumCulled = false; m.renderOrder = 5; m.visible = false;
  return m;
}
const HOT = new THREE.Color(0xfff0d0), EDGE = new THREE.Color(0xff7a2a), DEEP = new THREE.Color(0xff2a10), _c = new THREE.Color();
// base: the view model's rest position; gunMatrix: the blade's local matrix under the view-model root;
// root/tip: points on the blade in the blade's own space. boost brightens it (the contact freeze).
export function updateTrail(mesh, t, side, base, gunMatrix, root, tip, boost = 1) {
  const fade = t < 0.17 ? 1 : Math.max(0, 1 - (t - 0.17) / 0.12);
  if (t <= BLADE_COCK + 0.002 || fade <= 0) { mesh.visible = false; return; }
  mesh.visible = true;
  const t0 = Math.max(BLADE_COCK, t - WINDOW);
  const P = mesh.geometry.attributes.position, C = mesh.geometry.attributes.color;
  for (let i = 0; i < N; i++) {
    const k = i / (N - 1), s = t0 + (t - t0) * k; // k = 1 is now
    bladePose(s, side, pose);
    _p.set(base.x + pose[0], base.y + pose[1], base.z + pose[2]);
    _q.setFromEuler(_e.set(pose[3], pose[4], pose[5]));
    _m.compose(_p, _q, _one).multiply(gunMatrix);
    _a.copy(root).applyMatrix4(_m); _b.copy(tip).applyMatrix4(_m);
    P.setXYZ(i * 2, _a.x, _a.y, _a.z); P.setXYZ(i * 2 + 1, _b.x, _b.y, _b.z);
    const w = Math.pow(k, 1.6) * fade * boost * 0.8; // older slices fade out
    _c.copy(DEEP).lerp(EDGE, k).lerp(HOT, Math.pow(k, 4) * 0.8);
    C.setXYZ(i * 2, _c.r * w * 0.25, _c.g * w * 0.25, _c.b * w * 0.25); // dim toward the hilt
    C.setXYZ(i * 2 + 1, _c.r * w, _c.g * w, _c.b * w);
  }
  P.needsUpdate = true; C.needsUpdate = true;
}

// ---- world swoosh: a tapered crescent of hard light, for every swing other players see and for every cut
export function swooshMesh(radius, side, color = 0xff7a2a, sweep = 2.6) {
  const segs = 28, inner = radius * 0.62;
  const pos = [], col = [], idx = [], c = new THREE.Color(color), hot = new THREE.Color(0xfff0d0);
  for (let i = 0; i <= segs; i++) {
    const k = i / segs, a = -sweep / 2 + sweep * k, ri = inner + (radius - inner) * (1 - Math.pow(k, 0.7) * 0.85);
    pos.push(Math.cos(a) * ri, Math.sin(a) * ri, 0, Math.cos(a) * radius, Math.sin(a) * radius, 0);
    const w = Math.pow(k, 1.3), cc = c.clone().lerp(hot, Math.pow(k, 3) * 0.7);
    col.push(cc.r * w * 0.2, cc.g * w * 0.2, cc.b * w * 0.2, cc.r * w, cc.g * w, cc.b * w);
    if (i < segs) { const b = i * 2; idx.push(b, b + 1, b + 2, b + 1, b + 3, b + 2); }
  }
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3));
  g.setAttribute('color', new THREE.Float32BufferAttribute(col, 3));
  g.setIndex(idx);
  const m = new THREE.Mesh(g, new THREE.MeshBasicMaterial({ vertexColors: true, transparent: true, blending: THREE.AdditiveBlending, depthWrite: false, side: THREE.DoubleSide }));
  if (side < 0) m.scale.x = -1;
  return m;
}
