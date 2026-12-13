// SHOCKLINE peer-to-peer networking (listen server).
// The host's browser runs the real match; everyone else connects to it over WebRTC.
// PeerJS's free public signaling server introduces the browsers to each other; game
// traffic then flows browser to browser. Moving to a paid server later means running
// the host side somewhere else, with the same messages.
//
// Two data channels per player:
//   'u' unordered: snapshots (host -> client) and inputs (client -> host). Old ones are skipped.
//   'r' ordered:   lobby, roster, chat-like events, pings.
//
// Testing switches (URL): ?lag=120 adds 120 ms each way, ?loss=5 drops 5% of unordered messages,
// ?peerhost=localhost:9000 uses a local PeerJS server instead of the public one.

const params = new URLSearchParams(location.search);
const FAKE_LAG = Math.max(0, parseInt(params.get('lag') || '0', 10)) / 1000;
const FAKE_LOSS = Math.max(0, Math.min(90, parseFloat(params.get('loss') || '0'))) / 100;
const PREFIX = 'shockline-v1-';
const CODE_CHARS = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; // no 0/O or 1/I

function peerOptions() {
  const o = { debug: 1 };
  const ph = params.get('peerhost');
  if (ph) {
    const [host, port] = ph.split(':');
    Object.assign(o, { host, port: parseInt(port || '9000', 10), path: '/', secure: location.protocol === 'https:' });
  }
  return o;
}

export function makeCode() {
  let s = '';
  for (let i = 0; i < 4; i++) s += CODE_CHARS[Math.floor(Math.random() * CODE_CHARS.length)];
  return s;
}
export const cleanCode = (s) => (s || '').toUpperCase().replace(/[^A-Z0-9]/g, '').slice(0, 6);

// Wraps one remote browser: its two channels, fake lag and loss, and ping.
class Link {
  constructor(id) { this.id = id; this.r = null; this.u = null; this.ping = 0; this.open = false; this.heard = performance.now(); }
  send(ch, msg) {
    const c = ch === 'u' ? this.u : this.r;
    if (!c || !c.open) return;
    if (ch === 'u' && FAKE_LOSS && Math.random() < FAKE_LOSS) return;
    if (FAKE_LAG) setTimeout(() => { try { c.send(msg); } catch {} }, FAKE_LAG * 1000);
    else { try { c.send(msg); } catch {} }
  }
  close() { try { this.r?.close(); } catch {} try { this.u?.close(); } catch {} }
}

function deliver(fn, msg) { if (FAKE_LAG) setTimeout(() => fn(msg), FAKE_LAG * 1000); else fn(msg); }

// handlers: { onJoin(link, hello), onLeave(link), onMessage(link, msg), onError(text) }
export class HostNet {
  constructor(code, handlers) {
    this.code = code; this.h = handlers; this.links = new Map(); this.nextId = 1; this.ready = false;
    this.peer = new window.peerjs.Peer(PREFIX + code, peerOptions());
    this.peer.on('open', () => { this.ready = true; this.h.onReady?.(); });
    this.peer.on('error', (err) => this.h.onError?.(err.type === 'unavailable-id' ? 'taken' : String(err.type || err)));
    this.peer.on('connection', (conn) => this.accept(conn));
    // Ping everyone each second; drop anyone silent for 8 s (closed tab, lost Wi-Fi).
    this.pingTimer = setInterval(() => {
      for (const l of [...this.links.values()]) {
        if (l.open && performance.now() - l.heard > 8000) { this.drop(l); continue; }
        l.send('r', { ty: 'ping', t: performance.now() });
      }
    }, 1000);
  }
  accept(conn) {
    const tag = conn.metadata?.tag, ch = conn.label === 'u' ? 'u' : 'r';
    if (!tag) { conn.close(); return; }
    let link = [...this.links.values()].find((l) => l.tag === tag);
    if (!link) { link = new Link(this.nextId++); link.tag = tag; link.name = conn.metadata.name; this.links.set(link.id, link); }
    link[ch] = conn;
    conn.on('data', (msg) => { link.heard = performance.now(); deliver((m) => this.handle(link, m), msg); });
    conn.on('close', () => this.drop(link));
    conn.on('error', () => this.drop(link));
    const check = () => { if (!link.open && link.r?.open && link.u?.open) { link.open = true; this.h.onJoin(link); } };
    if (conn.open) check(); else conn.on('open', check);
  }
  handle(link, msg) {
    if (msg.ty === 'pong') { link.ping = Math.round(performance.now() - msg.t); link.send('r', { ty: 'yourPing', ms: link.ping }); return; }
    this.h.onMessage(link, msg);
  }
  drop(link) {
    if (!this.links.has(link.id)) return;
    this.links.delete(link.id); link.close();
    if (link.open) this.h.onLeave(link);
  }
  send(id, ch, msg) { this.links.get(id)?.send(ch, msg); }
  broadcast(ch, msg) { for (const l of this.links.values()) if (l.open) l.send(ch, msg); }
  close() { clearInterval(this.pingTimer); for (const l of this.links.values()) l.close(); this.links.clear(); try { this.peer.destroy(); } catch {} }
}

// handlers: { onOpen(), onMessage(msg), onClose(reason), onError(text) }
export class ClientNet {
  constructor(code, name, handlers) {
    this.h = handlers; this.link = new Link(0); this.closed = false; this.ping = 0;
    const tag = Math.random().toString(36).slice(2);
    this.peer = new window.peerjs.Peer(peerOptions());
    this.peer.on('error', (err) => this.fail(err.type === 'peer-unavailable' ? 'No party with that code. Check the link, or ask the host to start one.' : `Connection problem (${err.type || err})`));
    this.peer.on('open', () => {
      for (const ch of ['r', 'u']) {
        const conn = this.peer.connect(PREFIX + code, { label: ch, reliable: ch === 'r', serialization: 'json', metadata: { tag, name } });
        this.link[ch] = conn;
        conn.on('data', (msg) => { this.link.heard = performance.now(); deliver((m) => this.handle(m), msg); });
        conn.on('open', () => { if (!this.link.open && this.link.r?.open && this.link.u?.open) { this.link.open = true; this.h.onOpen(); } });
        conn.on('close', () => this.fail('The host left the party.'));
      }
    });
    this.timeout = setTimeout(() => { if (!this.link.open) this.fail('Could not reach the host. Their network or yours may block direct connections.'); }, 15000);
    this.watch = setInterval(() => { if (this.link.open && performance.now() - this.link.heard > 6000) this.fail('The host stopped responding.'); }, 1000);
  }
  handle(msg) {
    if (msg.ty === 'ping') { this.link.send('r', { ty: 'pong', t: msg.t }); return; }
    if (msg.ty === 'yourPing') { this.ping = msg.ms; return; }
    this.h.onMessage(msg);
  }
  send(ch, msg) { this.link.send(ch, msg); }
  fail(reason) {
    if (this.closed) return;
    this.closed = true; clearTimeout(this.timeout); clearInterval(this.watch); this.link.close();
    try { this.peer.destroy(); } catch {}
    this.h.onClose(reason);
  }
  close() { this.closed = true; clearTimeout(this.timeout); clearInterval(this.watch); this.link.close(); try { this.peer.destroy(); } catch {} }
}
