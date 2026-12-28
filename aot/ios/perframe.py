#!/usr/bin/env python3
"""Processor work per frame, from a game log: instructions, CPU time and energy per picture shown. Unlike fps this hardly
depends on how warm the phone is. usage: perframe.py log [seconds at the end, default 45]"""
import re, sys
for f in sys.argv[1:]:
    b = open(f, 'rb').read(); secs = 45
    P = [(int(a), float(t)) for a, t in re.findall(rb'Present #(\d+) t=([\d.]+)', b)]
    e = P[-1][1]; q = [p for p in P if p[1] >= e - secs]; fps = (q[-1][0] - q[0][0]) / (q[-1][1] - q[0][1])
    X = [(float(t), float(d), float(c), float(pc), float(i), float(m)) for t, d, c, pc, i, m in
         re.findall(rb'\[xp\] [\d:.]+ \+([\d.]+) dt=(\d+) cpu=(\d+).*? P=(\d+) E=.*?Minst=([\d.]+).*?mJ=([\d.]+)', b)]
    if not X: print(f, 'no processor numbers'); continue
    e = X[-1][0]; X = [x for x in X if x[0] >= e - secs]; d = sum(x[1] for x in X) / 1000; n = fps * d
    s = [sum(x[k] for x in X) for k in range(2, 6)]
    print('%-16s %5.1f fps | per frame: %5.0f million instructions, %5.1f ms processor time (%2.0f%% on fast cores), %5.1f mJ | %.1f cores, %.2f W' %
          (f.split('/')[-1][:-4], fps, s[2] / n, s[0] / n, 100 * s[1] / s[0], s[3] / n, s[0] / 1000 / d, s[3] / 1000 / d))
