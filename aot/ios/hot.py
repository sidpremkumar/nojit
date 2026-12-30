#!/usr/bin/env python3
"""THREAD=<start of a thread's name> counts that thread only; it then also lists where the time outside translated code is.
Which functions of the game the processor time goes to: a Time Profiler export (xctrace export, table time-profile) matched with the
translated libraries. usage: hot.py game.exe recordings-folder game-log export.xml...   (log and export from the same build)"""
import bisect, collections, glob, mmap, os, re, struct, sys
import xml.etree.ElementTree as E
exe, recs, log, xmls = sys.argv[1], sorted(glob.glob(sys.argv[2] + '/*.rec')), sys.argv[3], sys.argv[4:]
d = open(exe, 'rb').read(0x1000); pe = struct.unpack_from('<I', d, 0x3c)[0]; n, opt = struct.unpack_from('<H', d, pe + 6)[0], struct.unpack_from('<H', d, pe + 20)[0]
base = struct.unpack_from('<Q', d, pe + 24 + 24)[0]; prva, psize = struct.unpack_from('<2I', d, pe + 24 + 112 + 3 * 8)
f = open(exe, 'rb'); img = mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ)
sec = [struct.unpack_from('<4I', d, pe + 24 + opt + 40 * i + 8) for i in range(n)]
off = lambda rva: next((rva - v + p for vs, v, rs, p in sec if v <= rva < v + max(vs, rs)), None)
P = off(prva); fun = [struct.unpack_from('<3I', img, P + i) for i in range(0, psize, 12)]; fun = sorted(x for x in fun if x[0])
def root(x):                                              # a chained piece belongs to the function it was cut from
    for _ in range(8):
        u = off(x[2])
        if u is None or not img[u] >> 3 & 4: break
        c = img[u + 2]; x = struct.unpack_from('<3I', img, u + 4 + 2 * (c + (c & 1)))
    return x[0]
starts = [x[0] for x in fun]
def func(rip):
    i = bisect.bisect_right(starts, rip - base) - 1
    return base + root(fun[i]) if i >= 0 and rip - base < fun[i][1] else None
b = open(log, 'rb').read(); libs = {int(k): int(a, 16) for k, a in re.findall(rb'\[signed\] library (\d+): .*? code at 0x([0-9a-f]+)', b)}
size = {int(k): int(m) + 1 << 20 for k, m in re.findall(rb'\[signed\] library (\d+): \d+ addresses, (\d+) MB', b)}
W = collections.Counter(); tot = named = 0; TH = {}
for x in xmls:
    ids = {}; r = lambda e: ids.get(e.get('ref'), e) if e is not None and 'ref' in e.attrib else e
    for _, e in E.iterparse(x):
        if 'id' in e.attrib: ids[e.get('id')] = e
        if e.tag != 'row': continue
        t = r(e.find('thread'))
        if t is None or 'AotTest' not in t.get('fmt', ''): continue
        if not t.get('fmt').startswith(os.environ.get('THREAD', '')): continue
        w = int(r(e.find('weight')).text) / 1e6; tot += w; bt = r(e.find('tagged-backtrace')); bt = r(bt.find('backtrace')) if bt is not None and bt.find('backtrace') is not None else bt
        fr = bt.findall('frame') if bt is not None else []
        if not fr: continue
        named += w; W[int(r(fr[0]).get('addr', '0'), 16) & ~1, t.get('fmt').split(' (')[0]] += w
O = collections.Counter()
for (a, t), w in W.items():
    if not any(s <= a < s + size[k] for k, s in libs.items()): O[a >> 16] += w
G = collections.Counter(); R = collections.defaultdict(collections.Counter); T = collections.defaultdict(collections.Counter); by = collections.defaultdict(list)
for (a, t), w in W.items():
    for k, s in libs.items():
        if s <= a < s + size[k] and k < len(recs): by[k].append((a - s, t, w))
for k, L in by.items():
    f = open(recs[k], 'rb'); m = mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ); done = set(); at = []; bl = []; p = pos = 0
    while p + 24 <= len(m):
        rip, z, c = struct.unpack_from('<3Q', m, p); code = p + 24 + 16 * c; q = p; p = code + z
        if rip not in done: done.add(rip); at.append(pos); bl.append((rip, q, c)); pos += z + -z % 16
    for o, t, w in L:
        i = bisect.bisect_right(at, o) - 1; rip, q, c = bl[i]; e = struct.unpack_from('<%dQ' % (2 * c), m, q + 24)
        g = max(((h, a) for a, h in zip(e[::2], e[1::2]) if h <= o - at[i]), default=(0, rip))[1]; fn = func(g) or rip
        G[fn] += w; R[fn][g] += w; T[fn][t] += w
print('%.0f ms, %.0f%% of it with an address, %.0f%% in translated code (shares below are of what has an address)' % (tot, 100 * named / tot, 100 * sum(G.values()) / tot))
for fn, w in G.most_common(int(os.environ.get('N', 40))):
    print('%5.2f%%  %x  %-44s at %s' % (100 * w / named, fn, ' '.join('%s %.0f%%' % (k[:20], 100 * v / w) for k, v in T[fn].most_common(2)), ' '.join('%x:%.0f%%' % (k, 100 * v / w) for k, v in R[fn].most_common(3))))
if os.environ.get('THREAD'):
    print('outside translated code, by 64 KB of address:'); [print('%5.2f%%  %x' % (100 * w / named, a << 16)) for a, w in O.most_common(14)]
