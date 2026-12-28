#!/usr/bin/env python3
"""Draws the graphs of how-we-did-it.md into docs/img. Needs Pillow.   python3 docs/make_graphs.py
Frame rates are read from docs/bench.tsv. Numbers typed in below come from build/pg-dl/*.txt (work per frame, on/off tests)
and from the timestamps of the work session (phases)."""
import csv, datetime as dt, os
from PIL import Image, ImageDraw, ImageFont
HERE = os.path.dirname(os.path.abspath(__file__)); OUT = HERE + '/img'; os.makedirs(OUT, exist_ok=True)
INK, SOFT, GRID, PAPER = '#191919', '#666666', '#e4e4e4', '#ffffff'
BLUE, ORANGE, AQUA, GRAY = '#257de0', '#f47230', '#00b894', '#c4c8cd'
S = 2                                                     # drawn at double size, for sharp screens
FONT = '/System/Library/Fonts/HelveticaNeue.ttc'
def font(size, bold=False): return ImageFont.truetype(FONT, size * S, index=1 if bold else 0)

class Chart:
    def __init__(self, name, w, h, title, sub):
        self.name, self.w, self.h = name, w, h
        self.im = Image.new('RGB', (w * S, h * S), PAPER); self.d = ImageDraw.Draw(self.im)
        self.text(28, 22, title, 20, bold=True)
        for i, line in enumerate(sub.split('\n')): self.text(28, 51 + 19 * i, line, 13, SOFT)
    def width(self, t, size, bold=False): return self.d.textlength(t, font=font(size, bold)) / S
    def text(self, x, y, t, size=13, color=INK, at='la', bold=False):
        w = self.width(t, size, bold); x0 = x - (w if at[0] == 'r' else w / 2 if at[0] == 'm' else 0)
        assert x0 >= 0 and x0 + w <= self.w, (self.name, t)       # nothing may run off the picture
        self.d.text((x * S, y * S), t, font=font(size, bold), fill=color, anchor=at)
    def line(self, *p, color=GRID, w=1): self.d.line([v * S for v in p], fill=color, width=round(w * S))
    def bar(self, x0, y0, x1, y1, color):                         # flat at the axis, round at the data end
        self.d.rounded_rectangle([x0 * S, y0 * S, x1 * S, y1 * S], 4 * S, fill=color, corners=(False, True, True, False))
    def dot(self, x, y, color, r=5):
        for k, c in ((r + 1.5, PAPER), (r, color)): self.d.ellipse([(x - k) * S, (y - k) * S, (x + k) * S, (y + k) * S], fill=c)
    def save(self): self.im.save(f'{OUT}/{self.name}.png', optimize=True); print(self.name)

def bars(name, title, sub, rows, unit, top, left=290, w=860, foot='', color=BLUE):
    """rows: label, value, shown text"""
    y0 = 70 + 19 * (sub.count('\n') + 1); c = Chart(name, w, y0 + 38 * len(rows) + (58 if foot else 34), title, sub)
    x = lambda v: left + v / top * (w - left - 90)
    for i, (label, v, shown) in enumerate(rows):
        y = y0 + 38 * i; c.text(left - 12, y + 12, label, 13, at='rm'); c.bar(left, y, x(v), y + 24, color); c.text(x(v) + 8, y + 12, shown, 13, at='lm', bold=True)
    end = y0 + 38 * len(rows); c.line(left, y0 - 6, left, end - 8, color='#999999')
    c.text(left, end, unit, 12, SOFT)
    if foot: c.text(28, end + 26, foot, 12, SOFT)
    c.save()

def panels(name, title, sub, labels, sets, foot='', left=250, w=960):
    """one small bar chart per measure, side by side, each with its own scale"""
    y0 = 104 + 19 * sub.count('\n'); c = Chart(name, w, y0 + 34 * len(labels) + (54 if foot else 24), title, sub); room = (w - left - 24) / len(sets)
    for i, l in enumerate(labels): c.text(left - 12, y0 + 34 * i + 11, l, 13, at='rm')
    for k, (head, vals) in enumerate(sets):
        x0 = left + k * room; c.text(x0, y0 - 24, head, 13, bold=True); c.line(x0, y0 - 5, x0, y0 + 34 * len(labels) - 6, color='#999999')
        for i, v in enumerate(vals):
            e = x0 + v / max(vals) * (room - 66); c.bar(x0, y0 + 34 * i, e, y0 + 34 * i + 22, BLUE); c.text(e + 6, y0 + 34 * i + 11, f'{v:g}', 13, at='lm')
    if foot: c.text(28, y0 + 34 * len(labels) + 20, foot, 12, SOFT)
    c.save()

RUNS = list(csv.DictReader(open(HERE + '/bench.tsv'), delimiter='\t')); FPS = {r['test']: float(r['fps']) for r in RUNS}

# 1. The same spot, step by step
steps = [('Ground with fewer corners', 'ground-rested'), ('+ smaller picture, lighter smoothing', 'small-rested'), ('+ simpler copies of heavy shapes', 'shapes-rested'),
         ('+ detail chosen by size on screen', 'lod-rested'), ('+ helpers on the slower cores', 'gamemode-qos'), ('+ graphics memory from a pool', 'small-buffers'),
         ('+ ground redone, now correct', 'free-rested'), ('+ 3D world at 60% size', 'live60')]
bars('fps-by-step', 'From 17.6 to 42.7 frames a second in one day', 'Same quiet spot, normal number of Pals, Low, iPhone 16 Pro Max, rested phone, no made-up frames.\nOne run each, 27 December 2026.',
     [(l, FPS[t], f'{FPS[t]:.1f}') for l, t in steps], 'Real frames per second', 45, foot='The same build can differ by several frames from run to run, so read the trend, not each single step.')

# 2. Every run
MADE_UP = {'fgon', 'fgfree', 'fg30', 'even', 'helper', 'long', 'clean', 'pad', 'play', 'ua-old', 'ua-new', 'menus', 'chop', 'fs-calm0', 'lean-calm', 'cap30'}
NOT_PLAY = {'blank', 'kinds', 'fieldkinds', 'parts', 'parts2', 'comptry', 'try1', 'fieldtry', 'pals1', 'pals2', 'pals3', 'base', 'town-normal', 'town-busy'}
def world(r):
    if r['test'] in MADE_UP | NOT_PLAY or r['test'].startswith('INVALID') or not r['settings'].startswith('Low'): return None
    return {'normal': 0, 'crowd': 1, 'crowd-long': 1, 'crowd (after walk)': 1, 'busy': 2}.get(r['world'])
pts = [(dt.datetime.strptime(r['when'], '%Y-%m-%d %H:%M'), float(r['fps']), world(r)) for r in RUNS if world(r) is not None]
c = Chart('fps-all-runs', 900, 500, 'Every speed test: slow gains, a lot of scatter', f'{len(pts)} runs on Low, iPhone 16 Pro Max. Real frames only: runs with made-up frames, a 30 cap, parts switched off,\nbuildings or failed walks are left out. Phone temperature, spot and settings under test differ between runs.')
t0, t1 = dt.datetime(2026, 12, 27, 10), dt.datetime(2026, 12, 28, 9); X = lambda t: 60 + (t - t0) / (t1 - t0) * 810; Y = lambda v: 440 - v / 50 * 310
for v in range(0, 51, 10): c.line(60, Y(v), 870, Y(v)); c.text(50, Y(v), str(v), 12, SOFT, 'rm')
for h in range(0, 24, 4):
    t = t0 + dt.timedelta(hours=h); c.text(X(t), 450, t.strftime('%-d Dec %H:%M') if h in (0, 16) else t.strftime('%H:%M'), 12, SOFT, 'ma')
for (n, col), x in zip((('Normal Pals', BLUE), ('3x wild Pals', ORANGE), ('6x wild Pals', AQUA)), (62, 180, 300)): c.dot(x, 112, col); c.text(x + 11, 112, n, 13, at='lm')
for t, v, k in pts: c.dot(X(t), Y(v), (BLUE, ORANGE, AQUA)[k], 4.5)
c.text(870, 112, 'Real frames per second', 12, SOFT, 'rm'); c.save()

# 3. Work per frame, same spot as 1
panels('work-per-frame', 'Each frame costs a third to a half less work', 'Same quiet spot as the step-by-step chart, Low, rested phone. Whole app, all threads. Lower is better.',
       ['Detail by size on screen', '+ helpers on slower cores', '+ graphics memory pool', '+ memory blocks reused', '+ new ground, 3D world at 60%'],
       [('Million instructions', [505, 433, 385, 362, 289]), ('Processor time, ms', [159, 142.5, 131.7, 130.9, 103.2]), ('Energy, mJ (processor)', [50.7, 40.7, 33.7, 29.1, 26.5])],
       'Processor time adds up all cores, so it can be longer than the frame itself.')

# 4. The latest processor work
panels('leaner-code', 'The leaner code has not won in a crowd yet', '6x wild Pals, Low, rested phone, no made-up frames, 28 December 2026. One run each.',
       ['Before', '+ hand-written loops', 'Leaner translation'],
       [('Frames per second', [31.1, 21.6, 28.3]), ('Million instr. / frame', [412, 676, 398]), ('Processor ms / frame', [127.7, 163.6, 134.3]), ('Energy, mJ / frame', [45.1, 83.4, 51.2])],
       'The scene differed between the runs, and why the middle one was so slow is unexplained. The leaner build also contains the hand-written loops.', left=170)

# 5. Time
phases = [('Madeira with JIT on the Duo', 30.37, 3.44), ('Proof: translated code runs signed', 1.58, 1.30), ('Windows and graphics, signed', 5.93, 2.20), ('Steam and first starts', 9.38, 4.32),
          ('Simulator, phone away', 3.78, 2.25), ('From black screen to title', 20.30, 5.86), ('Title to walking in the world', 1.62, 1.61), ('Graphics speed-ups', 9.63, 5.22), ('Crowds, bases, smooth 60', 10.47, 3.37), ('Playing, leaner code, menu', 2.13, 1.47)]
c = Chart('time-by-phase', 900, 150 + 46 * len(phases), 'Four days on the calendar, about 31 hours of activity', 'Hours per phase, 24 to 28 December 2026. Active = time between two events of the session at most 10 minutes apart.')
c.d.rectangle([28 * S, 84 * S, 40 * S, 96 * S], fill=BLUE); c.text(46, 90, 'Active', 13, at='lm'); c.d.rectangle([110 * S, 84 * S, 122 * S, 96 * S], fill=GRAY); c.text(128, 90, 'Calendar time', 13, at='lm')
for i, (l, e, a) in enumerate(phases):
    y = 116 + 46 * i; c.text(270, y + 17, f'{i + 1}. {l}', 13, at='rm')
    for k, (v, col) in enumerate(((a, BLUE), (e, GRAY))): x = 282 + v / 31 * 550; c.bar(282, y + 17 * k, x, y + 17 * k + 15, col); c.text(x + 6, y + 17 * k + 8, f'{v:.1f}', 12, at='lm')
c.line(282, 110, 282, 116 + 46 * len(phases) - 6, color='#999999'); c.save()

# 6. Crowds
c = Chart('pals-and-speed', 760, 420, 'More Pals, fewer frames', 'Each dot is one run in or near the meadow. Low, rested phone, no made-up frames.\nBuilds and spots differ; the 20x runs are older builds.')
sets = [('Normal', ['meet-normal', 'pm-normal', 'long-normal']), ('3x (game maximum)', ['few3', 'proof3', 'fastdef', 'nocap']), ('6x', ['moves', 'moves2', 'meet-busy', 'pm-busy', 'fs-busy0']), ('20x', ['herd', 'few20', 'proof20'])]
Y = lambda v: 370 - v / 50 * 250
for v in range(0, 51, 10): c.line(60, Y(v), 730, Y(v)); c.text(50, Y(v), str(v), 12, SOFT, 'rm')
for i, (l, names) in enumerate(sets):
    x = 145 + 165 * i; c.text(x, 380, l, 13, at='ma'); vals = [FPS[n] for n in names]; m = sum(vals) / len(vals); c.text(x + 38, Y(m), f'avg {m:.0f}', 13, at='lm', bold=True)
    for k, v in enumerate(vals): c.dot(x + (k - (len(vals) - 1) / 2) * 11, Y(v), BLUE)
c.text(60, 103, 'Real frames per second, by number of wild Pals', 12, SOFT); c.save()

# 7. On/off tests
ab = [('Ground: new against full detail', 3.94, .87), ('Simpler shapes', 3.80, .85), ('Lighter effects, all together', 2.62, .25), ('Lighter Pals (few on screen)', .81, .32), ('Leaving out hidden shapes (best case)', .69, .38), ('Buffer reuse', .03, .16), ('Hidden shapes in simplest form', .01, .35)]
c = Chart('on-off-tests', 860, 150 + 36 * len(ab), 'What each graphics change really saved', 'Milliseconds of graphics time per frame. Each was switched on and off 12 to 30 times inside one run.\nThe line is the test tool\'s own uncertainty (+-); one that reaches zero may be chance.')
X = lambda v: 330 + (v + .5) / 5.5 * 440; bottom = 108 + 36 * len(ab)
for v in range(0, 6): c.line(X(v), 100, X(v), bottom, color='#999999' if v == 0 else GRID); c.text(X(v), bottom + 6, f'{v} ms', 12, SOFT, 'ma')
for i, (l, v, e) in enumerate(ab): y = 120 + 36 * i; c.text(280, y, l, 13, at='rm'); c.line(X(v - e), y, X(v + e), y, color=BLUE, w=2); c.dot(X(v), y, BLUE); c.text(X(v + e) + 9, y, f'{v:.1f}', 13, at='lm', bold=True)
c.save()
