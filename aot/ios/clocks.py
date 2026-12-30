#!/usr/bin/env python3
"""How fast iOS lets the processor run, every 10 seconds of a run.   usage: clocks.py log..."""
import re, sys
for f in sys.argv[1:]:
    b = open(f, 'rb').read().decode('latin1'); R = {}; first = None
    X = re.findall(r'\[xp\] (\d+):(\d+):([\d.]+) \+([\d.]+) dt=(\d+) cpu=\d+ .*? P=(\d+) E=(\d+) run=(\d+) .*?P=([\d.]+) E=([\d.]+) Minst=(\d+) IPC=[\d.]+ mJ=(\d+)', b)
    for h, m, s, up, dt, p, e, run, pg, eg, mi, mj in X:
        r = R.setdefault(int(float(up) // 10) * 10, [0.0] * 8); dt = float(dt)
        for i, v in enumerate((dt, float(p), float(e), float(run), float(pg) * dt, float(eg) * dt, float(mj), float(mi))): r[i] += v
    print('==', f.split('/')[-1]); J = 0
    turn = 'before'; T = {}      # MADEIRA_BLANK: with and without drawing, first 3 s of each turn left out
    for l in b.split('\n'):
        if '[heat]' in l: print('  ', l.strip()[:90])
        if '[blank]' in l: turn = re.sub(r'^\d\d:\d\d:\d\d ', '', l.split('] ')[-1].strip()); skip = 3000
        m = re.search(r'\[xp\] \S+ \S+ dt=(\d+) cpu=\d+ .*? P=(\d+) E=(\d+) run=(\d+) .*?P=([\d.]+) .*?mJ=(\d+)', l)
        if not m or turn == 'before': continue
        dt, p, e, w, g, mj = map(float, m.groups()); skip -= dt
        if skip < 0:
            t = T.setdefault(turn, [0.0] * 6)
            for i, v in enumerate((dt, p, e, w, g * dt, mj)): t[i] += v
    for k, t in T.items(): print('   %-17s %3.0f s: fast cores %.2f GHz, %3.0f%% used, slow %3.0f%%, %4.1f threads waiting, %.2f W' % (k, t[0] / 1e3, t[4] / t[0], 100 * t[1] / t[0], 100 * t[2] / t[0], t[3] / t[0], t[5] / t[0]))
    for k, r in sorted(R.items()):
        J += r[6] / 1000
        print('  %4d s: fast cores %.2f GHz, %3.0f%% used | slow %.2f GHz, %3.0f%% | %4.1f threads waiting | %.2f W, %4.0f J so far | %5.0f M instr/s' % (k, r[4] / r[0], 100 * r[1] / r[0], r[5] / r[0], 100 * r[2] / r[0], r[3] / r[0], r[6] / r[0], J, r[7] / r[0] * 1e3))
