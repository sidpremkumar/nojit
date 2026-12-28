#!/usr/bin/env python3
"""spot.py in.gvas out.gvas ahead_m right_deg up_m   Moves the saved character: metres along its heading turned by right_deg, and up."""
import os, struct, sys, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gvas
b = bytearray(open(sys.argv[1], 'rb').read()); T = {e[0]: e for e in gvas.props(b, gvas.header(b), len(b))}; m, a, up = map(float, sys.argv[3:6])
q = struct.unpack_from('<4d', b, T['SaveData.LastTransform.Rotation'][2]); o = T['SaveData.LastTransform.Translation'][2]; x, y, z = struct.unpack_from('<3d', b, o)
d = 2 * math.atan2(q[2], q[3]) + math.radians(a); n = (x + 100 * m * math.cos(d), y + 100 * m * math.sin(d), z + 100 * up); struct.pack_into('<3d', b, o, *n)
open(sys.argv[2], 'wb').write(b); print([round(v) for v in (x, y, z)], '->', [round(v) for v in n])
