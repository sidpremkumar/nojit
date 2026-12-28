#!/usr/bin/env python3
"""Write a copy of an x64 file moved to another base address, for study on the Mac. usage: rebase.py in out base"""
import os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from pe import PE
src, dst, base = sys.argv[1], sys.argv[2], int(sys.argv[3], 16)
p, d = PE(src), bytearray(open(src, 'rb').read())
pe = struct.unpack_from('<I', d, 0x3c)[0]
n, opt = struct.unpack_from('<H', d, pe + 6)[0], struct.unpack_from('<H', d, pe + 20)[0]
secs = [struct.unpack_from('<4I', d, pe + 24 + opt + 40 * i + 8) for i in range(n)]   # vsize, va, rawsize, raw
for rva, kind in p.relocs():
    if kind != 10:
        continue
    for vsz, va, rsz, raw in secs:
        if va <= rva and rva + 8 <= va + rsz:
            at = raw + rva - va
            struct.pack_into('<Q', d, at, (struct.unpack_from('<Q', d, at)[0] + base - p.base) & (1 << 64) - 1)
            break
struct.pack_into('<Q', d, pe + 24 + 24, base)
open(dst, 'wb').write(d)
