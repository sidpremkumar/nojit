#!/usr/bin/env python3
"""Carry the known unaligned loads and stores over to a new translation of the same program.

usage: carry.py old-folder new-folder [out.json]
folder/unaligned.json names them by block and offset in its code. A new translation has other offsets, but the same ordered loads
and stores in the same order: the n-th of the old block is the n-th of the new one. Blocks where the numbers differ are left out
(their spots are found again by aot/ua.py from a run's log)."""
import glob, json, mmap, struct, sys

def ordered(code):
    out = []
    for i, (v,) in enumerate(struct.iter_unpack('<I', code[:len(code) & ~3])):
        a, r = v & 0x3ffffc00, v & 0x3fe00c00
        if a in (0x38bfc000, 0x08dffc00) or r in (0x19400000, 0x19800000, 0x19c00000): out.append((4 * i, 'load'))
        elif a == 0x089ffc00 or r == 0x19000000: out.append((4 * i, 'store'))
    return out

def blocks(folder, want):
    found = {}
    for path in sorted(glob.glob(folder + '/rec/*.rec')):
        f = open(path, 'rb'); m = mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ); p = 0
        while p + 24 <= len(m):
            rip, size, count = struct.unpack_from('<3Q', m, p); c = p + 24 + 16 * count; q = c + ((size + 7) & ~7)
            if not rip or q > len(m): break
            if rip in want and rip not in found: found[rip] = m[c:c + size]
            p = q
    return found

if __name__ == '__main__':
    old, new = sys.argv[1:3]; fixes = {int(k, 16): v for k, v in json.load(open(old + '/unaligned.json')).items()}
    A, B = blocks(old, fixes), blocks(new, fixes); out, moved, lost, gone = {}, 0, 0, 0
    for rip, offs in fixes.items():
        if rip not in A or rip not in B: gone += len(offs); continue
        a, b = ordered(A[rip]), ordered(B[rip])
        if [k for _, k in a] != [k for _, k in b]: lost += len(offs); continue
        at = {o: n for n, (o, _) in enumerate(a)}; to = sorted(b[at[o]][0] for o in offs if o in at)
        lost += len(offs) - len(to); moved += len(to)
        if to: out['%x' % rip] = to
    json.dump(out, open(sys.argv[3] if len(sys.argv) > 3 else new + '/unaligned.json', 'w'))
    print('%d spots carried over, %d in blocks that differ, %d in blocks not there' % (moved, lost, gone))
