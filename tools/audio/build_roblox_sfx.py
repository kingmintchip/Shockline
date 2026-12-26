"""Renders the sounds the Roblox version needs as files, and packs everything to upload.

    python3 tools/audio/build_roblox_sfx.py [folder for the packed files]

The browser game synthesises its reloads, blades, hits and cues as it plays (src/audio.js). Roblox can only play uploaded
files, so they are rendered here, into art/audio/roblox/. The guns, blasts, melee and ambience are the browser game's own
files in art/audio/, used as they are. With a folder, the whole set is copied there, ready for Studio's Asset Manager.
Roblox rules: .ogg, under 7 minutes and 20 MB, 48 kHz at most, and a monthly number of uploads, so we keep to one or two
versions of each new sound; Audio.luau varies the pitch.
Needs: numpy, scipy, soundfile, and ffmpeg on PATH. The gun library is not needed. Licenses: art/audio/CREDITS.md.
"""
import os, shutil, sys

DEST = sys.argv[1] if len(sys.argv) > 1 else None
sys.argv = sys.argv[:1]
import numpy as np
import soundfile as sf
import build_sfx as b
from build_sfx import SR, ROOM_L, ROOM_M, ROOM_S, clank, env, fade, filt, finish, mix, mono, noise, pitch, sat, sweep, thump, verb

OUT = os.path.join(b.OUT, 'roblox')
MAPS = ('confetti', 'gunmetal', 'starlite')  # the maps on Roblox so far
GUNS = ('pistol', 'carbine', 'carbineTail', 'scatter', 'rail', 'orb', 'arc', 'arcEnd', 'marksman', 'explosion', 'melee', 'meleeKill')


# ------------------------------------------------------------------ helpers
def rec(name):
    """One of the browser game's files, built from the CC0 recordings."""
    x, sr = sf.read(os.path.join(b.OUT, name + '.ogg'), always_2d=True)
    assert sr == SR
    return x if x.shape[1] == 2 else np.repeat(x, 2, 1)

def hiss(dur, lo, hi, attack, decay):
    return filt(noise(dur), 'bandpass', [lo, hi]) * env(int(dur * SR), attack, decay)[:, None]

def whoosh(dur, f0, f1, width=0.5, peak=0.4):
    """Air moving past: noise whose band slides from f0 to f1, loudest `peak` of the way in."""
    n = int(dur * SR); x = noise(dur); out = np.zeros((n, 2)); k = np.linspace(0, 1, n)
    steps = 9
    for i in range(steps):
        c = f0 * (f1 / f0) ** (i / (steps - 1))
        w = np.clip(1 - np.abs(k * (steps - 1) - i), 0, 1)[:, None]
        out += filt(x, 'bandpass', [c * (1 - width), min(c * (1 + width), 20000)]) * w
    shape = np.where(k < peak, (k / peak) ** 2, (1 - (k - peak) / (1 - peak)) ** 2)[:, None]
    return out * shape

def tone(f0, f1, dur, attack, decay, wave='sine'):
    return mono(sweep(f0, f1, dur, wave) * env(int(dur * SR), attack, decay))

def bell(notes, dur, attack=0.002):
    """A soft struck glass tone: each note with a few quieter overtones."""
    return mix(*[(tone(f * r, f * r, dur, attack, dur / (4 + 3 * i)), g, 0) for f in notes for i, (r, g) in enumerate(((1, 1), (2.01, .35), (3.02, .15), (5.4, .07)))])

def latch(f, weight=1.0, ring=0.5):
    """Metal seating in metal: a click, the part's own ring, and the weight behind it."""
    return mix((hiss(0.03, f, f * 2.2, 0.0004, 0.005), 3.0, 0), (clank([f * .52, f * .87, f * 1.31, f * 2.07], 0.09, ring), 0.7, 0),
               (thump(280, 130, 0.06, 0.001), 0.4 * weight, 0), (hiss(0.05, 400, 1300, 0.001, 0.012), 2.4 * weight, 0.001))

def scrape(dur, f0, f1):
    """A part sliding in its rails."""
    g = 0.6 + 0.4 * (b.rng.random((int(dur * SR), 1)) > 0.5)
    return whoosh(dur, f0, f1, 0.35, 0.6) * g

def crackle(dur, density, lo, decay):
    n = int(dur * SR)
    return filt(noise(dur) * (b.rng.random((n, 1)) > 1 - density) * 4, 'highpass', lo) * env(n, 0.002, decay)[:, None]

def room(y, wet=0.1, peak=0.89):
    return finish(verb(y, ROOM_S, wet), peak)


# ------------------------------------------------------------------ handling
def mag_out(): return room(mix((latch(2300, 0.5), 0.8, 0), (scrape(0.14, 900, 1900), 1.6, 0.03), (thump(170, 90, 0.08), 0.4, 0.12)))
def mag_in(): return room(mix((scrape(0.07, 1500, 1000), 1.2, 0), (latch(1700, 1.6, 0.6), 1.0, 0.06), (latch(3100, 0.3), 0.5, 0.10)))
def slide(): return room(mix((scrape(0.09, 1400, 2600), 1.3, 0), (latch(2100, 0.8), 0.8, 0.07), (latch(2700, 1.4, 0.8), 1.0, 0.17)))
def shell(): return room(mix((clank([1450, 2320, 3700], 0.05, 0.5), 0.6, 0), (scrape(0.09, 800, 1500), 1.1, 0.01), (latch(1900, 1.1, 0.4), 0.9, 0.09)))
def pump(): return room(mix((scrape(0.07, 900, 1500), 1.1, 0), (latch(1500, 1.3, 0.6), 1.0, 0.05), (scrape(0.06, 1500, 900), 0.9, 0.15), (latch(2200, 1.7, 0.8), 1.1, 0.20)))
def cell(): return room(mix((latch(1500, 1.6, 0.7), 1.0, 0), (tone(140, 520, 0.7, 0.15, 0.3, 'saw'), 0.10, 0.05), (tone(280, 1040, 0.7, 0.2, 0.3), 0.22, 0.05), (crackle(0.3, 0.02, 3000, 0.1), 0.5, 0.02)), 0.15)
def round_in(): return room(mix((scrape(0.24, 350, 700), 1.8, 0), (clank([420, 910, 1640], 0.18, 0.8), 0.9, 0.2), (thump(130, 55, 0.2, 0.001), 0.6, 0.22), (latch(1300, 1.4), 0.8, 0.23)), 0.18)
def core(): return room(mix((scrape(0.12, 500, 1000), 1.5, 0), (thump(150, 70, 0.18), 0.5, 0.1), (tone(240, 560, 0.5, 0.04, 0.16), 0.5, 0.12), (tone(363, 840, 0.5, 0.06, 0.14), 0.3, 0.12), (latch(1800, 0.7), 0.6, 0.1)), 0.18)
def swap(): return room(mix((whoosh(0.16, 500, 1200), 0.9, 0), (latch(1900, 0.8), 0.7, 0.04), (latch(1300, 1.1), 0.9, 0.17)))
def empty(): return room(mix((latch(2900, 0.35, 0.3), 1.0, 0), (latch(2200, 0.2, 0.2), 0.35, 0.05)), 0.06)
def throw(): return room(mix((clank([2600, 4100, 6300], 0.12, 0.6), 0.7, 0), (hiss(0.02, 3000, 8000, 0.0005, 0.004), 1.5, 0), (whoosh(0.26, 420, 1100), 1.5, 0.05)))


# ------------------------------------------------------------------ melee and the Ion Cleaver
def swing(): return finish(mix((whoosh(0.26, 350, 1500, 0.5, 0.45), 1.0, 0), (whoosh(0.2, 150, 420, 0.6, 0.5), 0.9, 0)))
def lunge(): return finish(mix((whoosh(0.4, 300, 1400, 0.6, 0.55), 1.5, 0), (thump(95, 45, 0.25, 0.02), 0.1, 0)))

def edge(dur, f0, f1, attack, decay):
    """The hard-light blade: two rough, slightly detuned hums under a crackle."""
    hums = mix((tone(f0, f1, dur, attack, decay, 'saw'), 0.5, 0), (tone(f0 * 1.013, f1 * 1.013, dur, attack, decay, 'saw'), 0.5, 0))
    return mix((filt(sat(hums, 3), 'lowpass', 1900), 1.0, 0), (tone(f0 / 2, f1 / 2, dur, attack, decay), 0.8, 0), (crackle(dur, 0.012, 3500, decay), 0.7, 0))

def blade_wind(): return finish(mix((edge(0.2, 110, 230, 0.05, 0.1), 0.8, 0), (whoosh(0.16, 450, 1500), 1.8, 0)))
def blade_strike(): return room(mix((whoosh(0.3, 3200, 450, 0.55, 0.22), 1.6, 0), (edge(0.42, 260, 85, 0.015, 0.12), 0.9, 0), (thump(150, 48, 0.3, 0.02), 0.8, 0)), 0.15)
def blade_charge(): return finish(mix((edge(0.45, 150, 480, 0.15, 0.4), 0.8, 0), (whoosh(0.45, 300, 2200, 0.5, 0.85), 1.0, 0)))
def blade_kill():
    hit = pitch(rec('melee_1'), 0.85)[: int(0.8 * SR)]
    return finish(verb(sat(mix((fade(hit, 0, 0.3), 0.8, 0), (hiss(0.7, 2500, 9000, 0.002, 0.16), 1.1, 0.01), (crackle(0.8, 0.03, 2500, 0.25), 0.8, 0.03),
                                (edge(0.5, 420, 70, 0.002, 0.14), 0.7, 0), (thump(95, 26, 0.6), 1.0, 0)), 1.6), ROOM_M, 0.2))


# ------------------------------------------------------------------ things that fly, and what they do when they land
def rocket(i):
    x = fade(filt(pitch(rec(f'scatter_{i + 1}')[: int(0.35 * SR)], 0.6), 'lowpass', 1100), 0, 0.3)
    roar = filt(noise(1.3), 'bandpass', [320, 3400]) * env(int(1.3 * SR), 0.04, 0.33)[:, None] * b.lfo(int(1.3 * SR), 31, 0.25)[:, None]
    return finish(verb(sat(mix((x, 0.7, 0), (roar, 4.0, 0.02), (whoosh(1.0, 900, 2800, 0.5, 0.15), 0.8, 0.03), (thump(92, 32, 0.45), 0.6, 0)), 1.8), ROOM_M, 0.25))
def bounce(): return room(mix((clank([1180, 1910, 3270, 5200], 0.14, 0.9), 0.9, 0), (thump(330, 170, 0.05, 0.0005), 0.7, 0), (hiss(0.02, 2000, 7000, 0.0004, 0.004), 1.5, 0)), 0.15)
def orb_bounce(): return room(mix((tone(520, 210, 0.3, 0.002, 0.08), 0.9, 0), (tone(781, 330, 0.25, 0.002, 0.06), 0.4, 0), (thump(150, 70, 0.14), 0.6, 0), (crackle(0.2, 0.02, 3000, 0.06), 0.6, 0)), 0.2)
def pulse():
    drop = sat(mix((tone(900, 45, 0.9, 0.001, 0.22, 'saw'), 0.5, 0), (tone(910, 47, 0.9, 0.001, 0.22, 'saw'), 0.5, 0)), 2.5)
    return finish(verb(sat(mix((filt(drop, 'lowpass', 3200), 0.8, 0), (crackle(1.1, 0.04, 2500, 0.3), 1.0, 0.01), (thump(75, 24, 0.9), 1.2, 0), (hiss(0.5, 1500, 7000, 0.002, 0.1), 0.8, 0)), 1.6), ROOM_L, 0.3))


# ------------------------------------------------------------------ hits, shields and deaths
def hit_shield(): return finish(mix((hiss(0.05, 2600, 8000, 0.0005, 0.010), 1.5, 0), (bell([1480, 2217], 0.12), 0.45, 0), (thump(300, 160, 0.05, 0.001), 0.5, 0)))
def hit_body(): return finish(sat(mix((hiss(0.07, 500, 2600, 0.0005, 0.016), 4.0, 0), (thump(210, 75, 0.12, 0.001), 0.6, 0), (latch(1500, 0.6, 0.3), 0.35, 0)), 1.5))
def head(): return finish(mix((hit_body(), 0.6, 0), (clank([2350, 3530, 5280], 0.28, 0.9), 0.9, 0), (bell([2350], 0.25), 0.4, 0)))
def hurt(): return finish(sat(mix((thump(130, 48, 0.22, 0.001), 0.6, 0), (hiss(0.09, 350, 1700, 0.0005, 0.024), 4.0, 0), (clank([640, 1090, 1720], 0.12, 0.5), 0.6, 0)), 1.6))
def shield_pop():
    shards = mix(*[(bell([b.rng.uniform(1800, 5200)], 0.18), b.rng.uniform(.10, .25), b.rng.uniform(0.01, 0.22)) for _ in range(16)])
    return finish(verb(mix((hiss(0.35, 2200, 9000, 0.0005, 0.07), 2.0, 0), (tone(1500, 130, 0.4, 0.001, 0.1), 0.5, 0), (thump(170, 45, 0.35, 0.001), 1.1, 0), (shards, 1.0, 0)), ROOM_M, 0.22))
def shield_charge():
    n = int(1.4 * SR)
    lift = mix(*[(mono(sweep(f, f * 2.4, 1.4) * np.sin(np.linspace(0, np.pi, n)) ** 1.5), g, 0) for f, g in ((165, .8), (247.5, .5), (331, .35), (497, .15))])
    return finish(verb(mix((lift, 0.6, 0), (whoosh(1.4, 500, 3800, 0.4, 0.7), 0.6, 0), (bell([784, 1175], 0.5), 0.22, 1.05)), ROOM_M, 0.25))
def alarm(): return finish(filt(mix((tone(740, 740, 0.13, 0.004, 0.09, 'square'), 0.5, 0), (tone(370, 370, 0.13, 0.004, 0.08, 'saw'), 0.5, 0), (thump(150, 110, 0.1), 0.6, 0)), 'lowpass', 2300))
def kill(): return finish(verb(mix((hit_body(), 0.5, 0), (bell([659], 0.35), 0.6, 0.01), (bell([988, 1318], 0.55), 0.55, 0.085), (thump(110, 50, 0.25), 0.8, 0)), ROOM_S, 0.2))
def death(): return finish(verb(sat(mix((filt(tone(260, 42, 0.75, 0.004, 0.22, 'saw'), 'lowpass', 900), 0.9, 0), (hurt(), 0.7, 0), (clank([310, 540, 880, 1430], 0.3, 0.8), 0.4, 0.42), (thump(120, 45, 0.25), 0.9, 0.42)), 1.5), ROOM_M, 0.2))
def gib():
    x = rec('explosion_3')[: int(0.9 * SR)]
    scrap = mix(*[(clank(list(b.rng.uniform(700, 3800, 4)), b.rng.uniform(.08, .2), 0.8), b.rng.uniform(.2, .5), 0.22 + 0.09 * i + b.rng.uniform(0, .05)) for i in range(9)])
    return finish(verb(sat(mix((fade(pitch(x, 1.25), 0, 0.4), 0.9, 0), (hiss(0.3, 500, 2600, 0.001, 0.06), 2.0, 0), (scrap, 0.8, 0)), 1.4), ROOM_M, 0.22))
def melt():
    n = int(1.9 * SR)
    sear = filt(noise(1.9), 'bandpass', [1100, 6500]) * (0.4 + 0.6 * b.smooth_noise(n, 14))[:, None] * env(n, 0.03, 0.6)[:, None]
    bubbles = mix(*[(tone(f, f * 1.9, 0.07, 0.004, 0.025), b.rng.uniform(.3, .7), 0.25 + 0.085 * i + b.rng.uniform(0, .05)) for i, f in enumerate(b.rng.uniform(150, 420, 16))])
    return finish(verb(mix((sear, 3.0, 0), (crackle(1.9, 0.02, 2200, 0.7), 0.8, 0), (filt(tone(210, 48, 1.4, 0.05, 0.5, 'saw'), 'lowpass', 500), 0.7, 0), (bubbles, 0.6, 0)), ROOM_S, 0.2))


# ------------------------------------------------------------------ moving about, and cues
def pickup(): return room(mix((latch(1900, 1.0), 0.9, 0), (scrape(0.06, 900, 1500), 0.8, 0.03), (bell([587, 880], 0.35), 0.45, 0.06)))
def health(): return finish(verb(mix((bell([523, 784], 0.45), 0.5, 0), (bell([1047, 1568], 0.6), 0.4, 0.1), (whoosh(0.5, 700, 2600, 0.4, 0.4), 0.6, 0)), ROOM_M, 0.25))
def land(): return finish(mix((thump(105, 48, 0.16, 0.002), 0.45, 0), (hiss(0.09, 300, 1500, 0.001, 0.022), 3.2, 0), (clank([480, 830], 0.06, 0.4), 0.2, 0.005)))
def pad(): return finish(verb(mix((thump(70, 190, 0.35, 0.004), 0.4, 0), (whoosh(0.7, 300, 2400, 0.5, 0.25), 2.4, 0), (tone(130, 620, 0.5, 0.01, 0.17), 0.45, 0)), ROOM_M, 0.2))
def lanes_on(): return finish(verb(mix((latch(700, 2.0), 0.9, 0), (filt(tone(55, 165, 1.1, 0.25, 0.5, 'saw'), 'lowpass', 800), 0.8, 0.04), (whoosh(1.0, 300, 1600, 0.4, 0.7), 0.8, 0.04)), ROOM_M, 0.25))
def lanes_off(): return finish(verb(mix((filt(tone(165, 42, 1.0, 0.01, 0.35, 'saw'), 'lowpass', 800), 0.9, 0), (whoosh(0.9, 1400, 250, 0.4, 0.2), 0.7, 0), (latch(600, 2.0), 0.7, 0.75)), ROOM_M, 0.25))


# ------------------------------------------------------------------ the field weapons (R26)
def saucer(): return room(sat(mix((latch(2000, 1.6, 0.8), 0.9, 0), (thump(140, 55, 0.18), 0.9, 0), (whoosh(0.45, 600, 3200, 0.35, 0.25), 1.2, 0.01), (tone(260, 1250, 0.35, 0.02, 0.1, 'saw'), 0.14, 0.02)), 1.4), 0.15)
def ricochet(): return room(mix((clank([2100, 3370, 5150], 0.25, 1.0), 0.9, 0), (tone(3300, 1300, 0.35, 0.002, 0.09), 0.3, 0.005), (hiss(0.03, 3000, 9000, 0.0004, 0.006), 1.8, 0)), 0.2)
def disc_hit(): return room(sat(mix((hurt(), 0.9, 0), (clank([920, 1530, 2480, 3900], 0.2, 0.9), 1.0, 0), (hiss(0.1, 900, 4000, 0.0005, 0.025), 1.6, 0)), 1.5), 0.12)
def chill(): return finish(mix((hiss(0.2, 4200, 12000, 0.008, 0.05), 1.3, 0), (bell([2093, 2637, 3520], 0.18), 0.12, 0), (whoosh(0.2, 900, 400, 0.4, 0.2), 0.5, 0)))

NEW = {
    'magOut': mag_out, 'magIn': mag_in, 'slide': slide, 'shell': shell, 'pump': pump, 'cell': cell, 'round': round_in, 'core': core,
    'swap': swap, 'empty': empty, 'throw': throw,
    'whoosh': swing, 'lunge': lunge, 'bladeWind': blade_wind, 'bladeStrike': blade_strike, 'bladeCharge': blade_charge, 'bladeKill': blade_kill,
    'rocket_1': lambda: rocket(0), 'rocket_2': lambda: rocket(1), 'bounce': bounce, 'orbBounce': orb_bounce, 'pulse': pulse,
    'hitShield': hit_shield, 'hitBody': hit_body, 'head': head, 'hurt': hurt, 'shieldPop': shield_pop, 'shieldCharge': shield_charge, 'alarm': alarm,
    'kill': kill, 'death': death, 'gib': gib, 'melt': melt,
    'pickup': pickup, 'health': health, 'land': land, 'pad': pad, 'lanesOn': lanes_on, 'lanesOff': lanes_off,
    'saucer': saucer, 'ricochet': ricochet, 'discHit': disc_hit, 'chill': chill,
}


def upload_list():
    """Every file the Roblox version plays, by the name its asset gets."""
    files = [f for f in sorted(os.listdir(b.OUT)) if f.endswith('.ogg') and f.rsplit('_', 1)[0] in GUNS]
    files += [f'amb_{m}.ogg' for m in MAPS]
    return [os.path.join(b.OUT, f) for f in files] + [os.path.join(OUT, n + '.ogg') for n in NEW]

def main():
    os.makedirs(OUT, exist_ok=True)
    for name, make in NEW.items():
        b.rng = np.random.default_rng(sum(name.encode()))  # so that changing one sound leaves the others as they were
        b.to_ogg(make(), os.path.join(OUT, name + '.ogg'), 5)
    files = upload_list()
    if DEST:
        os.makedirs(DEST, exist_ok=True)
        for f in files:
            shutil.copy(f, os.path.join(DEST, 'shockline_' + os.path.basename(f)))
    print(len(files), 'files to upload,', sum(os.path.getsize(f) for f in files) // 1024, 'KB')

if __name__ == '__main__':
    main()
