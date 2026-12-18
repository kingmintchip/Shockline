// Game audio. Guns, melee and explosions play layered samples built from real CC0 firearm recordings
// (tools/audio/build_sfx.py -> src/audio_data.js; credits in art/audio/CREDITS.md). Each map has its own
// reverb (so every shot rings out in that space) and an ambience loop. UI blips and anything without a
// sample fall back to the synth recipes below.
// Rule of thumb: a pistol should sound like a shotgun, a shotgun like a cannon.
import { AUDIO } from './audio_data.js';

// Per-map space: reverb length/decay/brightness, an early echo (canyon slap), and the ambience level.
const SPACES = {
  relay:   { seconds: 3.6, decay: 2.2, bright: 0.55, echo: 0.23, echoGain: 0.35, wet: 0.5, amb: 0.32 }, // open canyon: long, airy, slap-back off the walls
  spindle: { seconds: 1.8, decay: 2.8, bright: 0.85, echo: 0.0, echoGain: 0, wet: 0.45, amb: 0.3 },    // roofed metal station: tighter, brighter
  cistern: { seconds: 4.2, decay: 1.6, bright: 0.3, echo: 0.11, echoGain: 0.25, wet: 0.65, amb: 0.36 }, // concrete channel over water: long, dark, wet
  confetti: { seconds: 2.8, decay: 2.2, bright: 0.7, echo: 0.0, echoGain: 0, wet: 0.5, amb: 0.3 },     // tiled indoor fun-plex atrium: bright, roomy
  halcyon: { seconds: 3.2, decay: 2.0, bright: 0.8, echo: 0.16, echoGain: 0.18, wet: 0.5, amb: 0.3 },   // glossy expo hall: bright tail, soft slap off the dome
  kosmograd: { seconds: 2.8, decay: 2.0, bright: 0.45, echo: 0.14, echoGain: 0.32, wet: 0.5, amb: 0.3 },  // poured-concrete campus: long hard tail, strong slap
  gunmetal: { seconds: 1.2, decay: 2.6, bright: 0.9, echo: 0.05, echoGain: 0.3, wet: 0.45, amb: 0.3 },  // tight chrome shaft: short, bright, ringing flutter
  whirligig: { seconds: 1.6, decay: 2.2, bright: 0.65, echo: 0.08, echoGain: 0.25, wet: 0.45, amb: 0.3 },  // big bright factory hall
  palmside: { seconds: 2.2, decay: 2.0, bright: 0.75, echo: 0.1, echoGain: 0.2, wet: 0.5, amb: 0.3 },  // big hard mall atrium: long, bright tail
  lumen: { seconds: 2.2, decay: 2.2, bright: 0.6, echo: 0.12, echoGain: 0.22, wet: 0.5, amb: 0.3 },     // stone rotunda under a dome: long, airy, a soft slap
  coralline: { seconds: 2.4, decay: 2.4, bright: 0.3, echo: 0.0, echoGain: 0, wet: 0.6, amb: 0.3 },     // tiled grotto under the sea: dark, wet, rolled-off highs
  starlite: { seconds: 1.2, decay: 3.0, bright: 0.6, echo: 0.09, echoGain: 0.3, wet: 0.35, amb: 0.3 },  // open desert night: short and dry, slap off the motel walls
};

export class Sfx {
  constructor() { this.ctx = null; this.volume = 0.6; this.buffers = {}; this.lastPick = {}; this.mapName = 'relay'; this.amb = null; this.ambLevel = 1; }

  init() {
    if (this.ctx) { if (this.ctx.state === 'suspended') this.ctx.resume(); return; }
    const AC = window.AudioContext || window.webkitAudioContext;
    if (!AC) return;
    const c = (this.ctx = new AC());
    // master: gain -> compressor (keeps big sounds big without clipping) -> out
    this.comp = c.createDynamicsCompressor();
    this.comp.threshold.value = -14; this.comp.knee.value = 8; this.comp.ratio.value = 6;
    this.comp.attack.value = 0.002; this.comp.release.value = 0.18;
    this.master = c.createGain(); this.master.gain.value = this.volume;
    // underwater muffle: a low-pass that stays wide open until setMuffled(true)
    this.muff = c.createBiquadFilter(); this.muff.type = 'lowpass'; this.muff.frequency.value = 20000; this.muff.Q.value = 0.7;
    this.master.connect(this.muff); this.muff.connect(this.comp); this.comp.connect(c.destination);
    // reverb send: a big hangar-like room
    this.verb = c.createConvolver(); this.verb.buffer = this.impulse(2.4, 2.6);
    this.verbIn = c.createGain(); this.verbIn.gain.value = 0.55;
    this.verbIn.connect(this.verb); this.verb.connect(this.master);
    // distortion for crunch
    this.shaper = c.createWaveShaper(); this.shaper.curve = this.distCurve(18); this.shaper.oversample = '2x';
    this.shaper.connect(this.master);
    const len = c.sampleRate;
    this.noiseBuf = c.createBuffer(1, len, c.sampleRate);
    const d = this.noiseBuf.getChannelData(0);
    for (let i = 0; i < len; i++) d[i] = Math.random() * 2 - 1;
    this.arcHum = null;
    // ambience bus (its own level so it can sit under the action)
    this.ambBus = c.createGain(); this.ambBus.gain.value = this.ambLevel; this.ambBus.connect(this.master);
    this.decodeAll();
    this.setMap(this.mapName, true);
  }

  async decodeAll() {
    const c = this.ctx;
    const jobs = Object.entries(AUDIO).map(async ([name, list]) => {
      try {
        this.buffers[name] = await Promise.all(list.map((b64) => {
          const bin = atob(b64), bytes = new Uint8Array(bin.length);
          for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
          return c.decodeAudioData(bytes.buffer);
        }));
        if (name === `amb_${this.mapName}`) this.startAmbience();
      } catch (e) { console.warn('audio: could not decode', name, e); }
    });
    await Promise.all(jobs);
  }

  // Switch the room sound and the ambience loop to a map (relay, spindle, cistern, confetti, halcyon, starlite, coralline, kosmograd, gunmetal, whirligig, lumen, palmside).
  setMap(name, force = false) {
    if (!SPACES[name]) name = 'relay';
    if (name === this.mapName && !force) return;
    this.mapName = name;
    if (!this.ctx) return;
    const S = SPACES[name];
    this.verb.buffer = this.space(S);
    this.verbIn.gain.value = S.wet;
    this.startAmbience();
  }

  // Everything sounds dull and far away while your head is in the water (Coralline's flooded pit).
  setMuffled(on) {
    if (on === this.muffled || !this.ctx) return;
    this.muffled = on;
    this.muff.frequency.setTargetAtTime(on ? 650 : 20000, this.ctx.currentTime, on ? 0.04 : 0.12);
  }

  setAmbience(level) { this.ambLevel = level; if (this.ambBus) this.ambBus.gain.value = level; }

  startAmbience() {
    const buf = this.buffers[`amb_${this.mapName}`]?.[0];
    if (!this.ctx || !buf) return;
    const c = this.ctx, t = c.currentTime, S = SPACES[this.mapName];
    if (this.amb?.name === this.mapName) return;
    if (this.amb) { const old = this.amb; old.g.gain.setTargetAtTime(0, t, 0.6); setTimeout(() => { try { old.src.stop(); } catch {} }, 3000); }
    const src = c.createBufferSource(); src.buffer = buf; src.loop = true;
    const g = c.createGain(); g.gain.setValueAtTime(0.0001, t); g.gain.setTargetAtTime(S.amb, t, 0.8);
    src.connect(g); g.connect(this.ambBus); src.start(t, Math.random() * buf.duration);
    this.amb = { src, g, name: this.mapName };
  }

  space(S) { // stereo room impulse: early slap echo + a tail that darkens as it decays
    const c = this.ctx, sr = c.sampleRate, len = Math.floor(sr * S.seconds), buf = c.createBuffer(2, len, sr);
    for (let ch = 0; ch < 2; ch++) {
      const d = buf.getChannelData(ch); let lp = 0;
      for (let i = 0; i < len; i++) {
        const k = i / len, a = S.bright * (1 - k) + 0.04 * k; // one-pole lowpass that closes over time
        lp += a * ((Math.random() * 2 - 1) - lp);
        d[i] = lp * Math.pow(1 - k, S.decay) * (i < 300 ? i / 300 : 1);
      }
      if (S.echo) { // a couple of discrete reflections, slightly different per ear
        for (let r = 1; r <= 3; r++) {
          const at = Math.floor(sr * (S.echo * r + ch * 0.013));
          for (let j = 0; j < 400 && at + j < len; j++) d[at + j] += (Math.random() * 2 - 1) * S.echoGain * Math.pow(0.55, r - 1) * (1 - j / 400);
        }
      }
    }
    return buf;
  }

  // Play a recorded variation. vol ~1 near the player, smaller with distance (also darker and wetter).
  sample(name, vol, rate = 1) {
    const list = this.buffers[name]; if (!list?.length) return false;
    const c = this.ctx, t = c.currentTime;
    let i = Math.floor(Math.random() * list.length);
    if (list.length > 1 && i === this.lastPick[name]) i = (i + 1) % list.length;
    this.lastPick[name] = i;
    const src = c.createBufferSource(); src.buffer = list[i];
    src.playbackRate.value = rate * (1 + (Math.random() - 0.5) * 0.06);
    const g = c.createGain(); g.gain.value = Math.min(1.2, vol);
    const near = Math.min(1, vol);
    const lp = c.createBiquadFilter(); lp.type = 'lowpass'; lp.frequency.value = 1200 + 19000 * Math.pow(near, 1.6);
    src.connect(lp); lp.connect(g); g.connect(this.master);
    const send = c.createGain(); send.gain.value = 0.12 + (1 - near) * 0.55; g.connect(send); send.connect(this.verbIn);
    src.start(t);
    return true;
  }

  impulse(seconds, decay) {
    const c = this.ctx, len = Math.floor(c.sampleRate * seconds), buf = c.createBuffer(2, len, c.sampleRate);
    for (let ch = 0; ch < 2; ch++) {
      const d = buf.getChannelData(ch);
      for (let i = 0; i < len; i++) d[i] = (Math.random() * 2 - 1) * Math.pow(1 - i / len, decay) * (i < 400 ? i / 400 : 1);
    }
    return buf;
  }

  distCurve(k) {
    const n = 1024, curve = new Float32Array(n);
    for (let i = 0; i < n; i++) { const x = (i * 2) / n - 1; curve[i] = ((3 + k) * x * 20 * (Math.PI / 180)) / (Math.PI + k * Math.abs(x)); }
    return curve;
  }

  setVolume(v) { this.volume = v; if (this.master) this.master.gain.value = v; }

  route(node, o) {
    node.connect(o.dist ? this.shaper : this.master);
    if (o.verb) { const s = this.ctx.createGain(); s.gain.value = o.verb; node.connect(s); s.connect(this.verbIn); }
  }

  // filtered noise burst. o: {q, delay, verb, dist, to (filter sweep end), attack}
  noise(dur, type, freq, gain, o = {}) {
    const c = this.ctx, t = c.currentTime + (o.delay || 0);
    const src = c.createBufferSource(); src.buffer = this.noiseBuf;
    const f = c.createBiquadFilter(); f.type = type; f.frequency.setValueAtTime(freq, t); f.Q.value = o.q ?? 0.8;
    if (o.to) f.frequency.exponentialRampToValueAtTime(o.to, t + dur);
    const g = c.createGain();
    if (o.attack) { g.gain.setValueAtTime(0.0001, t); g.gain.exponentialRampToValueAtTime(gain, t + o.attack); }
    else g.gain.setValueAtTime(gain, t);
    g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
    src.connect(f); f.connect(g); this.route(g, o);
    src.start(t, Math.random() * 0.5); src.stop(t + dur + 0.05);
  }

  // pitched tone with a frequency sweep. o: {delay, verb, dist, attack}
  tone(type, f0, f1, dur, gain, o = {}) {
    const c = this.ctx, t = c.currentTime + (o.delay || 0);
    const osc = c.createOscillator(); osc.type = type;
    osc.frequency.setValueAtTime(f0, t); osc.frequency.exponentialRampToValueAtTime(Math.max(1, f1), t + dur);
    const g = c.createGain();
    if (o.attack) { g.gain.setValueAtTime(0.0001, t); g.gain.exponentialRampToValueAtTime(gain, t + o.attack); }
    else g.gain.setValueAtTime(gain, t);
    g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
    osc.connect(g); this.route(g, o);
    osc.start(t); osc.stop(t + dur + 0.05);
  }

  // Arc Repeater hum while the trigger is held; spin 0..1 raises pitch.
  arc(on, spin = 0, vol = 1) {
    if (!this.ctx) return;
    const c = this.ctx;
    if (on && !this.arcHum) {
      const o1 = c.createOscillator(), o2 = c.createOscillator(), g = c.createGain(), f = c.createBiquadFilter();
      o1.type = 'sawtooth'; o2.type = 'square'; f.type = 'bandpass'; f.Q.value = 3;
      g.gain.value = 0; o1.connect(f); o2.connect(f); f.connect(g); g.connect(this.master);
      o1.start(); o2.start();
      this.arcHum = { o1, o2, g, f };
    }
    if (!this.arcHum) return;
    const h = this.arcHum, t = c.currentTime;
    if (on) {
      h.o1.frequency.setTargetAtTime(90 + spin * 160, t, 0.05);
      h.o2.frequency.setTargetAtTime(181 + spin * 330, t, 0.05);
      h.f.frequency.setTargetAtTime(600 + spin * 1800, t, 0.05);
      h.g.gain.setTargetAtTime(0.025 * vol, t, 0.03);
    } else {
      h.g.gain.setTargetAtTime(0, t, 0.04);
      const old = h; this.arcHum = null;
      setTimeout(() => { try { old.o1.stop(); old.o2.stop(); } catch {} }, 300);
    }
  }

  play(name, vol = 1, p = {}) {
    if (!this.ctx || vol < 0.02) return;
    // recorded samples first (the guns' identity lives there); synth below is the fallback
    const gain = { pistol: 1.0, carbine: 0.75, carbineTail: 0.6, arc: 0.55, arcEnd: 0.7, scatter: 1.1, rail: 1.1, marksman: 0.9, orb: 0.8, explosion: 1.2, melee: 1.0, meleeKill: 1.1 }[name];
    if (gain && this.sample(name, vol * gain, name === 'arc' ? 1 + (p.spin || 0) * 0.22 : 1)) return;
    const v = Math.min(1.2, vol);
    const far = vol < 0.35; // distant shots: less crunch, more room
    switch (name) {
      // ---- map events
      case 'siren': // Kosmograd engine test warning: three rising wails
        for (let i = 0; i < 3; i++) {
          this.tone('sawtooth', 320, 760, 0.85, 0.09 * v, { delay: i * 1.0, attack: 0.15, verb: 0.6 });
          this.tone('square', 322, 764, 0.85, 0.04 * v, { delay: i * 1.0, attack: 0.15 });
        }
        break;
      case 'engineTest': // the test engine fires: a long rocket roar that dies away
        this.noise(8, 'lowpass', 900, 0.7 * v, { to: 200, attack: 0.4, verb: 0.8, dist: true });
        this.noise(6, 'bandpass', 2400, 0.18 * v, { to: 800, attack: 0.3, q: 0.6 });
        this.tone('sine', 55, 38, 7, 0.6 * v, { attack: 0.5 });
        break;
      case 'klaxon': // Whirligig fill cycle warning: three goofy two-tone honks
        for (let i = 0; i < 3; i++) {
          this.tone('square', 330, 330, 0.32, 0.08 * v, { delay: i * 0.9, verb: 0.6 });
          this.tone('square', 262, 262, 0.32, 0.08 * v, { delay: i * 0.9 + 0.36, verb: 0.6 });
        }
        break;
      case 'gooFill': // the vat floods: a low glugging rush with bubbly blips
        this.noise(2.2, 'lowpass', 700, 0.5 * v, { to: 250, attack: 0.2, verb: 0.6 });
        for (let i = 0; i < 8; i++) this.tone('sine', 180 + i * 37 % 120, 420 + i * 53 % 200, 0.12, 0.07 * v, { delay: 0.15 + i * 0.22 });
        break;
      case 'mallChime': // Palmside: the mall PA's soft three-note chime before the shop grates swap
        [784, 659, 523].forEach((f, i) => {
          this.tone('sine', f, f, 0.9, 0.09 * v, { delay: i * 0.42, attack: 0.01, verb: 0.8 });
          this.tone('triangle', f * 2, f * 2, 0.5, 0.02 * v, { delay: i * 0.42, attack: 0.01, verb: 0.8 });
        });
        break;
      case 'shutterRoll': // the grates roll: a metal rattle and a motor whine
        this.noise(2.6, 'bandpass', 1800, 0.22 * v, { q: 2.5, attack: 0.1, verb: 0.6 });
        for (let i = 0; i < 18; i++) this.noise(0.03, 'highpass', 3000, 0.08 * v, { delay: i * 0.14 });
        this.tone('sawtooth', 70, 95, 2.6, 0.04 * v, { attack: 0.2 });
        break;
      case 'lanesOn': // Gunmetal speed lanes power up
        this.tone('sawtooth', 110, 880, 0.9, 0.08 * v, { attack: 0.3, verb: 0.5 });
        this.tone('sine', 220, 1760, 0.9, 0.06 * v, { attack: 0.3 });
        break;
      case 'lanesOff':
        this.tone('sawtooth', 660, 90, 0.7, 0.06 * v, { verb: 0.4 });
        break;
      // ---- Funhouse
      case 'partyHorn': // Confetti Kills: a popper crack, then a buzzy party horn that droops at the end
        this.noise(0.05, 'highpass', 1800, 0.7 * v, { verb: 0.3 });
        this.noise(0.12, 'bandpass', 900, 0.35 * v, { q: 1.5, to: 400 });
        this.tone('sawtooth', 310, 350, 0.5, 0.11 * v, { delay: 0.05, attack: 0.03, verb: 0.35 });
        this.tone('square', 621, 702, 0.5, 0.035 * v, { delay: 0.05, attack: 0.03 });
        this.noise(0.5, 'bandpass', 1400, 0.06 * v, { delay: 0.05, q: 4, attack: 0.03 });
        this.tone('sawtooth', 350, 210, 0.2, 0.09 * v, { delay: 0.53, verb: 0.35 });
        break;
      case 'boing': // Bobblehead: a spring
        this.tone('sine', 170, 560, 0.22, 0.28 * v, { verb: 0.2 });
        this.tone('triangle', 340, 1100, 0.18, 0.07 * v);
        this.tone('sine', 560, 300, 0.25, 0.1 * v, { delay: 0.2 });
        break;
      // ---- weapons
      case 'pistol': // a pistol that sounds like a shotgun
        this.noise(0.05, 'highpass', 2500, 0.7 * v, { dist: !far });
        this.noise(0.25, 'lowpass', 1400, 0.9 * v, { to: 300, dist: !far, verb: 0.5 });
        this.tone('sine', 140, 45, 0.28, 0.9 * v, { verb: 0.3 });
        this.tone('square', 600, 120, 0.05, 0.15 * v, { dist: true });
        this.noise(0.03, 'bandpass', 3800, 0.22 * v, { delay: 0.07, q: 4 }); // slide
        break;
      case 'carbine': // tight punchy thump, one per round
        this.noise(0.035, 'bandpass', 2200, 0.55 * v, { q: 1.2, dist: !far });
        this.noise(0.12, 'lowpass', 1100, 0.6 * v, { to: 250, verb: 0.3 });
        this.tone('sine', 110, 50, 0.12, 0.6 * v);
        break;
      case 'carbineTail': // mechanical rattle after the burst
        for (let i = 0; i < 3; i++) this.noise(0.025, 'bandpass', 3000 + i * 400, 0.12 * v, { q: 5, delay: 0.04 + i * 0.035 });
        this.tone('square', 900, 700, 0.03, 0.05 * v, { delay: 0.15 });
        break;
      case 'arc': { // electric zap, pitch rises with spin
        const s = 1 + (p.spin || 0) * 0.9;
        this.tone('square', 1300 * s, 260 * s, 0.05, 0.14 * v, { dist: true });
        this.noise(0.05, 'highpass', 4000, 0.25 * v, { verb: 0.15 });
        this.tone('sawtooth', 220 * s, 140 * s, 0.04, 0.12 * v);
        break;
      }
      case 'arcEnd': // sizzle when you let go
        this.noise(0.45, 'highpass', 5000, 0.18 * v, { to: 9000, verb: 0.2 });
        this.tone('sine', 1600, 300, 0.35, 0.06 * v);
        break;
      case 'scatter': // a shotgun that sounds like a cannon
        this.noise(0.06, 'highpass', 1800, 0.9 * v, { dist: true });
        this.noise(0.7, 'lowpass', 2000, 1.2 * v, { to: 120, dist: !far, verb: 0.9 });
        this.tone('sine', 85, 28, 0.6, 1.3 * v, { verb: 0.4 });
        this.tone('triangle', 160, 50, 0.3, 0.5 * v, { dist: true });
        // pump action: back, forward
        this.noise(0.05, 'bandpass', 1800, 0.35 * v, { q: 3, delay: 0.36 });
        this.tone('square', 260, 180, 0.04, 0.12 * v, { delay: 0.36 });
        this.noise(0.05, 'bandpass', 2600, 0.4 * v, { q: 3, delay: 0.5 });
        this.tone('square', 340, 240, 0.04, 0.14 * v, { delay: 0.5 });
        break;
      case 'rail': // thunder: zap + thunderclap + rolling tail + capacitor recharge
        this.tone('sawtooth', 3200, 180, 0.35, 0.3 * v, { dist: true, verb: 0.4 });
        this.noise(0.08, 'highpass', 3000, 0.8 * v, { dist: true });
        this.noise(1.4, 'lowpass', 900, 1.0 * v, { to: 60, verb: 1.0, attack: 0.02 });
        this.tone('sine', 60, 22, 1.0, 1.2 * v);
        this.tone('sine', 300, 2400, 0.8, 0.05 * v, { delay: 0.15, attack: 0.3 }); // recharge whine
        break;
      case 'marksman': // dry crack with a short coil zing
        this.noise(0.04, 'highpass', 3200, 0.75 * v, { dist: !far });
        this.noise(0.35, 'lowpass', 1800, 0.7 * v, { to: 250, verb: 0.7 });
        this.tone('sine', 110, 40, 0.3, 0.8 * v);
        this.tone('triangle', 1800, 3400, 0.12, 0.07 * v, { delay: 0.02 });
        break;
      case 'orb': // hollow thump and a wobbling plasma hum
        this.tone('sine', 180, 60, 0.35, 1.0 * v, { verb: 0.4 });
        this.noise(0.2, 'bandpass', 700, 0.4 * v, { to: 300, q: 2 });
        this.tone('triangle', 420, 260, 0.5, 0.12 * v, { delay: 0.05 });
        break;
      // Ion Cleaver. Your own swing is split in two so the whoosh lands on the cut: bladeWind as the blade
      // cocks, bladeStrike as it sweeps. Everyone else hears 'blade', both halves in one.
      case 'blade':
      case 'bladeWind': // the blade flares as it is drawn back: a hum climbing, a crackle along the edge
        this.tone('sine', 70, 150, 0.14, 0.35 * v, { attack: 0.03 });
        this.tone('sawtooth', 110, 210, 0.12, 0.05 * v, { dist: true, attack: 0.04 });
        this.noise(0.1, 'bandpass', 350, 0.22 * v, { to: 1000, q: 1.2, attack: 0.06 });
        this.noise(0.05, 'highpass', 6000, 0.06 * v, { delay: 0.02 });
        if (name === 'bladeWind') break;
        // fall through: the strike, a wind-up later
      case 'bladeStrike': { // the cut: a heavy hard-light whoosh tearing past, low hum riding under it
        const d = name === 'blade' ? 0.075 : 0;
        this.noise(0.11, 'bandpass', 500, 0.6 * v, { to: 3400, q: 1.1, attack: 0.035, delay: d });
        this.noise(0.2, 'bandpass', 3000, 0.4 * v, { to: 500, q: 1.3, delay: d + 0.09 });
        this.tone('sawtooth', 240, 85, 0.26, 0.13 * v, { dist: true, delay: d });
        this.tone('square', 480, 170, 0.14, 0.03 * v, { delay: d + 0.02 });
        this.tone('sine', 150, 50, 0.32, 0.55 * v, { delay: d, verb: 0.25 });
        this.noise(0.08, 'highpass', 6500, 0.12 * v, { delay: d + 0.05 });
        break;
      }
      case 'bladeCharge': // lunging in with the blade cocked: a rising, tightening whine
        this.tone('sawtooth', 170, 560, 0.38, 0.07 * v, { dist: true, attack: 0.12 });
        this.tone('sine', 60, 120, 0.4, 0.4 * v, { attack: 0.1 });
        this.noise(0.38, 'bandpass', 400, 0.3 * v, { to: 2400, q: 1.4, attack: 0.2 });
        break;
      case 'bladeKill': // the cut lands: a crack, a searing hiss and a deep drop
        this.noise(0.04, 'highpass', 1800, 0.9 * v, { dist: true });
        this.noise(0.18, 'bandpass', 2600, 0.5 * v, { to: 7000, q: 1.5 });
        this.noise(0.45, 'highpass', 3500, 0.3 * v, { to: 8000, verb: 0.3, delay: 0.03 });
        this.tone('sawtooth', 460, 80, 0.32, 0.22 * v, { dist: true });
        this.tone('sine', 95, 26, 0.55, 1.0 * v, { verb: 0.4 });
        break;
      case 'rocket': // Comet launch: a hollow cough, then the motor's roar tearing away
        this.noise(0.06, 'highpass', 1500, 0.7 * v, { dist: true });
        this.tone('sine', 95, 35, 0.35, 1.1 * v, { verb: 0.4 });
        this.noise(0.9, 'bandpass', 900, 0.8 * v, { to: 2600, q: 0.8, attack: 0.03, verb: 0.6 });
        this.noise(0.6, 'lowpass', 500, 0.5 * v, { to: 150, delay: 0.05 });
        break;
      case 'saucer': // a spring-loaded "thwip" and a rising whirr as the disc spins up and away
        this.noise(0.05, 'bandpass', 2400, 0.5 * v, { q: 2, dist: !far });
        this.tone('triangle', 300, 1400, 0.18, 0.25 * v, { verb: 0.3 });
        this.tone('square', 900, 1800, 0.12, 0.05 * v, { delay: 0.03 });
        this.tone('sine', 120, 60, 0.15, 0.5 * v);
        break;
      case 'ricochet': this.tone('sine', 2600, 1200, 0.18, 0.12 * v, { verb: 0.3 }); this.noise(0.05, 'highpass', 4000, 0.25 * v); break;
      case 'discHit': this.noise(0.08, 'bandpass', 1600, 0.6 * v, { q: 2, dist: true }); this.tone('square', 700, 300, 0.08, 0.15 * v); this.tone('sine', 110, 50, 0.15, 0.6 * v); break;
      case 'chill': // a cold hiss with a glassy shimmer, quiet: it fires ten times a second
        this.noise(0.12, 'highpass', 5500, 0.12 * v, { verb: 0.2 });
        this.tone('sine', 1900 + Math.random() * 500, 2400, 0.08, 0.025 * v);
        break;
      case 'swarm': // four quick motor coughs
        for (let i = 0; i < 4; i++) {
          this.noise(0.25, 'bandpass', 1100, 0.45 * v, { to: 2600, q: 0.9, delay: i * 0.06, attack: 0.02 });
          this.tone('sine', 110, 50, 0.15, 0.4 * v, { delay: i * 0.06 });
        }
        break;
      case 'lock': this.tone('square', 1500, 1500, 0.06, 0.07 * v); this.tone('square', 2000, 2000, 0.09, 0.07 * v, { delay: 0.08 }); break;
      case 'orbBounce': this.tone('sine', 520, 300, 0.12, 0.2 * v); this.tone('triangle', 900, 700, 0.08, 0.06 * v); break;
      // ---- melee
      case 'whoosh': this.noise(0.18, 'bandpass', 500, 0.35 * v, { to: 1800, q: 1.5, attack: 0.05 }); break;
      case 'lunge': this.noise(0.3, 'bandpass', 300, 0.4 * v, { to: 1200, q: 1, attack: 0.1 }); break;
      case 'melee':
        this.noise(0.15, 'lowpass', 700, 1.0 * v, { dist: true });
        this.tone('sine', 120, 40, 0.25, 1.1 * v, { verb: 0.25 });
        this.tone('square', 900, 500, 0.06, 0.18 * v, { dist: true }); // metal clank
        this.noise(0.08, 'bandpass', 3200, 0.3 * v, { q: 6 });
        break;
      case 'meleeKill': // from behind: deeper, with crunch
        this.play('melee', vol);
        this.noise(0.25, 'bandpass', 1400, 0.5 * v, { q: 2, dist: true, delay: 0.02 });
        this.tone('sine', 70, 25, 0.5, 1.0 * v, { verb: 0.4 });
        break;
      // ---- feedback
      case 'hit': this.tone('sine', 1700, 1700, 0.04, 0.12 * v); break;
      case 'head': this.tone('sine', 2500, 2500, 0.06, 0.18 * v); this.tone('triangle', 3700, 3700, 0.05, 0.06 * v); break;
      case 'shieldPop': this.noise(0.3, 'highpass', 2500, 0.45 * v, { verb: 0.3 }); this.tone('sine', 1300, 200, 0.3, 0.22 * v); break;
      case 'shieldCharge': this.tone('sine', 280, 950, 0.7, 0.1 * v); this.tone('triangle', 140, 475, 0.7, 0.06 * v); break;
      case 'beep': this.tone('square', 980, 980, 0.07, 0.06 * v); break;
      case 'explosion':
        this.noise(0.05, 'highpass', 1500, 0.9 * v, { dist: true });
        this.noise(1.3, 'lowpass', 1200, 1.2 * v, { to: 80, dist: !far, verb: 1.0 });
        this.tone('sine', 70, 20, 1.0, 1.3 * v);
        this.noise(0.6, 'bandpass', 4000, 0.15 * v, { delay: 0.15, q: 0.5, verb: 0.5 }); // debris
        break;
      case 'bounce': this.tone('triangle', 620, 380, 0.04, 0.12 * v); break;
      case 'throw': this.tone('square', 2200, 2200, 0.015, 0.08 * v); this.noise(0.15, 'bandpass', 800, 0.25 * v, { delay: 0.05 }); break;
      case 'reload': this.noise(0.04, 'bandpass', 1500, 0.25 * v, { q: 4 }); this.noise(0.05, 'bandpass', 2400, 0.3 * v, { q: 4, delay: 0.3 }); break;
      case 'empty': this.tone('square', 1400, 1400, 0.02, 0.08 * v); break;
      case 'pickup': this.tone('sine', 600, 1250, 0.12, 0.18 * v); break;
      case 'swap': this.noise(0.06, 'bandpass', 2200, 0.2 * v, { q: 3 }); this.noise(0.05, 'bandpass', 1300, 0.2 * v, { q: 3, delay: 0.2 }); break;
      case 'land': this.noise(0.08, 'lowpass', 300, 0.25 * v); break;
      case 'gib': // the suit bursts: a sharp crack, a wet thump and scrap clattering down
        this.noise(0.05, 'highpass', 2000, 0.8 * v, { dist: true });
        this.tone('sine', 120, 35, 0.4, 1.0 * v, { verb: 0.5 });
        this.noise(0.5, 'lowpass', 900, 0.6 * v, { to: 120, verb: 0.6 });
        for (let i = 0; i < 4; i++) this.tone('triangle', 900 + i * 430, 600 + i * 300, 0.05, 0.08 * v, { delay: 0.25 + i * 0.11 + Math.random() * 0.05 });
        break;
      case 'melt': // a searing hiss that sinks into a bubbling sizzle
        this.noise(1.6, 'bandpass', 5000, 0.35 * v, { to: 1200, q: 0.7, verb: 0.3 });
        this.tone('sawtooth', 220, 55, 1.2, 0.12 * v, { dist: true, attack: 0.1 });
        for (let i = 0; i < 5; i++) this.tone('sine', 300 + Math.random() * 300, 120, 0.06, 0.1 * v, { delay: 0.3 + i * 0.22 + Math.random() * 0.1 });
        break;
      case 'death': this.tone('sawtooth', 300, 55, 0.5, 0.18 * v, { verb: 0.3 }); break;
      case 'kill': this.tone('sine', 880, 880, 0.08, 0.15 * v); this.tone('sine', 1320, 1320, 0.1, 0.15 * v, { delay: 0.08 }); break;
    }
  }
}
