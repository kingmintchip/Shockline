"""Builds the Roblox game's sound bank: every punchy sound in one long file, because Roblox allows few audio uploads.

    python3 tools/audio/build_roblox_bank.py [folder for the separate sounds, to listen to]

Reads   art/audio/roblox2/src/   CC0 recordings (art/audio/roblox2/CREDITS.md)
Writes  art/audio/roblox2/bank.ogg, art/audio/roblox2/amb_confetti2.ogg, roblox/src/client/Bank.luau
Needs numpy, scipy, soundfile, and ffmpeg.

Every gun is the same five layers, so they belong together: a real bang for the crack, a recorded laser for the body, a falling
synth growl for the science fiction, a sub drop for the weight, and a short room. Nothing in a gun is a plain high tone: that is
what made the old ones ping. Everything with a note in it (hits, kills, rewards) is in D minor pentatonic, so they
sound like one tune when they pile up.
"""
import os, subprocess, sys, tempfile
import numpy as np
import soundfile as sf
from scipy import signal

SR = 44100
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
HOME = os.path.join(ROOT, 'art', 'audio', 'roblox2')
SRC = os.path.join(HOME, 'src')
rng = np.random.default_rng(1984)

# ------------------------------------------------------------------ helpers (all signals: (n, 2) float)
# Every sound comes in three takes, so none wears out: 1 as designed, 2 heavier and longer, 3 sharper and tighter. A take shifts what
# rec, drop, sub and gun make; notes stay in tune. The Arc has a fourth, close to 1.
#        recordings' speed, where the laser starts, its length, the sub's pitch, how much bite
TAKES = ((1, 1, 1, 1, 1.5), (0.92, 0.8, 1.18, 0.94, 1.05), (1.08, 1.27, 0.86, 1.06, 2.1), (0.97, 1.12, 1.05, 0.98, 1.3))
SOFT = {'arc': 0.6, 'chill': 0.7, 'hit': 0.7}  # heard so many times a second that big steps would sound like a tune
take = TAKES[0]
def set_take(name, i):
    global take
    k = SOFT.get(name, 1); take = tuple(a + (b - a) * k for a, b in zip(TAKES[0], TAKES[i]))
def alt(i, *names): return names[i % len(names)]

def rec(name, ratio=1.0, dur=None, at=0.0):
    """A recording from its first loud moment, `ratio` < 1 = lower and longer."""
    x, sr = sf.read(os.path.join(SRC, name + '.ogg'), always_2d=True); ratio *= take[0]
    x = np.repeat(x[:, :1], 2, 1) if x.shape[1] == 1 else x[:, :2]
    x = signal.resample_poly(x, int(round(1000 * SR / sr / ratio)), 1000, axis=0)
    a = np.abs(x).max(1)
    x = x[max(0, int(np.argmax(a > 0.25 * a.max())) - 60) + int(at * SR):]
    if dur: x = x[:int(dur * SR)]
    return fade(x / np.abs(x).max(), 0.0005, len(x) / SR * 0.3)

def fade(y, fin, fout):
    y = y.copy(); i, o = int(fin * SR), min(len(y), int(fout * SR))
    if i: y[:i] *= np.linspace(0, 1, i)[:, None]
    if o: y[-o:] *= (np.linspace(1, 0, o) ** 2)[:, None]
    return y

def filt(y, kind, f, order=2):
    return signal.sosfilt(signal.butter(order, f, btype=kind, fs=SR, output='sos'), y, axis=0)

def lp(y, f): return filt(y, 'lowpass', f)
def hp(y, f): return filt(y, 'highpass', f)
def bp(y, a, b): return filt(y, 'bandpass', [a, b])
def sat(y, drive): return np.tanh(y * drive) / np.tanh(drive)
def both(m): return np.stack([m, m], 1)
def T(dur): return np.arange(int(dur * SR)) / SR
def env(dur, attack, decay): t = T(dur); return np.minimum(1, t / attack) * np.exp(-t / decay)
def hiss(dur): return rng.standard_normal((int(dur * SR), 2)) * 0.3

def drop(f0, f1, dur, bend=5.0, wave='saw', detune=0.012):
    """The laser: a detuned pair falling fast at first and then settling, one to each side."""
    f0 = f1 + (f0 - f1) * take[1]; dur *= take[2]
    t = T(dur); f = f1 + (f0 - f1) * np.exp(-bend * t / dur); out = []
    for d in (-detune, detune):
        ph = np.cumsum(f * (1 + d)) / SR
        out.append({'saw': 2 * (ph % 1) - 1, 'square': np.sign(np.sin(2 * np.pi * ph)) * 0.8, 'sine': np.sin(2 * np.pi * ph)}[wave])
    return np.stack(out, 1) * env(dur, 0.001, dur / 3)[:, None]

def sub(f0, f1, dur, decay=None):
    f0, f1 = f0 * take[3], f1 * take[3]
    t = T(dur); ph = np.cumsum(f1 + (f0 - f1) * np.exp(-t / (dur * 0.12))) / SR
    return both(np.sin(2 * np.pi * ph) * env(dur, 0.002, decay or dur / 3))

def note(f, dur, decay, bright=2.0, attack=0.002):
    """A warm electric piano note, not a pure tone."""
    t = T(dur); m = bright * np.exp(-t / (decay * 0.4))
    y = np.sin(2 * np.pi * f * t + m * np.sin(2 * np.pi * f * t)) + 0.4 * np.sin(4 * np.pi * f * t) * np.exp(-t / (decay * 0.3))
    wide = np.sin(2 * np.pi * f * 1.004 * t + m * np.sin(2 * np.pi * f * 1.004 * t))
    e = env(dur, attack, decay)
    return fade(np.stack([(y + wide * 0.4) * e, (wide + y * 0.4) * e], 1) * 0.6, 0, dur * 0.25)

def mix(*parts):
    n = max(int(o * SR) + len(s) for s, _, o in parts); out = np.zeros((n, 2))
    for s, g, o in parts:
        a = int(o * SR); out[a:a + len(s)] += s * g
    return out

def room(seconds, decay, dark):
    t = T(seconds); ir = lp(rng.standard_normal((len(t), 2)) * np.exp(-t * 6.9 / decay)[:, None], dark)
    ir[:int(0.012 * SR)] = 0
    return ir / np.sqrt((ir ** 2).sum())
SMALL, BIG, HUGE = room(0.5, 0.45, 3200), room(1.2, 1.1, 2200), room(2.4, 2.2, 1500)

def verb(y, ir, wet):
    w = np.stack([signal.fftconvolve(y[:, c], ir[:, c]) for c in (0, 1)], 1); w[:len(y)] += 0; w *= wet; w[:len(y)] += y
    return w

def finish(y, peak=0.92, cut=28, tail=-46):
    y = hp(y - y.mean(0), cut); a = np.abs(y).max(1); y = y[:np.nonzero(a > a.max() * 10 ** (tail / 20))[0][-1] + 1]
    y = fade(y, 0, min(0.12, len(y) / SR / 3)); return y * peak / np.abs(y).max()

def gun(crack, body, growl, weight, extra=(), drive=2.2, ir=SMALL, wet=0.2, push=1.7):
    y = sat(mix(crack, body, growl, weight) * 0.8, drive)
    y = verb(mix((y, 1, 0), *extra), ir, wet)
    return loud(y + take[4] * bp(y, 650, 4500), push)  # the bite that small phone speakers can play, since they lose the sub

def loud(y, push=1.7): return finish(sat(y / np.abs(y).max(), push))

# ------------------------------------------------------------------ guns: i is the take
def pistol(i):  # a hand cannon that fires light
    return gun((rec(('shot_03', 'shot_01', 'shot_02')[i % 3], 0.85), 0.75, 0), (rec('laserLarge_000', 1.05), 0.8, 0),
               (lp(drop(1500, 95, 0.24, 6), 2600), 0.75, 0), (sub(170, 48, 0.3), 1.0, 0), [(hp(rec('bfh1_metal_hit_04', 1.3, 0.12), 300), 0.12, 0.07), (rec('bang_03', 0.8), 0.45, 0.005)], 2.6, BIG, 0.26, 2.6)
def scatter(i):  # five lasers at once over a cannon, gone in a quarter of a second, and then the pump, in step with GunAnim's
    fan = sum(np.pad(lp(drop(900 * k, 50 * k ** 0.5, 0.2, 7), 2600), ((int(j * 40), 5 * 40 - int(j * 40)), (0, 0))) for j, k in enumerate((1, 1.31, 1.68, 2.2, 2.9)))
    blast = gun((rec(alt(i, 'cannon_02', 'cannon_01', 'cannon_05'), 1.0, 0.3), 1.0, 0), (rec('explosionCrunch_000', 1.15, 0.32), 0.9, 0), (fan / 3, 1.0, 0),
                (sub(150, 40, 0.36, 0.1), 1.2, 0), (), 3.2, SMALL, 0.14, 3.0)
    slide = bp(hiss(0.11), 900, 4500) * np.sin(np.pi * T(0.11) / 0.11)[:, None]
    back = mix((slide, 0.35, 0), (rec('slam_05', 1.0, 0.16), 0.8, 0.1), (rec('bfh1_metal_hit_03', 0.95, 0.14), 0.5, 0.1), (sub(210, 95, 0.09), 0.5, 0.1))
    forth = mix((slide, 0.25, 0), (rec('slam_01', 1.0, 0.24), 1.0, 0.07), (rec('bfh1_metal_hit_04', 0.85, 0.2), 0.6, 0.07), (sub(180, 70, 0.13), 0.7, 0.07))
    return finish(mix((blast, 1, 0), (verb(mix((back, 0.42, 0), (forth, 0.5, 0.19)), SMALL, 0.15), 1, 0.33)))
def rail(i):  # the big one: a bolt of light tears the air, and the thunder follows
    tear = lp(drop(5200, 60, 0.75, 7, 'saw', 0.02), 4200)
    return gun((rec(alt(i, 'bang_05', 'bang_03', 'bang_06'), 0.9), 1.0, 0), (rec('laserLarge_002', 0.62), 1.0, 0), (tear, 0.95, 0), (sub(150, 30, 1.1), 1.3, 0),
               [(rec('explosionCrunch_003', 0.7), 0.5, 0.03), (bp(hiss(0.9), 500, 3000) * env(0.9, 0.05, 0.25)[:, None], 0.25, 0.05)], 2.6, HUGE, 0.34, 2.4)
def marksman(i):  # one hard, tight snap with a thud behind it
    return gun((rec(alt(i, 'shot_02', 'bang_06', 'shot_01'), 0.9, 0.6), 1.0, 0), (rec('laserRetro_001', 0.62), 0.75, 0), (lp(drop(2600, 110, 0.2, 7, 'square'), 3000), 0.6, 0),
               (sub(190, 46, 0.34), 1.1, 0), [(rec('bang_06', 0.75, 0.5), 0.35, 0.01)], 2.4, BIG, 0.2)
def arc(i):  # 12 to 16 a second, so each is short and low: a string of thumps with electricity on top
    zap = hp(hiss(0.1), 1800) * (rng.random((int(0.1 * SR), 1)) > 0.82) * 2.2 * env(0.1, 0.001, 0.035)[:, None]
    return gun((rec('shot_01', 1.15, 0.13), 0.85, 0), (rec('laserRetro_000', 0.7, 0.16), 0.8, 0),
               (lp(drop(1100, 120, 0.13, 5, 'square', 0.02), 2400), 0.8, 0), (sub(200, 72, 0.15, 0.05), 1.1, 0), [(zap, 0.32, 0)], 2.4, SMALL, 0.1)
def arcEnd(i):  # power running down
    w = drop(420, 45, 0.7, 3, 'saw'); t = np.arange(len(w)) / SR; w = w * (0.65 + 0.35 * np.sign(np.sin(2 * np.pi * (38 - 26 * t / t[-1]) * t)))[:, None]
    c = hp(hiss(0.6), 1500) * (rng.random((int(0.6 * SR), 1)) > 0.97) * 3 * env(0.6, 0.002, 0.18)[:, None]
    return finish(verb(mix((lp(w, 1100), 1, 0), (c, 0.35, 0)), SMALL, 0.3))
def orb(i):  # a mortar full of plasma
    wob = rec('forceField_003', 0.75, 0.5)
    return gun((rec(alt(i, 'cannon_01', 'cannon_04', 'cannon_02'), 0.8, 0.6), 0.9, 0), (rec('laserLarge_004', 0.7), 0.8, 0), (lp(drop(620, 58, 0.36, 4), 1400), 0.8, 0),
               (sub(130, 40, 0.45), 1.2, 0), [(wob, 0.35, 0.05)], 2.2, BIG, 0.22)
def rocket(i):
    burn = rec('thrusterFire_000', 1.25, 1.5) * np.exp(-T(1.5) / 0.55)[:, None]
    return gun((rec(alt(i, 'cannon_04', 'cannon_02', 'cannon_05'), 0.8), 1.0, 0), (rec('explosionCrunch_002', 0.85), 0.7, 0), (lp(drop(900, 50, 0.5, 5), 1500), 0.6, 0), (sub(120, 34, 0.6), 1.2, 0),
               [(burn, 0.75, 0.04), (bp(hiss(1.3), 300, 1800) * env(1.3, 0.05, 0.4)[:, None], 0.5, 0.05)], 2.4, BIG, 0.25)
def saucer(i):  # flung off a rail: a quick snap, then a small disc whirring up and away
    t = T(0.34); f = 150 + 260 * (1 - np.exp(-t / 0.07)); whir = both(2 * ((np.cumsum(f) / SR) % 1) - 1) * (0.55 + 0.45 * np.sin(2 * np.pi * 48 * t))[:, None] * env(0.34, 0.012, 0.11)[:, None]
    return gun((rec('bfh1_metal_hit_05', 1.3), 0.8, 0), (rec('laserSmall_000', 1.05), 0.8, 0), (lp(drop(1200, 140, 0.12, 5), 2500), 0.75, 0), (sub(210, 70, 0.2), 0.9, 0),
               [(lp(whir, 2000), 0.7, 0.01)], 2.2, SMALL, 0.12)
def chill(i):  # ten a second: a cold gust, no chime
    g = bp(hiss(0.24), 350 * take[1], 2600 * take[1]) * env(0.24, 0.012, 0.075)[:, None]
    return finish(verb(mix((g, 1.6, 0), (lp(drop(340, 130, 0.2, 3), 700), 0.6, 0), (sub(140, 70, 0.16, 0.05), 0.5, 0)), SMALL, 0.25))
def explosion(i):
    b = ('explosionCrunch_003', 'explosionCrunch_001', 'chunky')[i]
    return gun((rec(alt(i, 'cannon_02', 'cannon_04', 'cannon_05'), 0.62), 1.0, 0), (rec(b, (0.85, 0.8, 0.8)[i], 2.2), 1.1, 0), (lp(drop(500, 32, 0.9, 5), 700), 0.6, 0), (sub(95, 26, 1.3), 1.4, 0),
               [(hp(rec('bfh1_rock_breaking_01', 0.8), 500), 0.22, 0.12)], 3.0, HUGE, 0.32, 2.3)

# ------------------------------------------------------------------ fists and the Ion Cleaver
def melee(i):
    return gun((rec(('punch_05', 'punch_12', 'punch_20')[i], 0.85), 0.9, 0), (rec(alt(i, 'bfh1_hit_07', 'bfh1_hit_06', 'bfh1_hit_07'), 0.8), 1.0, 0), (rec('impactMetal_002', 0.9), 0.7, 0), (sub(160, 42, 0.3), 1.1, 0), (), 2.4, SMALL, 0.12)
def meleeKill(i):
    return gun((rec(alt(i, 'punch_12', 'punch_05', 'punch_20'), 0.7), 1.0, 0), (rec('explosionCrunch_000', 0.85), 0.9, 0), (rec('bfh1_hit_06', 0.75), 0.8, 0.01), (sub(130, 32, 0.6), 1.3, 0), [(hp(rec('bfh1_rock_breaking_01', 1.0, 0.4), 400), 0.25, 0.02)], 2.8, BIG, 0.2)
def whoosh(i):
    n = bp(hiss(0.26), 200 * take[1], 1500 * take[1]) * np.sin(np.pi * T(0.26) / 0.26)[:, None] ** 2
    return finish(mix((n, 2, 0), (lp(drop(180, 70, 0.24, 2, 'sine'), 400), 0.4, 0.03)))
def lunge(i):
    n = bp(hiss(0.42), 150 * take[1], 1300 * take[1]) * (np.sin(np.pi * T(0.42) / 0.42) ** 2)[:, None]
    return finish(mix((n, 2, 0), (rec('thrusterFire_003', 1.4, 0.4), 0.5, 0)))

# The Cleaver hums like a transformer and cuts like a torch.
def hum(f0, f1, dur, rate):
    t = T(dur); f = (f0 + (f1 - f0) * t / dur) * take[0]
    return lp(both(2 * ((np.cumsum(f) / SR) % 1) - 1) + both(2 * ((np.cumsum(f * 1.507) / SR) % 1) - 1) * 0.5, 900) * (0.75 + 0.25 * np.sin(2 * np.pi * rate * t))[:, None]
def bladeWind(i):  # drawn back: the hum swells
    h = hum(75, 170, 0.3, 27) * (np.sin(np.pi * T(0.3) / 0.3) ** 0.7)[:, None]
    return finish(verb(mix((h, 1, 0), (rec('laserSmall_000', 0.6, 0.2), 0.4, 0), (whoosh(i), 0.35, 0.02)), SMALL, 0.2))
def bladeCharge(i):
    h = hum(80, 260, 0.45, 36) * (T(0.45) / 0.45)[:, None] ** 0.8
    return finish(verb(mix((fade(h, 0.01, 0.08), 1, 0), (lunge(i), 0.4, 0)), SMALL, 0.2))
def bladeStrike(i):  # the cut through air
    n = bp(hiss(0.32), 250 * take[1], 2400 * take[1]) * np.sin(np.pi * T(0.32) / 0.32)[:, None] ** 2
    return gun((n, 1.6, 0), (rec('laserLarge_003', 0.8), 0.7, 0.05), (lp(drop(700, 70, 0.34, 4), 1500), 0.8, 0.04), (sub(140, 48, 0.35), 0.9, 0.05), (), 2.0, SMALL, 0.25)
def bladeKill(i):  # and through them: a sear on top of the heavy melee hit that plays with it
    sear = bp(hiss(0.7), 600, 4500) * (rng.random((int(0.7 * SR), 1)) > 0.6) * env(0.7, 0.002, 0.16)[:, None]
    return gun((rec('laserLarge_001', 0.7), 1.0, 0), (rec('explosionCrunch_000', 0.8), 0.7, 0), (lp(drop(1200, 45, 0.6, 5), 1600), 0.8, 0), (sub(130, 34, 0.7), 1.1, 0), [(sear, 0.6, 0.01)], 2.4, BIG, 0.25)
def land(i): return finish(mix((rec('bfh1_hit_07', 1.1, 0.2), 0.8, 0), (sub(120, 55, 0.14), 0.8, 0), (rec('bfh1_metal_hit_05', 0.9, 0.1), 0.25, 0.01)), cut=45)

# ------------------------------------------------------------------ what you are told: hits, kills, your own shield
D = 146.83                                      # D3; the scale is D F G A C
def st(n): return D * 2 ** (n / 12)
def hit(i):  # a knock, felt more than heard
    return finish(mix((rec('bfh1_wood_hit_02', 1.5, 0.09), 1.0, 0), (bp(rec('shot_01', 1.3, 0.06), 600, 5000), 1.0, 0), (sub(320, 150, 0.07, 0.022), 0.7, 0)), cut=110)
def head(i):  # the same knock with something cracking in it
    return finish(mix((hit(i), 0.9, 0), (hp(rec('bfh1_glass_hit_01', 0.6, 0.16), 700), 0.7, 0.004), (bp(rec('shot_02', 1.0, 0.1), 500, 4000), 0.8, 0), (rec('bfh1_metal_hit_04', 1.2, 0.14), 0.7, 0), (sub(420, 110, 0.12, 0.04), 0.9, 0)), cut=70)
def kill(i):  # a door slams on them, and two low notes say it was you
    stab = mix((note(st(0), 0.5, 0.16, 3.0), 0.8, 0), (note(st(7), 0.5, 0.16, 3.0), 0.7, 0.0), (note(st(12), 0.55, 0.18, 2.4), 0.7, 0.075), (note(st(alt(i, 19, 15, 24)), 0.5, 0.15, 1.8), 0.35, 0.075))
    return finish(verb(mix((sat(mix((rec(alt(i, 'impactMetal_003', 'impactMetal_000', 'impactMetal_002'), 0.9), 0.9, 0), (rec('bfh1_hit_07', 0.9), 0.8, 0), (sub(150, 42, 0.35), 1.1, 0)), 2.0), 0.8, 0), (stab, 0.55, 0.01)), SMALL, 0.22))
def spree(i):  # laid over the kill from the second in a row; code raises its pitch each time
    y = mix(*[(note(st(n), 0.7, 0.24, 2.6), 0.6, k * 0.055) for k, n in enumerate((0, 7, 12, 15, 19))], (rec('laserLarge_003', 0.8), 0.35, 0), (sub(150, 50, 0.4), 0.7, 0))
    return finish(verb(y, BIG, 0.3))
def shieldPop(i):  # glass under pressure
    return gun((rec('bfh1_glass_breaking_01', alt(i, 0.62, 0.55, 0.7)), 0.6, 0), (rec('laserLarge_001', 0.8), 0.7, 0), (lp(drop(1300, 80, 0.4, 5, 'square'), 1700), 0.6, 0), (sub(170, 45, 0.4), 1.0, 0), (), 2.0, BIG, 0.25)
def shieldCharge(i):
    t = T(1.0); f = 70 * take[0] * 2 ** (1.6 * t); y = both(2 * ((np.cumsum(f) / SR) % 1) - 1) * (np.minimum(1, t / 0.3) * np.minimum(1, (1.0 - t) / 0.2))[:, None]
    return finish(verb(mix((lp(y, 750), 1, 0), (rec('sfx_08a', 0.7), 0.3, 0.1)), SMALL, 0.3))
def beep(i):  # shield gone: a low pulse like a heartbeat, twice a second
    return finish(mix((lp(drop(210, 105, 0.16, 3, 'square'), 620), 0.8, 0), (sub(130, 60, 0.18, 0.06), 1.0, 0)))
def death(i):
    return finish(verb(mix((lp(drop(330, 38, 0.9, 2.4), 900), 0.9, 0), (rec('impactMetal_000', 0.7), 0.8, 0), (sub(110, 30, 0.8), 1.0, 0)), BIG, 0.3))
def gib(i):
    return gun((rec(alt(i, 'cannon_05', 'cannon_02', 'cannon_01'), 0.7), 1.0, 0), (rec('explosionCrunch_001', 0.95), 1.0, 0), (lp(drop(700, 40, 0.5, 6), 1000), 0.5, 0), (sub(120, 30, 0.8), 1.3, 0), [(hp(rec('bfh1_metal_falling_02', 0.8), 250), 0.3, 0.2)], 2.8, BIG, 0.25)
def pickup(i):
    y = mix((rec('bfh1_metal_hit_05', 1.2, 0.2), 0.7, 0), (note(st(alt(i, 7, 5, 7)), 0.4, 0.12, 2.5), 0.6, 0.02), (note(st(alt(i, 12, 12, 15)), 0.5, 0.16, 2.2), 0.7, 0.085), (sub(180, 75, 0.2), 0.7, 0))
    return finish(verb(y, SMALL, 0.2))

# ------------------------------------------------------------------ hands and things in the air
def reload(i): return finish(mix((rec('bfh1_metal_hit_03', 1.0, 0.16), 0.8, 0), (sub(220, 90, 0.08), 0.5, 0), (rec('bfh1_metal_hit_04', 0.85, 0.2), 1.0, 0.3), (sub(200, 70, 0.12), 0.7, 0.3)), cut=60)
def swap(i): return finish(mix((rec('bfh1_metal_hit_04', 1.35, 0.1), 0.7, 0), (rec('bfh1_metal_hit_05', 1.15, 0.2), 1.0, 0.18), (sub(180, 80, 0.1), 0.5, 0.18)), cut=60)
def empty(i): return finish(mix((rec('bfh1_metal_hit_05', 1.9, 0.07), 1, 0)), cut=120)
def throw(i): return finish(mix((rec('bfh1_metal_hit_04', 1.7, 0.06), 0.4, 0), (whoosh(i), 0.9, 0.03)), cut=60)
def bounce(i): return finish(mix((rec('impactMetal_004', 1.7, 0.12), 1, 0), (rec('bfh1_metal_hit_04', 1.3, 0.1), 0.6, 0)), cut=80)
def orbBounce(i): return finish(verb(mix((rec('impactMetal_004', 0.9, 0.3), 0.8, 0), (lp(drop(420, 95, 0.24, 4), 900), 0.8, 0)), SMALL, 0.25))
def ricochet(i): return finish(verb(mix((rec('bfh1_metal_hit_04', 0.8, 0.25), 0.9, 0), (rec('impactMetal_002', 1.2, 0.2), 0.8, 0), (lp(drop(900, 180, 0.2, 4), 1500), 0.4, 0)), SMALL, 0.25))
def discHit(i): return gun((rec('punch_20', 0.9), 0.8, 0), (rec('bfh1_metal_hit_05', 0.8), 0.9, 0), (lp(drop(900, 80, 0.2, 5), 1600), 0.7, 0), (sub(160, 45, 0.28), 1.1, 0))

# ------------------------------------------------------------------ after the match. The code plays xpTick up the scale as the bar fills, and coin as each Bolt lands
def cardIn(i): return finish(verb(mix((whoosh(0), 0.5, 0), (rec('impactMetal_004', 0.8), 0.9, 0.14), (sub(140, 48, 0.3), 0.9, 0.14)), SMALL, 0.25))
def xpTick(i):  # D4 with a click on the front
    return finish(mix((note(st(12), 0.24, 0.07, 1.6), 0.8, 0), (rec('chips-collide-1', 1.0, 0.05), 0.25, 0), (sub(294, 147, 0.06, 0.02), 0.4, 0)), cut=80)
def xpFill(i):  # under the ticks: a tank filling
    t = T(1.6); f = 73.4 * 2 ** (1.5 * (1 - (1 - t / 1.6) ** 3)); y = both(2 * ((np.cumsum(f) / SR) % 1) - 1) + both(2 * ((np.cumsum(f * 1.502) / SR) % 1) - 1) * 0.6
    e = np.minimum(1, t / 0.15) * np.minimum(1, (1.6 - t) / 0.25)
    lo, hi = lp(y, 350), lp(y, 1600); k = (t / 1.6)[:, None] ** 1.5
    n = bp(hiss(1.6), 300, 1800) * k * 0.4
    return finish(verb((lo * (1 - k) + hi * k + n) * e[:, None], SMALL, 0.2))
def xpFull(i):  # the bar stops: it lands
    return finish(verb(mix((rec('impactMetal_004', 0.9), 0.7, 0), (note(st(0), 0.8, 0.3, 2.2), 0.6, 0), (note(st(7), 0.8, 0.3, 2.0), 0.55, 0), (note(st(12), 0.9, 0.35, 1.8), 0.6, 0), (sub(140, 60, 0.35), 0.8, 0)), BIG, 0.25))
def coin(i):  # a heavy Bolt dropped on the pile, no jackpot jingle
    return finish(mix((rec(f'chips-collide-{i + 1}', 0.8), 0.8, 0), (note(st(19), 0.3, 0.09, 1.4), 0.4, 0), (sub(260, 120, 0.07, 0.025), 0.5, 0)), cut=80)
def coins(i):  # the last of them
    return finish(verb(mix((rec('chips-handle-6', 0.85), 0.7, 0), (rec('chips-stack-1', 0.75), 0.8, 0.05), (note(st(12), 0.7, 0.25, 1.8), 0.5, 0.06), (note(st(19), 0.7, 0.25, 1.6), 0.5, 0.06), (note(st(24), 0.8, 0.3, 1.2), 0.35, 0.12), (sub(150, 60, 0.25), 0.7, 0.05)), SMALL, 0.3))
def tune(notes, step, ring, chord, hits=True):
    parts = [(note(st(n), ring, ring * 0.38, 2.4), 0.5, k * step) for k, n in enumerate(notes)]; end = (len(notes)) * step
    for n in chord: parts += [(note(st(n), ring * 2, ring * 0.8, 2.2), 0.42, end), (lp(drop(st(n), st(n), ring * 1.6, 1), 1500), 0.12, end)]
    if hits: parts += [(rec('impactMetal_003', 0.8), 0.7, end), (sub(150, 44, 0.6), 1.0, end)]
    return finish(verb(mix(*parts), BIG, 0.35), tail=-40)
def levelUp(i): return tune((0, 7, 12, 15), 0.085, 0.7, (0, 7, 12, 19, 24))
def unlock(i): return tune((12, 15, 19), 0.07, 0.55, (3, 10, 15, 22), False)
def win(i): return tune((0, 0, 7, 12), 0.13, 0.9, (-12, 0, 7, 12, 16, 19))
def lose(i): return tune((12, 10, 7), 0.17, 0.8, (-12, 0, 3, 7))
def start(i):  # GO: doors blow open
    return finish(verb(mix((rec('laserLarge_003', 0.6), 0.6, 0), (rec('lowFrequency_explosion_001', 0.9), 0.8, 0), *[(note(st(n), 1.1, 0.45, 2.6), 0.45, 0) for n in (-12, 0, 7, 12)], (sub(130, 36, 0.8), 1.1, 0)), BIG, 0.3))

# name: (recipe, takes, level (your own, 0-1), is a real recording, has a far version)
BANK = {
    'pistol': (pistol, 3, .82, 1, 1), 'scatter': (scatter, 3, .96, 1, 1), 'rail': (rail, 3, .9, 1, 1), 'marksman': (marksman, 3, .78, 1, 1),
    'arc': (arc, 4, .62, 1, 1), 'arcEnd': (arcEnd, 3, .34, 1, 0), 'orb': (orb, 3, .76, 1, 1), 'rocket': (rocket, 3, .86, 1, 1), 'saucer': (saucer, 3, .72, 1, 0),
    'chill': (chill, 3, .3, 1, 0), 'explosion': (explosion, 3, .92, 1, 1), 'melee': (melee, 3, .8, 1, 0), 'meleeKill': (meleeKill, 3, .86, 1, 0),
    'bladeWind': (bladeWind, 3, .42, 1, 0), 'bladeCharge': (bladeCharge, 3, .4, 1, 0), 'bladeStrike': (bladeStrike, 3, .66, 1, 0), 'bladeKill': (bladeKill, 3, .74, 1, 0), 'land': (land, 3, .14, 1, 0),
    'whoosh': (whoosh, 3, .3, 1, 0), 'lunge': (lunge, 3, .36, 1, 0), 'hit': (hit, 3, .34, 1, 0), 'head': (head, 3, .5, 1, 0), 'kill': (kill, 3, .56, 0, 0), 'spree': (spree, 1, .42, 0, 0),
    'shieldPop': (shieldPop, 3, .74, 1, 0), 'shieldCharge': (shieldCharge, 3, .24, 0, 0), 'beep': (beep, 1, .26, 0, 0), 'death': (death, 3, .5, 1, 0), 'gib': (gib, 3, .88, 1, 0),
    'pickup': (pickup, 3, .4, 0, 0), 'reload': (reload, 3, .3, 1, 0), 'swap': (swap, 3, .24, 1, 0), 'empty': (empty, 3, .22, 1, 0), 'throw': (throw, 3, .26, 1, 0),
    'bounce': (bounce, 3, .26, 1, 0), 'orbBounce': (orbBounce, 3, .4, 1, 0), 'ricochet': (ricochet, 3, .5, 1, 0), 'discHit': (discHit, 3, .7, 1, 0),
    'cardIn': (cardIn, 1, .45, 0, 0), 'xpTick': (xpTick, 1, .34, 0, 0), 'xpFill': (xpFill, 1, .26, 0, 0), 'xpFull': (xpFull, 1, .46, 0, 0), 'coin': (coin, 4, .4, 0, 0), 'coins': (coins, 1, .5, 0, 0),
    'levelUp': (levelUp, 1, .6, 0, 0), 'unlock': (unlock, 1, .5, 0, 0), 'win': (win, 1, .6, 0, 0), 'lose': (lose, 1, .5, 0, 0), 'start': (start, 1, .6, 0, 0),
}
GAP = 0.25  # seconds of silence between two, so a region that runs late never plays the next one

def far(y, ir): return loud(verb(lp(y, 1300) * 0.7, ir, 0.6), 1.4)

# ------------------------------------------------------------------ Confetti: an empty fun-plex after closing. No hiss at all: that was the static
def confetti(dur=57.6):
    """Muzak drifting in from another floor, over the deep hum of the building."""
    beat, n = 0.9, int(dur * SR); out = np.zeros((n + 6 * SR, 2)); bar = 4 * beat   # 16 slow bars
    chords = [(-7, 0, 5, 9, 16), (-5, 2, 5, 10, 17), (-10, 0, 5, 7, 14), (-3, 0, 4, 7, 14)] * 4  # Gmaj7, Am7, Em7, Bm7
    tunes = [21, None, 19, 17, 14, None, None, 12, 16, None, 17, 19, None, None, 21, None]
    def add(y, g, at):
        a = int(at * SR); out[a:a + len(y)] += y[:len(out) - a] * g
    for b, c in enumerate(chords):
        for k, s in enumerate(c): add(note(st(s), 3.6, 1.5, 0.9, 0.02), 0.2, b * bar + k * 0.045)
        add(note(st(c[0] - 12), 3.4, 1.4, 0.5, 0.01), 0.34, b * bar)
        add(note(st(c[2]), 1.4, 0.4, 0.8, 0.01), 0.12, b * bar + 2.5 * beat)
        if b % 8 >= 2:  # the tune sits out now and then
            for k in range(4):
                s = tunes[(b * 4 + k) % 16]
                if s is not None: add(note(st(s), 2.0, 0.6, 1.0, 0.012), 0.13, b * bar + k * beat + (0.06 if k % 2 else 0))
    out[:6 * SR] += out[n:n + 6 * SR]; out = out[:n]                                  # the end rings over the start: no seam
    t = np.arange(n) / SR; wow = both(np.interp(t + 0.0035 * np.sin(2 * np.pi * 7 * t / dur * 4), t, out[:, 0])); wow[:, 1] = np.interp(t + 0.0035 * np.cos(2 * np.pi * 28 * t / dur), t, out[:, 1])
    tiled = np.concatenate([wow, wow]); m = lp(verb(tiled, room(3.0, 2.8, 1100), 0.9)[:2 * n], 1100)[n:]
    k = lambda f: round(f * dur) / dur                                                # whole turns in the loop
    hum = both(0.5 * np.sin(2 * np.pi * k(55) * t) + 0.3 * np.sin(2 * np.pi * k(82.5) * t) + 0.12 * np.sin(2 * np.pi * k(110) * t)) * (0.75 + 0.25 * np.sin(2 * np.pi * t / dur * 3))[:, None]
    y = m / np.abs(m).max() * 0.8 + hum * 0.13
    return y * 0.6 / np.abs(y).max()

# ------------------------------------------------------------------ writing it all
def ogg(y, path, q='6'):
    with tempfile.TemporaryDirectory() as d:
        w = os.path.join(d, 'x.wav'); sf.write(w, y, SR, subtype='PCM_16')
        subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', w, '-c:a', 'libvorbis', '-q:a', q, '-map_metadata', '-1', path], check=True)

def main():
    alone = sys.argv[1] if len(sys.argv) > 1 else None
    if alone: os.makedirs(alone, exist_ok=True)
    parts, at, rows, levels = [], 0.0, [], []
    def put(name, y):
        nonlocal at
        if alone: sf.write(os.path.join(alone, name + '.wav'), y, SR, subtype='PCM_16')
        pad = int(np.ceil((len(y) / SR + GAP) * 100) / 100 * SR) - len(y)            # each starts on a hundredth of a second
        parts.append(np.concatenate([y, np.zeros((pad, 2))])); rows.append(f'\t\t{name} = {{ {at:.2f}, {at + len(y) / SR:.3f} }},'); at += (len(y) + pad) / SR
    parts.append(np.zeros((int(0.1 * SR), 2))); at = 0.1
    for name, (make, takes, level, sampled, distant) in BANK.items():
        ys = []
        for i in range(takes):
            set_take(name, i if takes < 4 or name == 'arc' else 0); ys.append(make(i))
        set_take(name, 0)
        if name != 'coin':  # no take louder than another, going by the loudest tenth of a second
            power = [np.sqrt(np.convolve((y ** 2).mean(1), np.ones(SR // 10) / (SR // 10)).max()) for y in ys]; ys = [y * min(power) / q for y, q in zip(ys, power)]
        for i, y in enumerate(ys): put(f'{name}_{i + 1}', y)
        for i in range(2 if distant else 0): put(f'{name}_far_{i + 1}', far(ys[i], SMALL if name == 'arc' else HUGE))
        r = f'takes = {takes}, level = {level}' + (', sampled = true' if sampled else '') + (f', far = {{ takes = 2, level = {level * 0.95:.2f} }}' if distant else '')
        levels.append(f'\t\t{name} = {{ {r} }},')
    ogg(np.concatenate(parts), os.path.join(HOME, 'bank.ogg'))
    ogg(confetti(), os.path.join(HOME, 'amb_confetti2.ogg'))
    with open(os.path.join(ROOT, 'roblox', 'src', 'client', 'Bank.luau'), 'w') as f:
        f.write('-- GENERATED by tools/audio/build_roblox_bank.py. Many sounds in one uploaded file, since Roblox allows few uploads.\n'
                '--   at      where each is in it, in seconds: from, to\n--   levels  how to play them, as in Recordings.luau, which these replace\n'
                'return {\n\tat = {\n' + '\n'.join(rows) + '\n\t} :: { [string]: { number } },\n\tlevels = {\n' + '\n'.join(levels) + '\n\t} :: { [string]: any },\n}\n')
    print(f'{len(rows)} sounds, {at:.1f} s, {os.path.getsize(os.path.join(HOME, "bank.ogg")) / 1e6:.2f} MB')

if __name__ == '__main__':
    main()
