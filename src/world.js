// Arena geometry, collision (axis-aligned boxes) and bot navigation graph.
import * as THREE from '../vendor/three.module.js';

const TEX = 2; // metres per texture tile

function panelTexture(base, line, { size = 128, div = 2, noise = 10, stripe = null } = {}) {
  const c = document.createElement('canvas'); c.width = c.height = size;
  const g = c.getContext('2d');
  g.fillStyle = base; g.fillRect(0, 0, size, size);
  const img = g.getImageData(0, 0, size, size);
  for (let i = 0; i < img.data.length; i += 4) {
    const n = (Math.random() - 0.5) * noise;
    img.data[i] += n; img.data[i + 1] += n; img.data[i + 2] += n;
  }
  g.putImageData(img, 0, 0);
  g.strokeStyle = line; g.lineWidth = 3; g.strokeRect(1.5, 1.5, size - 3, size - 3);
  g.lineWidth = 1; g.globalAlpha = 0.45;
  for (let i = 1; i < div; i++) {
    const p = (i * size) / div;
    g.beginPath(); g.moveTo(p, 0); g.lineTo(p, size); g.moveTo(0, p); g.lineTo(size, p); g.stroke();
  }
  g.globalAlpha = 1;
  if (stripe) { g.fillStyle = stripe; g.fillRect(0, size * 0.44, size, size * 0.12); }
  const t = new THREE.CanvasTexture(c);
  t.wrapS = t.wrapT = THREE.RepeatWrapping;
  t.colorSpace = THREE.SRGBColorSpace;
  t.anisotropy = 4;
  return t;
}

function scaleBoxUVs(geo, w, h, d) {
  const uv = geo.attributes.uv;
  const dims = [[d, h], [d, h], [w, d], [w, d], [w, h], [w, h]];
  for (let f = 0; f < 6; f++) for (let k = 0; k < 4; k++) {
    const i = f * 4 + k;
    uv.setXY(i, (uv.getX(i) * dims[f][0]) / TEX, (uv.getY(i) * dims[f][1]) / TEX);
  }
}

export function makeSky(radius = 300) {
  // Retro-future sunset: violet zenith, magenta band, orange horizon, striped sun.
  const geo = new THREE.SphereGeometry(radius, 32, 16);
  const mat = new THREE.ShaderMaterial({
    side: THREE.BackSide, depthWrite: false, fog: false,
    uniforms: { sunDir: { value: new THREE.Vector3(1, 0.12, -0.15).normalize() } },
    vertexShader: `varying vec3 vDir; void main(){ vDir = normalize(position); gl_Position = projectionMatrix * modelViewMatrix * vec4(position,1.0); }`,
    fragmentShader: `
      varying vec3 vDir; uniform vec3 sunDir;
      void main(){
        float h = vDir.y;
        vec3 zen = vec3(0.10,0.05,0.25), mid = vec3(0.55,0.18,0.55), hor = vec3(1.0,0.55,0.30), below = vec3(0.12,0.06,0.18);
        vec3 col = h > 0.0 ? mix(hor, mix(mid, zen, smoothstep(0.15,0.7,h)), smoothstep(0.0,0.18,h)) : mix(hor*0.6, below, smoothstep(0.0,0.2,-h));
        float s = dot(vDir, sunDir);
        float disc = smoothstep(0.985, 0.988, s);
        float bands = step(0.5, fract((vDir.y - sunDir.y) * 60.0)) + step(sunDir.y + 0.02, vDir.y);
        col = mix(col, mix(vec3(1.0,0.85,0.35), vec3(1.0,0.35,0.55), smoothstep(0.15,-0.02,vDir.y - sunDir.y + 0.05)), disc * clamp(bands,0.0,1.0));
        col += vec3(1.0,0.5,0.4) * pow(max(s,0.0), 24.0) * 0.35;
        gl_FragColor = vec4(col, 1.0);
      }`,
  });
  return new THREE.Mesh(geo, mat);
}

export class World {
  constructor(scene) {
    this.scene = scene;
    this.boxes = [];
    this.spawns = [];
    this.pickupSpots = [];
    this._q = [];
    this.mats = {
      floor: new THREE.MeshStandardMaterial({ map: panelTexture('#3b3550', '#241f33', { div: 2 }), roughness: 0.85, metalness: 0.1 }),
      wall: new THREE.MeshStandardMaterial({ map: panelTexture('#e8dcc4', '#b8a888', { div: 1, stripe: '#d9773a' }), roughness: 0.6, metalness: 0.05 }),
      panel: new THREE.MeshStandardMaterial({ map: panelTexture('#d9cfb8', '#a99b80', { div: 2 }), roughness: 0.55, metalness: 0.1 }),
      chrome: new THREE.MeshStandardMaterial({ color: 0xcfd6e0, roughness: 0.18, metalness: 0.95 }),
      orange: new THREE.MeshStandardMaterial({ map: panelTexture('#d9773a', '#9c4f22', { div: 1 }), roughness: 0.5, metalness: 0.2 }),
      teal: new THREE.MeshStandardMaterial({ map: panelTexture('#2a9d9a', '#1b6664', { div: 1 }), roughness: 0.5, metalness: 0.2 }),
      crate: new THREE.MeshStandardMaterial({ map: panelTexture('#5a5f6e', '#30333d', { div: 2, stripe: '#e0b030' }), roughness: 0.7, metalness: 0.3 }),
      ramp: new THREE.MeshStandardMaterial({ map: panelTexture('#8a7f9e', '#5a5070', { div: 4 }), roughness: 0.8, metalness: 0.1 }),
      neonPink: new THREE.MeshStandardMaterial({ color: 0x000000, emissive: 0xff3fb4, emissiveIntensity: 2.2 }),
      neonCyan: new THREE.MeshStandardMaterial({ color: 0x000000, emissive: 0x3ff6ff, emissiveIntensity: 2.2 }),
      neonOrange: new THREE.MeshStandardMaterial({ color: 0x000000, emissive: 0xff8a2a, emissiveIntensity: 2.2 }),
    };
    this.build();
    this.buildNav();
  }

  addBox(cx, y0, cz, w, h, d, mat, opts = {}) {
    if (opts.collide !== false) {
      this.boxes.push(new THREE.Box3(new THREE.Vector3(cx - w / 2, y0, cz - d / 2), new THREE.Vector3(cx + w / 2, y0 + h, cz + d / 2)));
    }
    if (!mat) return null;
    const geo = new THREE.BoxGeometry(w, h, d);
    scaleBoxUVs(geo, w, h, d);
    const m = new THREE.Mesh(geo, mat);
    m.position.set(cx, y0 + h / 2, cz);
    m.castShadow = opts.shadow !== false; m.receiveShadow = true;
    this.scene.add(m);
    return m;
  }

  neon(cx, y, cz, w, d, mat) { // thin glowing strip, no collision
    this.addBox(cx, y, cz, w, 0.08, d, mat, { collide: false, shadow: false });
  }

  // Ramp along one axis: bottom at `from`, top at `to`. Visual wedge + invisible stair colliders.
  addRamp(axis, from, to, across, width, y0, y1, mat) {
    const L = Math.abs(to - from), rise = y1 - y0, s = Math.sign(to - from);
    const shape = new THREE.Shape();
    shape.moveTo(0, 0); shape.lineTo(L, 0); shape.lineTo(L, rise); shape.lineTo(0, 0);
    const geo = new THREE.ExtrudeGeometry(shape, { depth: width, bevelEnabled: false });
    geo.translate(-L / 2, 0, -width / 2);
    const uv = geo.attributes.uv;
    for (let i = 0; i < uv.count; i++) uv.setXY(i, uv.getX(i) / TEX, uv.getY(i) / TEX);
    const mesh = new THREE.Mesh(geo, mat);
    const dx = axis === 'x' ? s : 0, dz = axis === 'z' ? s : 0;
    mesh.rotation.y = Math.atan2(-dz, dx);
    const mid = (from + to) / 2;
    mesh.position.set(axis === 'x' ? mid : across, y0, axis === 'z' ? mid : across);
    mesh.castShadow = true; mesh.receiveShadow = true;
    this.scene.add(mesh);
    const n = Math.ceil(rise / 0.2);
    for (let k = 1; k <= n; k++) {
      const a0 = from + (s * L * (k - 1)) / n, a1 = from + (s * L * k) / n;
      const lo = Math.min(a0, a1), hi = Math.max(a0, a1), top = y0 + (rise * (k - 0.5)) / n;
      const min = axis === 'x' ? new THREE.Vector3(lo, y0, across - width / 2) : new THREE.Vector3(across - width / 2, y0, lo);
      const max = axis === 'x' ? new THREE.Vector3(hi, top, across + width / 2) : new THREE.Vector3(across + width / 2, top, hi);
      this.boxes.push(new THREE.Box3(min, max));
    }
  }

  build() {
    const M = this.mats;
    // floor + outer walls
    this.addBox(0, -1, 0, 74, 1, 50, M.floor, { shadow: false });
    this.addBox(0, 0, -24.5, 74, 9, 1, M.wall);
    this.addBox(0, 0, 24.5, 74, 9, 1, M.wall);
    this.addBox(-36.5, 0, 0, 1, 9, 50, M.wall);
    this.addBox(36.5, 0, 0, 1, 9, 50, M.wall);
    // neon strip along the top of the long walls
    this.neon(0, 8.2, -23.95, 72, 0.12, M.neonPink);
    this.neon(0, 8.2, 23.95, 72, 0.12, M.neonPink);

    // ---- center: raised platform with two ramps, rail gun on top
    this.addBox(0, 0, 0, 8, 2.5, 8, M.panel);
    this.addBox(0, 2.5, 0, 8.2, 0.12, 8.2, M.chrome, { collide: false });
    this.addRamp('z', -12, -4, 0, 3, 0, 2.5, M.ramp);
    this.addRamp('z', 12, 4, 0, 3, 0, 2.5, M.ramp);
    this.addBox(-3.7, 2.5, 0, 0.5, 1.0, 4, M.chrome);
    this.addBox(3.7, 2.5, 0, 0.5, 1.0, 4, M.chrome);
    this.neon(-3.7, 3.5, 0, 0.52, 4, M.neonCyan);
    this.neon(3.7, 3.5, 0, 0.52, 4, M.neonCyan);
    // halo ring of light at the base of the centre (decorative)
    this.neon(0, 0.02, -4.1, 8, 0.15, M.neonCyan);
    this.neon(0, 0.02, 4.1, 8, 0.15, M.neonCyan);

    // side lanes: walls with a doorway
    for (const sz of [-1, 1]) {
      this.addBox(-5.25, 0, sz * 15, 7.5, 2.2, 0.8, M.panel);
      this.addBox(5.25, 0, sz * 15, 7.5, 2.2, 0.8, M.panel);
      this.neon(-5.25, 2.2, sz * 15, 7.5, 0.82, M.neonOrange);
      this.neon(5.25, 2.2, sz * 15, 7.5, 0.82, M.neonOrange);
      // small cover blocks in the side lanes
      this.addBox(-6, 0, sz * 20, 1.6, 1.3, 1.6, M.crate);
      this.addBox(6, 0, sz * 20, 1.6, 1.3, 1.6, M.crate);
    }

    // ---- mirrored bases
    for (const s of [-1, 1]) {
      const trim = s < 0 ? M.orange : M.teal;
      const glow = s < 0 ? M.neonOrange : M.neonCyan;
      // deck
      this.addBox(s * 29, 0, 0, 14, 3, 20, M.panel);
      this.addBox(s * 22.1, 0, 0, 0.3, 3, 20, trim, { collide: false });
      this.neon(s * 22.05, 2.9, 0, 0.32, 20, glow);
      // bunker on deck
      this.addBox(s * 33, 3, 0, 6, 3.5, 8, trim);
      this.addBox(s * 33, 6.5, 0, 6.4, 0.25, 8.4, M.chrome, { collide: false });
      // deck lip cover
      this.addBox(s * 22.6, 3, 0, 0.6, 1.1, 6, M.chrome);
      // ramps up to the deck
      this.addRamp('x', s * 14, s * 22, -8.5, 3, 0, 3, M.ramp);
      this.addRamp('x', s * 14, s * 22, 8.5, 3, 0, 3, M.ramp);
      // mid cover wall (jumpable)
      this.addBox(s * 16, 0, 0, 0.8, 1.3, 6, M.chrome);
      // pillars
      for (const pz of [-6, 6]) {
        this.addBox(s * 10, 0, pz, 2, 6, 2, trim);
        this.neon(s * 10, 6, pz, 2.02, 2.02, glow);
      }
      // crate stairs to the deck from the corners
      for (const sz of [-1, 1]) {
        this.addBox(s * 25, 0, sz * 14.5, 2, 1.2, 2, M.crate);
        this.addBox(s * 27, 0, sz * 11.25, 2, 2.4, 2.5, M.crate);
        this.addBox(s * 18, 0, sz * 19, 2.4, 2, 2.4, M.crate);
        this.addBox(s * 16.1, 0, sz * 19, 1.0, 1.0, 1.4, M.crate); // v0.3.1: step so you can climb onto the marksman crate (2 m is above the 1.9 m jump)
      }
      // spawns (yaw faces the centre)
      for (const [x, y, z] of [[s * 27, 3, -6.5], [s * 27, 3, 6.5], [s * 34.5, 3, -7], [s * 34.5, 3, 7], [s * 31, 0, -21], [s * 31, 0, 21], [s * 13, 0, 0], [s * 21, 0, -15], [s * 21, 0, 15]]) {
        this.spawns.push({ pos: new THREE.Vector3(x, y, z), yaw: Math.atan2(x, z) });
      }
      this.pickupSpots.push({ kind: 'weapon', weapon: 'arc', pos: new THREE.Vector3(s * 26.5, 3, 0), respawn: 30 });
      this.pickupSpots.push({ kind: 'weapon', weapon: 'carbine', pos: new THREE.Vector3(s * 13, 0, -3), respawn: 25 });
      this.pickupSpots.push({ kind: 'weapon', weapon: 'marksman', pos: new THREE.Vector3(s * 18, 2, -19), respawn: 40 }); // v0.3: on the corner crate
      this.pickupSpots.push({ kind: 'health', pos: new THREE.Vector3(s * 33, 0, -19), respawn: 30 });
      this.pickupSpots.push({ kind: 'health', pos: new THREE.Vector3(s * 33, 0, 19), respawn: 30 });
      this.pickupSpots.push({ kind: 'grenade', pos: new THREE.Vector3(s * 6, 0, -11), respawn: 20 });
      this.pickupSpots.push({ kind: 'grenade', pos: new THREE.Vector3(s * 6, 0, 11), respawn: 20 });
    }
    this.pickupSpots.push({ kind: 'weapon', weapon: 'rail', pos: new THREE.Vector3(0, 2.5, 0), respawn: 60 });
    this.pickupSpots.push({ kind: 'weapon', weapon: 'scatter', pos: new THREE.Vector3(0, 0, -19.5), respawn: 45 });
    this.pickupSpots.push({ kind: 'weapon', weapon: 'orb', pos: new THREE.Vector3(0, 0, 19.5), respawn: 60 });  // v0.3: one side gets the new Bounce Orb
  }

  // ---------- collision queries
  query(minx, miny, minz, maxx, maxy, maxz) {
    const out = this._q; out.length = 0;
    for (const b of this.boxes) {
      if (b.max.x > minx && b.min.x < maxx && b.max.y > miny && b.min.y < maxy && b.max.z > minz && b.min.z < maxz) out.push(b);
    }
    return out;
  }

  // nearest box hit along a ray, or Infinity
  raycast(ray, maxT) {
    let best = maxT; const hit = this._hp || (this._hp = new THREE.Vector3());
    let normal = null;
    for (const b of this.boxes) {
      if (ray.intersectBox(b, hit)) {
        const t = hit.distanceTo(ray.origin);
        if (t < best) { best = t; normal = b; }
      }
    }
    return { t: best, box: normal };
  }

  los(a, b) {
    const ray = this._ray || (this._ray = new THREE.Ray());
    const d = a.distanceTo(b);
    ray.origin.copy(a); ray.direction.subVectors(b, a).normalize();
    return this.raycast(ray, d).t >= d - 0.05;
  }

  // ---------- navigation
  occupied(x, h, z, r) { return this.query(x - r, h + 0.56, z - r, x + r, h + 1.75, z + r).length > 0; }

  groundAt(x, z, ymax, r) {
    let best = -Infinity;
    for (const b of this.boxes) {
      if (x > b.min.x && x < b.max.x && z > b.min.z && z < b.max.z && b.max.y <= ymax + 0.001 && b.max.y > best) {
        if (!this.occupied(x, b.max.y, z, r)) best = b.max.y;
      }
    }
    return best;
  }

  walkable(a, b, maxStep) {
    const dist = Math.hypot(b.x - a.x, b.z - a.z);
    const n = Math.ceil(dist / 0.35);
    let y = a.y;
    for (let i = 1; i <= n; i++) {
      const t = i / n;
      const g = this.groundAt(a.x + (b.x - a.x) * t, a.z + (b.z - a.z) * t, y + maxStep, 0.33);
      if (g === -Infinity) return false;
      y = g;
    }
    return Math.abs(y - b.y) < 0.25;
  }

  buildNav() {
    const cell = 2, nodes = [], grid = new Map();
    const key = (i, j) => i * 1000 + j;
    for (let i = 0, x = -35; x <= 35; x += cell, i++) {
      for (let j = 0, z = -23; z <= 23; z += cell, j++) {
        const tops = new Set();
        for (const b of this.boxes) if (x > b.min.x && x < b.max.x && z > b.min.z && z < b.max.z) tops.add(b.max.y);
        for (const h of tops) {
          if (h > 6 || this.occupied(x, h, z, 0.42)) continue;
          const node = { id: nodes.length, x, y: h, z, i, j, links: [] };
          nodes.push(node);
          const k = key(i, j); if (!grid.has(k)) grid.set(k, []); grid.get(k).push(node);
        }
      }
    }
    for (const a of nodes) {
      for (let di = -1; di <= 1; di++) for (let dj = -1; dj <= 1; dj++) {
        if (!di && !dj) continue;
        const list = grid.get(key(a.i + di, a.j + dj)); if (!list) continue;
        for (const b of list) {
          const d = Math.hypot(b.x - a.x, b.y - a.y, b.z - a.z);
          if (this.walkable(a, b, 0.6)) a.links.push({ to: b.id, cost: d });
          else if (b.y - a.y > 0.6 && b.y - a.y < 1.5 && this.walkable(a, b, 1.5)) a.links.push({ to: b.id, cost: d + 2, jump: true });
        }
      }
    }
    this.nodes = nodes;
  }

  nearestNode(p) {
    let best = null, bd = Infinity;
    for (const n of this.nodes) {
      const dy = n.y - p.y;
      if (dy > 1.0 || dy < -2.5) continue;
      const d = (n.x - p.x) ** 2 + (n.z - p.z) ** 2 + dy * dy * 4;
      if (d < bd) { bd = d; best = n; }
    }
    return best;
  }

  findPath(start, goal) {
    if (!start || !goal) return null;
    const N = this.nodes, g = new Map([[start.id, 0]]), came = new Map(), closed = new Set();
    const h = (n) => Math.hypot(n.x - goal.x, n.y - goal.y, n.z - goal.z);
    const open = [{ id: start.id, f: h(start) }];
    while (open.length) {
      let bi = 0;
      for (let i = 1; i < open.length; i++) if (open[i].f < open[bi].f) bi = i;
      const cur = open.splice(bi, 1)[0];
      if (cur.id === goal.id) {
        const path = [cur.id]; let c = cur.id;
        while (came.has(c)) { c = came.get(c); path.push(c); }
        return path.reverse();
      }
      if (closed.has(cur.id)) continue;
      closed.add(cur.id);
      const gc = g.get(cur.id);
      for (const l of N[cur.id].links) {
        if (closed.has(l.to)) continue;
        const ng = gc + l.cost;
        if (ng < (g.get(l.to) ?? Infinity)) {
          g.set(l.to, ng); came.set(l.to, cur.id);
          open.push({ id: l.to, f: ng + h(N[l.to]) });
        }
      }
    }
    return null;
  }
}
