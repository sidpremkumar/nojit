#!/usr/bin/env python3
"""Reads the [ab-pair] lines of a run (MADEIRA_AB): what one change saves, from the last pairs only, so that loading does not count.
usage: ab.py log [how many of the last pairs: 18]"""
import re, statistics as st, sys
b = open(sys.argv[1], 'rb').read().decode('latin1'); N = int(sys.argv[2]) if len(sys.argv) > 2 else 18
P = re.findall(r'\[ab-pair\] ([\w-]+) \d+: ms ([\d.]+) ([\d.]+), gpu ([\d.]+) ([\d.]+), minstr ([\d.]+) ([\d.]+), mj ([\d.]+) ([\d.]+)', b)[-N:]
if len(P) < 5: sys.exit('only %d pairs in the log' % len(P))
for k, what in enumerate(('ms/frame', 'GPU ms/frame', 'million instructions', 'mJ/frame')):
    w = [float(p[1 + 2 * k]) for p in P]; o = [float(p[2 + 2 * k]) for p in P]; d = [y - x for x, y in zip(w, o)]
    m, e = st.mean(d), st.stdev(d) / len(d) ** .5
    print(f'{P[0][0]}: {what:21s} with {st.mean(w):7.2f}  without {st.mean(o):7.2f}  saves {m:6.2f} +- {e:.2f} ({100 * m / st.mean(o):+.1f}%){"" if abs(m) > 2 * e else "  not certain"}  [{len(P)} pairs]')
