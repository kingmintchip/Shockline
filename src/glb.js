// Minimal GLB reader for the Blender exports (meshes, materials, node tree, rigid skins).
// Characters and guns use flat PBR colours; the maps add an albedo + normal map (stored once in TEXTURES).
import * as THREE from '../vendor/three.module.js';
import { ASSETS, TEXTURES } from './assets_data.js';

const COMP = { 5120: Int8Array, 5121: Uint8Array, 5122: Int16Array, 5123: Uint16Array, 5125: Uint32Array, 5126: Float32Array };
const SIZE = { SCALAR: 1, VEC2: 2, VEC3: 3, VEC4: 4, MAT4: 16 };
const cache = new Map();
const texCache = new Map();

// One shared THREE.Texture per image name (the maps all use the same set). Loads async; three uploads it once ready.
function texture(name, srgb) {
  const key = name + (srgb ? ':s' : ':l');
  if (texCache.has(key)) return texCache.get(key);
  const b64 = TEXTURES[name];
  if (!b64) return null;
  const img = new Image();
  const t = new THREE.Texture(img);
  img.onload = () => { t.needsUpdate = true; };
  img.src = 'data:image/jpeg;base64,' + b64;
  t.flipY = false; // glTF UV origin is top-left
  t.wrapS = t.wrapT = THREE.RepeatWrapping;
  t.colorSpace = srgb ? THREE.SRGBColorSpace : THREE.NoColorSpace;
  t.anisotropy = 8;
  texCache.set(key, t);
  return t;
}

function decode(b64) {
  const s = atob(b64), u = new Uint8Array(s.length);
  for (let i = 0; i < s.length; i++) u[i] = s.charCodeAt(i);
  return u;
}

// Parse once, keep geometry and materials so every instance shares them.
export function loadGLB(name) {
  if (cache.has(name)) return cache.get(name);
  const src = ASSETS[name];
  if (!src) throw new Error(`missing asset ${name}`);
  const u = decode(src), dv = new DataView(u.buffer);
  const jlen = dv.getUint32(12, true);
  const json = JSON.parse(new TextDecoder().decode(u.subarray(20, 20 + jlen)));
  const bstart = 20 + jlen + 8, blen = dv.getUint32(20 + jlen, true);
  const bin = u.buffer.slice(bstart, bstart + blen);

  const accessor = (i) => {
    const a = json.accessors[i], bv = json.bufferViews[a.bufferView], C = COMP[a.componentType], n = SIZE[a.type];
    const off = (bv.byteOffset || 0) + (a.byteOffset || 0);
    const stride = bv.byteStride || 0;
    if (!stride || stride === n * C.BYTES_PER_ELEMENT) return new C(bin.slice(off, off + a.count * n * C.BYTES_PER_ELEMENT));
    const out = new C(a.count * n), src2 = new C(bin, 0);
    for (let k = 0; k < a.count; k++) for (let c = 0; c < n; c++) out[k * n + c] = src2[(off + k * stride) / C.BYTES_PER_ELEMENT + c];
    return out;
  };

  const materials = (json.materials || []).map((m) => {
    const pbr = m.pbrMetallicRoughness || {};
    const bc = pbr.baseColorFactor || [1, 1, 1, 1];
    const mat = new THREE.MeshStandardMaterial({
      color: new THREE.Color().setRGB(bc[0], bc[1], bc[2]),
      metalness: pbr.metallicFactor ?? 1, roughness: pbr.roughnessFactor ?? 1,
    });
    if (m.emissiveFactor) {
      const s = m.extensions?.KHR_materials_emissive_strength?.emissiveStrength ?? 1;
      mat.emissive.setRGB(m.emissiveFactor[0], m.emissiveFactor[1], m.emissiveFactor[2]);
      // Blender exports glow as strength 2-ish; ACES in the game washes that to white, so scale it down a bit.
      mat.emissiveIntensity = Math.min(s, 2.5) * 0.7;
    }
    const texOf = (ref) => (ref ? json.images?.[json.textures?.[ref.index]?.source]?.name : null);
    const bn = texOf(pbr.baseColorTexture), nn = texOf(m.normalTexture);
    if (bn) mat.map = texture(bn, true);
    const en = texOf(m.emissiveTexture);
    if (en) { mat.emissiveMap = texture(en, true); if (!m.emissiveFactor) mat.emissive.setRGB(1, 1, 1); }
    if (nn) { mat.normalMap = texture(nn, false); const s = m.normalTexture.scale ?? 1; mat.normalScale.set(s, s); }
    if (m.alphaMode === 'BLEND') { mat.transparent = true; mat.opacity = bc[3]; mat.depthWrite = false; }
    if (m.doubleSided) mat.side = THREE.DoubleSide;
    mat.name = m.name || '';
    return mat;
  });

  const meshes = (json.meshes || []).map((me) => me.primitives.map((p) => {
    const g = new THREE.BufferGeometry();
    g.setAttribute('position', new THREE.BufferAttribute(accessor(p.attributes.POSITION), 3));
    if (p.attributes.NORMAL !== undefined) g.setAttribute('normal', new THREE.BufferAttribute(accessor(p.attributes.NORMAL), 3));
    if (p.attributes.TEXCOORD_0 !== undefined) g.setAttribute('uv', new THREE.BufferAttribute(accessor(p.attributes.TEXCOORD_0), 2));
    if (p.attributes.JOINTS_0 !== undefined) g.userData.joints = accessor(p.attributes.JOINTS_0);
    if (p.indices !== undefined) g.setIndex(new THREE.BufferAttribute(accessor(p.indices), 1));
    if (!g.attributes.normal) g.computeVertexNormals();
    return { geometry: g, material: materials[p.material ?? 0] || new THREE.MeshStandardMaterial() };
  }));

  // world matrices (glTF space) for every node
  const world = new Array(json.nodes.length);
  const local = (n) => {
    const m = new THREE.Matrix4();
    if (n.matrix) return m.fromArray(n.matrix);
    const t = n.translation || [0, 0, 0], r = n.rotation || [0, 0, 0, 1], s = n.scale || [1, 1, 1];
    return m.compose(new THREE.Vector3(...t), new THREE.Quaternion(...r), new THREE.Vector3(...s));
  };
  const parent = new Array(json.nodes.length).fill(-1);
  json.nodes.forEach((n, i) => (n.children || []).forEach((c) => (parent[c] = i)));
  const walk = (i, pm) => { world[i] = pm.clone().multiply(local(json.nodes[i])); (json.nodes[i].children || []).forEach((c) => walk(c, world[i])); };
  json.nodes.forEach((n, i) => { if (parent[i] < 0) walk(i, new THREE.Matrix4()); });

  const res = { json, materials, meshes, world, parent, local, accessor };
  cache.set(name, res);
  return res;
}

// A fresh Object3D tree for a static asset (guns, helmets, maps). Geometry and materials are shared.
// Every node keeps its glTF name, so sockets like Socket_Muzzle can be found with getObjectByName.
export function instance(name) {
  const A = loadGLB(name), J = A.json;
  const build = (i) => {
    const n = J.nodes[i];
    let o;
    if (n.mesh !== undefined && !n.skin) {
      o = new THREE.Group();
      for (const p of A.meshes[n.mesh]) {
        const m = new THREE.Mesh(p.geometry, p.material); m.castShadow = true; m.receiveShadow = true; o.add(m);
      }
    } else o = new THREE.Object3D();
    o.name = n.name || '';
    A.local(n).decompose(o.position, o.quaternion, o.scale);
    for (const c of n.children || []) o.add(build(c));
    return o;
  };
  const root = new THREE.Group();
  J.nodes.forEach((n, i) => { if (A.parent[i] < 0) root.add(build(i)); });
  return root;
}
