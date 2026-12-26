"""Builds SHOCKLINE's game audio from the CC0 Free Firearm Sound Library + rendered layers.

    python3 tools/audio/build_sfx.py "/path/to/Prepared SFX Library"

Writes one OGG per sound variation to art/audio/ and embeds them all in src/audio_data.js
(the game decodes them at start, so the single-file build keeps working offline).
Needs: numpy, scipy, soundfile, and ffmpeg on PATH (for OGG encoding).

Each gun = real recorded shot (transient + body) + sub-bass thump + a rendered signature layer
(slide, coil zap, pump, rail capacitor) + light saturation + a short baked room. The big arena tail is
added at runtime by the per-map reverb in src/audio.js, so every gun sits in the same space.
Licenses: see art/audio/CREDITS.md.
"""
import sys, os, glob, json, base64, subprocess, tempfile
import numpy as np
import soundfile as sf
from scipy import signal

SR = 44100
rng = np.random.default_rng(7)
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
LIB = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, '..', 'Prepared SFX Library')
OUT = os.path.join(ROOT, 'art', 'audio')

# ------------------------------------------------------------------ helpers (all signals: (n, 2) float)
_cache = {}
def load(rel):
    if rel not in _cache:
        x, sr = sf.read(os.path.join(LIB, rel), always_2d=True)
        if x.shape[1] == 1: x = np.repeat(x, 2, 1)
        x = signal.resample_poly(x, SR, sr, axis=0)
        _cache[rel] = x.astype(np.float64)
    return _cache[rel]

def shot(rel, t, dur, pre=0.004):
    """Slice one shot starting at onset t (seconds), with a short fade-in and a fade-out over the last 30%."""
    x = load(rel); a = max(0, int((t - pre) * SR)); b = min(len(x), a + int(dur * SR))
    y = x[a:b].copy()
    # snap the start to the first big sample so every shot hits on the beat
    k = int(np.argmax(np.abs(y[: int(0.05 * SR)]).max(1) > 0.3 * np.abs(y).max()))
    y = y[max(0, k - int(0.002 * SR)):]
    return fade(y, 0.002, dur * 0.3)

def fade(y, fin, fout):
    y = y.copy(); n = len(y)
    i = min(n, int(fin * SR)); o = min(n, int(fout * SR))
    if i: y[:i] *= np.linspace(0, 1, i)[:, None]
    if o: y[n - o:] *= (np.linspace(1, 0, o) ** 2)[:, None]
    return y

def pitch(y, ratio):
    """Resample: ratio < 1 = lower and longer (tape-style, keeps the punch)."""
    up, down = int(round(1000 / ratio)), 1000
    return signal.resample_poly(y, up, down, axis=0)

def filt(y, kind, f, order=2):
    sos = signal.butter(order, f, btype=kind, fs=SR, output='sos')
    return signal.sosfilt(sos, y, axis=0)

def sat(y, drive):
    return np.tanh(y * drive) / np.tanh(drive)

def mono(m):
    return np.stack([m, m], 1)

def env(n, attack, decay):
    t = np.arange(n) / SR
    e = np.minimum(1, t / max(attack, 1e-4)) * np.exp(-t / decay)
    return e

def sweep(f0, f1, dur, wave='sine'):
    n = int(dur * SR); t = np.arange(n) / SR
    f = f0 * (f1 / f0) ** (t / dur)
    ph = 2 * np.pi * np.cumsum(f) / SR
    if wave == 'sine': w = np.sin(ph)
    elif wave == 'saw': w = 2 * ((ph / (2 * np.pi)) % 1) - 1
    elif wave == 'square': w = np.sign(np.sin(ph)) * 0.7
    return w

def thump(f0, f1, dur, attack=0.002):
    w = sweep(f0, f1, dur) * env(int(dur * SR), attack, dur / 3.5)
    return mono(w)

def noise(dur):
    return rng.standard_normal((int(dur * SR), 2)) * 0.3

def room(seconds, decay, bright=6000, dark=1200):
    """Stereo impulse: decaying noise that gets darker over time."""
    n = int(seconds * SR); t = np.arange(n) / SR
    ir = rng.standard_normal((n, 2)) * (np.exp(-t * 6.9 / decay))[:, None]
    hi = filt(ir, 'lowpass', bright); lo = filt(ir, 'lowpass', dark)
    mix = np.linspace(0, 1, n)[:, None] ** 0.5
    ir = hi * (1 - mix) + lo * mix
    ir[: int(0.006 * SR)] = 0  # pre-delay
    return ir / np.sqrt((ir ** 2).sum())

def verb(y, ir, wet):
    w = np.stack([signal.fftconvolve(y[:, c], ir[:, c]) for c in range(2)], 1)
    out = np.zeros_like(w); out[: len(y)] += y
    return out + w * wet

def mix(*parts):
    """mix((signal, gain, offset_seconds), ...)"""
    n = max(int(o * SR) + len(s) for s, g, o in parts)
    out = np.zeros((n, 2))
    for s, g, o in parts:
        a = int(o * SR); out[a:a + len(s)] += s * g
    return out

def clank(freqs, dur, gain=1.0):
    """Metallic ring: a few inharmonic partials with fast decay + a noise click."""
    n = int(dur * SR); t = np.arange(n) / SR; m = np.zeros(n)
    for i, f in enumerate(freqs): m += np.sin(2 * np.pi * f * t + rng.random() * 6) * np.exp(-t / (dur / (2 + i)))
    click = filt(noise(0.01), 'highpass', 3000)[:, 0]
    m[: len(click)] += click * 2
    return mono(m / len(freqs) * gain)

def mech(dur=0.05, f=2200, gain=1.0):
    """A dry mechanical clack (bolt, pump, slide): resonant filtered noise burst + low knock."""
    b = filt(noise(dur), 'bandpass', [f * 0.7, f * 1.4], order=3) * env(int(dur * SR), 0.0005, dur / 5)[:, None]
    k = thump(320, 140, 0.04)
    return mix((b, 3.0 * gain, 0), (k, 0.5 * gain, 0))

def finish(y, peak=0.89, tail_db=-60):
    y = y - y.mean(0)
    # trim silent tail
    a = np.abs(y).max(1); thr = a.max() * 10 ** (tail_db / 20)
    last = np.nonzero(a > thr)[0]; y = y[: (last[-1] + 1) if len(last) else len(y)]
    y = fade(y, 0, min(0.05, len(y) / SR / 4))
    return y * (peak / max(1e-9, np.abs(y).max()))

ROOM_S = room(0.6, 0.45)          # baked "close room" for player guns
ROOM_M = room(1.4, 1.1)
ROOM_L = room(3.2, 2.6, 4000, 700)

# ------------------------------------------------------------------ recipes
P = {  # shots: (file, onset seconds)
    '1911': [('1911/A_34P.wav', 1.54), ('1911/A_34P.wav', 6.66), ('1911/A_42P.wav', 0.94), ('1911/A_42P.wav', 5.0)],
    'ar15': [('AR-15/D_24P.wav', 0.55), ('AR-15/D_24P.wav', 3.91), ('AR-15/D_32P.wav', 0.7), ('AR-15/D_32P.wav', 5.65)],
    'm45': [('Carl Gustav M45/G_24P.wav', t) for t in (0.18, 0.46, 0.76, 1.06)],
    'shotgun': [('Mossberg/N_26P.wav', 0.79), ('Mossberg/N_26P.wav', 4.57), ('Mossberg/N_30P.wav', 1.7), ('Model 12/K_17P.wav', 0.91), ('Nova/O_21P.wav', 0.43)],
    'bolt': [('Savage 10 .300 Blackout/T_17P.wav', 0.86), ('Savage 10 .300 Blackout/T_17P.wav', 4.25), ('Tikka/W_24P.wav', 0.75)],
    'lever': [('Marlin 336/I_17P.wav', 0.6), ('Marlin 336/I_17P.wav', 6.84), ('Model 1894/L_17P.wav', 0.59)],
}

def s_pistol(i):  # a pistol that sounds like a shotgun
    f, t = P['1911'][i % 4]; x = shot(f, t, 1.4)
    body = filt(pitch(x, 0.78), 'lowpass', 1500)
    slide = mech(0.05, 3200, 0.5)
    y = mix((x, 1.0, 0), (body, 0.55, 0), (thump(130, 42, 0.32), 0.75, 0), (slide, 0.45, 0.075))
    return finish(verb(sat(y, 1.6), ROOM_S, 0.18))

def s_carbine(i):  # tight punchy round (three play per burst)
    f, t = P['ar15'][i % 4]; x = shot(f, t, 0.55)
    y = mix((x, 1.0, 0), (filt(x, 'lowpass', 700), 0.4, 0), (thump(105, 45, 0.16), 0.55, 0))
    return finish(verb(sat(y, 1.4), ROOM_S, 0.08))

def s_carbine_tail(i):  # the room ringing out after the burst + bolt rattle
    f, t = P['ar15'][(i + 1) % 4]; x = load(f)[int((t + 0.12) * SR): int((t + 1.8) * SR)]
    x = fade(x, 0.03, 0.8)
    r = mix(*[(mech(0.03, 2600 + k * 500, 0.35), 1.0, 0.03 + k * 0.035) for k in range(3)], (mech(0.04, 1500, 0.3), 1.0, 0.16))
    return finish(mix((x, 1.0, 0), (r, 0.5, 0)), peak=0.6)

def s_arc(i):  # SMG crack pitched up + electric zap + crackle
    f, t = P['m45'][i % 4]; x = filt(pitch(shot(f, t, 0.21), 1.28), 'highpass', 220)
    z = filt(mono(sweep(1500, 320, 0.07, 'square')) * env(int(0.07 * SR), 0.001, 0.025)[:, None], 'bandpass', [400, 5000])
    n = filt(noise(0.09), 'highpass', 4500) * (rng.random((int(0.09 * SR), 1)) > 0.93) * 4
    y = mix((x, 0.8, 0), (z, 0.55, 0), (n, 0.4, 0.004), (thump(180, 70, 0.07), 0.35, 0))
    return finish(verb(sat(y, 2.0), ROOM_S, 0.1))

def s_arc_end(i):  # sizzle + coil wind-down when you let go
    n = int(0.6 * SR); t = np.arange(n) / SR
    hiss = filt(noise(0.6), 'highpass', 5000) * np.exp(-t / 0.18)[:, None]
    crack = filt(noise(0.6), 'highpass', 3000) * (rng.random((n, 1)) > 0.985) * 3 * np.exp(-t / 0.25)[:, None]
    wind = mono(sweep(900, 140, 0.5, 'saw') * env(int(0.5 * SR), 0.005, 0.15)) 
    return finish(verb(mix((hiss, 0.7, 0), (crack, 0.6, 0), (filt(wind, 'lowpass', 1800), 0.25, 0)), ROOM_S, 0.2), peak=0.55)

def pump(gain=1.0):  # slide back ... slide forward
    return mix((mech(0.05, 1700, gain), 1.0, 0), (thump(240, 160, 0.05), 0.3 * gain, 0),
               (mech(0.06, 2500, gain * 1.2), 1.0, 0.14), (clank([1900, 3100, 4600], 0.08, 0.5 * gain), 1.0, 0.14))

def s_scatter(i):  # a shotgun that sounds like a cannon
    f, t = P['shotgun'][i % 5]; x = shot(f, t, 1.8)
    cannon = filt(pitch(x, 0.68), 'lowpass', 900)
    y = mix((x, 1.0, 0), (cannon, 0.9, 0), (thump(78, 24, 0.75, 0.003), 1.0, 0), (pump(0.8), 0.55, 0.36))
    return finish(verb(sat(y, 2.2), ROOM_M, 0.22))

def s_rail(i):  # crack + capacitor zap + thunder roll + recharge whine
    f, t = P['bolt'][i % 3]; x = filt(shot(f, t, 1.8), 'highpass', 120)
    zap = filt(mono(sweep(4200, 160, 0.4, 'saw')) * env(int(0.4 * SR), 0.001, 0.12)[:, None], 'bandpass', [300, 7000])
    thunder = filt(pitch(shot(f, t, 1.6), 0.5), 'lowpass', 600)
    whine = mono(sweep(300, 2600, 0.85) * np.linspace(0, 1, int(0.85 * SR)) ** 2 * np.linspace(1, 0, int(0.85 * SR)) ** 0.3)
    y = mix((x, 1.0, 0), (sat(zap, 2.5), 0.45, 0), (thunder, 0.9, 0.01), (thump(62, 22, 1.0, 0.004), 1.0, 0), (whine, 0.07, 0.18))
    return finish(verb(sat(y, 1.5), ROOM_L, 0.25))

def s_marksman(i):  # lever rifle crack + coil chirp
    f, t = P['lever'][i % 3]; x = shot(f, t, 1.3)
    coil = filt(mono(sweep(700, 2600, 0.09, 'saw')) * env(int(0.09 * SR), 0.004, 0.04)[:, None], 'bandpass', [500, 6000])
    y = mix((x, 1.0, 0), (filt(pitch(x, 0.8), 'lowpass', 1100), 0.45, 0), (coil, 0.35, 0), (thump(110, 40, 0.25), 0.6, 0), (mech(0.04, 2800, 0.4), 0.5, 0.3))
    return finish(verb(sat(y, 1.5), ROOM_S, 0.15))

def s_orb(i):  # launcher thunk + plasma bloop
    f, t = P['shotgun'][(i + 2) % 5]; x = filt(pitch(shot(f, t, 1.0), 0.55), 'lowpass', 700)
    bloop = mono(sweep(420, 110, 0.22) * env(int(0.22 * SR), 0.003, 0.08))
    y = mix((x, 0.8, 0), (bloop, 0.7, 0), (thump(90, 40, 0.2), 0.6, 0), (filt(noise(0.2), 'bandpass', [1500, 5000]) * env(int(0.2 * SR), 0.01, 0.05)[:, None], 0.4, 0.02))
    return finish(verb(sat(y, 1.6), ROOM_S, 0.15))

def s_explosion(i):
    f, t = P['shotgun'][i % 5]; x = shot(f, t, 1.8)
    boom = filt(pitch(x, 0.38 + 0.05 * i), 'lowpass', 1300)
    debris = filt(noise(1.4), 'bandpass', [2000, 7000]) * (rng.random((int(1.4 * SR), 1)) > 0.97) * env(int(1.4 * SR), 0.05, 0.4)[:, None] * 3
    y = mix((x, 0.6, 0), (boom, 1.2, 0), (thump(60, 18, 1.4, 0.004), 1.2, 0), (debris, 0.25, 0.12))
    return finish(verb(sat(y, 2.4), ROOM_L, 0.3))

def s_melee(i):  # rifle-butt bash: dull body thud + armour clank
    f, t = P['shotgun'][(i + 3) % 5]; body = filt(pitch(shot(f, t, 0.6), 0.32), 'lowpass', 380)
    y = mix((body, 1.0, 0), (thump(150, 45, 0.25, 0.001), 0.9, 0), (clank([820 + 60 * i, 1370, 2210, 3480], 0.22, 0.9), 0.5, 0.003),
            (filt(noise(0.03), 'lowpass', 2500) * env(int(0.03 * SR), 0.0005, 0.008)[:, None], 1.5, 0))
    return finish(verb(sat(y, 2.0), ROOM_S, 0.12))

def s_melee_kill(i):  # from behind: heavier, with a crunch
    crunch = filt(noise(0.25), 'bandpass', [700, 3000]) * (rng.random((int(0.25 * SR), 1)) > 0.8) * env(int(0.25 * SR), 0.002, 0.07)[:, None] * 3
    y = mix((s_melee(i), 1.0, 0), (crunch, 0.6, 0.015), (thump(85, 25, 0.6, 0.002), 0.9, 0.01))
    return finish(verb(y, ROOM_M, 0.15))

SOUNDS = {
    'pistol': (s_pistol, 4), 'carbine': (s_carbine, 4), 'carbineTail': (s_carbine_tail, 2), 'arc': (s_arc, 4),
    'arcEnd': (s_arc_end, 1), 'scatter': (s_scatter, 3), 'rail': (s_rail, 3), 'marksman': (s_marksman, 3),
    'orb': (s_orb, 2), 'explosion': (s_explosion, 3), 'melee': (s_melee, 3), 'meleeKill': (s_melee_kill, 2),
}

# ------------------------------------------------------------------ ambience (rendered, seamless loops)
def loopify(y, xf=2.0):
    """Crossfade the end into the start so the loop has no seam."""
    n = int(xf * SR); head, body, tail = y[:n], y[n:-n], y[-n:]
    r = np.linspace(0, 1, n)[:, None]
    return np.concatenate([tail * (1 - r) + head * r, body])  # starts where the tail fades out

def lfo(n, rate, depth, base=1.0, phase=None):
    t = np.arange(n) / SR
    return base + depth * np.sin(2 * np.pi * rate * t + (rng.random() * 6 if phase is None else phase))

def smooth_noise(n, rate):
    """Slowly wandering 0..1 control signal."""
    k = max(2, int(n / SR * rate))
    pts = rng.random(k + 3)
    x = np.linspace(0, k, n)
    return np.interp(x, np.arange(k + 3), pts)

def wind(dur, center, width, gust_rate):
    n = int(dur * SR); w = np.zeros((n, 2)); blk = int(0.05 * SR)
    src = rng.standard_normal((n, 2))
    g = smooth_noise(n, gust_rate) ** 2
    fc = center * (0.6 + 0.8 * smooth_noise(n, gust_rate * 1.5))
    # three fixed bands, cross-faded by the wandering centre frequency
    bands = [filt(src, 'bandpass', [center * k * (1 - width), center * k * (1 + width)], 2) for k in (0.6, 1.0, 1.6)]
    wsel = np.clip((fc / center - 0.6) / 0.8, 0, 1)[:, None]
    w = bands[0] * (1 - wsel) + bands[1] * (1 - np.abs(wsel - 0.5) * 2) + bands[2] * wsel
    return w * (0.25 + g[:, None])

def hum(dur, f0, harmonics, gain):
    n = int(dur * SR); t = np.arange(n) / SR; m = np.zeros(n)
    for k, a in harmonics: m += a * np.sin(2 * np.pi * f0 * k * t)
    return mono(m * gain)

def pad(dur, notes, cutoff, detune=0.004):
    n = int(dur * SR); t = np.arange(n) / SR; out = np.zeros((n, 2))
    for f in notes:
        for c, d in ((0, -detune), (1, detune)):
            ph = 2 * np.pi * f * (1 + d) * t
            out[:, c] += (2 * ((ph / (2 * np.pi)) % 1) - 1) + 0.5 * (2 * (((ph * 1.003) / (2 * np.pi)) % 1) - 1)
    sweepc = cutoff * (0.6 + 0.6 * smooth_noise(n, 0.08))
    lo, hi = filt(out, 'lowpass', cutoff * 0.6), filt(out, 'lowpass', cutoff * 1.4)
    k = ((sweepc - cutoff * 0.6) / (cutoff * 0.8)).clip(0, 1)[:, None]
    return (lo * (1 - k) + hi * k) / (len(notes) * 3)

def events(dur, rate, make, spread=1.0):
    """Scatter one-shot sounds through the loop (never in the crossfade zone)."""
    n = int(dur * SR); out = np.zeros((n, 2)); t = 2.5
    while True:
        t += rng.exponential(1 / rate)
        if t > dur - 3: break
        s = make(); pan = 0.5 + (rng.random() - 0.5) * spread
        a = int(t * SR); b = min(n, a + len(s)); s = s[: b - a]
        out[a:b, 0] += s[:, 0] * (1 - pan) * 2; out[a:b, 1] += s[:, 1] * pan * 2
    return out

def amb_relay(dur=24):
    """Relay: 70s supergraphic relay station in a canyon. Canyon wind, transformer hum, telemetry chirps, radio static."""
    n = int(dur * SR)
    w = wind(dur, 500, 0.35, 0.12)
    whistle = filt(wind(dur, 1800, 0.05, 0.2), 'bandpass', [1600, 2100]) * 0.5
    h = hum(dur, 60, [(1, 0.5), (2, 0.35), (3, 0.15), (5, 0.06)], 0.05) * lfo(n, 0.07, 0.3)[:, None]
    def chirp():
        f = rng.choice([880, 1046, 1318, 1568, 1760]); k = rng.integers(2, 5); parts = []
        for j in range(k): parts.append((mono(np.sin(2 * np.pi * (f * (1.5 if j % 2 else 1)) * np.arange(int(0.06 * SR)) / SR) * env(int(0.06 * SR), 0.003, 0.03)), 0.5, j * 0.09))
        return verb(mix(*parts), ROOM_L, 0.9) * 0.4
    def static():
        d = rng.uniform(0.8, 2.0); s = filt(noise(d), 'bandpass', [1200, 4000]) * np.sin(np.linspace(0, np.pi, int(d * SR)))[:, None]
        return s * 0.5
    y = mix((w, 0.9, 0), (whistle, 0.25, 0), (h, 1.0, 0), (events(dur, 0.12, chirp), 0.35, 0), (events(dur, 0.06, static), 0.2, 0))
    return finish(loopify(y), peak=0.5)

def amb_spindle(dur=24):
    """Spindle: 80s laser-grid station with a low-grav atrium. Synth pad drone, grid buzz, air handlers, distant arpeggio."""
    n = int(dur * SR)
    p = pad(dur, [55, 82.4, 110, 164.8], 900)
    air = filt(rng.standard_normal((n, 2)), 'lowpass', 400) * 0.08
    buzz = hum(dur, 120, [(1, 0.4), (3, 0.3), (5, 0.2), (7, 0.1)], 0.03) * (0.6 + 0.4 * (lfo(n, 6.5, 1, 0)[:, None] > 0))
    grid = mono(np.sin(2 * np.pi * 3520 * np.arange(n) / SR) * 0.012 * lfo(n, 0.3, 0.8))
    def arp():
        notes = [220, 261.6, 329.6, 392, 440, 523.2]; seq = rng.choice(notes, 6); parts = []
        for j, f in enumerate(seq):
            tone = sweep(f, f, 0.18, 'saw') * env(int(0.18 * SR), 0.004, 0.06)
            parts.append((filt(mono(tone), 'lowpass', 1800), 0.3, j * 0.125))
        return verb(mix(*parts), ROOM_L, 1.2) * 0.35
    y = mix((p, 1.0, 0), (air, 1.0, 0), (buzz, 1.0, 0), (grid, 1.0, 0), (events(dur, 0.07, arp), 0.4, 0))
    return finish(loopify(y), peak=0.5)

def amb_cistern(dur=24):
    """Cistern: cassette-futurist coolant channel. Running water, drips with echo, pump thrum, pipe groans, valve hiss."""
    n = int(dur * SR)
    src = rng.standard_normal((n, 2))
    water = filt(src, 'bandpass', [300, 2500]) * (0.6 + 0.4 * smooth_noise(n, 2.0)[:, None]) * 0.25
    bubbles = filt(src * (rng.random((n, 1)) > 0.995) * 6, 'bandpass', [600, 1800], 4) * 0.4
    thrum = hum(dur, 38, [(1, 0.6), (2, 0.3), (3, 0.1)], 0.12) * (0.55 + 0.45 * np.sin(2 * np.pi * 1.6 * np.arange(n) / SR) ** 2)[:, None]
    def drip():
        f = rng.uniform(900, 1700); d = 0.12; t = np.arange(int(d * SR)) / SR
        s = np.sin(2 * np.pi * f * (1 + 0.6 * t / d) * t) * np.exp(-t / 0.02)
        return verb(mono(s), ROOM_L, 1.5) * 0.5
    def groan():
        d = rng.uniform(1.5, 3.0); f = rng.uniform(55, 90)
        s = sweep(f, f * rng.uniform(0.8, 1.25), d, 'saw') * np.sin(np.linspace(0, np.pi, int(d * SR)))
        return verb(filt(mono(s), 'lowpass', 400), ROOM_L, 0.6) * 0.5
    def valve():
        d = rng.uniform(0.6, 1.4); s = filt(noise(d), 'highpass', 3500) * np.sin(np.linspace(0, np.pi, int(d * SR)))[:, None] ** 0.5
        return s * 0.6
    y = mix((water, 1.0, 0), (bubbles, 1.0, 0), (thrum, 1.0, 0), (events(dur, 0.5, drip), 0.5, 0), (events(dur, 0.06, groan), 0.6, 0), (events(dur, 0.05, valve), 0.25, 0))
    return finish(loopify(filt(y, 'lowpass', 6000)), peak=0.5)

def amb_confetti(dur=24):
    """Confetti: an empty 1980s Memphis-Milano fun-plex. Mall air handling, a food-court fountain, arcade
    cabinets bleeping in attract mode, and a far-off chime jingle echoing round the atrium (dead-mall nostalgia)."""
    n = int(dur * SR)
    hvac = filt(rng.standard_normal((n, 2)), 'lowpass', 350) * 0.09 + hum(dur, 120, [(1, 0.3), (2, 0.15)], 0.015)
    fountain = filt(rng.standard_normal((n, 2)), 'bandpass', [1500, 6000]) * (0.7 + 0.3 * smooth_noise(n, 3)[:, None]) * 0.05
    def arcade():
        parts = []; base = rng.choice([523.2, 659.2, 784, 1046.5])
        for j in range(rng.integers(3, 7)):
            f = base * rng.choice([1, 1.25, 1.5, 2]); d = 0.07
            parts.append((mono(sweep(f, f * rng.choice([1, 0.5, 2]), d, 'square') * env(int(d * SR), 0.002, 0.03)), 0.25, j * 0.08))
        return verb(filt(mix(*parts), 'lowpass', 3500), ROOM_L, 0.8) * 0.3
    def jingle():  # FM-ish bell motif, major key, far away
        notes = [784, 988, 1175, 1568, 1175, 988]; parts = []
        for j, f in enumerate(notes[: rng.integers(3, 7)]):
            d = 0.6; t = np.arange(int(d * SR)) / SR
            bell = np.sin(2 * np.pi * f * t + 2.0 * np.exp(-t / 0.15) * np.sin(2 * np.pi * f * 3.5 * t)) * np.exp(-t / 0.25)
            parts.append((mono(bell), 0.3, j * 0.22))
        return verb(filt(mix(*parts), 'lowpass', 4000), ROOM_L, 2.0) * 0.25
    y = mix((hvac, 1.0, 0), (fountain, 1.0, 0), (events(dur, 0.18, arcade), 0.4, 0), (events(dur, 0.05, jingle), 0.5, 0))
    return finish(loopify(filt(y, 'lowpass', 6000)), peak=0.5)

def amb_halcyon(dur=24):
    """Halcyon Expo: a 2001 tech pavilion on launch night. Big glossy hall air, a dreamy major-seventh pad drifting
    out of the pavilion PA, a far-off crowd murmur under the dome, and demo kiosks chiming as they boot."""
    n = int(dur * SR)
    air = filt(rng.standard_normal((n, 2)), 'lowpass', 280) * 0.08 + hum(dur, 100, [(1, 0.25), (3, 0.08)], 0.01)
    pa = pad(dur, [174.6, 220.0, 261.6, 329.6], 1400) * (0.7 + 0.3 * lfo(n, 0.05, 1.0)[:, None]) * 0.5
    pa = verb(pa, ROOM_L, 2.5) * 0.6
    crowd = filt(rng.standard_normal((n, 2)), 'bandpass', [250, 1400]) * (0.55 + 0.45 * smooth_noise(n, 1.5)[:, None]) * 0.05
    def kiosk():  # bright two- or three-note boot chime, FM bell, far away in the hall
        notes = [[1318.5, 1975.5], [1046.5, 1568, 2093], [1174.7, 1760]][rng.integers(0, 3)]; parts = []
        for j, f in enumerate(notes):
            d = 0.9; t = np.arange(int(d * SR)) / SR
            bell = np.sin(2 * np.pi * f * t + 1.4 * np.exp(-t / 0.2) * np.sin(2 * np.pi * f * 2.0 * t)) * np.exp(-t / 0.35)
            parts.append((mono(bell), 0.3, j * 0.16))
        return verb(filt(mix(*parts), 'lowpass', 5000), ROOM_L, 2.4) * 0.22
    y = mix((air, 1.0, 0), (pa, 1.0, 0), (crowd, 1.0, 0), (events(dur, 0.09, kiosk), 0.5, 0))
    return finish(loopify(filt(y, 'lowpass', 6000)), peak=0.5)

def amb_starlite(dur=24):
    """Starlite Motor Court: a 1958 desert motor court at dusk. Crickets, buzzing neon transformers, an original
    doo-wop-ish chord loop drifting from the diner jukebox, bowling pins crashing in the lanes, a truck on the highway."""
    n = int(dur * SR); t = np.arange(n) / SR
    air = filt(rng.standard_normal((n, 2)), 'lowpass', 220) * 0.05
    def cricket():
        f = rng.uniform(4200, 4800); k = rng.integers(3, 7); parts = []
        for j in range(k):
            d = 0.035; tt = np.arange(int(d * SR)) / SR
            parts.append((mono(np.sin(2 * np.pi * f * tt) * np.sin(np.pi * tt / d) ** 2), 0.5, j * 0.06))
        return mix(*parts) * 0.5
    buzz = hum(dur, 120, [(1, 0.4), (2, 0.25), (3, 0.2), (5, 0.08)], 0.02) * (0.7 + 0.3 * lfo(n, 0.13, 1.0)[:, None])
    # jukebox: I-vi-IV-V in C, a slow shuffle of soft organ chords through a lowpass, like it's coming through the diner glass
    chords = [[261.6, 329.6, 392.0], [220.0, 261.6, 329.6], [174.6, 220.0, 261.6], [196.0, 246.9, 293.7]]
    juke = np.zeros((n, 2)); bar = dur / 8
    for b in range(8):
        a, e = int(b * bar * SR), int((b + 1) * bar * SR)
        seg = np.zeros(e - a); tt = np.arange(e - a) / SR
        for f in chords[b % 4]:
            seg += np.sin(2 * np.pi * f * tt) + 0.3 * np.sin(2 * np.pi * f * 2 * tt)
        beat = 0.55 + 0.45 * (np.sin(np.pi * ((tt * 2.2) % 1.0)) ** 2)   # a lazy 12/8 pulse
        juke[a:e] += mono(seg * beat * np.minimum(1, np.minimum(tt, (e - a) / SR - tt) * 20))
    juke = verb(filt(juke / 6, 'lowpass', 1100), ROOM_L, 1.0) * 0.35
    def pins():
        d = 0.8; s_ = filt(noise(d), 'bandpass', [900, 5000]) * np.exp(-np.arange(int(d * SR)) / SR / 0.12)[:, None]
        roll = filt(noise(1.2), 'lowpass', 300) * np.linspace(0.2, 1, int(1.2 * SR))[:, None]
        return verb(mix((roll, 0.4, 0), (s_, 1.0, 1.2)), ROOM_L, 0.8) * 0.35
    def truck():
        d = rng.uniform(4, 6); tt = np.arange(int(d * SR)) / SR; env_ = np.sin(np.pi * tt / d) ** 2
        s_ = filt(noise(d), 'lowpass', 500) * env_[:, None] + mono(np.sin(2 * np.pi * 48 * tt) * env_ * 0.3)
        return s_ * 0.5
    y = mix((air, 1.0, 0), (buzz, 1.0, 0), (juke, 1.0, 0), (events(dur, 1.6, cricket), 0.35, 0), (events(dur, 0.08, pins), 0.45, 0),
            (events(dur, 0.05, truck), 0.5, 0))
    return finish(loopify(filt(y, 'lowpass', 9000)), peak=0.5)

def amb_coralline(dur=24):
    """Coralline: a 1992 undersea resort. Soft bubbling, deep hull creaks, distant whale-like groans, a fountain trickling
    into the pool, and a slow original harp-and-pad lounge tune from somewhere upstairs."""
    n = int(dur * SR)
    deep = filt(rng.standard_normal((n, 2)), 'lowpass', 160) * (0.7 + 0.3 * smooth_noise(n, 0.3)[:, None]) * 0.12
    fountain = filt(rng.standard_normal((n, 2)), 'bandpass', [700, 3000]) * (0.75 + 0.25 * smooth_noise(n, 4)[:, None]) * 0.035
    padl = verb(pad(dur, [130.8, 196.0, 246.9, 329.6], 700) * 0.45, ROOM_L, 2.5) * 0.5
    def bubble():
        parts = []
        for j in range(rng.integers(2, 6)):
            f = rng.uniform(500, 1300); d = 0.07; tt = np.arange(int(d * SR)) / SR
            parts.append((mono(np.sin(2 * np.pi * f * (1 + 2.5 * tt / d) * tt) * np.exp(-tt / 0.025)), 0.4, j * rng.uniform(0.04, 0.12)))
        return filt(mix(*parts), 'lowpass', 2500) * 0.5
    def creak():
        d = rng.uniform(1.2, 2.4); f = rng.uniform(70, 120)
        s_ = sweep(f, f * rng.uniform(0.7, 1.3), d, 'saw') * np.sin(np.linspace(0, np.pi, int(d * SR))) ** 2
        return verb(filt(mono(s_), 'bandpass', [80, 600]), ROOM_L, 1.0) * 0.4
    def whale():
        d = rng.uniform(3, 5); tt = np.arange(int(d * SR)) / SR; f0 = rng.uniform(160, 260)
        f = f0 * (1 + 0.35 * np.sin(np.pi * tt / d) + 0.05 * np.sin(2 * np.pi * 3 * tt))
        s_ = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.sin(np.pi * tt / d) ** 2
        return verb(filt(mono(s_), 'lowpass', 900), ROOM_L, 3.0) * 0.25
    def harp():
        notes = [261.6, 329.6, 392.0, 493.9, 523.2, 659.3]; parts = []; start = rng.integers(0, 3)
        for j in range(rng.integers(4, 7)):
            f = notes[(start + j) % len(notes)]; d = 1.6; tt = np.arange(int(d * SR)) / SR
            pl = (np.sin(2 * np.pi * f * tt) + 0.4 * np.sin(2 * np.pi * f * 2 * tt) + 0.15 * np.sin(2 * np.pi * f * 3 * tt)) * np.exp(-tt / 0.6)
            parts.append((mono(pl), 0.25, j * 0.18))
        return verb(filt(mix(*parts), 'lowpass', 3000), ROOM_L, 2.4) * 0.3
    y = mix((deep, 1.0, 0), (fountain, 1.0, 0), (padl, 1.0, 0), (events(dur, 0.5, bubble), 0.5, 0), (events(dur, 0.1, creak), 0.5, 0),
            (events(dur, 0.04, whale), 0.6, 0), (events(dur, 0.07, harp), 0.5, 0))
    return finish(loopify(filt(y, 'lowpass', 5000)), peak=0.5)

def amb_kosmograd(dur=24):
    """Kosmograd: a space campus at winter dusk. Cold wind over the plain, a buzzing sodium lamp, crows, a loose
    roofing sheet flapping now and then, and a crackly loudspeaker reading an invented countdown in a made-up language."""
    n = int(dur * SR)
    wind = filt(rng.standard_normal((n, 2)), 'bandpass', [180, 1400]) * (0.45 + 0.55 * smooth_noise(n, 0.25)[:, None] ** 2) * 0.09
    tt = np.arange(n) / SR
    buzz = mono(np.sign(np.sin(2 * np.pi * 100 * tt)) * 0.5 + np.sin(2 * np.pi * 200 * tt)) * 0.006 * (0.8 + 0.2 * smooth_noise(n, 2)[:, None])
    def crow():
        parts = []
        for j in range(rng.integers(1, 4)):
            d = 0.28; t_ = np.arange(int(d * SR)) / SR; f = rng.uniform(520, 680)
            s_ = np.sign(np.sin(2 * np.pi * f * (1 - 0.25 * t_ / d) * t_)) * np.sin(np.pi * t_ / d) ** 0.6
            parts.append((mono(s_), 0.25, j * rng.uniform(0.35, 0.5)))
        return verb(filt(mix(*parts), 'bandpass', [400, 2600]), ROOM_L, 2.0) * 0.3
    def flap():
        parts = []
        for j in range(rng.integers(2, 5)):
            d = 0.12; t_ = np.arange(int(d * SR)) / SR
            parts.append((filt(mono(rng.standard_normal(len(t_)) * np.exp(-t_ / 0.03)), 'lowpass', 900), 0.5, j * rng.uniform(0.15, 0.3)))
        return verb(mix(*parts), ROOM_L, 1.5) * 0.35
    def speaker():
        parts = []
        for j in range(rng.integers(3, 6)):       # syllables of a made-up language, band-limited like a loudspeaker
            d = rng.uniform(0.12, 0.3); t_ = np.arange(int(d * SR)) / SR; f = rng.uniform(120, 170)
            v = (np.sin(2 * np.pi * f * t_) + 0.6 * np.sin(2 * np.pi * f * 2 * t_) + 0.4 * np.sin(2 * np.pi * f * 3.1 * t_)) * np.sin(np.pi * t_ / d)
            parts.append((mono(v), 0.3, j * rng.uniform(0.28, 0.4)))
        return verb(filt(mix(*parts), 'bandpass', [500, 2500]), ROOM_L, 3.0) * 0.18
    y = mix((wind, 1.0, 0), (buzz, 1.0, 0), (events(dur, 0.12, crow), 0.6, 0), (events(dur, 0.06, flap), 0.5, 0),
            (events(dur, 0.05, speaker), 0.6, 0))
    return finish(loopify(filt(y, 'lowpass', 6000)), peak=0.5)


def amb_gunmetal(dur=24):
    """Gunmetal: inside a broadcast server. A deep machine hum, cooling fans rising and falling, relay clicks and soft
    data chirps, with a faint metallic ring from the shaft."""
    n = int(dur * SR)
    tt = np.arange(n) / SR
    hum = mono(np.sin(2 * np.pi * 55 * tt) + 0.5 * np.sin(2 * np.pi * 110 * tt) + 0.2 * np.sin(2 * np.pi * 165 * tt)) * 0.035
    fans = filt(rng.standard_normal((n, 2)), 'bandpass', [300, 2400]) * (0.5 + 0.5 * smooth_noise(n, 0.15)[:, None]) * 0.05
    def click():
        parts = []
        for j in range(rng.integers(1, 4)):
            d = 0.02; t_ = np.arange(int(d * SR)) / SR
            parts.append((filt(mono(rng.standard_normal(len(t_)) * np.exp(-t_ / 0.003)), 'highpass', 2000), 0.5, j * rng.uniform(0.05, 0.12)))
        return verb(mix(*parts), ROOM_L, 1.0) * 0.3
    def chirp():
        d = 0.18; t_ = np.arange(int(d * SR)) / SR; f = rng.choice([880, 1320, 1760])
        return verb(mono(np.sin(2 * np.pi * f * t_) * np.exp(-t_ / 0.05)), ROOM_L, 1.2) * 0.08
    def ring():
        d = 2.5; t_ = np.arange(int(d * SR)) / SR; f = rng.uniform(300, 420)
        s_ = (np.sin(2 * np.pi * f * t_) + 0.5 * np.sin(2 * np.pi * f * 2.76 * t_)) * np.exp(-t_ / 0.8)
        return verb(mono(s_), ROOM_L, 1.5) * 0.06
    y = mix((hum, 1.0, 0), (fans, 1.0, 0), (events(dur, 0.6, click), 0.5, 0), (events(dur, 0.25, chirp), 0.5, 0),
            (events(dur, 0.05, ring), 0.6, 0))
    return finish(loopify(filt(y, 'lowpass', 7000)), peak=0.5)

def amb_whirligig(dur=24):
    """Whirligig Works: a cartoon gadget factory on first shift. A stamping press keeps a swung beat (period divides the
    looped length, so the beat survives the crossfade), conveyor rollers rattle under a motor hum, springs boing, goo
    burps from the vat and a two-tone PA chime sounds once a loop."""
    n = int(dur * SR); tt = np.arange(n) / SR
    P = (dur - 2) / 8   # 2.75 s: eight bars in the 22 s loop that loopify leaves
    hum = mono(np.sin(2 * np.pi * 98 * tt) + 0.4 * np.sin(2 * np.pi * 196 * tt)) * 0.03 * lfo(n, 0.2, 0.2)[:, None]
    roll = filt(rng.standard_normal((n, 2)), 'bandpass', [500, 3000]) * (0.55 + 0.45 * np.sin(2 * np.pi * 9 * tt))[:, None] ** 2
    roll *= (0.6 + 0.4 * smooth_noise(n, 0.2))[:, None] * 0.035
    def stamp(big):
        d = 0.9; t_ = np.arange(int(d * SR)) / SR
        f = 55 + 70 * np.exp(-t_ / 0.03)
        thud = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t_ / 0.12)
        clank = sum(np.sin(2 * np.pi * fr * t_) * np.exp(-t_ / dk) for fr, dk in ((410, 0.25), (1130, 0.12), (1876, 0.08)))
        hiss = filt(rng.standard_normal(len(t_)), 'highpass', 3000) * np.exp(-((t_ - 0.12) / 0.08) ** 2) * 0.25
        return verb(mono(thud * (1.0 if big else 0.55) + clank * (0.12 if big else 0.07) + hiss), ROOM_L, 1.3)
    beat = np.zeros((n, 2))
    for k in range(int(dur / P) + 2):
        for off, big in ((0.0, True), (P * 0.58, False), (P * 0.75, False)):
            a = int((k * P + off) * SR)
            if a >= n: continue
            s_ = stamp(big); b = min(n, a + len(s_)); beat[a:b] += s_[: b - a]
    def boing():
        d = 0.7; t_ = np.arange(int(d * SR)) / SR; f0 = rng.uniform(220, 380)
        f = f0 * (1 + 0.35 * np.sin(2 * np.pi * 11 * t_) * np.exp(-t_ / 0.25))
        return verb(mono(np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t_ / 0.22)), ROOM_L, 1.0) * 0.12
    def burp():
        parts = []
        for j in range(rng.integers(2, 5)):
            d = 0.12; t_ = np.arange(int(d * SR)) / SR; f = rng.uniform(70, 120) * (1 + 1.5 * t_ / d)
            parts.append((mono(np.sin(2 * np.pi * np.cumsum(f) / SR) * np.sin(np.pi * t_ / d) ** 2), 1.0, j * rng.uniform(0.07, 0.15)))
        return filt(mix(*parts), 'lowpass', 900) * 0.35
    def chime():
        out = []
        for j, fr in enumerate((784, 659.3)):
            d = 1.6; t_ = np.arange(int(d * SR)) / SR
            bell = sum(a * np.sin(2 * np.pi * fr * m * t_) * np.exp(-t_ / (0.9 / m)) for m, a in ((1, 1), (2.0, 0.3), (3.0, 0.12)))
            out.append((verb(mono(bell), ROOM_L, 1.6), 1.0, j * 0.55))
        return mix(*out) * 0.07
    pa = np.zeros((n, 2)); c = chime(); a = int(9.5 * SR); pa[a:a + len(c)] += c[: n - a]
    y = mix((hum, 1.0, 0), (roll, 1.0, 0), (beat, 0.09, 0), (events(dur, 0.25, boing), 0.5, 0),
            (events(dur, 0.35, burp), 0.5, 0), (pa, 1.0, 0))
    return finish(loopify(filt(y, 'lowpass', 8000)), peak=0.5)

def amb_lumen(dur=24):
    """Lumen Academy: a sunlit 1997 magnet school rotunda. Airy stone hall, the orrery's gears ticking, a soft synth-pad
    "discovery" chime, a calm PA voice in made-up syllables, distant page turns and the greenhouse fountain."""
    n = int(dur * SR)
    air = filt(rng.standard_normal((n, 2)), 'lowpass', 320) * 0.06 + hum(dur, 120, [(1, 0.15), (2, 0.05)], 0.008)
    water = filt(rng.standard_normal((n, 2)), 'bandpass', [900, 4200]) * (0.6 + 0.4 * smooth_noise(n, 3.0)[:, None]) * 0.018
    def tick():   # brass gear escapement: a short metallic tick, sometimes a tock
        d = 0.06; t = np.arange(int(d * SR)) / SR; f = rng.choice([2400, 1800])
        s_ = np.sin(2 * np.pi * f * t) * np.exp(-t / 0.008) + 0.4 * np.sin(2 * np.pi * f * 1.51 * t) * np.exp(-t / 0.005)
        return verb(mono(s_), ROOM_L, 2.2) * 0.05
    ticks = np.zeros((n, 2))
    period = int(SR * 0.75)
    for a in range(int(2.5 * SR), n - int(3 * SR), period):
        s_ = tick(); ticks[a:a + len(s_)] += s_
    def chime():  # the "discovery" swell: a warm major-ninth pad blooming and fading, with a glassy bell on top
        d = 4.0; m = int(d * SR)
        p_ = pad(d, [261.6, 329.6, 392.0, 587.3], 1800) * (np.sin(np.pi * np.arange(m) / m) ** 2)[:, None]
        t = np.arange(m) / SR
        bell = np.sin(2 * np.pi * 1567.98 * t + 1.2 * np.exp(-t / 0.3) * np.sin(2 * np.pi * 3136 * t)) * np.exp(-t / 0.8)
        return verb(p_ * 0.8 + mono(bell) * 0.08, ROOM_L, 2.0) * 0.35
    def pa():     # calm narrator over the hall speakers: warm made-up syllables, band-limited, long tail
        parts = []
        for j in range(rng.integers(4, 8)):
            d = rng.uniform(0.14, 0.32); t_ = np.arange(int(d * SR)) / SR; f = rng.uniform(105, 135)
            v = (np.sin(2 * np.pi * f * t_) + 0.5 * np.sin(2 * np.pi * f * 2 * t_) + 0.3 * np.sin(2 * np.pi * f * 3.02 * t_)) * np.sin(np.pi * t_ / d)
            parts.append((mono(v), 0.25, j * rng.uniform(0.24, 0.36)))
        return verb(filt(mix(*parts), 'bandpass', [350, 3000]), ROOM_L, 3.0) * 0.14
    def page():   # a page turning somewhere in the library
        d = 0.35; t_ = np.arange(int(d * SR)) / SR
        s_ = rng.standard_normal(len(t_)) * np.sin(np.pi * t_ / d) ** 3
        return verb(filt(mono(s_), 'bandpass', [1500, 7000]), ROOM_L, 0.8) * 0.06
    y = mix((air, 1.0, 0), (water, 1.0, 0), (ticks, 1.0, 0), (events(dur, 0.06, chime), 0.6, 0),
            (events(dur, 0.05, pa), 0.6, 0), (events(dur, 0.25, page), 0.6, 0))
    return finish(loopify(filt(y, 'lowpass', 7000)), peak=0.5)

def amb_palmside(dur=24):
    """Palmside Galleria: an empty mall at 2 a.m. Slowed, warbly smooth jazz (our own chords and tune: electric piano,
    round bass, a breathy sax-like lead) from ceiling speakers, the fountain splashing, an escalator humming and ticking,
    a fluorescent buzz. The music's bar (2.75 s) divides the 22 s loop that loopify leaves, so it loops in time."""
    n = int(dur * SR); tt = np.arange(n) / SR
    bar = (dur - 2) / 8
    hz = lambda m: 440.0 * 2 ** ((m - 69) / 12)                                       # noqa: E731  MIDI note -> Hz
    chords = [(53, [57, 60, 64, 65]), (52, [55, 59, 62, 64]), (50, [53, 57, 60, 64]), (55, [53, 57, 59, 62])] * 2
    music = np.zeros(n)
    def ep(f, d):     # electric piano: sine + bell overtone, soft attack, long decay
        t_ = np.arange(int(d * SR)) / SR
        v = np.sin(2 * np.pi * f * t_ + 0.6 * np.exp(-t_ / 0.4) * np.sin(2 * np.pi * f * 7 * t_)) * np.exp(-t_ / 1.4)
        return v * np.minimum(1, t_ / 0.01)
    def put(v, at, g):
        a = int(at * SR); b = min(n, a + len(v)); music[a:b] += v[: b - a] * g
    for k, (root, notes) in enumerate(chords):
        t0 = k * bar
        for off in (0.0, bar * 0.375, bar * 0.75):
            for j, m in enumerate(notes):
                put(ep(hz(m), 2.2), t0 + off + 0.012 * j, 0.11 if off == 0 else 0.07)
        for off, m in ((0.0, root - 12), (bar * 0.5, root - 12 + 7), (bar * 0.875, root - 12 + 12)):   # round bass
            d = bar * 0.45; t_ = np.arange(int(d * SR)) / SR; f = hz(m)
            put((np.sin(2 * np.pi * f * t_) + 0.25 * np.sin(4 * np.pi * f * t_)) * np.exp(-t_ / 0.6) * np.minimum(1, t_ / 0.02), t0 + off, 0.28)
    # the lead: a lazy tune over the eight bars (MIDI note, start in bars, length in bars)
    tune = [(72, 0.0, 0.9), (69, 1.0, 0.5), (71, 1.5, 0.45), (67, 2.0, 1.4), (69, 3.5, 0.45), (72, 4.0, 0.7),
            (76, 4.75, 0.7), (74, 5.5, 0.45), (72, 6.0, 1.2), (69, 7.25, 0.6)]
    for m, st, ln in tune:
        d = ln * bar; t_ = np.arange(int(d * SR)) / SR; f = hz(m) * (1 + 0.006 * np.sin(2 * np.pi * 5.2 * t_) * np.minimum(1, t_ / 0.4))
        ph = 2 * np.pi * np.cumsum(f) / SR
        v = np.sin(ph) + 0.45 * np.sin(2 * ph) + 0.2 * np.sin(3 * ph) + 0.08 * rng.standard_normal(len(t_))   # breath
        v *= np.minimum(1, t_ / 0.12) * np.minimum(1, (d - t_) / 0.25)
        put(v, st * bar, 0.06)
    # tape wow: wobble the playback time, then squeeze it through a small ceiling speaker
    wob = tt + 0.006 * np.sin(2 * np.pi * 0.55 * tt) + 0.0015 * np.sin(2 * np.pi * 3.1 * tt)
    music = np.interp(wob, tt, music)
    music = sat(filt(mono(music), 'bandpass', [180, 3200]), 1.4)
    music = verb(music, ROOM_L, 1.4)[:n] * (0.75 + 0.25 * smooth_noise(n, 0.15))[:, None]
    fountain = filt(rng.standard_normal((n, 2)), 'bandpass', [700, 6000]) * (0.7 + 0.3 * smooth_noise(n, 4.0)[:, None]) * 0.02
    esc = hum(dur, 58, [(1, 0.5), (2, 0.3), (3, 0.1)], 0.012) * lfo(n, 0.3, 0.15)[:, None]
    tick = np.zeros((n, 2))
    for a in range(int(0.3 * SR), n, int(0.55 * SR)):                # escalator step plates passing the comb
        d = int(0.03 * SR); tick[a:a + d] += filt(rng.standard_normal((d, 2)), 'bandpass', [1200, 3000]) * np.exp(-np.arange(d) / (0.006 * SR))[:, None] * 0.02
    buzz = mono(sum(a * np.sin(2 * np.pi * 120 * k * tt) for k, a in ((1, 1), (2, 0.5), (3, 0.3), (5, 0.15)))) * 0.004 * (smooth_noise(n, 0.3) > 0.5)[:, None]
    y = mix((music, 0.9, 0), (fountain, 1.0, 0), (esc, 1.0, 0), (verb(tick, ROOM_L, 0.8)[:n], 1.0, 0), (buzz, 1.0, 0))
    return finish(loopify(filt(y[:n], 'lowpass', 7500)), peak=0.3)   # dense music: a lower peak keeps it as loud as the others

AMBIENCE = {'amb_relay': amb_relay, 'amb_spindle': amb_spindle, 'amb_cistern': amb_cistern, 'amb_confetti': amb_confetti,
            'amb_halcyon': amb_halcyon, 'amb_starlite': amb_starlite, 'amb_coralline': amb_coralline,
            'amb_kosmograd': amb_kosmograd, 'amb_gunmetal': amb_gunmetal, 'amb_lumen': amb_lumen,
            'amb_whirligig': amb_whirligig, 'amb_palmside': amb_palmside}

# ------------------------------------------------------------------ write
def to_ogg(y, path, q):
    with tempfile.NamedTemporaryFile(suffix='.wav', delete=False) as tmp:
        sf.write(tmp.name, np.clip(y, -1, 1).astype(np.float32), SR, subtype='PCM_16')
    subprocess.run(['ffmpeg', '-y', '-loglevel', 'error', '-i', tmp.name, '-c:a', 'libvorbis', '-q:a', str(q), path], check=True)
    os.unlink(tmp.name)

def add_ambience(names):
    """Render only these ambience loops and merge them into the existing src/audio_data.js (no gun library needed).
        python3 tools/audio/build_sfx.py --ambience amb_halcyon"""
    path = os.path.join(ROOT, 'src', 'audio_data.js')
    src = open(path).read()
    head, body = src.split('export const AUDIO = ', 1)
    data = json.loads(body.rstrip().rstrip(';'))
    for name in names:
        p = os.path.join(OUT, f'{name}.ogg'); to_ogg(AMBIENCE[name](), p, 0)
        data[name] = [base64.b64encode(open(p, 'rb').read()).decode()]
        print('wrote', os.path.relpath(p, ROOT), os.path.getsize(p) // 1024, 'KB')
    open(path, 'w').write(head + 'export const AUDIO = ' + json.dumps(data, separators=(',', ':')) + ';\n')

def main():
    if '--ambience' in sys.argv:
        return add_ambience(sys.argv[sys.argv.index('--ambience') + 1:])
    os.makedirs(OUT, exist_ok=True)
    data = {}
    for name, (fn, count) in SOUNDS.items():
        data[name] = []
        for i in range(count):
            p = os.path.join(OUT, f'{name}_{i + 1}.ogg'); to_ogg(fn(i), p, 4)
            data[name].append(base64.b64encode(open(p, 'rb').read()).decode())
            print('wrote', os.path.relpath(p, ROOT), os.path.getsize(p) // 1024, 'KB')
    for name, fn in AMBIENCE.items():
        p = os.path.join(OUT, f'{name}.ogg'); to_ogg(fn(), p, 0)
        data[name] = [base64.b64encode(open(p, 'rb').read()).decode()]
        print('wrote', os.path.relpath(p, ROOT), os.path.getsize(p) // 1024, 'KB')
    js = ('// GENERATED by tools/audio/build_sfx.py from the CC0 Free Firearm Sound Library + rendered layers.\n'
          '// Do not edit by hand. Credits and licenses: art/audio/CREDITS.md\n'
          'export const AUDIO = ' + json.dumps(data, separators=(',', ':')) + ';\n')
    open(os.path.join(ROOT, 'src', 'audio_data.js'), 'w').write(js)
    print('src/audio_data.js', len(js) // 1024, 'KB')

if __name__ == '__main__':
    main()
