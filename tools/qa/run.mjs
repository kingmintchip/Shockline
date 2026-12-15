// QA bots: play bot-only matches on every map and mode in headless Chromium and report anything that looks like a bug.
//
//   node tools/qa/run.mjs                         quick smoke run (every map, FFA + Team, 1 seed, 2 minutes each)
//   node tools/qa/run.mjs --seeds 4 --seconds 600 the nightly run
//   node tools/qa/run.mjs --only spindle:ffa:3    replay one match exactly (same seed, same result)
//
// Modes: ffa or team, plus any rules joined with +: hill, wire (objective modes), grabbag (random guns), low (Low Orbit),
// and Funhouse toggles bighead, bighands, bobble, confetti.
//   e.g. --modes ffa,team,ffa+hill,team+wire,ffa+grabbag+low,ffa+bighead+confetti
// Options: --maps relay,spindle  --modes ffa,team  --seeds N  --seed-start N  --seconds S  --out dir  --fail-on-crash
// Writes <out>/report.json, <out>/report.md and <out>/shots/*.jpg. Needs Playwright (`npm i playwright`).
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { createRequire } from 'node:module';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const arg = (name, def) => { const i = process.argv.indexOf(`--${name}`); return i < 0 ? def : process.argv[i + 1]; };
const flag = (name) => process.argv.includes(`--${name}`);

const { LEVELS } = await import(pathToFileURL(path.join(root, 'src/assets_data.js')).href);
const { T } = await import(pathToFileURL(path.join(root, 'src/config.js')).href);
let runs = [];
if (arg('only')) {
  const [map, mode, seed] = arg('only').split(':');
  runs.push({ map, mode: mode || 'ffa', seed: Number(seed) || 1 });
} else {
  const maps = arg('maps', 'all') === 'all' ? Object.keys(LEVELS) : arg('maps').split(',');
  const modes = arg('modes', 'ffa,team').split(',');
  const seeds = Number(arg('seeds', 1)), start = Number(arg('seed-start', 1));
  for (const map of maps) for (const mode of modes) for (let s = start; s < start + seeds; s++) runs.push({ map, mode, seed: s });
}
const seconds = Number(arg('seconds', 120));
const out = path.resolve(arg('out', path.join(root, 'qa-report')));
const TICK_BUDGET_MS = Number(arg('tick-budget', 4)); // GUESS: a sim tick over this (95th percentile) in headless CI is worth a look
fs.rmSync(out, { recursive: true, force: true });
fs.mkdirSync(path.join(out, 'shots'), { recursive: true });

// ---- static file server for the game
const types = { '.html': 'text/html', '.js': 'text/javascript', '.json': 'application/json', '.png': 'image/png', '.jpg': 'image/jpeg', '.glb': 'model/gltf-binary' };
const server = http.createServer((req, res) => {
  const url = decodeURIComponent(req.url.split('?')[0]);
  const file = path.normalize(path.join(root, url === '/' ? 'index.html' : url));
  if (!file.startsWith(root)) { res.writeHead(403); return res.end(); }
  fs.readFile(file, (err, data) => {
    if (err) { res.writeHead(404); return res.end('not found'); }
    res.writeHead(200, { 'Content-Type': types[path.extname(file)] || 'application/octet-stream' }); res.end(data);
  });
});
await new Promise((r) => server.listen(0, '127.0.0.1', r));
const base = `http://127.0.0.1:${server.address().port}`;

const { chromium } = createRequire(import.meta.url)('playwright'); // require() also finds a global install
const browser = await chromium.launch({ args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--mute-audio', '--autoplay-policy=no-user-gesture-required'] });
const monitor = fs.readFileSync(path.join(root, 'tools/qa/monitor.js'), 'utf8');

const results = [];
// A mode string is a team setting plus optional rules: ffa, team+hill, ffa+wire+grabbag, team+low ...
const modeQuery = (m) => {
  const parts = m.split('+'), q = [`mode=${parts.includes('team') ? 'team' : 'ffa'}`];
  for (const x of parts) {
    if (x === 'hill' || x === 'wire') q.push(`game=${x}`);
    else if (x === 'grabbag') q.push('weapons=grabbag');
    else if (x === 'low') q.push('gravity=low');
  }
  const fun = parts.filter((x) => ['bighead', 'bighands', 'bobble', 'confetti'].includes(x)); // Funhouse toggles
  if (fun.length) q.push(`fun=${fun.join(',')}`);
  return q.join('&');
};
for (const r of runs) {
  const label = `${r.map}:${r.mode}:${r.seed}`;
  process.stdout.write(`${label} ... `);
  const t0 = Date.now();
  const ctx = await browser.newContext({ viewport: { width: 960, height: 540 } });
  const page = await ctx.newPage();
  const consoleErrors = [];
  page.on('console', (m) => { if (m.type() === 'error') consoleErrors.push(m.text()); });
  page.on('pageerror', (e) => consoleErrors.push(String(e.stack || e)));
  let res;
  try {
    await page.goto(`${base}/index.html?qa&map=${r.map}&${modeQuery(r.mode)}&seed=${r.seed}&bots=7`, { waitUntil: 'load' });
    await page.waitForFunction(() => typeof window.__step === 'function' && window.__world, null, { timeout: 60000 });
    await page.addScriptTag({ content: monitor });
    res = await page.evaluate(([s, limit]) => window.__qaRun({ seconds: s, timeLimit: limit }), [seconds, T.timeLimit]);
  } catch (err) {
    res = { findings: [{ kind: 'load-failed', severity: 'bug', who: 'page', x: 0, y: 0, z: 0, t: 0, tick: 0, detail: String(err.message || err).split('\n')[0] }], pickups: [], stats: {} };
  }
  for (const msg of new Set(consoleErrors)) res.findings.push({ kind: 'console-error', severity: 'bug', who: 'browser', x: 0, y: 0, z: 0, t: 0, tick: 0, detail: msg.split('\n').slice(0, 3).join(' | ').slice(0, 400) });
  if (res.stats.tickMs && res.stats.tickMs.p95 > TICK_BUDGET_MS) res.findings.push({ kind: 'slow-sim', severity: 'warn', who: 'sim', x: 0, y: 0, z: 0, t: 0, tick: 0, detail: `95% of sim ticks took up to ${res.stats.tickMs.p95} ms (budget ${TICK_BUDGET_MS} ms; worst ${res.stats.tickMs.max} ms at ${res.stats.tickMs.maxAt} s). Headless CI machines are slow, so compare against earlier runs.` });

  // One screenshot per distinct problem spot in this match, replayed to the moment it happened.
  for (const f of res.findings) f.fp = fingerprint(r, f);
  const wanted = new Map();
  for (const f of res.findings) if (hasSpot(f) && !wanted.has(f.fp) && wanted.size < 6) wanted.set(f.fp, f);
  if (wanted.size) {
    try {
      await page.goto(`${base}/index.html?qa&map=${r.map}&${modeQuery(r.mode)}&seed=${r.seed}&bots=7`, { waitUntil: 'load' });
      await page.waitForFunction(() => typeof window.__step === 'function' && window.__world, null, { timeout: 60000 });
      let at = 0;
      for (const f of [...wanted.values()].sort((a, b) => a.tick - b.tick)) {
        const img = await page.evaluate(([n, x, y, z]) => { window.__step(n); return shoot(x, y, z);
          function shoot(px, py, pz) { // pick a camera spot that can actually see the problem
            const w = window.__world, V3 = window.__dbg.V3, target = new V3(px, py + 1, pz);
            const tries = [[5, 4, 5], [-5, 4, 5], [5, 4, -5], [-5, 4, -5], [3, 2, 0], [-3, 2, 0], [0, 2, 3], [0, 2, -3], [0, 8, 0.1]];
            let cam = tries[tries.length - 1];
            for (const d of tries) { const c = new V3(px + d[0], py + d[1], pz + d[2]); if (w.los(c, target)) { cam = d; break; } }
            return window.__qaView(px + cam[0], py + cam[1], pz + cam[2], px, py + 1, pz);
          } }, [f.tick - at, f.x, f.y, f.z]);
        at = f.tick;
        const file = `${f.fp.replace(/[^a-z0-9-]+/gi, '_')}.jpg`;
        fs.writeFileSync(path.join(out, 'shots', file), Buffer.from(img.split(',')[1], 'base64'));
        for (const g of res.findings) if (g.fp === f.fp) g.shot = `shots/${file}`;
      }
    } catch (err) { console.warn(`screenshots failed: ${err.message}`); }
  }
  await ctx.close();
  results.push({ ...r, ...res });
  const bugs = res.findings.filter((f) => f.severity === 'bug').length, warns = res.findings.length - bugs;
  console.log(`${res.stats.simSeconds ?? '?'} s sim in ${((Date.now() - t0) / 1000).toFixed(0)} s, ${bugs} bug signs, ${warns} warnings`);
}
await browser.close();
server.close();

// ---- group findings across matches
function hasSpot(f) { return !['console-error', 'slow-sim', 'exception', 'load-failed', 'match-never-ended', 'no-kills'].includes(f.kind); }
function fingerprint(r, f) {
  if (!hasSpot(f)) return `${f.kind}-${r.map}${f.kind === 'console-error' || f.kind === 'exception' ? '-' + hashStr(f.detail.replace(/[0-9]+/g, '')) : ''}`;
  if (f.island) return `${f.kind}-${r.map}-area-${f.island}`; // one issue per cut-off area, wherever in it a bot got stuck
  if (f.kind.startsWith('nav-')) return `${f.kind}-${r.map}-${Math.round(f.x)}_${Math.round(f.z)}`;
  return `${f.kind}-${r.map}-${Math.round(f.x / 6) * 6}_${Math.round(f.y)}_${Math.round(f.z / 6) * 6}`; // 6 m cells
}
function hashStr(s) { let h = 2166136261; for (const c of s) h = Math.imul(h ^ c.charCodeAt(0), 16777619); return (h >>> 0).toString(36); }

const groups = new Map();
for (const r of results) for (const f of r.findings) {
  let g = groups.get(f.fp);
  if (!g) groups.set(f.fp, (g = { fp: f.fp, kind: f.kind, severity: f.severity, map: r.map, count: 0, matches: new Set(), example: null, replay: null, shot: null }));
  g.count++; g.matches.add(`${r.map}:${r.mode}:${r.seed}`);
  if (!g.example) { g.example = f; g.replay = `node tools/qa/run.mjs --only ${r.map}:${r.mode}:${r.seed} --seconds ${seconds}`; }
  if (!g.shot && f.shot) g.shot = f.shot;
}
// pickups nobody touched in any match on that map
const pickupUse = new Map();
for (const r of results) for (const p of r.pickups.filter((q) => !/^(health|grenade) /.test(q.label))) { // health and grenades only matter when a bot is low
  const k = `${r.map}|${p.label}|${p.x.toFixed(1)}|${p.z.toFixed(1)}`;
  const u = pickupUse.get(k) || { map: r.map, ...p, taken: 0, matches: 0 }; u.taken += p.taken; u.matches++; pickupUse.set(k, u);
}
// Bots only detour for pickups now and then, so this needs plenty of match time on the map to mean anything.
for (const u of pickupUse.values()) if (u.taken === 0 && u.matches * seconds >= 1200) {
  const fp = `pickup-unused-${u.map}-${Math.round(u.x)}_${Math.round(u.z)}`;
  groups.set(fp, { fp, kind: 'pickup-unused', severity: 'warn', map: u.map, count: u.matches, matches: new Set(), example: { x: u.x, y: u.y, z: u.z, detail: `No bot picked up the ${u.label} in ${u.matches} matches. It may be unreachable.` }, replay: null, shot: null });
}
const list = [...groups.values()].map((g) => ({ ...g, matches: [...g.matches] }))
  .sort((a, b) => (a.severity === b.severity ? b.count - a.count : a.severity === 'bug' ? -1 : 1));

const NAMES = {
  'bot-stuck': 'Bot stuck', 'bot-trapped': 'Bot trapped in a small area', 'inside-geometry': 'Player inside geometry', 'left-map': 'Player left the map',
  'fell-through-floor': 'Fell through the floor', 'nan-position': 'Position became NaN', 'spawn-death': 'Death right after spawning',
  'no-kills': 'Long stretch with no kills', 'match-never-ended': 'Match never ended', exception: 'Game code crashed', 'console-error': 'Console error',
  'load-failed': 'Game failed to load', 'slow-sim': 'Slow simulation', 'pickup-unused': 'Pickup never used', 'nav-island': 'Spot cut off from bot navigation',
  'nav-pocket': 'Bots can enter but not leave', 'nav-missing': 'No bot navigation near spot',
};
const title = (g) => `${NAMES[g.kind] || g.kind}${g.example?.island && !g.kind.startsWith('nav-') ? ' in a cut-off area' : ''} on ${LEVELS[g.map]?.title || g.map}${g.example && hasSpot(g) ? ` near (${Math.round(g.example.x)}, ${Math.round(g.example.y)}, ${Math.round(g.example.z)})` : ''}`;
// spawn deaths are normal now and then; only call it out when a spot keeps doing it
const shown = list.filter((g) => g.kind !== 'spawn-death' || g.count >= Math.max(3, runs.length));
for (const g of shown) g.title = title(g);
const report = {
  when: new Date().toISOString(), commit: process.env.GITHUB_SHA || null, seconds, runs: results.map((r) => ({ map: r.map, mode: r.mode, seed: r.seed, stats: r.stats })),
  groups: shown,
};
fs.writeFileSync(path.join(out, 'report.json'), JSON.stringify(report, null, 1));

const bugs = shown.filter((g) => g.severity === 'bug'), warns = shown.filter((g) => g.severity !== 'bug');
const md = [];
md.push(`**${runs.length} bot matches**, ${seconds} s each, on ${[...new Set(runs.map((r) => LEVELS[r.map]?.title || r.map))].join(', ')}. **${bugs.length}** likely bugs, **${warns.length}** warnings.`, '');
const table = (gs) => ['| Problem | Seen | Details |', '|---|---|---|', ...gs.map((g) => `| ${g.title} | ${g.count}× in ${g.matches.length || g.count} match${(g.matches.length || g.count) === 1 ? '' : 'es'} | ${(g.example?.detail || '').replace(/\|/g, '/')} |`), ''];
if (bugs.length) md.push('#### 🐞 Likely bugs', '', ...table(bugs));
if (warns.length) md.push(`<details><summary>⚠️ ${warns.length} warnings</summary>`, '', ...table(warns), '</details>', '');
md.push('<details><summary>Matches</summary>', '', '| Match | Sim time | Ended | Score | Deaths | Spawn deaths | Tick p95 |', '|---|---|---|---|---|---|---|');
for (const r of results) md.push(`| ${r.map} ${r.mode} seed ${r.seed} | ${r.stats.simSeconds ?? '-'} s | ${r.stats.ended ? 'yes' : 'no'} | ${r.stats.score ?? '-'} | ${r.stats.deaths ?? '-'} | ${r.stats.spawnDeaths ?? '-'} | ${r.stats.tickMs?.p95 ?? '-'} ms |`);
md.push('', '</details>', '', 'Replay any match exactly with `node tools/qa/run.mjs --only map:mode:seed`.');
fs.writeFileSync(path.join(out, 'report.md'), md.join('\n') + '\n');
console.log(`\n${bugs.length} likely bugs, ${warns.length} warnings. Report: ${path.relative(process.cwd(), path.join(out, 'report.md'))}`);
for (const g of shown) console.log(`  ${g.severity === 'bug' ? 'BUG ' : 'warn'} ${g.title} (${g.count}x)`);

const crash = shown.some((g) => ['exception', 'console-error', 'load-failed', 'match-never-ended', 'nan-position'].includes(g.kind));
if (flag('fail-on-crash') && crash) process.exit(1);
