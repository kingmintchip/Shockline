// Packs index.html + src/*.js + vendor three.js + the embedded Blender assets into ONE offline HTML file.
//   node tools/make_assets.mjs && node tools/bundle.mjs   ->  dist/shockline.html
// Each ES module is stored as inert text; a tiny loader turns them into blob: URLs, maps the
// specifiers with an import map, then imports the game. Works from file:// in Chrome and Edge.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const web = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const mods = {
  'shk/three-core': 'vendor/three.core.js',
  three: 'vendor/three.module.js',
  'shk/config': 'src/config.js',
  'shk/audio_data': 'src/audio_data.js',
  'shk/audio': 'src/audio.js',
  'shk/net': 'src/net.js',
  'shk/models': 'src/models.js',
  'shk/assets_data': 'src/assets_data.js',
  'shk/glb': 'src/glb.js',
  'shk/mk2': 'src/mk2.js',
  'shk/world': 'src/world.js',
  'shk/modes': 'src/modes.js',
  'shk/bots': 'src/bots.js',
  'shk/ragdoll': 'src/ragdoll.js',
  'shk/deathfx': 'src/deathfx.js',
  'shk/blade': 'src/blade.js',
  'shk/funhouse': 'src/funhouse.js',
  'shk/game': 'src/game.js',
};
const byFile = Object.fromEntries(Object.entries(mods).map(([k, f]) => [path.basename(f), k]));

let blocks = '';
for (const [spec, file] of Object.entries(mods)) {
  let src = fs.readFileSync(path.join(web, file), 'utf8');
  // rewrite relative imports ('./config.js', '../vendor/three.module.js') to the bare specifiers above
  src = src.replace(/(\bfrom\s*|\bimport\s*\(?\s*)(['"])(\.{1,2}\/[^'"]+)\2/g, (m, pre, q, p) => {
    const k = byFile[path.basename(p)];
    if (!k) throw new Error(`${file}: unknown import ${p}`);
    return `${pre}${q}${k}${q}`;
  });
  if (/<\/script/i.test(src)) src = src.replace(/<\/script/gi, '<\\/script');
  blocks += `<script type="text/plain" data-module="${spec}">${src}</script>\n`;
}

const loader = `<script>
(() => {
  const imports = {};
  for (const el of document.querySelectorAll('script[data-module]')) {
    imports[el.dataset.module] = URL.createObjectURL(new Blob([el.textContent], { type: 'text/javascript' }));
  }
  const map = document.createElement('script');
  map.type = 'importmap';
  map.textContent = JSON.stringify({ imports });
  document.head.appendChild(map);
  import('shk/game').catch((e) => { document.body.insertAdjacentHTML('beforeend', '<pre style="position:fixed;bottom:0;left:0;color:#f66;background:#000;padding:8px;z-index:99">' + e + '</pre>'); throw e; });
})();
</script>`;

let html = fs.readFileSync(path.join(web, 'index.html'), 'utf8');
// undo tools/stamp.js's cache-busting block: the bundle inlines every script, so it needs none
html = html.replace(/<!-- stamped by tools\/stamp\.js[\s\S]*?<!-- end stamp -->/, '<script src="vendor/peerjs.min.js"></script>\n<script type="module" src="src/game.js"></script>');
// classic scripts (PeerJS for party play) are inlined as they are
// (tools/stamp.js adds ?v=<hash> cache-busters and an import map for the web build; neither is needed here)
html = html.replace(/<script src="(vendor\/[^"?]+)(\?[^"]*)?"><\/script>/g, (m, f) => `<script>${fs.readFileSync(path.join(web, f), 'utf8').replace(/<\/script/gi, '<\\/script')}</script>`);
html = html.replace(/<script type="importmap">[\s\S]*?<\/script>\s*/, '');
const entry = /<script type="module" src="src\/game.js"><\/script>|<script type="module">import '\.\/src\/game\.js';<\/script>/;
if (!entry.test(html)) throw new Error('index.html: game entry script not found');
html = html.replace(entry, () => `${blocks}${loader}`);
fs.mkdirSync(path.join(web, 'dist'), { recursive: true });
const out = path.join(web, 'dist', 'shockline.html');
fs.writeFileSync(out, html);
console.log(out, (html.length / 1e6).toFixed(2), 'MB');
