// Runs inside the game page (loaded by tools/qa/run.mjs). Plays one bot match with window.__step and watches
// every entity for things that look like bugs. Returns plain data: findings, stats and per-tick timing.
// Each finding: { kind, severity: 'bug' | 'warn', who, x, y, z, t, tick, detail }
window.__qaRun = function qaRun(opts) {
  const G = window.__shockline, world = window.__world;
  const TICK = 1 / 60, SAMPLE = 30;               // check positions every half second
  const maxTicks = Math.round(opts.seconds / TICK);
  const findings = [], seen = new Set();
  let tick = 0;
  const add = (f, onceKey) => {
    if (onceKey) { if (seen.has(onceKey)) return; seen.add(onceKey); }
    findings.push({ ...f, t: +G.time.toFixed(2), tick, x: +f.x.toFixed(2), y: +f.y.toFixed(2), z: +f.z.toFixed(2) });
  };

  // Lowest standable surface and the arena's footprint, for "fell through the floor" and "left the map".
  let floor = Infinity;
  for (const b of world.boxes) floor = Math.min(floor, b.max.y);
  const hx = world.size[0] / 2 + 3, hz = world.size[1] / 2 + 3;

  // ---- static check: can the navigation graph reach every spawn and pickup?
  const nodes = world.nodes, comp = new Int32Array(nodes.length).fill(-1), sizes = [];
  for (const n of nodes) {
    if (comp[n.id] >= 0) continue;
    const c = sizes.length; let size = 0; const stack = [n.id]; comp[n.id] = c;
    while (stack.length) { const id = stack.pop(); size++; for (const l of nodes[id].links) if (comp[l.to] < 0) { comp[l.to] = c; stack.push(l.to); } }
    sizes.push(size);
  }
  // links are one-way (drops), so also check the way back: a pocket you can drop into but not walk out of
  const main = sizes.indexOf(Math.max(...sizes));
  const back = new Array(nodes.length).fill(null).map(() => []);
  for (const n of nodes) for (const l of n.links) back[l.to].push(n.id);
  const reachesMain = new Uint8Array(nodes.length);
  const mainIds = nodes.filter((n) => comp[n.id] === main).map((n) => n.id);
  { const stack = [...mainIds]; for (const id of stack) reachesMain[id] = 1; while (stack.length) { const id = stack.pop(); for (const f of back[id]) if (!reachesMain[f]) { reachesMain[f] = 1; stack.push(f); } } }
  const islands = new Map(), pockets = new Map(); // component -> spots on it
  const mids = new Map();
  const midOf = (c) => {
    if (!mids.has(c)) { const ns = nodes.filter((n) => comp[n.id] === c); mids.set(c, ns.reduce((a, n) => (a.x += n.x / ns.length, a.y += n.y / ns.length, a.z += n.z / ns.length, a), { x: 0, y: 0, z: 0 })); }
    return mids.get(c);
  };
  // which cut-off area a position is in (null if it's on the main map), so bots trapped there group with it
  const islandAt = (pos) => { const n = world.nearestNode(pos); if (!n || comp[n.id] === main) return null; const m = midOf(comp[n.id]); return `${Math.round(m.x)}_${Math.round(m.z)}`; };
  const navCheck = (label, pos) => {
    const n = world.nearestNode(pos);
    if (!n) add({ kind: 'nav-missing', severity: 'bug', who: label, ...pos, detail: `No walkable navigation point near the ${label}. Bots can't path here.` });
    else if (comp[n.id] !== main) { const c = comp[n.id]; if (!islands.has(c)) islands.set(c, []); islands.get(c).push(label); }
    else if (!reachesMain[n.id]) { if (!pockets.has(n.id)) pockets.set(n.id, []); pockets.get(n.id).push(label); }
  };
  world.spawns.forEach((s, i) => navCheck(`spawn ${i + 1}${s.team ? ` (${s.team})` : ''}`, s.pos));
  world.pickupSpots.forEach((p) => navCheck(`${p.weapon || p.kind} pickup`, p.pos));
  for (const [c, labels] of islands) {
    const ns = nodes.filter((n) => comp[n.id] === c), mid = midOf(c);
    const xs = ns.map((n) => n.x), zs = ns.map((n) => n.z);
    add({ kind: 'nav-island', severity: 'bug', who: labels.join(', '), ...mid, island: `${Math.round(mid.x)}_${Math.round(mid.z)}`, area: [Math.min(...xs), Math.max(...xs), Math.min(...zs), Math.max(...zs)],
      detail: `An area (x ${Math.min(...xs)} to ${Math.max(...xs)}, z ${Math.min(...zs)} to ${Math.max(...zs)}) is cut off from the rest of the bots' walking routes. On it: ${labels.join(', ')}. Bots can't walk there, or out of it if they spawn there. Bot routes include hops up to 1.5 m, drops, lifts and jump pads (world.js buildNav), so this needs a way in that none of those covers.` });
  }
  for (const [id, labels] of pockets) add({ kind: 'nav-pocket', severity: 'bug', who: labels.join(', '), x: nodes[id].x, y: nodes[id].y, z: nodes[id].z, detail: `Bots can walk to ${labels.join(', ')} but have no walkable way back out.` });
  return runMatch();

  function runMatch() {
    const track = new Map(); // entity -> { win: [{t, x, z, intent}], life: {...}, wallT }
    const tickMs = []; let worst = { ms: 0, t: 0 };
    let lastKillT = 0, spawnDeaths = 0, deaths = 0, lastDeaths = 0, ended = false, error = null;
    let t = 0;
    for (t = 1; t <= maxTicks; t++) {
      tick = t; const t0 = performance.now();
      try { window.__step(1); } catch (err) { error = String(err && err.stack || err); break; }
      const ms = performance.now() - t0; tickMs.push(ms);
      if (ms > worst.ms) worst = { ms, t: G.time };
      if (G.state !== 'playing') { ended = true; break; }
      checkTick();
      if (t % SAMPLE === 0) sample();
    }
    // a match that ran past its time limit without ending is stuck
    const limit = opts.timeLimit;
    if (!ended && !error && G.time > limit + 5) add({ kind: 'match-never-ended', severity: 'bug', who: 'match', x: 0, y: 0, z: 0, detail: `Still playing ${G.time.toFixed(0)} s in, past the ${limit} s time limit.` });
    if (error) add({ kind: 'exception', severity: 'bug', who: 'sim', x: 0, y: 0, z: 0, detail: error.split('\n').slice(0, 4).join(' | ') });
    tickMs.sort((a, b) => a - b);
    const pct = (q) => +(tickMs[Math.min(tickMs.length - 1, Math.floor(tickMs.length * q))] || 0).toFixed(3);
    const pickups = G.pickups.filter((p) => !p.dropped).map((p) => ({ label: `${p.weapon || p.kind} pickup`, x: p.base.x, y: p.base.y, z: p.base.z, taken: p.taken || 0 }));
    return {
      findings, pickups,
      stats: {
        simSeconds: +G.time.toFixed(1), ended, endState: G.state, deaths, spawnDeaths,
        tickMs: { p50: pct(0.5), p95: pct(0.95), p99: pct(0.99), max: +worst.ms.toFixed(2), maxAt: +worst.t.toFixed(1) },
        score: G.mode === 'team' ? G.teamScore.map(Math.floor).join('-') : Math.max(...G.entities.map((e) => (G.game && G.game !== 'slayer' ? Math.floor(e.score) : e.kills))),
      },
    };

    function checkTick() {
      for (const e of G.entities) {
        let s = track.get(e);
        if (!s) track.set(e, (s = { win: [], alive: false, wallT: 0, lifeStart: 0, box: null, flagged: {} }));
        // deaths: spawn kills, and kills stop happening at all
        if (s.alive && !e.alive) {
          deaths++;
          const life = G.time - (e.spawnTime ?? G.time);
          if (life < 2.5 && e.spawnPos) {
            spawnDeaths++;
            add({ kind: 'spawn-death', severity: 'warn', who: e.name, ...e.spawnPos, detail: `${e.name} died ${life.toFixed(1)} s after spawning here.` });
          }
        }
        if (!s.alive && e.alive) { s.win.length = 0; s.wallT = 0; s.lifeStart = G.time; s.box = null; s.flagged = {}; }
        s.alive = e.alive;
        if (!e.alive) continue;
        const p = e.pos;
        if (!Number.isFinite(p.x + p.y + p.z)) { add({ kind: 'nan-position', severity: 'bug', who: e.name, x: 0, y: 0, z: 0, detail: `${e.name}'s position became NaN.` }, `nan-${e.name}`); continue; }
        if (Math.abs(p.x) > hx || Math.abs(p.z) > hz) add({ kind: 'left-map', severity: 'bug', who: e.name, x: p.x, y: p.y, z: p.z, detail: `${e.name} got outside the arena walls.` }, `out-${e.name}-${s.lifeStart}`);
        if (p.y < floor - 1.5) add({ kind: 'fell-through-floor', severity: 'bug', who: e.name, x: p.x, y: p.y, z: p.z, detail: `${e.name} dropped below the lowest floor of the map (${floor.toFixed(1)} m).` }, `fell-${e.name}-${s.lifeStart}`);
        // body overlapping solid geometry for over a second: stuck inside a wall or prop
        const R = 0.3, inWall = world.query(p.x - R, p.y + 0.45, p.z - R, p.x + R, p.y + e.height - 0.15, p.z + R).length > 0;
        s.wallT = inWall ? s.wallT + TICK : 0;
        if (s.wallT > 1) add({ kind: 'inside-geometry', severity: 'bug', who: e.name, x: p.x, y: p.y, z: p.z, detail: `${e.name} spent over a second with its body inside solid geometry.` }, `wall-${e.name}-${s.lifeStart}`);
      }
      const k = G.entities.reduce((a, e) => a + e.deaths, 0);
      if (k > lastDeaths) { lastDeaths = k; lastKillT = G.time; }
      if (G.time - lastKillT > 90) add({ kind: 'no-kills', severity: 'warn', who: 'match', x: 0, y: 0, z: 0, detail: `Nobody died for 90 s. Bots may be failing to find each other.` }, `nokill-${Math.floor(lastKillT)}`);
    }

    function sample() {
      for (const e of G.entities) {
        if (!e.alive || !e.isBot) continue;
        const s = track.get(e), inp = e.input;
        const intent = Math.abs(inp.fz) > 0.4 || Math.abs(inp.fx) > 0.4;
        s.win.push({ t: G.time, x: e.pos.x, y: e.pos.y, z: e.pos.z, intent, fight: !!(e.targetVisible && e.target) });
        while (s.win.length && G.time - s.win[0].t > 30) s.win.shift();
        // stuck: trying to move for 6 s but going nowhere
        const recent = s.win.filter((w) => G.time - w.t <= 6);
        if (recent.length >= 12) {
          const ax = recent[0].x, az = recent[0].z;
          const far = Math.max(...recent.map((w) => Math.hypot(w.x - ax, w.z - az)));
          const trying = recent.filter((w) => w.intent && !w.fight).length / recent.length;
          if (far < 1.5 && trying > 0.7 && !s.flagged.stuck) {
            s.flagged.stuck = true;
            add({ kind: 'bot-stuck', severity: 'bug', who: e.name, island: islandAt(e.pos), x: e.pos.x, y: e.pos.y, z: e.pos.z, detail: `${e.name} tried to move for 6 s but stayed within ${far.toFixed(1)} m.` });
          }
        }
        // confined: 30 s alive without leaving a 6 m area and without fighting much (walking in circles, trapped in a pocket)
        if (G.time - s.lifeStart >= 30 && s.win.length >= 55) {
          const xs = s.win.map((w) => w.x), zs = s.win.map((w) => w.z);
          const span = Math.max(Math.max(...xs) - Math.min(...xs), Math.max(...zs) - Math.min(...zs));
          const fighting = s.win.filter((w) => w.fight).length / s.win.length;
          if (span < 6 && fighting < 0.3 && !s.flagged.confined) {
            s.flagged.confined = true;
            add({ kind: 'bot-trapped', severity: 'bug', who: e.name, island: islandAt(e.pos), x: e.pos.x, y: e.pos.y, z: e.pos.z, detail: `${e.name} stayed inside a ${span.toFixed(1)} m area for 30 s without fighting. It may be trapped.` });
          }
        }
      }
    }
  }
};
