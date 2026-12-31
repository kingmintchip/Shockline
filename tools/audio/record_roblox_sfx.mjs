// Records the sounds the Roblox version uploads, from the browser game's own mixer, so both games sound the same.
//
//     node tools/audio/record_roblox_sfx.mjs [folder for the packed files]
//
// Roblox can only play uploaded files, so each sound is played once through src/audio.js as you hear your own: at the
// game's volume, with Confetti's room, the master volume and the compressor. The sampled sounds, which the game dulls with
// distance, are also recorded from FAR away. Writes art/audio/roblox/*.ogg and roblox/src/client/Recordings.luau (files are
// stored as loud as they fit; the levels put them back in proportion).
// Needs playwright and ffmpeg. Licenses: art/audio/CREDITS.md.
import { createRequire } from 'node:module';
import { spawnSync } from 'node:child_process';
import { copyFileSync, existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { extname, join, resolve } from 'node:path';

export const ROOT = resolve(import.meta.dirname, '../..');
export const RATE = 44100;
const MAPS = ['confetti', 'gunmetal', 'starlite', 'halcyon', 'kosmograd']; // the maps on Roblox so far

// Sound: how loud the game plays it for you (src/game.js).
export const OWN = {
  carbine: 0.9, pistol: 0.9, scatter: 0.9, rail: 0.9, orb: 0.9, rocket: 0.9, arc: 0.9, marksman: 0.9, saucer: 0.9, chill: 0.9,
  carbineTail: 0.8, arcEnd: 0.8, reload: 0.7, swap: 0.8, empty: 0.6, throw: 0.8,
  whoosh: 0.7, lunge: 0.8, melee: 1, meleeKill: 1, bladeWind: 0.9, bladeCharge: 0.8, bladeStrike: 0.9, bladeKill: 1,
  explosion: 1.2, bounce: 0.7, orbBounce: 1, ricochet: 1, discHit: 1,
  hit: 0.7, head: 0.7, shieldPop: 1, shieldCharge: 0.8, beep: 1, kill: 0.8, death: 0.8, gib: 1, melt: 1,
  pickup: 1, land: 0.6, lanesOn: 1, lanesOff: 1, siren: 1, engineTest: 1,
  partyHorn: 1, boing: 1, // party modes
};

// How loud it plays everyone else's, right beside you, where that isn't 1 (roblox/src/client/Sounds.luau has the same).
export const OTHERS = { explosion: 1.2, carbineTail: 0.6, shieldPop: 0.8, death: 0.6, bounce: 0.7 };
const FAR = 0.3; // 1 / (1 + 28 m / 12 m)
const NO_FAR = ['arcEnd']; // you only hear your own

// Opens the recorder page. Returns { record(options) -> interleaved stereo samples, takes, lengths, close }.
export async function openRecorder() {
  const types = { '.js': 'text/javascript', '.html': 'text/html' };
  const server = createServer((req, res) => {
    try {
      const body = readFileSync(join(ROOT, decodeURIComponent(new URL(req.url, 'http://x').pathname)));
      res.writeHead(200, { 'content-type': types[extname(req.url)] || 'application/octet-stream' }).end(body);
    } catch { res.writeHead(404).end(); }
  });
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  const { chromium } = createRequire(import.meta.url)('playwright');
  const browser = await chromium.launch();
  const page = await browser.newPage();
  page.on('pageerror', (e) => { throw e; });
  await page.goto(`http://127.0.0.1:${server.address().port}/tools/audio/record.html`);
  await page.waitForFunction(() => window.ready);
  return {
    takes: await page.evaluate(() => window.takes),
    lengths: await page.evaluate(() => window.lengths),
    async record(options) {
      const b = Buffer.from(await page.evaluate((o) => window.record(o), options), 'base64');
      return new Float32Array(b.buffer, b.byteOffset, b.length / 4).slice();
    },
    async close() { await browser.close(); server.close(); },
  };
}

export const peakOf = (x) => x.reduce((m, v) => Math.max(m, Math.abs(v)), 0);

// Cuts the silence before and after, with a short fade at the end.
export function trim(x) {
  const quiet = peakOf(x) * 10 ** (-62 / 20);
  let a = 0, b = x.length / 2 - 1;
  while (Math.max(Math.abs(x[a * 2]), Math.abs(x[a * 2 + 1])) < quiet) a++;
  while (Math.max(Math.abs(x[b * 2]), Math.abs(x[b * 2 + 1])) < quiet) b--;
  const y = x.slice(a * 2, (b + 1) * 2), n = y.length / 2, fade = Math.min(n, Math.round(0.03 * RATE));
  for (let i = 0; i < fade; i++) for (const c of [0, 1]) y[(n - 1 - i) * 2 + c] *= i / fade;
  return y;
}

export function encode(x, gain, path, args) {
  const y = x.map((v) => v * gain);
  const r = spawnSync('ffmpeg', ['-y', '-loglevel', 'error', '-f', 'f32le', '-ar', String(RATE), '-ac', '2', '-i', '-', ...args, path], { input: Buffer.from(y.buffer) });
  if (r.status !== 0) throw new Error(String(r.stderr));
}

const energy = (x) => Math.sqrt(x.reduce((sum, v) => sum + v * v, 0));

function decode(path) {
  const b = spawnSync('ffmpeg', ['-loglevel', 'error', '-i', path, '-f', 'f32le', '-'], { maxBuffer: 1 << 28 }).stdout;
  return new Float32Array(b.buffer.slice(b.byteOffset, b.byteOffset + b.length));
}

// The encoder never gives quite the same file twice. If nobody could hear the difference, the old one, which has been
// uploaded, is as good.
function sameSound(a, b) {
  const x = decode(a), y = decode(b), n = Math.min(x.length, y.length);
  if (Math.abs(x.length - y.length) > 0.05 * RATE * 2) return false;
  return energy(x.slice(0, n).map((v, i) => v - y[i])) < 0.05 * energy(x);
}

async function main() {
  const out = join(ROOT, 'art/audio/roblox');
  mkdirSync(out, { recursive: true });
  const rec = await openRecorder();
  const rows = [], files = [], changed = [];
  const save = (name, sounds, quality) => { // returns how loud to play them
    const loudest = Math.max(...sounds.map(peakOf));
    sounds.forEach((x, i) => {
      const file = `${name}${sounds.length > 1 || !name.startsWith('amb_') ? `_${i + 1}` : ''}.ogg`;
      const old = join(out, file), fresh = join(tmpdir(), `shockline_${process.pid}.ogg`);
      encode(x, 0.9 / loudest, fresh, ['-c:a', 'libvorbis', '-q:a', String(quality)]);
      if (!existsSync(old) || !sameSound(old, fresh)) { copyFileSync(fresh, old); changed.push(file); }
      rmSync(fresh);
      files.push(file);
    });
    return loudest / 0.9;
  };
  for (const [name, own] of Object.entries(OWN)) {
    const sampled = rec.takes[name];
    const take = (vol, i, seconds = 10) => rec.record({ plays: [{ name, vol, take: sampled ? i : undefined }], seconds });
    const near = [];
    for (let i = 0; i < (sampled || 1); i++) near.push(await take(own, i));
    // The compressor holds loud sounds down, so they fade less with distance than quiet ones. `carry` is by how much.
    const carry = Math.max(1, energy(await take(0.06, 0)) / energy(near[0]) / (0.06 / own));
    const row = [`takes = ${near.length}`, `level = ${save(name, near.map(trim), 6).toFixed(4)}`, `own = ${own}`, `carry = ${carry.toFixed(2)}`];
    if (sampled) {
      row.push('sampled = true');
      if (!NO_FAR.includes(name)) {
        const far = [], vol = FAR * (OTHERS[name] || 1), r = vol / own;
        const left = (carry * r) / Math.cbrt(1 + (carry ** 3 - 1) * r ** 3); // as in Audio.luau
        for (let i = 0; i < Math.min(2, sampled); i++) far.push(trim(await take(vol, i)));
        const level = save(`${name}_far`, far, 5) / left; // as if it were your own
        row.push(`far = { takes = ${far.length}, level = ${level.toFixed(4)} }`);
      }
    }
    rows.push(`\t${name} = { ${row.join(', ')} },`);
  }
  for (const map of MAPS) { // the second time round the loop, once the volume has settled
    const n = rec.lengths[`amb_${map}`];
    const x = await rec.record({ map, ambience: true, seconds: (2 * n) / RATE });
    const level = save(`amb_${map}`, [x.slice(n * 2)], 3);
    rows.push(`\tamb_${map} = { takes = 0, level = ${level.toFixed(4)}, own = 1, carry = 1 },`);
  }
  await rec.close();
  writeFileSync(join(ROOT, 'roblox/src/client/Recordings.luau'), `-- GENERATED by tools/audio/record_roblox_sfx.mjs from the browser game's own mixer, so both games are as loud and sound the same.
--   takes    recordings to pick from: name_1, name_2 and so on
--   level    how loud to play them, for your own
--   own      the volume the browser game plays your own at, next to which everyone else's is measured
--   carry    how much further than its volume says it carries, since loud sounds are held down up close
--   sampled  a real recording, not a synthesized one: its pitch wanders a little, and distance dulls it
--   far      the same from far off (name_far_1), duller and with more of the room in it
export type Recording = { takes: number, level: number, own: number, carry: number, sampled: boolean?, far: { takes: number, level: number }? }
return {
${rows.join('\n')}
} :: { [string]: Recording }
`);
  const to = process.argv[2];
  if (to) {
    mkdirSync(to, { recursive: true });
    for (const f of files) copyFileSync(join(out, f), join(to, `shockline_${f}`));
  }
  console.log(`${files.length} files. New or changed, so to upload: ${changed.join(', ') || 'none'}`);
}

if (process.argv[1] === import.meta.filename) await main();
