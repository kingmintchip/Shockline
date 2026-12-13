// Cache-busting for the static site (GitHub Pages caches files for about 10 minutes).
// Adds ?v=<content hash> to every script the page loads, through an import map, so a
// browser that cached an older deploy never mixes old modules with a new page.
//   node tools/stamp.js          update index.html
//   node tools/stamp.js --check  fail if index.html is out of date (run in CI)
const fs = require('fs'), path = require('path'), crypto = require('crypto');
const root = path.join(__dirname, '..'), page = path.join(root, 'index.html');
// Hash with LF line endings, so a Windows checkout (CRLF) and CI (LF) agree on every stamp.
const hash = (f) => crypto.createHash('sha1').update(fs.readFileSync(path.join(root, f), 'utf8').replace(/\r\n/g, '\n')).digest('hex').slice(0, 8);
const files = ['src', 'vendor'].flatMap((d) => fs.readdirSync(path.join(root, d)).filter((f) => f.endsWith('.js')).sort().map((f) => `${d}/${f}`));
const modules = files.filter((f) => f !== 'vendor/peerjs.min.js');
const imports = Object.fromEntries(modules.map((f) => [`./${f}`, `./${f}?v=${hash(f)}`]));
const block = `<!-- stamped by tools/stamp.js: do not edit by hand -->
<script src="vendor/peerjs.min.js?v=${hash('vendor/peerjs.min.js')}"></script>
<script type="importmap">${JSON.stringify({ imports }, null, 1)}</script>
<script type="module">import './src/game.js';</script>
<!-- end stamp -->`;
const html = fs.readFileSync(page, 'utf8');
const eol = html.includes('\r\n') ? '\r\n' : '\n';
const re = /<!-- stamped by tools\/stamp\.js[\s\S]*?<!-- end stamp -->|<script src="vendor\/peerjs\.min\.js"><\/script>\s*(<script type="module" src="src\/game\.js"><\/script>)?/;
if (!re.test(html)) { console.error('index.html: script block not found'); process.exit(2); }
const out = html.replace(re, block.replace(/\n/g, eol));
if (process.argv.includes('--check')) {
  if (out !== html) { console.error('index.html is out of date: run `node tools/stamp.js` and commit it.'); process.exit(1); }
  console.log('index.html stamps are current');
} else { fs.writeFileSync(page, out); console.log(`stamped ${files.length} scripts`); }
