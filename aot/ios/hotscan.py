#!/usr/bin/env python3
"""hotscan.py folder log hot.bin [last-windows] > hot.txt
Turns the scanner's block header addresses (MADEIRA_HOTSCAN, Documents/hot.bin) into block addresses with counts,
most run first. Uses the libraries' places from the run's log and the record order of the build that ran."""
import sys, re, glob, mmap, struct, bisect, collections, os
folder, log, hot = sys.argv[1:4]; last = int(sys.argv[4]) if len(sys.argv) > 4 else 5
b = open(log, 'rb').read()
lib = {int(k): int(a, 16) for k, a in re.findall(rb'\[signed\] library (\d+): .*? code at 0x([0-9a-f]+)', b)}
size = {int(k): int(m) + 1 << 20 for k, m in re.findall(rb'\[signed\] library (\d+): \d+ addresses, (\d+) MB', b)}
wins = []; cur = []
for l in b.split(b'\n'):
    i = l.find(b'[hot] ')
    if i >= 0: cur += [int(x, 16) if j == 0 else int(x) for pair in l[i + 6:].split() for j, x in enumerate(pair.split(b':'))]
    elif b'[hotscan] window' in l:
        m = re.search(rb'window at (\d+): (\d+) threads', l); wins.append((int(m.group(1)), int(m.group(2)), cur)); cur = []
print('windows: %s' % ' '.join('%d:%d' % (w[1], len(w[2]) // 2) for w in wins), file=sys.stderr)
S = collections.Counter()
for t, nf, pairs in wins[-last:]:
    for a, c in zip(pairs[::2], pairs[1::2]): S[a] += c
recs = sorted(glob.glob(folder + '/rec/*.rec')); G = collections.Counter(); out = 0
by = collections.defaultdict(list)
for a, c in S.items():
    for k, s in lib.items():
        if s <= a < s + size[k]: by[k].append((a - s, c)); break
    else: out += c
for k, lst in by.items():
    f = open(recs[k], 'rb'); m = mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ); done = set(); ps = []; rs = []; p = pos = 0
    while p + 24 <= len(m):
        rip, z, c = struct.unpack_from('<3Q', m, p); p += 24 + 16 * c + ((z + 7) & ~7)
        if rip and rip not in done:
            done.add(rip); ps.append(pos); rs.append(rip); pos += z + -z % 16
            if os.environ.get('SPIN', 'wfe') in ('1', 'wfe', 'wfe-ab'):            # room record.py leaves after a block for each spin wait
                code = p - ((z + 7) & ~7); at = m.find(b'\x3f\x20\x03\xd5', code, code + z)
                while at >= 0:
                    if not (at - code) & 3: pos += 64
                    at = m.find(b'\x3f\x20\x03\xd5', at + 1, code + z)
    for o, c in lst: G[rs[bisect.bisect_right(ps, o) - 1]] += c
tot = sum(G.values())
print('%d blocks, %d samples in libraries, %d outside' % (len(G), tot, out), file=sys.stderr)
for g, w in G.most_common(): print('%x %d' % (g, w))
