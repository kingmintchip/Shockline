# Top-down layout sheets for the first three SHOCKLINE arenas. Writes SVGs.
import math, sys
OUT = sys.argv[1]

H = {  # height colour key
    'pit': ('#1d2a44', 'Pit, 2 m below the floor'),
    'floor': ('#3b3550', 'Ground floor'),
    'low': ('#6c6488', 'Low cover, about 1.3 m (jump over)'),
    'mid': ('#9b8fb8', 'Tower top or catwalk, 2.5 to 3 m'),
    'high': ('#d9cfb8', 'Base deck, 3 m'),
    'top': ('#f2e6cc', 'Bunker roof, 6.5 m'),
    'upper': ('#c4b8dc', 'Upper deck or roof, 6 m'),
    'wall': ('#160c24', 'Wall, full height'),
}
EMBER, TIDE = '#e8642a', '#2f7fd6'
PICK = {'rail': ('#ff4fd8', 'Longshot Rail (power, 120 s)'), 'scatter': ('#ffb36b', 'Scatter Cannon (power, 90 s)'),
        'orb': ('#3ff6ff', 'Bounce Orb Launcher (power, 120 s)'), 'marks': ('#c87a3a', 'Coil Marksman (45 s)'),
        'arc': ('#7ff6ff', 'Arc Repeater (30 s)'), 'carb': ('#ffd27a', 'VK-3 Carbine (30 s)'),
        'hp': ('#ff3f5a', 'Health pack (30 s)'), 'gren': ('#a0e060', 'Grenades (20 s)'), 'lift': ('#ffffff', 'Lift or jump pad')}


class Sheet:
    def __init__(self, w_m, d_m, scale=11, title='', sub=''):
        self.s = scale; self.w = w_m; self.d = d_m
        self.ox = 40 + w_m / 2 * scale; self.oy = 110 + d_m / 2 * scale
        self.W = int(w_m * scale + 80 + 330); self.H = int(d_m * scale + 170)
        self.el = []; self.top = []
        self.title, self.sub = title, sub
    def P(self, x, z): return self.ox + x * self.s, self.oy + z * self.s
    def rect(self, x0, z0, x1, z1, kind=None, fill=None, stroke='#00000055', sw=1, op=1, dash=None):
        X0, Y0 = self.P(min(x0, x1), min(z0, z1)); X1, Y1 = self.P(max(x0, x1), max(z0, z1))
        f = fill or H[kind][0]
        d = f' stroke-dasharray="{dash}"' if dash else ''
        self.el.append(f'<rect x="{X0:.1f}" y="{Y0:.1f}" width="{X1-X0:.1f}" height="{Y1-Y0:.1f}" fill="{f}" stroke="{stroke}" stroke-width="{sw}" opacity="{op}"{d}/>')
    def mirror_rect(self, x0, z0, x1, z1, kind=None, **k):
        self.rect(x0, z0, x1, z1, kind, **k); self.rect(-x0, z0, -x1, z1, kind, **k)
    def ramp(self, x0, z0, x1, z1, up='x+'):
        self.rect(x0, z0, x1, z1, fill='#857aa0')
        # chevrons pointing uphill
        cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
        dx = {'x+': 1, 'x-': -1}.get(up, 0); dz = {'z+': 1, 'z-': -1}.get(up, 0)
        for t in (-0.25, 0.1):
            L = abs(x1 - x0) if dx else abs(z1 - z0)
            px, pz = cx + dx * t * L, cz + dz * t * L
            a = self.P(px - dx * 0.8 + dz * 0.9, pz - dz * 0.8 + dx * 0.9); b = self.P(px, pz); c = self.P(px - dx * 0.8 - dz * 0.9, pz - dz * 0.8 - dx * 0.9)
            self.el.append(f'<polyline points="{a[0]:.1f},{a[1]:.1f} {b[0]:.1f},{b[1]:.1f} {c[0]:.1f},{c[1]:.1f}" fill="none" stroke="#f2e6cc" stroke-width="1.6" opacity=".8"/>')
    def mirror_ramp(self, x0, z0, x1, z1, up):
        self.ramp(x0, z0, x1, z1, up); self.ramp(-x0, z0, -x1, z1, {'x+': 'x-', 'x-': 'x+'}.get(up, up))
    def pick(self, x, z, kind):
        X, Y = self.P(x, z); c = PICK[kind][0]
        if kind == 'lift':
            self.top.append(f'<circle cx="{X:.1f}" cy="{Y:.1f}" r="7" fill="none" stroke="#fff" stroke-width="2"/><circle cx="{X:.1f}" cy="{Y:.1f}" r="2.5" fill="#fff"/>')
        elif kind in ('rail', 'scatter', 'orb'):
            pts = ' '.join(f'{X + 9 * math.cos(a):.1f},{Y + 9 * math.sin(a):.1f}' for a in [i * math.pi / 2 + math.pi / 4 for i in range(4)])
            self.top.append(f'<polygon points="{pts}" fill="{c}" stroke="#160c24" stroke-width="2" transform="rotate(45 {X:.1f} {Y:.1f})"/>')
        else:
            self.top.append(f'<circle cx="{X:.1f}" cy="{Y:.1f}" r="5.5" fill="{c}" stroke="#160c24" stroke-width="1.5"/>')
    def mpick(self, x, z, kind): self.pick(x, z, kind); self.pick(-x, z, kind)
    def spawn(self, x, z, team):
        X, Y = self.P(x, z)
        self.top.append(f'<path d="M{X-5:.1f},{Y+4:.1f} L{X:.1f},{Y-6:.1f} L{X+5:.1f},{Y+4:.1f} Z" fill="{team}" stroke="#160c24" stroke-width="1"/>')
    def callout(self, x, z, text, size=12, color='#f2e6cc', anchor='middle'):
        X, Y = self.P(x, z)
        dark = color == '#160c24'; halo = '#f2e6cc' if dark else '#160c24'   # outside the f-string for Python 3.11
        self.top.append(f'<text x="{X:.1f}" y="{Y:.1f}" fill="{color}" font-size="{size}" text-anchor="{anchor}" font-family="Arial Narrow, Arial" letter-spacing="1" style="paint-order:stroke" stroke="{halo}" stroke-width="{2 if dark else 3}">{text.upper()}</text>')
    def sight(self, x0, z0, x1, z1, color='#ff4fd8', label=None):
        A = self.P(x0, z0); B = self.P(x1, z1)
        self.top.append(f'<line x1="{A[0]:.1f}" y1="{A[1]:.1f}" x2="{B[0]:.1f}" y2="{B[1]:.1f}" stroke="{color}" stroke-width="1.5" stroke-dasharray="6 4" opacity=".85"/>')
        if label:
            self.top.append(f'<text x="{(A[0]+B[0])/2:.1f}" y="{(A[1]+B[1])/2 - 5:.1f}" fill="{color}" font-size="10" text-anchor="middle" font-family="Arial">{label}</text>')
    def legend(self, kinds, picks, notes):
        x = self.W - 310; y = 120
        out = [f'<text x="{x}" y="{y-20}" fill="#f2e6cc" font-size="13" font-family="Arial" letter-spacing="2">KEY</text>']
        for k in kinds:
            out.append(f'<rect x="{x}" y="{y-10}" width="16" height="12" fill="{H[k][0]}" stroke="#ffffff33"/><text x="{x+24}" y="{y}" fill="#e8dcc4" font-size="11" font-family="Arial">{H[k][1]}</text>'); y += 18
        out.append(f'<rect x="{x}" y="{y-10}" width="16" height="12" fill="#857aa0"/><text x="{x+24}" y="{y}" fill="#e8dcc4" font-size="11" font-family="Arial">Ramp, arrows point uphill</text>'); y += 18
        out.append(f'<path d="M{x+3},{y+1} L{x+8},{y-9} L{x+13},{y+1} Z" fill="{EMBER}"/><path d="M{x+15},{y+1} L{x+20},{y-9} L{x+25},{y+1} Z" fill="{TIDE}"/><text x="{x+32}" y="{y}" fill="#e8dcc4" font-size="11" font-family="Arial">Spawn points (Ember, Tide)</text>'); y += 26
        for p in picks:
            c = PICK[p][0]
            if p in ('rail', 'scatter', 'orb'): out.append(f'<rect x="{x+3}" y="{y-9}" width="10" height="10" fill="{c}" transform="rotate(45 {x+8} {y-4})"/>')
            elif p == 'lift': out.append(f'<circle cx="{x+8}" cy="{y-4}" r="6" fill="none" stroke="#fff" stroke-width="2"/>')
            else: out.append(f'<circle cx="{x+8}" cy="{y-4}" r="5" fill="{c}"/>')
            out.append(f'<text x="{x+24}" y="{y}" fill="#e8dcc4" font-size="11" font-family="Arial">{PICK[p][1]}</text>'); y += 18
        y += 14
        out.append(f'<text x="{x}" y="{y}" fill="#f2e6cc" font-size="13" font-family="Arial" letter-spacing="2">NOTES</text>'); y += 20
        for n in notes:
            words, line = n.split(), ''
            for w in words:
                if len(line + w) > 50: out.append(f'<text x="{x}" y="{y}" fill="#cfc4b0" font-size="11" font-family="Arial">{line}</text>'); y += 15; line = ''
                line += w + ' '
            out.append(f'<text x="{x}" y="{y}" fill="#cfc4b0" font-size="11" font-family="Arial">{line}</text>'); y += 21
        self.H = max(self.H, y + 20)
        self.top += out
    def save(self, path):
        sb = []
        X0, Y0 = self.P(-self.w / 2, self.d / 2)
        for m in range(0, 11, 10):
            pass
        bar = f'<line x1="40" y1="{self.H-30}" x2="{40+10*self.s}" y2="{self.H-30}" stroke="#f2e6cc" stroke-width="2"/><text x="{45+10*self.s}" y="{self.H-26}" fill="#f2e6cc" font-size="11" font-family="Arial">10 m</text>'
        svg = f'''<svg xmlns="http://www.w3.org/2000/svg" width="{self.W}" height="{self.H}" viewBox="0 0 {self.W} {self.H}">
<rect width="100%" height="100%" fill="#1a1424"/>
<text x="40" y="44" fill="#f2e6cc" font-size="24" font-family="Arial Narrow, Arial" letter-spacing="3">{self.title.upper()}</text>
<text x="40" y="68" fill="#bfb3a0" font-size="13" font-family="Arial" letter-spacing="1">{self.sub}</text>
{''.join(self.el)}
{''.join(self.top)}
{bar}
</svg>'''
        open(path, 'w').write(svg)


# ------------------------------------------------------------------ RELAY
s = Sheet(74, 50, 11, 'Map 1: Relay (4v4, Slayer and CTF)', 'Canyon research relay at sunset. Evolves the feel-test arena: same bases and tower, new side pits and catwalks. 74 x 50 m.')
s.rect(-37, -25, 37, 25, 'floor')
# side pits
for sz in (-1, 1):
    s.rect(-7, sz * 15, 7, sz * 22.5, 'pit')
    s.mirror_ramp(7, sz * 16, 11, sz * 21, 'x+')  # ramps out of the pit up to the floor
s.callout(-4.5, -21.5, 'Dish pit', 11); s.callout(-4.5, 22, 'Solar pit', 11)
# bridges over the pits (catwalk height) connecting the two catwalk runs
for sz in (-1, 1):
    s.rect(-2, sz * 14.5, 2, sz * 24, 'mid', op=.9)
    s.rect(-28, sz * 22.5, 28, sz * 24.5, 'mid', op=.9)
s.callout(6, -23.1, 'Dish bridge', 10, '#160c24'); s.callout(6, 23.9, 'Solar bridge', 10, '#160c24')
# bases
for sx, col in ((-1, EMBER), (1, TIDE)):
    s.rect(sx * 22, -10, sx * 36, 10, 'high')
    s.rect(sx * 30, -4, sx * 36, 4, 'top')
    s.rect(sx * 22.2, -10, sx * 22.6, 10, fill=col, stroke='none')
    s.rect(sx * 22.4, -3, sx * 23, 3, 'low')
    s.rect(sx * 15.6, -3, sx * 16.4, 3, 'low')
    for pz in (-6, 6): s.rect(sx * 9, pz - 1, sx * 11, pz + 1, 'wall')
    for sz in (-1, 1):
        s.rect(sx * 24, sz * 13.5, sx * 26, sz * 15.5, 'low'); s.rect(sx * 26, sz * 10, sx * 28, sz * 12.5, 'low')
        s.rect(sx * 17, sz * 17.8, sx * 19.4, sz * 20.2, 'low')
        s.rect(sx * 28, sz * 22.5, sx * 36, sz * 24.5, 'mid', op=.9)  # catwalk into the base corner
# ramps up to decks
s.mirror_ramp(-22, -10, -14, -7, 'x-'); s.mirror_ramp(-22, 7, -14, 10, 'x-')
# center tower
s.rect(-4, -4, 4, 4, 'mid'); s.rect(-4, -4, -3.4, 4, 'low'); s.rect(3.4, -4, 4, 4, 'low')
s.ramp(-1.5, -12, 1.5, -4, 'z+'); s.ramp(-1.5, 4, 1.5, 12, 'z-')
# lane walls at the pit edge, with gaps
for sz in (-1, 1):
    s.mirror_rect(1.5, sz * 12.4, 6.5, sz * 13.2, 'low')
    s.mirror_rect(4.5, sz * 7, 6, sz * 9, 'low')
# outer walls
for r in ((-37, -25, 37, -24.6), (-37, 24.6, 37, 25), (-37, -25, -36.6, 25), (36.6, -25, 37, 25)): s.rect(*r, 'wall')
# pickups
s.pick(0, 0, 'rail'); s.pick(0, -19, 'scatter'); s.pick(0, 19, 'scatter')
s.mpick(-26.5, 0, 'arc'); s.mpick(-13, -3, 'carb'); s.mpick(-33, -19, 'hp'); s.mpick(-33, 19, 'hp')
s.mpick(-6, -10.5, 'gren'); s.mpick(-6, 10.5, 'gren'); s.pick(0, -23.5, 'marks'); s.pick(0, 23.5, 'marks')
s.mpick(-29, -23.5, 'lift'); s.mpick(-29, 23.5, 'lift'); s.mpick(-33, 0, 'lift')
# spawns
for sx, col in ((-1, EMBER), (1, TIDE)):
    for x, z in ((27, -6.5), (27, 6.5), (34.5, -7), (34.5, 7), (31, -20), (31, 20), (20, -14), (20, 14)): s.spawn(sx * x, z, col)
# callouts
s.callout(-29, -11.2, 'Ember deck', 12, EMBER); s.callout(29, -11.2, 'Tide deck', 12, TIDE)
s.callout(-33, 0.5, 'Bunker', 10, '#160c24'); s.callout(33, 0.5, 'Bunker', 10, '#160c24')
s.callout(0, 1.5, 'Tower', 12, '#160c24'); s.callout(-10, -8, 'Pillars', 10); s.callout(10, -8, 'Pillars', 10)
s.callout(-18, 2, 'Courtyard', 10); s.callout(18, 2, 'Courtyard', 10)
s.sight(-3, 0, -23, -8, label='rail: tower to deck 21 m'); s.sight(-30, 23.5, 30, 23.5, '#3ff6ff', None)
s.callout(-14, 21.6, 'Catwalk lane: long, exposed, fast', 10, '#3ff6ff')
s.legend(['pit', 'floor', 'low', 'mid', 'high', 'top', 'wall'], ['rail', 'scatter', 'marks', 'arc', 'carb', 'hp', 'gren', 'lift'], [
    'Three routes between bases: the ground courtyard through the tower, the catwalk lane along each wall, and the pits underneath.',
    'The tower top holds the Rail. It sees both decks but has no hard cover from either catwalk, so holding it costs you.',
    'Each pit has a Scatter Cannon. Pits are fast and safe from the Rail but anyone on the bridge above can drop grenades in.',
    'Bunker roofs are reached by the lift at the back of each base. Good for defence, a dead end if you get pushed.',
    'GUESS: timings, sizes and the spawn list are first numbers to test in a 4v4 greybox, not tuned values.'])
s.save(f'{OUT}/map-relay.svg')

# ------------------------------------------------------------------ SPINDLE (bubble/flow diagram)
s = Sheet(64, 40, 12, 'Map 2: Spindle (4v4, Slayer)', 'Interior of a spinning orbital ring. Tight corridors, one big glass atrium. 64 x 40 m. Blockout sketch.')
s.rect(-32, -20, 32, 20, fill='#120c1c', stroke='none')
s.rect(-30, -18, 30, 18, 'floor')
s.rect(-9, -9, 9, 9, 'pit')  # atrium floor sunk
s.rect(-9, -9, 9, -7.6, 'mid'); s.rect(-9, 7.6, 9, 9, 'mid')  # atrium balconies
s.callout(0, 3.5, 'Atrium (sunken 2 m, low gravity)', 12)
s.callout(0, -10.3, 'Earth window: long view, no cover', 10, '#3ff6ff')
for sx, col in ((-1, EMBER), (1, TIDE)):
    s.rect(sx * 20, -8, sx * 30, 8, 'high'); s.rect(sx * 20, -8, sx * 20.4, 8, fill=col, stroke='none')
    s.rect(sx * 12, -18, sx * 14, -9, 'wall'); s.rect(sx * 12, 9, sx * 14, 18, 'wall')
    s.rect(sx * 9, -2, sx * 20, 2, 'mid')   # spine corridor upper
    s.rect(sx * 14, -18, sx * 20, -12, 'low', op=.6); s.rect(sx * 14, 12, sx * 20, 18, 'low', op=.6)
    for x, z in ((26, -5), (26, 5), (29, 0), (22, -14), (22, 14)): s.spawn(sx * x, z, col)
    s.pick(sx * 24, 0, 'carb'); s.pick(sx * 17, -15, 'arc'); s.pick(sx * 17, 15, 'hp'); s.pick(sx * 11, 0, 'lift')
s.ramp(-12, -18, -9, -12, 'z+'); s.ramp(9, 12, 12, 18, 'z-')
s.callout(-25, -9.4, 'Ember dock', 12, EMBER); s.callout(25, -9.4, 'Tide dock', 12, TIDE)
s.callout(-15, 0.4, 'Spine', 10, '#160c24'); s.callout(15, 0.4, 'Spine', 10, '#160c24')
s.callout(0, -16.6, 'Outer ring corridor (curves up out of sight)', 11); s.callout(0, 17.4, 'Outer ring corridor', 11)
s.pick(0, 0, 'orb'); s.pick(0, -15, 'marks'); s.pick(0, 15, 'gren')
s.mpick(-6, -8.3, 'lift'); s.mpick(-6, 8.3, 'lift')
s.legend(['pit', 'floor', 'low', 'mid', 'high', 'wall'], ['orb', 'marks', 'arc', 'carb', 'hp', 'gren', 'lift'], [
    'Hook: the outer corridors curve upward because the ring spins, so you cannot see far down them. Short sightlines, lots of corners.',
    'The atrium is the one open space. Low gravity inside it means huge jumps and slow falls, which makes grenade and Orb fights there feel different.',
    'The Bounce Orb Launcher sits on the atrium floor. Grabbing it means dropping into the lowest, most exposed spot on the map.',
    'Upper spine corridors let you cross over the atrium on a balcony and shoot down into it.',
    'GUESS: low gravity needs a feel test. If it confuses players, drop it and keep the layout.'])
s.save(f'{OUT}/map-spindle.svg')

# ------------------------------------------------------------------ CISTERN
s = Sheet(70, 46, 11, 'Map 3: Cistern (4v4 and 8v8 later, Slayer, CTF, King of the Hill)', 'Coolant pumping works on an ice moon. Three lanes over a shallow coolant channel. 70 x 46 m. Blockout sketch.')
s.rect(-35, -23, 35, 23, 'floor')
s.rect(-5, -23, 5, 23, 'pit')   # coolant channel running across the middle
s.callout(0, -19, 'Coolant channel', 11, '#3ff6ff'); s.callout(0, -17.6, 'shallow, slows you 30%', 9, '#3ff6ff')
for z in (-12, 0, 12):
    s.rect(-5, z - 1.6, 5, z + 1.6, 'mid', op=.95)  # three bridges
s.callout(0, -14.2, 'North bridge', 10); s.callout(0, 3.2, 'Pump bridge', 10); s.callout(0, 15.6, 'South bridge', 10)
s.rect(-2.5, -2.5, 2.5, 2.5, 'top'); s.callout(0, 0.5, 'Pump', 9, '#160c24')
for sx, col in ((-1, EMBER), (1, TIDE)):
    s.rect(sx * 25, -9, sx * 35, 9, 'high'); s.rect(sx * 25, -9, sx * 25.4, 9, fill=col, stroke='none')
    s.rect(sx * 12, -23, sx * 13, -14, 'wall'); s.rect(sx * 12, 14, sx * 13, 23, 'wall')
    s.rect(sx * 12, -6, sx * 13, 6, 'wall')
    for z in (-17, 17): s.rect(sx * 16, z - 2, sx * 19, z + 2, 'low')
    for z in (-6, 6): s.rect(sx * 18, z - 1, sx * 20, z + 1, 'low')
    s.rect(sx * 6, -9, sx * 8, -6, 'low'); s.rect(sx * 6, 6, sx * 8, 9, 'low')
    for x, z in ((30, -5), (30, 5), (33, 0), (28, -18), (28, 18), (22, 0)): s.spawn(sx * x, z, col)
    s.pick(sx * 22, 0, 'carb'); s.pick(sx * 10, -18, 'marks'); s.pick(sx * 10, 18, 'arc'); s.pick(sx * 31, -15, 'hp'); s.pick(sx * 31, 15, 'hp')
    s.pick(sx * 26, 0, 'lift')
s.mirror_ramp(-25, -9, -20, -5, 'x-'); s.mirror_ramp(-25, 5, -20, 9, 'x-')
s.pick(0, -7, 'rail'); s.pick(0, 7, 'scatter')
s.pick(0, 20, 'orb')
s.callout(-30, -10.2, 'Ember intake', 12, EMBER); s.callout(30, -10.2, 'Tide intake', 12, TIDE)
s.callout(-16, -21, 'North lane', 10); s.callout(-16, 22, 'South lane', 10); s.callout(-16, -0.8, 'Middle lane', 10)
s.legend(['pit', 'floor', 'low', 'mid', 'high', 'top', 'wall'], ['rail', 'scatter', 'orb', 'marks', 'arc', 'carb', 'hp', 'lift'], [
    'Classic three-lane layout: every lane crosses the coolant channel on a bridge, and walls between lanes stop you seeing across the whole map.',
    'Power weapons sit down in the channel under the bridges, so taking one means wading slowly while people above shoot down.',
    'The pump in the middle is a natural King of the Hill zone and the main landmark for callouts.',
    'Built bigger than the others so it can scale to 8v8 later by opening the side lanes wider.',
    'GUESS: the slow-down water is a test. It must never feel like a punishment for just crossing the map, so the bridges stay quick.'])
s.save(f'{OUT}/map-cistern.svg')
print('ok')

# ------------------------------------------------------------------ CONFETTI (Memphis-Milano, added after the mood board)
s = Sheet(50, 50, 16, 'Map 4: Confetti (FFA and 2v2 to 4v4, Slayer, King of the Hill)', 'A 1980s Memphis fun-plex atrium. Sunken food court, four ziggurats, two balconies. 50 x 50 m. Greybox plan.')
s.rect(-25, -25, 25, 25, 'floor')
# sunken food court with the landmark (red ball on a cobalt cone) in the middle, ramps down from all four sides
s.rect(-6, -6, 6, 6, 'pit')
s.ramp(-10, -2, -6, 2, 'x-'); s.ramp(6, -2, 10, 2, 'x+'); s.ramp(-2, -10, 2, -6, 'z-'); s.ramp(-2, 6, 2, 10, 'z+')
s.rect(-1, -1, 1, 1, 'wall')                       # landmark core (pillar)
for sz in (-1, 1):                                 # rim cover either side of the north and south ramps
    s.mirror_rect(2.6, sz * 6.4, 5.4, sz * 7.2, 'low')
# team stages on the west and east walls
for sx, col in ((-1, EMBER), (1, TIDE)):
    s.rect(sx * 19, -5, sx * 25, 5, 'high'); s.rect(sx * 19, -5, sx * 19.4, 5, fill=col, stroke='none')
s.mirror_ramp(-19, -2, -14, 2, 'x-')
# four ziggurats (2 m tops): a ramp toward the middle lane, a step block on the inner side
for sx in (-1, 1):
    for sz in (-1, 1):
        s.rect(sx * 11, sz * 11, sx * 17, sz * 17, 'high')
        s.ramp(sx * 13, sz * 6, sx * 15, sz * 11, 'z-' if sz < 0 else 'z+')
        s.rect(sx * 9.5, sz * 12, sx * 11, sz * 16, 'low')
# north and south balconies at 3 m, ramps up at both ends, a jump pad in the middle
for sz in (-1, 1):
    s.rect(-15, sz * 22.5, 15, sz * 25, 'mid', op=.9)
    s.ramp(-21, sz * 22.5, -15, sz * 25, 'x+'); s.ramp(15, sz * 22.5, 21, sz * 25, 'x-')
# arches over the north-south lane (pillars), checker columns at the food-court corners
for sz in (-1, 1):
    s.mirror_rect(1.9, sz * 12.4, 3.1, sz * 13.6, 'wall')
for sx in (-1, 1):
    for sz in (-1, 1):
        s.rect(sx * 7.9, sz * 7.9, sx * 9.1, sz * 9.1, 'wall')
# full-height laminate partitions that cut the long diagonals
for sx in (-1, 1):
    for sz in (-1, 1):
        s.rect(sx * 20, sz * 9, sx * 20.6, sz * 15, 'wall')
        s.rect(sx * 6, sz * 18, sx * 9, sz * 18.6, 'wall')
# cover: spheres, cones, vending machines, squiggle tables
for sx in (-1, 1):
    for sz in (-1, 1):
        s.rect(sx * 11.2, sz * 3.6, sx * 12.8, sz * 5.2, 'low')
        s.rect(sx * 21, sz * 19, sx * 23, sz * 21, 'low')
        s.rect(sx * 16, sz * 7, sx * 17.6, sz * 8.6, 'low')
# pickups
s.pick(0, 3.5, 'scatter'); s.pick(0, -23.75, 'rail'); s.pick(0, 23.75, 'orb')
s.mpick(-14, -14, 'arc'); s.mpick(-14, 14, 'carb'); s.mpick(-23, 0, 'marks')
s.mpick(-4, -3.5, 'hp'); s.mpick(-22.5, -20, 'hp'); s.mpick(-22.5, 20, 'hp')
s.mpick(-2.5, -16, 'gren'); s.mpick(-2.5, 16, 'gren')
s.mpick(-7, -23.75, 'lift'); s.mpick(-7, 23.75, 'lift')
for sx, col in ((-1, EMBER), (1, TIDE)):
    for x, z in ((21.5, -3), (21.5, 3), (23, -12), (23, 12), (12, -20), (12, 20), (16, -3.5), (8, -13)): s.spawn(sx * x, z, col)
# callouts
s.callout(0, 1.7, 'Big Top', 11, '#160c24'); s.callout(0, -4.4, 'Food court', 10)
s.callout(-14, -10.2, 'Pink Steps', 11, '#ff9ec8'); s.callout(14, -10.2, 'Mint Steps', 11, '#9ee6c8')
s.callout(14, 18.6, 'Lemon Steps', 11, '#ffe66b'); s.callout(-14, 18.6, 'Sky Steps', 11, '#8fd3f4')
s.callout(-22, -5.6, 'Ember stage', 11, EMBER); s.callout(22, -5.6, 'Tide stage', 11, TIDE)
s.callout(0, -21.6, 'North balcony', 10); s.callout(0, 22.2, 'South balcony', 10)
s.callout(0, -11.3, 'North arch', 10); s.callout(0, 14.9, 'South arch', 10)
s.legend(['pit', 'floor', 'low', 'mid', 'high', 'wall'], ['scatter', 'rail', 'orb', 'marks', 'arc', 'carb', 'hp', 'gren', 'lift'], [
    'Square and symmetric so it plays as FFA as well as teams. Each quarter has its own colour, so every spot has a callout: Pink Steps, Lemon Steps.',
    'Three heights: the sunken food court (-1.5 m), the floor and ziggurat tops (2 m), and the two balconies (3 m) that hold the Rail and the Orb.',
    'The Big Top in the food court is the King of the Hill zone. The Scatter sits under it, so the low ground is strong up close and weak from above.',
    'Partitions and checker columns cut the long diagonals, so the balconies see lanes, not the whole map.',
    'GUESS: sizes, heights and spawns are first numbers for a bot test, not tuned values.'])
s.save(f'{OUT}/map-confetti.svg')
print('confetti ok')

# ------------------------------------------------------------------ HALCYON EXPO (Y2K, added after the mood board)
# Point-symmetric (turn the plan 180 degrees and Ember becomes Tide), so single power weapons sit on the x = 0 line.
# Ideas taken from classic Quake / Skulltag deathmatch maps: a multi-floor central room ringed by routes (every
# strong spot has three ways in), a risky power item in a dead-end alley, a jump pad that shortcuts to the high route.
FLIP = {'x+': 'x-', 'x-': 'x+', 'z+': 'z-', 'z-': 'z+'}
s = Sheet(56, 40, 14, 'Map 5: Halcyon Expo (4v4, Slayer, King of the Hill)', 'A 2001 launch-night tech pavilion. Sunken dome floor, two S-curve catwalks, raised display pods. 56 x 40 m. Greybox plan.')
def rrect(x0, z0, x1, z1, kind=None, **k): s.rect(x0, z0, x1, z1, kind, **k); s.rect(-x0, -z0, -x1, -z1, kind, **k)
def rramp(x0, z0, x1, z1, up): s.ramp(x0, z0, x1, z1, up); s.ramp(-x0, -z0, -x1, -z1, FLIP[up])
def rpick(x, z, kind): s.pick(x, z, kind); s.pick(-x, -z, kind)
s.rect(-28, -20, 28, 20, 'floor')
# the sunken dome floor (1.5 m down), the swoosh sculpture in the middle, lava-lamp columns on the corners
s.rect(-7, -6, 7, 6, 'pit')
rramp(-11, -2, -7, 2, 'x-'); rramp(-5, -10, -2, -6, 'z-')
s.rect(-0.8, -0.8, 0.8, 0.8, 'wall')
rrect(-8.6, -7.6, -7.6, -6.6, 'wall'); rrect(7.6, -7.6, 8.6, -6.6, 'wall')
# product-pod team bases (3 m decks), two ramps up the front, low cover on the deck
rrect(-28, -8, -21, 8, 'high')
s.rect(-21.4, -8, -21, 8, fill=EMBER, stroke='none'); s.rect(21, -8, 21.4, 8, fill=TIDE, stroke='none')
rramp(-21, -8, -16, -5.5, 'x-'); rramp(-21, 5.5, -16, 8, 'x-')
rrect(-23.2, -2.5, -22.6, 2.5, 'low')
# the two S-curve catwalks (3 m): each leaves one base, kinks over the middle and lands by the other base's corner
rrect(-23, -10.5, -21, -8, 'mid', op=.9); rrect(-23, -12.5, -4, -10.5, 'mid', op=.9)
rrect(-4, -16.5, -2, -10.5, 'mid', op=.9); rrect(-2, -16.5, 23, -14.5, 'mid', op=.9)
rramp(23, -16.5, 27, -14.5, 'x-')
# raised display pods (2 m), one ramp each
rrect(9, -13.5, 15.5, -7, 'mid'); rramp(10.5, -7, 13, -2, 'z-')
# frosted acrylic dividers: full height, you see silhouettes through them but cannot shoot through
rrect(-16, -6.5, -15.4, -1, 'wall'); rrect(-9, 8.5, -3, 9.1, 'wall'); rrect(-26, -13, -25.4, -9, 'wall')
# cover: blob sofas (long) and orb speakers (small squares)
rrect(-18, -15.6, -15, -14.3, 'low'); rrect(-13.5, -5.5, -12.2, -3, 'low'); rrect(-19, 10, -17.4, 11.6, 'low')
rrect(-6.2, 12.6, -5, 13.8, 'low'); rrect(-11, 17, -8, 18.3, 'low'); rrect(4.4, 2.6, 5.4, 3.6, 'low')
# pickups: power weapons on the x = 0 line, everything else in turned pairs
s.pick(0, -3.5, 'scatter'); s.pick(0, -18.5, 'rail'); s.pick(0, 18.5, 'orb')
rpick(12.25, -10.25, 'marks'); rpick(-18.5, 0, 'carb'); rpick(-10, -15, 'arc')
rpick(-25, -15.5, 'hp'); rpick(-4, 4, 'hp'); rpick(-19, 17.5, 'gren'); rpick(-3, -13, 'lift')
for x, z in ((-23.5, -5), (-23.5, 5), (-26.5, 0), (-26, -17.5), (-25.5, 12), (-14, -8.5), (-12, 18.5), (-19, -3)):
    s.spawn(x, z, EMBER); s.spawn(-x, -z, TIDE)
# callouts
s.callout(0, 2.4, 'Dome floor', 11); s.callout(0, -1.4, 'Swoosh', 9, '#160c24')
s.callout(-24.5, -8.8, 'Ember pod', 12, EMBER); s.callout(24.5, 9.6, 'Tide pod', 12, TIDE)
s.callout(-13, -9.8, 'North S', 10, '#160c24'); s.callout(13, 10.6, 'South S', 10, '#160c24')
s.callout(12.25, -9.5, 'Lime pod', 10, '#160c24'); s.callout(-12.25, 11, 'Grape pod', 10, '#160c24')
s.callout(0, -19, 'Rail alley', 10); s.callout(0, 19.6, 'Orb alley', 10)
s.callout(-15.7, -7.2, 'Frost', 9, '#9fe8ff'); s.callout(15.7, 7.9, 'Frost', 9, '#9fe8ff')
s.legend(['pit', 'floor', 'low', 'mid', 'high', 'wall'], ['scatter', 'rail', 'orb', 'marks', 'arc', 'carb', 'hp', 'gren', 'lift'], [
    'Turn the plan 180 degrees and Ember becomes Tide: every route, pod and pickup has a twin, and the three power weapons sit on the centre line.',
    'Quake idea: one big multi-floor room in the middle (dome floor, ground, pods at 2 m, catwalks at 3 m) with loops all the way round it.',
    'Each S-catwalk starts on one base deck and lands by the other base, so every base has three ways in: two front ramps and a catwalk.',
    'The Rail and Orb sit in dead-end alleys behind the catwalks. Fast to grab, easy to get trapped, and anyone on the catwalk can drop on you.',
    'The jump pads under each catwalk kink are the shortcut up. Frosted walls show silhouettes but stop bullets.',
    'GUESS: sizes, heights and spawns are first numbers for a bot test, not tuned values.'])
s.save(f'{OUT}/map-halcyon.svg')
print('halcyon ok')

# ------------------------------------------------------------------ STARLITE MOTOR COURT (Googie, added after the mood board)
# Point-symmetric like Halcyon. Quake / Skulltag ideas: the round diner is the multi-floor centre room (sunken lounge,
# diner floor, canopy roofs, the rocket sign's star) with a loop round it through the lot, the lanes and the pool court;
# each motel wing (base) has three ways in; the Orb sits on the star, reached only by jump pad (the zed trick), and
# the Rail and Scatter sit in dead-end alleys on the centre line.
s = Sheet(52, 44, 15, 'Map 6: Starlite Motor Court (4v4, Slayer, King of the Hill)', 'Opening night, 1958. A rocket diner, motel and bowling alley under boomerang canopies. 52 x 44 m. Greybox plan.')
def rrect(x0, z0, x1, z1, kind=None, **k): s.rect(x0, z0, x1, z1, kind, **k); s.rect(-x0, -z0, -x1, -z1, kind, **k)
def rramp(x0, z0, x1, z1, up): s.ramp(x0, z0, x1, z1, up); s.ramp(-x0, -z0, -x1, -z1, FLIP[up])
def rpick(x, z, kind): s.pick(x, z, kind); s.pick(-x, -z, kind)
s.rect(-26, -22, 26, 22, 'floor')
# the diner: a sunken lounge trench (1.5 m) under the rocket sign, ramps down at both ends, booth counters round it
s.rect(-7, -1.4, 7, 1.4, 'pit')
rramp(-10, -1.4, -7, 1.4, 'x-')
s.rect(-0.6, -0.6, 0.6, 0.6, 'wall')                       # rocket pylon, holds up the star
s.rect(-1.5, -1, 1.5, 1, 'mid')                            # the star platform (3 m), jump pads either side
s.pick(-0.5, -0.9, 'lift'); s.pick(0.5, 0.9, 'lift')
rrect(-8, -4.6, -3, -3.8, 'low'); rrect(3, -4.6, 8, -3.8, 'low')
rrect(-9.5, -6.5, -8.5, -5.5, 'wall'); rrect(8.5, -6.5, 9.5, -5.5, 'wall')   # diner columns
# motel wings (team bases, 3 m decks): two front ramps and a canopy walkway each
rrect(-26, -12, -20, 12, 'high')
s.rect(-20.4, -12, -20, 12, fill=EMBER, stroke='none'); s.rect(20, -12, 20.4, 12, fill=TIDE, stroke='none')
rramp(-20, -8, -15, -5.5, 'x-'); rramp(-20, 5.5, -15, 8, 'x-')
rrect(-23, -2.5, -22.4, 2.5, 'low')
# boomerang canopies (3 m): each leaves one wing, passes the diner and drops by ramp near the other side
rrect(-20, -12, 6, -10, 'mid', op=.9)
rramp(6, -12, 12, -10, 'x-')
rpick(-3, -11, 'lift')
# the Rail and Scatter alleys: dead ends on the centre line, the canopy looks down into their mouths
rrect(-2.5, -22, -2, -15, 'wall'); rrect(2, -22, 2.5, -15, 'wall')
# bowling lanes (north-east, turned twin south-west): a corridor with ball-return dividers, open at both ends
rrect(6, -16, 20, -15.4, 'wall')
rrect(8, -19.4, 18, -18.8, 'low')
# parking lot (north-west, twin south-east): tail-fin cars and atomic pumps break the long diagonals
rrect(-16, -19, -12, -17.4, 'low'); rrect(-9, -16, -5, -14.4, 'low'); rrect(-13, -14, -12, -13, 'low')
# pool court in front of each wing: loungers, a partition and the vacancy sign that blocks the base-to-base line
rrect(13, -8, 17.5, -7.4, 'low'); rrect(13, -4, 17.5, -3.4, 'low')
rrect(-11.6, 3.5, -11, 9.5, 'wall')
rrect(-13, -1, -12, 1, 'wall')
rrect(-17, 2.5, -16, 3.5, 'low')
# pickups: power weapons on the centre line, the rest in turned pairs
s.pick(0, 0, 'orb'); s.pick(0, -19.5, 'rail'); s.pick(0, 19.5, 'scatter')
rpick(-14, -11, 'marks'); rpick(-24, 8, 'carb'); rpick(-10, -17, 'arc')
rpick(-25, -20, 'hp'); rpick(-5, 6.5, 'hp'); rpick(-22, 15, 'gren')
for x, z in ((-23.5, -5), (-23.5, 5), (-25, 0), (-25, -17), (-24, 17), (-16, -9.5), (-12, 18), (-18, -2)):
    s.spawn(x, z, EMBER); s.spawn(-x, -z, TIDE)
# callouts
s.callout(0, 2.3, 'Rocket', 10, '#160c24'); s.callout(-4.5, 0.4, 'Lounge', 10)
s.callout(-23, -12.8, 'Ember wing', 12, EMBER); s.callout(23, 13.6, 'Tide wing', 12, TIDE)
s.callout(-8, -12.6, 'North canopy', 10, '#160c24'); s.callout(8, 13.2, 'South canopy', 10, '#160c24')
s.callout(-11, -20.8, 'Lot', 11); s.callout(11, 21.6, 'Lot', 11)
s.callout(13, -20.8, 'Lanes', 11); s.callout(-13, 21.6, 'Lanes', 11)
s.callout(0, -14, 'Rail alley', 10); s.callout(0, 14.6, 'Scatter alley', 10)
s.callout(14.5, -5.4, 'Pool', 10, '#9fe8ff'); s.callout(-14.5, 6, 'Pool', 10, '#9fe8ff')
s.callout(-12.5, -1.6, 'Vacancy', 9)
s.legend(['pit', 'floor', 'low', 'mid', 'high', 'wall'], ['scatter', 'rail', 'orb', 'marks', 'arc', 'carb', 'hp', 'gren', 'lift'], [
    'Turn the plan 180 degrees and Ember becomes Tide. The Orb sits dead centre on the rocket sign\'s star; the Rail and Scatter sit on the centre line.',
    'Quake idea: the diner is one multi-floor room (lounge trench, diner floor, canopies and star at 3 m) with a loop round it: lot, lanes, pool court.',
    'Each motel wing has three ways in: two front ramps and a canopy walkway. The vacancy sign and pool partition break the base-to-base line.',
    'The star is reached only by the two jump pads beside the lounge. You fly in full view of both canopies: the zed trick.',
    'Rail and Scatter sit in dead-end alleys. Fast to grab, easy to get trapped, and the canopy looks straight down into them.',
    'GUESS: sizes, heights and spawns are first numbers for a bot test, not tuned values. Searchlights come with the dressing pass.'])
s.save(f'{OUT}/map-starlite.svg')
print('starlite ok')

# ------------------------------------------------------------------ CORALLINE (Nouveau Organic, added after the mood board)
# Mirror-symmetric (Coral grotto west, Abalone grotto east) so it plays as 2v2 and as FFA. Quake / Skulltag ideas:
# the kelp atrium is the multi-floor centre room (flooded pit, ring floor, the tower top under the dome) ringed by a
# porthole tunnel that loops all the way round; the Scatter sits in the slow flooded pit; current tubes (jump pads)
# are the fast way from the pit to the tower top; Rail and Orb sit in dead-end grottos on the centre line.
s = Sheet(46, 46, 16, 'Map 7: Coralline (FFA and 2v2, Slayer, King of the Hill)', 'A 1992 undersea resort. Flooded pit, tower top under a stained-glass dome, porthole ring. 46 x 46 m. Greybox plan.')
s.rect(-23, -23, 23, 23, 'floor')
# the Pool of Pearls: a flooded pit (1 m, water slows you) with the tower top (2.5 m) over its middle
s.rect(-7, -7, 7, 7, 'pit')
s.rect(-3, -2.5, 3, 2.5, 'mid')
s.pick(0, -2, 'lift'); s.pick(0, 2, 'lift')               # current tubes: pit up to the tower top, one each side
s.mirror_ramp(-8.5, -1, -3, 1, 'x+')                      # spiral ramps from the ring floor up to the tower top
for sz in (-1, 1):
    s.mirror_rect(-9, sz * 8, -8, sz * 9, 'wall')        # bone columns at the pit corners
    s.rect(-4, sz * 9.3, 4, sz * 10, 'low')               # shell booths on the ring floor
# atrium walls with two openings a side, so every way into the middle has a twin
for sz in (-1, 1):
    for x0, x1 in ((-13, -8), (-4, 4), (8, 13)):
        s.rect(x0, sz * 13, x1, sz * 13.6, 'wall')
for x0, x1 in ((-13, -8), (-4, 4), (8, 13)):
    s.mirror_rect(-13.6, x0, -13, x1, 'wall')
# Coral (west) and Abalone (east) grottos: spawn rooms open to the ring, low cover inside
s.mirror_rect(-23, -6.6, -17, -6, 'wall'); s.mirror_rect(-23, 6, -17, 6.6, 'wall')
s.rect(-23, -6, -22.6, 6, fill=EMBER, stroke='none'); s.rect(22.6, -6, 23, 6, fill=TIDE, stroke='none')
s.mirror_rect(-21, -1.5, -20.4, 1.5, 'low')
# Rail and Orb grottos: dead ends on the centre line
for sz in (-1, 1):
    s.rect(-2.6, sz * 17, -2, sz * 23, 'wall'); s.rect(2, sz * 17, 2.6, sz * 23, 'wall')
# porthole ring: benches by the windows, urchin planters and clam fountains break the long curves
for sz in (-1, 1):
    s.mirror_rect(-12, sz * 21.8, -7, sz * 22.4, 'low')
    s.mirror_rect(-10, sz * 16.5, -9, sz * 17.5, 'low')
    s.mirror_rect(-19, sz * 17, -17, sz * 19, 'low')
s.mirror_rect(-15.5, -3, -14.5, -1, 'low'); s.mirror_rect(-15.5, 1, -14.5, 3, 'low')
# pickups
s.pick(0, 5.5, 'scatter'); s.pick(0, -21, 'rail'); s.pick(0, 21, 'orb'); s.pick(0, 0, 'marks')
s.mpick(-16, -16, 'arc'); s.mpick(-20, -10, 'carb'); s.mpick(-10, 0, 'hp'); s.mpick(-20, 20, 'hp')
s.mpick(-11, -11, 'gren')
for x, z in ((-21, -3), (-21, 3), (-19, 0), (-20, -15), (-20, 15), (-15, -9), (-15, 9), (-10, -20)):
    s.spawn(x, z, EMBER); s.spawn(-x, z, TIDE)
# callouts
s.callout(0, 9, 'Pool of Pearls', 10); s.callout(0, -0.9, 'Tower', 9, '#160c24')
s.callout(-20, -7.4, 'Coral grotto', 11, EMBER); s.callout(20, -7.4, 'Abalone grotto', 11, TIDE)
s.callout(0, -16.2, 'Rail grotto', 10); s.callout(0, 16.9, 'Orb grotto', 10)
s.callout(-18, -21, 'Porthole ring', 10); s.callout(18, 21.6, 'Porthole ring', 10)
s.callout(-8.5, -10, 'Bones', 9); s.callout(8.5, 10.6, 'Bones', 9)
s.legend(['pit', 'floor', 'low', 'mid', 'wall'], ['scatter', 'rail', 'orb', 'marks', 'arc', 'carb', 'hp', 'gren', 'lift'], [
    'Mirror-symmetric for 2v2 (Coral grotto west, Abalone east) and square enough for FFA.',
    'Quake idea: the atrium is one multi-floor room (flooded pit at -1 m, ring floor, tower top at 2.5 m) with the porthole ring looping all the way round it.',
    'The Scatter sits in the flooded pit. Water halves your speed and muffles the sound, so diving in is a real risk.',
    'Current tubes (jump pads) shoot you from the pit to the tower top; the spiral ramps are the slow way up.',
    'Every wall of the atrium has two openings, and the Rail and Orb sit in dead-end grottos on the centre line.',
    'GUESS: sizes, heights and spawns are first numbers for a bot test, not tuned values.'])
s.save(f'{OUT}/map-coralline.svg')
print('coralline ok')

# ------------------------------------------------------------------ KOSMOGRAD (cosmic modernism, added after the mood board)
# Mirror-symmetric (Red Sun lab west, Orbit lab east) for 4v4 and CTF. Quake / Skulltag ideas: the saucer hall is the
# multi-floor centre room (test trench at -2 m, the hall floor, the saucer rim at 3 m, the saucer roof at 6 m) with a
# loop round it through the dish yard (north) and the statue court (south); each lab has three ways in (two front ramps
# and a bridge to the rim); the trench holds a power weapon and fills with engine smoke every 90 s (rapture1's Quad in
# slime); the gantry top and the saucer roof are reached only by jump pads in full view (the zed trick).
s = Sheet(60, 40, 13, 'Map 8: Kosmograd (4v4, Slayer, CTF, King of the Hill)', 'A 1970s space-research campus at winter dusk. Saucer hall, test trench, two lab blocks, rocket gantry. 60 x 40 m. Greybox plan.')
s.rect(-30, -20, 30, 20, 'floor')
# the test trench (2 m down) under the saucer: the test engine closes its north end, a ramp climbs out of the south end
s.rect(-3, -14, 3, 14, 'pit')
s.rect(-2, -14, 2, -13, 'wall')                            # test engine (smoke source)
s.ramp(-2.5, 14, 2.5, 18, 'z+')
s.mirror_ramp(-7, -12, -3, -9, 'x-'); s.mirror_ramp(-7, 9, -3, 12, 'x-')
s.rect(-0.8, -0.8, 0.8, 0.8, 'wall')                       # the saucer's single stem, down in the trench
# the saucer: rim at 3 m round the trench, roof at 6 m over the stem; ramps from the hall floor up to the rim
s.rect(-9, -8, 9, -5.5, 'mid', op=.9); s.rect(-9, 5.5, 9, 8, 'mid', op=.9)
s.mirror_rect(-9, -5.5, -5.5, 5.5, 'mid', op=.9)
s.rect(-4.5, -3.5, 4.5, 3.5, 'upper', op=.95)
s.pick(-4.2, 2, 'lift'); s.pick(4.2, -2, 'lift')           # rim pads up onto the roof, one each side
s.mirror_rect(-7.85, -0.6, -6.65, 0.6, 'wall')             # rim columns: break the lab-to-lab line
s.mirror_ramp(-14, -8, -9, -5.5, 'x+'); s.mirror_ramp(-14, 5.5, -9, 8, 'x+')
# lab blocks (team bases, 3 m decks): two front ramps and a bridge to the saucer rim each
s.mirror_rect(-30, -10, -22, 10, 'high')
s.rect(-22.4, -10, -22, 10, fill=EMBER, stroke='none'); s.rect(22, -10, 22.4, 10, fill=TIDE, stroke='none')
s.mirror_ramp(-22, -10, -17, -7.5, 'x-'); s.mirror_ramp(-22, 7.5, -17, 10, 'x-')
s.mirror_rect(-22, -1, -9, 1, 'mid', op=.9)
s.mirror_rect(-27, -3, -26.4, 3, 'low')
# the rocket gantry over the trench's north end: a 3 m platform reached only by jump pads
s.rect(-2, -19, 2, -15, 'mid', op=.9)
s.pick(-1.5, -17, 'lift'); s.pick(1.5, -17, 'lift')
# dish yard (north): antenna dishes, capsule mock-ups and instrument benches break the long east-west line
s.mirror_rect(-10, -18, -8, -16, 'wall')
s.mirror_rect(-14, -15.5, -12.5, -14, 'low'); s.mirror_rect(-20, -18.5, -17.5, -17.5, 'low'); s.mirror_rect(-10, -12.5, -8.5, -11, 'low')
# statue court (south): cosmonaut statues and benches
s.mirror_rect(-10, 16, -8.5, 17.5, 'wall')
s.mirror_rect(-14, 14, -12.5, 15.5, 'low'); s.mirror_rect(-20, 17.5, -17.5, 18.5, 'low'); s.mirror_rect(-10, 11, -8.5, 12.5, 'low')
# courtyards between each lab and the saucer, under the bridge
s.mirror_rect(-16, -4, -15, -2.5, 'low'); s.mirror_rect(-16, 2.5, -15, 4, 'low')
# pickups
s.pick(0, 4.5, 'scatter'); s.pick(0, 0, 'rail'); s.pick(0, -17, 'orb')
s.mpick(-14, -17, 'arc'); s.mpick(-14, 17, 'marks'); s.mpick(-25, -15, 'hp'); s.mpick(-26, 0, 'gren')
for x, z in ((-27, -6), (-27, 6), (-29, 0), (-24.5, -8.5), (-26, -16), (-26, 16), (-21, -18), (-21, 18)):
    s.spawn(x, z, EMBER); s.spawn(-x, z, TIDE)
# callouts
s.callout(0, 10.5, 'Test trench', 10); s.callout(0, -12, 'Engine', 9)
s.callout(0, -2.2, 'Saucer roof', 9, '#160c24'); s.callout(-7.2, -8.6, 'Rim', 9, '#160c24')
s.callout(-26, -10.8, 'Red Sun lab', 11, EMBER); s.callout(26, -10.8, 'Orbit lab', 11, TIDE)
s.callout(0, -19.6, 'Gantry', 10); s.callout(-15, -19, 'Dish yard', 11); s.callout(15, 19.6, 'Statue court', 11)
s.callout(-15.5, -0.2, 'Bridge', 9, '#160c24'); s.callout(15.5, -0.2, 'Bridge', 9, '#160c24')
s.legend(['pit', 'floor', 'low', 'mid', 'high', 'upper', 'wall'], ['scatter', 'rail', 'orb', 'marks', 'arc', 'hp', 'gren', 'lift'], [
    'Mirror-symmetric for 4v4 and CTF: Red Sun lab (Ember) west, Orbit lab (Tide) east, flags in each lab.',
    'Quake idea: the saucer hall is one multi-floor room (test trench -2 m, hall floor, rim 3 m, roof 6 m) with the dish yard and statue court looping round it.',
    'The Scatter waits at the bottom of the trench. Every 90 s the test engine fills the trench with smoke for 10 s: time your push with it.',
    'Jump pads on the rim throw you onto the saucer roof (Rail); pads under the gantry throw you onto it (Orb). You fly in full view.',
    'Each lab has three ways in: two front ramps and a bridge to the rim. Rim columns break the lab-to-lab line.',
    'GUESS: sizes, heights and spawns are first numbers for a bot test, not tuned values.'])
s.save(f'{OUT}/map-kosmograd.svg')
print('kosmograd ok')

# ------------------------------------------------------------------ GUNMETAL (Metalheart, added after the mood board)
# Point-symmetric (turn it 180 degrees and the Yellow bay becomes the Blue bay), small and vertical for any player
# count. Quake / Skulltag ideas: the core shaft is the multi-floor centre room with four floors you can see at once
# (shaft floor -3 m, ground ring, galleries and bridges at 3 m, upper decks and bridges at 6 m); the spiral (ramp up
# to a gallery, gallery to the upper deck, bridge across) loops all the way round it; the Orb hangs on a floating
# platform in the shaft, reached only by the jump pads on the shaft floor (the zed trick).
s = Sheet(32, 32, 20, 'Map 9: Gunmetal (any size, Slayer, King of the Hill)', 'Inside a broadcast server, 2001. Four floors round a core shaft, a floating platform, timed speed lanes. 32 x 32 m. Greybox plan.')
def rrect(x0, z0, x1, z1, kind=None, **k): s.rect(x0, z0, x1, z1, kind, **k); s.rect(-x0, -z0, -x1, -z1, kind, **k)
def rramp(x0, z0, x1, z1, up): s.ramp(x0, z0, x1, z1, up); s.ramp(-x0, -z0, -x1, -z1, FLIP[up])
def rpick(x, z, kind): s.pick(x, z, kind); s.pick(-x, -z, kind)
s.rect(-16, -16, 16, 16, 'floor')
# the core shaft (3 m down), ramps down into it, the floating platform (3 m) over its middle
s.rect(-6, -6, 6, 6, 'pit')
rramp(-11, 3, -6, 6, 'x-')
s.rect(-1.5, -1.5, 1.5, 1.5, 'mid')
s.pick(-1, -0.8, 'lift'); s.pick(1, 0.8, 'lift')
# galleries (3 m) on two sides, joined by two bridges across the shaft
rrect(-16, -10, 7, -6, 'mid', op=.9)
rrect(-5, -6, -3.5, 6, 'mid', op=.9)
# upper decks (6 m) along the bays, joined by two high bridges across the shaft
rrect(-16, -16, -12, 16, 'upper', op=.95)
rrect(-12, -4.5, 12, -3, 'upper', op=.95)
# the spiral: ground up to a gallery, the gallery up to the far upper deck
rramp(-12, -15, -9.5, -10, 'z+')
rramp(7, -10, 12, -7.5, 'x+')
# speed lanes (drawn as outlines; World turns them on and off): one on the ground, one on each gallery
for x0, z0, x1, z1 in ((-11.6, -9.4, -9.6, 2), (-14, -9, 6, -7)):
    s.rect(x0, z0, x1, z1, fill='none', stroke='#ffc21a', sw=2, dash='6 3')
    s.rect(-x0, -z0, -x1, -z1, fill='none', stroke='#ffc21a', sw=2, dash='6 3')
# Yellow bay (Ember, west) and Blue bay (Tide, east): ground under the upper decks
s.rect(-12.4, -16, -12, 16, fill=EMBER, stroke='none'); s.rect(12, -16, 12.4, 16, fill=TIDE, stroke='none')
# data pylons (2.7 m racks) and cable cages (low) break the ground ring's sightlines
rrect(-9, -2, -8, -1, 'wall'); rrect(-6, 11, -4.5, 12.5, 'wall'); rrect(-15, -3, -14, -2, 'wall')
rrect(-14.5, 5.5, -13.5, 7.5, 'low'); rrect(-2, 11, 0, 12, 'low'); rrect(-15, 11.5, -13.5, 12.5, 'low')
# pickups: Orb on the floating platform, two on the shaft floor, Marksman on the high bridges, Arc on the galleries
s.pick(0, 0, 'orb'); s.pick(-2.5, 5.2, 'scatter'); s.pick(2.5, -5.2, 'rail')
rpick(0, -3.75, 'marks'); rpick(-10, -8, 'arc'); rpick(-8, 13, 'hp'); rpick(-14, 0, 'gren')
for x, z in ((-14, 3), (-14, 9), (-14, 14.5), (-9, 14.5), (-3, 14.5), (-13.5, -5), (-3, -13.5), (-14, -13)):
    s.spawn(x, z, EMBER); s.spawn(-x, -z, TIDE)
# callouts
s.callout(0, 7.4, 'Core shaft', 10); s.callout(0, 2.6, 'Platform', 9, '#160c24')
s.callout(-14, -14.6, 'Yellow bay', 10, EMBER); s.callout(14, 15.4, 'Blue bay', 10, TIDE)
s.callout(-5, -10.6, 'North gallery', 9); s.callout(5, 11.2, 'South gallery', 9)
s.callout(-8.5, -4.9, 'High bridge', 9, '#160c24'); s.callout(8.5, 5.6, 'High bridge', 9, '#160c24')
s.legend(['pit', 'floor', 'low', 'mid', 'upper', 'wall'], ['scatter', 'rail', 'orb', 'marks', 'arc', 'hp', 'gren', 'lift'], [
    'Turn the plan 180 degrees and the Yellow bay becomes the Blue bay. Small on purpose: chaotic with 2 players or 8.',
    'Quake idea: the core shaft is one room with four floors (shaft floor -3 m, ground, galleries and bridges 3 m, upper decks and high bridges 6 m).',
    'The spiral loops all the way up: ramp to a gallery, gallery ramp to the far upper deck, high bridge back across.',
    'The Orb hangs on the floating platform, reached only by the jump pads on the shaft floor. You fly in full view of every floor.',
    'Speed lanes (yellow outlines) on the ground and both galleries switch on for 20 s, off for 20 s: they push you along and double your pace.',
    'GUESS: sizes, heights and spawns are first numbers for a bot test, not tuned values.'])
s.save(f'{OUT}/map-gunmetal.svg')
print('gunmetal ok')

# ------------------------------------------------------------------ WHIRLIGIG WORKS (Factory Pomo / Wacky Pomo, added after the mood board)
# Point-symmetric (turn it 180 degrees and the Orange dock becomes the Blue dock) for 4v4. Quake / Skulltag ideas: the
# Goo Room is the multi-floor centre room (vat floor -2.5 m, factory floor, the two rim catwalks at 3 m); the conveyor
# belt loops all the way round it, clockwise; each dock has three ways in (two front ramps and the pipe gallery); the
# Scatter waits on the vat floor and the vat floods with goo every 50 s (rapture1's Quad in slime); spring pads on the
# vat floor are the fast way out, onto the rims, in full view.
s = Sheet(50, 46, 13, 'Map 10: Whirligig Works (4v4, Slayer, King of the Hill)', 'A 1991 cartoon gadget factory. Goo vat that floods every 50 s, clockwise conveyor loop, two docks. 50 x 46 m. Greybox plan.')
def rrect(x0, z0, x1, z1, kind=None, **k): s.rect(x0, z0, x1, z1, kind, **k); s.rect(-x0, -z0, -x1, -z1, kind, **k)
def rramp(x0, z0, x1, z1, up): s.ramp(x0, z0, x1, z1, up); s.ramp(-x0, -z0, -x1, -z1, FLIP[up])
def rpick(x, z, kind): s.pick(x, z, kind); s.pick(-x, -z, kind)
s.rect(-25, -23, 25, 23, 'floor')
# the mixing vat (2.5 m down): a ramp out on each side, spring pads up onto the rims
s.rect(-7, -5, 7, 5, 'pit')
rramp(-12, 1, -7, 4.5, 'x-')
# rim catwalks (3 m) along the vat's north and south edges, a ramp up to each from the factory floor
rrect(-9, -8, 9, -5, 'mid', op=.9)            # flush with the vat edge: no ledge under the rim to get stuck on
rramp(-13, -8, -9, -5, 'x+')
s.pick(-3, -5.3, 'lift'); s.pick(3, 5.3, 'lift')      # on the rim's vat edge: a spring pad in the vat below it
# Orange dock (Ember, west) and Blue dock (Tide, east): 3 m decks with two front ramps each
rrect(-25, -12, -19, 12, 'high')
s.rect(-19.4, -12, -19, 12, fill=EMBER, stroke='none'); s.rect(19, -12, 19.4, 12, fill=TIDE, stroke='none')
rramp(-19, -11, -16.5, -8, 'x-'); rramp(-19, 8, -16.5, 11, 'x-')
# pipe galleries (3 m): from each dock along the outer wall, a bridge onto the near rim, a ramp down at the far end
rrect(-25, -19, 4, -17, 'mid', op=.9)
rrect(-25, -17, -23, -12, 'mid', op=.9)
rrect(-2, -17, 0, -8, 'mid', op=.9)
rramp(4, -19, 8, -17, 'x-')
# the conveyor ring (drawn as outlines; World moves you along it, clockwise from above)
for x0, z0, x1, z1 in ((-16, -13.5, 14, -11.5), (14, -13.5, 16, 11.5)):
    s.rect(x0, z0, x1, z1, fill='none', stroke='#ffc21a', sw=2, dash='6 3')
    s.rect(-x0, -z0, -x1, -z1, fill='none', stroke='#ffc21a', sw=2, dash='6 3')
# stack columns (full height) break the dock-to-dock line over the vat; crates and goo barrels break the ring's diagonals
rrect(-13, -2.5, -12, -1.5, 'wall'); rrect(-4, -21.5, -3, -20.5, 'wall')
rrect(-9, -16, -7, -14.5, 'low'); rrect(5, -10.5, 7, -9, 'low'); rrect(-20, -16, -18.5, -14.5, 'low'); rrect(-6, 15, -4, 16.5, 'low')
# pickups: Scatter on the vat floor, Rail / Orb on the rims, Marksman on the galleries, Arc on the factory floor
s.pick(0, 0, 'scatter'); s.pick(4, -6.75, 'rail'); s.pick(-4, 6.75, 'orb')
rpick(-12, -18, 'marks'); rpick(-9, 9, 'arc'); rpick(-21, 17, 'hp'); rpick(-23, 0, 'gren')
for x, z in ((-23, -6), (-23, 6), (-21, 0), (-22, 17), (-22, 21), (-14, 21), (-21, -21), (-10, -21)):
    s.spawn(x, z, EMBER); s.spawn(-x, -z, TIDE)
# callouts
s.callout(0, 3.6, 'Goo vat', 10); s.callout(-6, -8.6, 'North rim', 9, '#160c24'); s.callout(6, 9.4, 'South rim', 9, '#160c24')
s.callout(-22, -12.8, 'Orange dock', 10, EMBER); s.callout(22, 13.6, 'Blue dock', 10, TIDE)
s.callout(-12, -19.6, 'Pipe gallery', 9); s.callout(12, 20.2, 'Pipe gallery', 9)
s.callout(0, -14.2, 'Conveyor', 9, '#ffc21a'); s.callout(0, 15, 'Conveyor', 9, '#ffc21a')
s.legend(['pit', 'floor', 'low', 'mid', 'high', 'wall'], ['scatter', 'rail', 'orb', 'marks', 'arc', 'hp', 'gren', 'lift'], [
    'Turn the plan 180 degrees and the Orange dock (Ember) becomes the Blue dock (Tide).',
    'Quake idea: the Goo Room is one multi-floor room (vat floor -2.5 m, factory floor, rims 3 m) with the conveyor looping round it.',
    'The Scatter sits on the vat floor. Every 50 s a klaxon honks and goo floods the vat for 12 s: it slows you and burns shield, then health.',
    'Spring pads on the vat floor throw you up onto the rims (Rail north, Orb south). You fly in full view of both docks.',
    'The conveyor (yellow outlines) carries you clockwise: fast with it, slow against it.',
    'Each dock has three ways in: two front ramps and the pipe gallery. The stack columns break the dock-to-dock line.',
    'GUESS: sizes, heights and spawns are first numbers for a bot test, not tuned values.'])
s.save(f'{OUT}/map-whirligig.svg')
print('whirligig ok')
# ------------------------------------------------------------------ LUMEN ACADEMY (Utopian Scholastic, added after the mood board)
# MIRROR symmetric (flip left to right and the Science wing becomes the Library wing), built for CTF and 4v4. Quake /
# Skulltag ideas: the Orrery Rotunda is the multi-floor centre room (Time Capsule pit -2.5 m, map floor, balcony ring 3 m,
# observatory 6 m); the Hall of Maps (3 m) and the Greenhouse Walk (floor) each loop the whole map; each flag deck has
# three ways in (two front ramps and the Hall of Maps); the Comet waits in a sunken dead end and the Rail sits on the
# observatory, reached by riding the orrery planets (world.js moves them) or by one jump pad in full view.
s = Sheet(64, 40, 12, 'Map 12: Lumen Academy (4v4, Slayer, King of the Hill, CTF-ready)', 'A 1997 edutainment magnet school: brass orrery rotunda, Science wing and Library wing. 64 x 40 m. Greybox plan.')
s.rect(-32, -20, 32, 20, 'floor')
# Orrery Rotunda: Time Capsule pit under the observatory, a ramp out to the south only (a dead end)
s.rect(-2, -2, 2, 2, 'pit')
s.ramp(-2, 2, 2, 6.5, 'z+')
s.rect(-3, -3, 3, 3, 'upper', op=.9)
s.pick(0, -2.9, 'lift')                     # on the observatory's north edge: a jump pad on the floor just outside it
# balcony ring (3 m), clear of the planets' orbit (radius 6, they reach 7 m out)
s.rect(-10.5, -10.5, 10.5, -7.5, 'mid', op=.9); s.rect(-10.5, 7.5, 10.5, 10.5, 'mid', op=.9)
s.mirror_rect(-10.5, -7.5, -7.5, 7.5, 'mid', op=.9)
# rotunda walls with doors: two north, two south, three each side (the middle one under the wing bridge)
for sz in (-1, 1):
    s.rect(-11, sz * 10.5, -6, sz * 11, 'wall'); s.rect(-3, sz * 10.5, 3, sz * 11, 'wall'); s.rect(6, sz * 10.5, 11, sz * 11, 'wall')
for z0, z1 in ((-11, -6), (-3, -1.5), (1.5, 3), (6, 11)):
    s.mirror_rect(-11, z0, -10.5, z1, 'wall')
# wing bridges (3 m) out of the balcony, each with a ramp down into its wing
s.mirror_rect(-16, -1.5, -10.5, 1.5, 'mid', op=.9)
s.mirror_ramp(-22, -1.5, -16, 1.5, 'x+')
# Hall of Maps (3 m) along the north wall, bridged onto the balcony, with a ramp up from each side of the corridor
s.rect(-27, -19.5, 27, -16.5, 'mid', op=.9)
s.mirror_rect(-6, -16.5, -3, -10.5, 'mid', op=.9)
s.mirror_ramp(-15, -16.5, -12, -11, 'z-')
# flag decks (3 m): Science (Ember, west) and Library (Tide, east), two front ramps, and a catwalk to the Hall of Maps
s.mirror_rect(-32, -7, -26, 7, 'high')
s.rect(-26.4, -7, -26, 7, fill=EMBER, stroke='none'); s.rect(26, -7, 26.4, 7, fill=TIDE, stroke='none')
s.mirror_ramp(-26, -7, -22, -4, 'x-'); s.mirror_ramp(-26, 4, -22, 7, 'x-')
s.mirror_rect(-31, -19.5, -27, -7, 'mid', op=.9)
# wing walls: the north corridor and the Greenhouse Walk open into each wing near the rotunda
for sz in (-1, 1): s.mirror_rect(-26, sz * 11, -17, sz * 11.5, 'wall')
# cover: display cases in the wing halls, the globe and plinths under the Hall of Maps, planters in the greenhouse
for sz in (-1, 1):
    s.mirror_rect(-21, sz * 6.5, -18, sz * 8, 'low')
    s.mirror_rect(-9, sz * 14.5, -7, sz * 16.5, 'low')
    s.mirror_rect(-22, sz * 15, -20, sz * 17, 'low')
s.rect(-1, 14.5, 1, 16.5, 'low')
# pickups: Comet (Scatter mark) in the pit, Rail on the observatory, Marksman on the Hall, Arc in the greenhouse
s.pick(0, 0, 'scatter'); s.pick(0, 2.4, 'rail')
s.mpick(-14, -18, 'marks'); s.mpick(-14, 15.5, 'arc'); s.mpick(-20, -9.5, 'hp'); s.mpick(-20, 9.5, 'hp'); s.mpick(-30, 0, 'gren')
for x, z in ((-29, -4), (-29, 4), (-24, -9), (-24, 9), (-21, -13.5), (-21, 14), (-14, -6), (-14, 6)):
    s.spawn(x, z, EMBER); s.spawn(-x, z, TIDE)
# callouts
s.callout(0, -5.6, 'Rotunda', 10); s.callout(0, 9.4, 'Balcony', 9, '#160c24'); s.callout(4.4, -1, 'Obs.', 8, '#160c24')
s.callout(0, -17.6, 'Hall of Maps', 10, '#160c24'); s.callout(0, 19, 'Greenhouse Walk', 10)
s.callout(-29, -8, 'Science', 10, EMBER); s.callout(29, -8, 'Library', 10, TIDE)
s.callout(-19, 4.6, 'Dino hall', 9); s.callout(19, 4.6, 'Reading room', 9)
s.legend(['pit', 'floor', 'low', 'mid', 'high', 'upper', 'wall'], ['scatter', 'rail', 'marks', 'arc', 'hp', 'gren', 'lift'], [
    'Flip the plan left to right and the Science wing (Ember) becomes the Library wing (Tide): mirror symmetry, so CTF flags sit on the decks.',
    'Quake idea: the Rotunda is one multi-floor room (pit -2.5 m, floor, balcony 3 m, observatory 6 m). The Hall of Maps (high) and Greenhouse Walk (low) each loop the map.',
    'Orrery: four planets orbit the rotunda (radius 6 m, 48 s a lap). Two rise from the floor to the balcony at the wing bridges, two from the balcony to the observatory at the north and south.',
    'The Rail sits on the observatory: ride a planet up or take the one jump pad, in full view. The Comet waits in the Time Capsule pit, a dead end with one ramp out.',
    'Each flag deck has three ways in: two front ramps and the Hall of Maps catwalk.',
    'GUESS: sizes, heights and spawns are first numbers for a bot test, not tuned values.'])
s.save(f'{OUT}/map-lumen.svg')
print('lumen ok')

# ------------------------------------------------------------------ PALMSIDE GALLERIA (vaporwave mall, added after the mood board)
# POINT symmetric (turn the plan 180 degrees and Sunset Court becomes Lagoon Court). Quake / Skulltag ideas: the Fountain
# Court is the multi-floor centre room (sunken food court -2.5 m, mall floor, the 3 m gallery ring, the 6 m skylight
# bridge); the gallery ring and the mall street each loop the court, and the service corridors loop behind the shops.
# The Comet waits in the food court (low, overlooked from both galleries); the Rail sits on the skylight bridge, reached
# only by the two glass lifts (jump pads) in the food court. Eight shops are shortcuts from the street to the service
# corridor through roll-up grates that swap every 45 s (set A pink, set B teal: see world.js shutters).
s = Sheet(56, 40, 13, 'Map 15: Palmside Galleria (4v4, Slayer, King of the Hill)', 'A 1989 shopping mall at 2 a.m. Fountain court, gallery ring, shops with roll-up grates that swap every 45 s. 56 x 40 m. Greybox plan.')
def rrect(x0, z0, x1, z1, kind=None, **k): s.rect(x0, z0, x1, z1, kind, **k); s.rect(-x0, -z0, -x1, -z1, kind, **k)
def rramp(x0, z0, x1, z1, up): s.ramp(x0, z0, x1, z1, up); s.ramp(-x0, -z0, -x1, -z1, FLIP[up])
def rpick(x, z, kind): s.pick(x, z, kind); s.pick(-x, -z, kind)
SET_A, SET_B = '#ff6fb5', '#3fe0d0'
s.rect(-28, -20, 28, 20, 'floor')
# Fountain Court: the sunken food court with the fountain in it, a ramp out to the west and to the east
s.rect(-6, -4, 6, 4, 'pit')
rramp(-10, -1.5, -6, 1.5, 'x-')
s.rect(-1.5, -1.5, 1.5, 1.5, 'low')                  # the fountain basin
# skylight bridge (6 m) over the fountain, reached by the two glass lifts (jump pads) on the food court floor
s.rect(-3.5, -1.5, 3.5, 1.5, 'upper', op=.9)
s.pick(-3.4, 0, 'lift'); s.pick(3.4, 0, 'lift')
# gallery ring (3 m): north and south galleries along the shop fronts, joined by bridges over the street at each end
rrect(-16, -12, 16, -8, 'mid', op=.9)
rrect(-17, -8, -14, 8, 'mid', op=.9)
# four escalators (ramps) from the street up to the galleries
rramp(-12, -8, -10, -3.5, 'z-'); rramp(10, -8, 12, -3.5, 'z-')
# Sunset Court (Ember, west) and Lagoon Court (Tide, east): 3 m decks, two front ramps and a bridge onto the gallery ring
rrect(-28, -8, -22, 8, 'high')
s.rect(-22.4, -8, -22, 8, fill=EMBER, stroke='none'); s.rect(22, -8, 22.4, 8, fill=TIDE, stroke='none')
rramp(-22, -8, -19, -5.5, 'x-'); rramp(-22, 5.5, -19, 8, 'x-')
rrect(-22, -1.5, -17, 1.5, 'mid', op=.9)
# shop rows: four 8 x 4 m shops on each side, a 3 m door onto the street (under the gallery) and one onto the service
# corridor. Each door is a roll-up grate (outlined in its set's colour); both of a shop's grates are in the same set.
# The walls sit on even metres so the bots' 2 m nav grid has points on both sides of every door.
for i, a in enumerate((-16, -8, 0, 8)):
    col = SET_A if i % 2 == 0 else SET_B
    for z in (-12, -16):
        rrect(a, z - 0.125, a + 2.5, z + 0.125, 'wall'); rrect(a + 5.5, z - 0.125, a + 8, z + 0.125, 'wall')
        rrect(a + 2.5, z - 0.275, a + 5.5, z + 0.275, fill='none', stroke=col, sw=2)
# side walls; the shops pair up (A beside B) through a side door, so a shop whose grates are down never traps anyone:
# you leave through the open shop next door
for x in (-16, 0, 16):
    rrect(x - 0.12, -15.875, x + 0.12, -12.125, 'wall')
for x in (-8, 8):
    rrect(x - 0.12, -15.875, x + 0.12, -14.2, 'wall')
# cover: planters at the court corners, counters in two shops (the 3 m service corridors stay clear)
rrect(-9, -7.5, -7.5, -6, 'low'); rrect(7.5, -7.5, 9, -6, 'low')
rrect(-15.5, -14.5, -14, -13.5, 'low'); rrect(1, -14.5, 2.5, -13.5, 'low')
# pickups: Comet (Scatter mark) in the food court, Rail on the skylight bridge, Marksman in the service corridors,
# Arc on the galleries, health in two shops (only while their grates are up), grenades on the base decks
s.pick(0, 3, 'scatter'); s.pick(0, 0, 'rail')
rpick(1, -19, 'marks'); rpick(-6, -9.5, 'arc'); rpick(-4, -14, 'hp'); rpick(-25, 0, 'gren'); rpick(-24, -13, 'hp')
for x, z in ((-26.5, -5), (-26.5, 5), (-23.5, -3), (-25, -11), (-25, 11), (-20, -14), (-20, 14), (-19.5, -3.5)):
    s.spawn(x, z, EMBER); s.spawn(-x, -z, TIDE)
# callouts
s.callout(0, 6.4, 'Fountain', 10); s.callout(0, -2.2, 'Skylight', 8, '#160c24')
s.callout(0, -9.6, 'North gallery', 9, '#160c24'); s.callout(0, 10, 'South gallery', 9, '#160c24')
s.callout(-25, -8.6, 'Sunset Court', 10, EMBER); s.callout(25, 9.4, 'Lagoon Court', 10, TIDE)
s.callout(-6, -18.2, 'Service', 9); s.callout(6, 18.8, 'Service', 9)
s.callout(-12, -13.6, 'Shops', 9); s.callout(12, 14.4, 'Shops', 9)
s.legend(['pit', 'floor', 'low', 'mid', 'high', 'upper', 'wall'], ['scatter', 'rail', 'marks', 'arc', 'hp', 'gren', 'lift'], [
    'Turn the plan 180 degrees and Sunset Court (Ember) becomes Lagoon Court (Tide).',
    'Quake idea: the Fountain Court is one multi-floor room (food court -2.5 m, mall floor, gallery ring 3 m, skylight bridge 6 m). The gallery ring and the street each loop it; the service corridors loop behind the shops.',
    'Closing time: each shop has a grate at the front and back. Every 45 s a chime plays and the sets swap: pink grates roll down, teal roll up (then back). Shots pass a closed grate; bodies do not. Shops pair up through a side door, so nobody is ever shut in.',
    'The Comet sits by the fountain in the food court, overlooked from both galleries. The Rail sits on the skylight bridge: only the two glass lifts reach it, in full view.',
    'Each base has three ways in: two front ramps and the gallery bridge, plus the service corridor behind it.',
    'GUESS: sizes, heights and spawns are first numbers for a bot test, not tuned values.'])
s.save(f'{OUT}/map-palmside.svg')
print('palmside ok')
