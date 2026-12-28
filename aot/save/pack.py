#!/usr/bin/env python3
"""pack.py in.gvas out.sav   Wraps save data for the game: Oodle blocks marked "stored", so nothing has to be compressed."""
import struct, sys
d = open(sys.argv[1], 'rb').read(); o = b''
for i in range(0, len(d), 0x40000): o += b'\xcc\x06' + d[i:i + 0x40000]
open(sys.argv[2], 'wb').write(struct.pack('<II', len(d), len(o)) + b'PlM1' + o)
