#!/usr/bin/env python3
"""Every place already recorded code jumps to that isn't recorded itself, so one run can record them all.

usage: missing.py folder out.bin     (folder/rec/*.rec; out: 8-byte addresses)"""
import glob, mmap, multiprocessing, re, struct, sys

# A jump thunk: b, br xN, ldr, blr xM, host address, guest address (FEX BranchOps.cpp).
THUNK = re.compile(rb'\x02\x00\x00\x14[\x00\x20\x40\x60\x80\xa0\xc0\xe0][\x00-\x03]\x1f\xd6....[\x00\x20\x40\x60\x80\xa0\xc0\xe0][\x00-\x03]\x3f\xd6.{8}(.{8})', re.S)

def scan(path):
    with open(path, 'rb') as f:
        if not f.seek(0, 2):
            return set(), set()
        d = mmap.mmap(f.fileno(), 0, prot=mmap.PROT_READ)
    have, to, at = set(), set(), 0
    while at + 24 <= len(d):
        rip, size, count = struct.unpack_from('<QQQ', d, at)
        code = at + 24 + 16 * count
        if not rip or code + size > len(d):
            break
        have.update(struct.unpack_from('<%dQ' % (2 * count), d, at + 24)[::2])
        to.update(struct.unpack('<Q', m.group(1))[0] for m in THUNK.finditer(d, code, code + size))
        at = code + ((size + 7) & ~7)
    return have, to

if __name__ == '__main__':
    have, to = set(), set()
    with multiprocessing.Pool(4) as pool:
        for h, t in pool.map(scan, glob.glob(sys.argv[1] + '/rec/*.rec')):
            have |= h
            to |= t
    missing = sorted(a for a in to - have if 0x140000000 <= a < 0x180000000 or 0x7130000000 <= a < 0x7150038000)
    open(sys.argv[2], 'wb').write(struct.pack('<%dQ' % len(missing), *missing))
    print(len(missing), 'jump targets not recorded yet')
