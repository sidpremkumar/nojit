#!/usr/bin/env python3
"""setopt.py in.gvas out.gvas Name=value ...   Changes number and yes/no settings in a WorldOption save, in place."""
import os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gvas
b = bytearray(open(sys.argv[1], 'rb').read()); T = {e[0].split('.')[-1]: e for e in gvas.props(b, gvas.header(b), len(b))}
for a in sys.argv[3:]:
    k, v = a.split('='); e = T[k]; f = {'IntProperty': ('<i', int), 'FloatProperty': ('<f', float)}.get(e[1])
    old = gvas.show(b, e)
    if e[1] == 'BoolProperty': b[e[4][0]] = int(v)
    else: struct.pack_into(f[0], b, e[2], f[1](v))
    print(k, old, '->', gvas.show(b, e))
open(sys.argv[2], 'wb').write(b)
