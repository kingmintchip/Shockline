// Turns a QA report into GitHub issues (run by .github/workflows/qa-nightly.yml).
//   GITHUB_TOKEN, GITHUB_REPOSITORY, SHOTS_BASE (URL the screenshots were published under), RUN_URL
//   node tools/qa/issues.mjs qa-report/report.json
// One issue per likely bug, keyed by a fingerprint (kind + map + 4 m cell), so the same bug stays one issue night after night.
// A known issue gets its "last seen" section updated in place (no comment, no notification). A closed one that shows up
// again is reopened with a comment, unless it has the qa-ignore label. Warnings go in one rolling summary issue.
import fs from 'node:fs';

const report = JSON.parse(fs.readFileSync(process.argv[2] || 'qa-report/report.json', 'utf8'));
const { GITHUB_TOKEN: token, GITHUB_REPOSITORY: repo, SHOTS_BASE: shots = '', RUN_URL: runUrl = '' } = process.env;
const DRY = !!process.env.DRY_RUN; // print what would happen instead of calling GitHub
if (!DRY && (!token || !repo)) { console.error('GITHUB_TOKEN and GITHUB_REPOSITORY are required'); process.exit(2); }
const LABEL = 'qa-bot', IGNORE = 'qa-ignore', SUMMARY = 'qa-summary';
const FOOTER = `\n\n---\n_Filed by the Shockline QA bots${runUrl ? ` ([workflow run](${runUrl}))` : ''}._`;

let fake = 1;
async function gh(method, url, body) {
  if (DRY) { if (method !== 'GET') console.log(`[dry run] ${method} ${url} ${body?.title || ''}`); return method === 'GET' ? [] : { number: fake++ }; }
  const res = await fetch(`https://api.github.com/repos/${repo}${url}`, {
    method, body: body && JSON.stringify(body),
    headers: { Authorization: `Bearer ${token}`, Accept: 'application/vnd.github+json', 'X-GitHub-Api-Version': '2022-11-28', 'Content-Type': 'application/json' },
  });
  if (!res.ok && !(method === 'POST' && url === '/labels' && res.status === 422)) throw new Error(`${method} ${url}: ${res.status} ${await res.text()}`);
  return res.status === 204 ? null : res.json();
}
for (const [name, color, description] of [[LABEL, 'f97316', 'Found by the QA bots'], [IGNORE, 'cccccc', 'QA bots: never reopen this'], [SUMMARY, '3b82f6', 'QA bots nightly summary']]) {
  await gh('POST', '/labels', { name, color, description });
}
// every issue the bots ever filed, open or closed
const known = [];
for (let page = 1; ; page++) {
  const batch = await gh('GET', `/issues?labels=${LABEL}&state=all&per_page=100&page=${page}`);
  known.push(...batch.filter((i) => !i.pull_request));
  if (batch.length < 100) break;
}
const fpOf = (i) => (i.body || '').match(/<!-- qa-fp: (\S+) -->/)?.[1];
const byFp = new Map(known.filter(fpOf).map((i) => [fpOf(i), i]));

const day = report.when.slice(0, 10);
const seenBlock = (g) => [
  '<!-- qa-seen -->',
  `**Last seen:** ${day}, ${g.count}× in ${g.matches.length || g.count} of ${report.runs.length} matches${report.commit ? ` at ${report.commit.slice(0, 7)}` : ''}.`,
  g.shot && shots ? `\n![Where it happened (the problem spot is in the middle)](${shots}/${g.shot.replace(/^shots\//, '')})` : '',
  '<!-- /qa-seen -->',
].join('\n');
const body = (g) => [
  `<!-- qa-fp: ${g.fp} -->`,
  g.example.detail,
  '',
  `- **Map:** ${g.map}`,
  g.example.who ? `- **Who/what:** ${g.example.who}` : '',
  g.example.x !== undefined ? `- **Position:** x ${g.example.x}, y ${g.example.y}, z ${g.example.z}${g.example.t ? ` at ${g.example.t} s into the match` : ''}` : '',
  g.replay ? `- **Replay:** \`${g.replay}\`` : '',
  '',
  seenBlock(g),
  '',
  'Close this when it\'s fixed. If the bots see it again it gets reopened. Add the `qa-ignore` label to stop that.',
].filter((l) => l !== '').join('\n').replace(/\n(?=<!-- qa-seen)/, '\n\n') + FOOTER;

const bugs = report.groups.filter((g) => g.severity === 'bug');
const lines = [];
for (const g of bugs) {
  const issue = byFp.get(g.fp);
  if (!issue) {
    const made = await gh('POST', '/issues', { title: `[QA] ${g.title}`, body: body(g), labels: [LABEL] });
    lines.push(`- 🆕 #${made.number} ${g.title}`); continue;
  }
  const newBody = (issue.body || '').replace(/<!-- qa-seen -->[\s\S]*?<!-- \/qa-seen -->/, seenBlock(g));
  if (issue.state === 'closed') {
    if (issue.labels.some((l) => l.name === IGNORE)) { lines.push(`- 💤 #${issue.number} ${g.title} (ignored)`); continue; }
    await gh('PATCH', `/issues/${issue.number}`, { state: 'open', body: newBody });
    await gh('POST', `/issues/${issue.number}/comments`, { body: `The QA bots saw this again on ${day}, so it's reopened.${FOOTER}` });
    lines.push(`- 🔁 #${issue.number} ${g.title} (reopened)`);
  } else {
    if (newBody !== issue.body) await gh('PATCH', `/issues/${issue.number}`, { body: newBody });
    lines.push(`- #${issue.number} ${g.title}`);
  }
}
const seenFps = new Set(bugs.map((g) => g.fp));
const quiet = known.filter((i) => i.state === 'open' && fpOf(i) && !seenFps.has(fpOf(i)) && !i.labels.some((l) => l.name === SUMMARY));

// rolling summary issue: replaced each night
const warns = report.groups.filter((g) => g.severity !== 'bug');
const runs = report.runs;
const summary = [
  `Nightly QA run on ${day}: **${runs.length} bot matches**, ${report.seconds} s each${report.commit ? `, commit ${report.commit.slice(0, 7)}` : ''}.`,
  '', `### Likely bugs (${bugs.length})`, lines.length ? lines.join('\n') : 'None.',
  quiet.length ? `\n### Open QA issues not seen tonight (maybe fixed)\n${quiet.map((i) => `- #${i.number} ${i.title}`).join('\n')}` : '',
  '', `### Warnings (${warns.length})`, warns.length ? warns.map((g) => `- ${g.title}: ${g.example.detail}`).join('\n') : 'None.',
  '', '<details><summary>Matches</summary>', '', '| Match | Ended | Score | Deaths | Spawn deaths | Tick p95 |', '|---|---|---|---|---|---|',
  ...runs.map((r) => `| ${r.map} ${r.mode} seed ${r.seed} | ${r.stats.ended ? 'yes' : 'no'} | ${r.stats.score ?? '-'} | ${r.stats.deaths ?? '-'} | ${r.stats.spawnDeaths ?? '-'} | ${r.stats.tickMs?.p95 ?? '-'} ms |`),
  '', '</details>',
].join('\n') + FOOTER;
const existing = known.find((i) => i.state === 'open' && i.labels.some((l) => l.name === SUMMARY));
if (existing) await gh('PATCH', `/issues/${existing.number}`, { body: summary });
else await gh('POST', '/issues', { title: '[QA] Nightly bot report', body: summary, labels: [LABEL, SUMMARY] });
console.log(summary);
