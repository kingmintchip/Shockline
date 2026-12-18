// Railing check: every railing you can see in a map must stop you (standing rule for every map, now and later).
//
//   node tools/qa/rails.mjs            check every map, exit 1 on any railing without collision
//   node tools/qa/rails.mjs relay      check one map
//
// A railing is any mesh in art/export/godot/maps/<map>_blockout.glb whose name matches RAILING in src/config.js
// (Rails, RampRails, Balustrades, Banister, Fence, Guard...). Every vertex of it must sit inside, or within 4 cm of, a
// collision box in art/export/web/<map>_level.json. build_map.py makes those boxes: next to each railing mesh, add a
// lv.slab("<Part>-col", ..., visual=False) from the walkway up to the top bar. If a railing would block a route, cut a
// gap in the mesh and its box together, or take the railing out; never leave the mesh without the box.
//
// It also warns (no failure) where a railing box stands across a walkway that carries on at the same height on the
// other side, since that usually means the railing blocks a route the map meant to keep open.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const { RAILING } = await import(pathToFileURL(path.join(root, 'src/config.js')).href);
const TOL = 0.04;
const MAPS = ['relay', 'spindle', 'cistern', 'confetti', 'halcyon', 'starlite', 'coralline', 'kosmograd', 'gunmetal', 'whirligig', 'lumen', 'palmside'];
const maps = process.argv.slice(2).length ? process.argv.slice(2) : MAPS;

// ---- minimal GLB reader: node names, TRS/matrix transforms, POSITION accessors
function readGlb(file) {
  const b = fs.readFileSync(file);
  const jl = b.readUInt32LE(12), json = JSON.parse(b.subarray(20, 20 + jl).toString('utf8'));
  const bin = b.subarray(20 + jl + 8);
  return { json, bin };
}
const mul = (a, b) => { const o = new Array(16).fill(0); for (let c = 0; c < 4; c++) for (let r = 0; r < 4; r++) for (let k = 0; k < 4; k++) o[c * 4 + r] += a[k * 4 + r] * b[c * 4 + k]; return o; };
function local(n) {
  if (n.matrix) return n.matrix;
  const [tx, ty, tz] = n.translation || [0, 0, 0], [x, y, z, w] = n.rotation || [0, 0, 0, 1], [sx, sy, sz] = n.scale || [1, 1, 1];
  return [(1 - 2 * (y * y + z * z)) * sx, 2 * (x * y + z * w) * sx, 2 * (x * z - y * w) * sx, 0,
    2 * (x * y - z * w) * sy, (1 - 2 * (x * x + z * z)) * sy, 2 * (y * z + x * w) * sy, 0,
    2 * (x * z + y * w) * sz, 2 * (y * z - x * w) * sz, (1 - 2 * (x * x + y * y)) * sz, 0, tx, ty, tz, 1];
}
function railingVerts({ json, bin }) {
  const out = []; // [name, x, y, z]
  const visit = (i, parent, inherited) => {
    const n = json.nodes[i], m = mul(parent, local(n)), name = n.name || '';
    const mesh = n.mesh != null ? json.meshes[n.mesh] : null;
    const isRail = inherited || RAILING.test(name) || (mesh && RAILING.test(mesh.name || ''));
    if (mesh && isRail) {
      for (const p of mesh.primitives) {
        const acc = json.accessors[p.attributes.POSITION], bv = json.bufferViews[acc.bufferView];
        const stride = bv.byteStride || 12, off = (bv.byteOffset || 0) + (acc.byteOffset || 0);
        for (let k = 0; k < acc.count; k++) {
          const x = bin.readFloatLE(off + k * stride), y = bin.readFloatLE(off + k * stride + 4), z = bin.readFloatLE(off + k * stride + 8);
          out.push([name, m[0] * x + m[4] * y + m[8] * z + m[12], m[1] * x + m[5] * y + m[9] * z + m[13], m[2] * x + m[6] * y + m[10] * z + m[14]]);
        }
      }
    }
    for (const c of n.children || []) visit(c, m, isRail);
  };
  const I = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1];
  for (const i of json.scenes[json.scene || 0].nodes) visit(i, I, false);
  return out;
}

let failed = 0;
for (const map of maps) {
  const level = JSON.parse(fs.readFileSync(path.join(root, 'art/export/web', `${map}_level.json`), 'utf8'));
  const boxes = level.cols.map((c) => ({ part: c.part, x0: c.x0, x1: c.x1, z0: c.z0, z1: c.z1, b: c.b, t: Math.max(...c.tops), lo: Math.min(...c.tops) }));
  const verts = railingVerts(readGlb(path.join(root, 'art/export/godot/maps', `${map}_blockout.glb`)));
  const inside = (x, y, z) => boxes.some((c) => x > c.x0 - TOL && x < c.x1 + TOL && z > c.z0 - TOL && z < c.z1 + TOL && y > c.b - TOL && y < c.t + TOL);
  const bad = new Map();
  for (const [name, x, y, z] of verts) {
    if (inside(x, y, z)) continue;
    const k = `${name} near (${x.toFixed(1)}, ${y.toFixed(1)}, ${z.toFixed(1)})`;
    const cell = `${name}:${Math.round(x / 2)}:${Math.round(z / 2)}`;
    if (!bad.has(cell)) bad.set(cell, k);
  }
  // warn: a railing box across a walkway that continues at the same height just beyond it
  const rails = boxes.filter((c) => RAILING.test(c.part));
  const ramps = boxes.filter((c) => c.t - c.lo >= 0.01);
  const onRamp = (x, z) => ramps.some((c) => x > c.x0 && x < c.x1 && z > c.z0 && z < c.z1);
  // flat floors only; a spot over a ramp's footprint (the floor runs on under it) is the ramp, not a walkway
  const floors = boxes.filter((c) => !RAILING.test(c.part) && c.t - c.lo < 0.01);
  const warns = [];
  for (const r of rails) {
    const alongX = r.x1 - r.x0 >= r.z1 - r.z0, len = alongX ? r.x1 - r.x0 : r.z1 - r.z0;
    for (let f = 0.5; f < len; f += 1) {
      const u = (alongX ? r.x0 : r.z0) + f;
      for (const side of [-1, 1]) {
        const off = side * 0.6, x = alongX ? u : (r.x0 + r.x1) / 2 + off, z = alongX ? (r.z0 + r.z1) / 2 + off : u;
        const at = floors.filter((c) => x > c.x0 && x < c.x1 && z > c.z0 && z < c.z1 && Math.abs(c.t - r.b) < 0.3).length;
        const other = floors.filter((c) => { const x2 = alongX ? u : (r.x0 + r.x1) / 2 - off, z2 = alongX ? (r.z0 + r.z1) / 2 - off : u; return x2 > c.x0 && x2 < c.x1 && z2 > c.z0 && z2 < c.z1 && Math.abs(c.t - r.b) < 0.3; }).length;
        const x2 = alongX ? u : (r.x0 + r.x1) / 2 - off, z2 = alongX ? (r.z0 + r.z1) / 2 - off : u;
        if (at && other && !onRamp(x, z) && !onRamp(x2, z2)) { warns.push(`${r.part} at (${x.toFixed(1)}, ${r.b.toFixed(1)}, ${z.toFixed(1)}) has walkway at the same height on both sides`); f = len; break; }
      }
    }
  }
  const n = new Set(verts.map((v) => v[0])).size;
  if (bad.size) {
    failed++;
    console.log(`FAIL ${map}: ${bad.size} railing spot(s) with no collision`);
    for (const s of [...bad.values()].slice(0, 12)) console.log(`  ${s}`);
  } else console.log(`ok   ${map}: ${n} railing mesh(es), ${verts.length} vertices, all inside ${rails.length} railing box(es)`);
  for (const w of warns) console.log(`  warn ${w}`);
}
process.exit(failed ? 1 : 0);
