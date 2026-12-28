#!/usr/bin/env python3
"""ua.py folder log...   Finds, in logs of runs on the phone, the loads and stores of the signed code that the phone took the slow way
(unaligned, one interruption each time; the first log says which libraries count) and adds them to folder/unaligned.json; the next build writes them as plain ones with a barrier."""
import bisect, glob, json, mmap, os, re, struct, sys
folder, logs = sys.argv[1], sys.argv[2:]; recs = sorted(glob.glob(folder + '/rec/*.rec')); want = {}
for f in logs:
    b = open(f, 'rb').read(); libs = [(int(a, 16), int(n), int(mb)) for n, mb, a in re.findall(rb'\[signed\] library (\d+): \d+ addresses, (\d+) MB, code at 0x([0-9a-f]+)', b)]
    sums = tuple(re.findall(rb'\[signed\] library (\d+: \d+) addresses', b))
    if len(set(ref := globals().setdefault('REF', sums)) ^ set(sums)): print('other libraries, left out:', os.path.basename(f)); continue
    for n, off in re.findall(rb'\[ua-site\] (\d+) ([0-9a-f]+)', b): want.setdefault(int(n), {}).setdefault((int(off, 16), 0), 0)
    for pc, insn in re.findall(rb'\[unaligned-native\] mach-path pc=0x([0-9a-f]+) \S+ insn=0x([0-9a-f]+)', b):
        pc = int(pc, 16)
        for base, n, mb in libs:
            if base <= pc < base + ((mb + 1) << 20): c = want.setdefault(n, {}); k = (pc - base, int(insn, 16)); c[k] = c.get(k, 0) + 1
path = folder + '/unaligned.json'; fixes = {k: set(v) for k, v in json.load(open(path)).items()} if os.path.exists(path) else {}; new = 0
for n, offs in sorted(want.items()):
    if n >= len(recs): continue
    f = open(recs[n], 'rb'); d = mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ); done = set(); starts = []; blocks = []; p = pos = 0
    while p + 24 <= len(d):                                     # laid out as record.py --library does it
        rip, size, count = struct.unpack_from('<3Q', d, p); code = p + 24 + 16 * count; p = code + size
        if rip not in done: done.add(rip); starts.append(pos); blocks.append((rip, code, size)); pos += size + -size % 16
    for (off, insn), times in sorted(offs.items(), key=lambda x: -x[1]):
        i = bisect.bisect_right(starts, off) - 1; rip, code, size = blocks[i]; at = off - starts[i]
        near = struct.unpack_from('<3I', d, code + at - 4) if 4 <= at < size - 4 else (0, 0, 0); have = fixes.setdefault('%x' % rip, set()); fresh = at not in have
        ok = insn in (0, near[1]) and 0xd503201f in (near[0], near[2])
        if times: print('%-6s %4d times  block %x +%x  %08x [%08x] %08x  %s' % (os.path.basename(recs[n])[:-4], times, rip, at, *near, 'new' if fresh and ok else 'known' if ok else 'not usable'))
        if ok and fresh: have.add(at); new += 1
fixes = {k: v for k, v in fixes.items() if v}
if '--dry' not in sys.argv: json.dump({k: sorted(v) for k, v in fixes.items()}, open(path, 'w'))
print('unaligned sites: %d new' % new)
