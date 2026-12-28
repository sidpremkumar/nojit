#!/usr/bin/env python3
"""Add up a Time Profiler export of the phone: which thread, which library and which function the time goes to.
usage: profile.py export.xml [dlls.h]      (aot/ios/profile.sh makes the export)"""
import collections, re, sys
import xml.etree.ElementTree as E
ids = {}
def r(e):
    if e is None: return None
    if 'ref' in e.attrib: return ids[e.get('ref')]
    return e
lib = []
if len(sys.argv) > 2:
    lib = [(int(a, 16), n, int(z, 16)) for a, n, z in re.findall(r'\{0x([0-9a-f]+)ull,"([^"]+)",0x([0-9a-f]+)ull\}', open(sys.argv[2]).read())]
def name(f):
    b = r(f.find('binary')); a = int(f.get('addr', '0'), 16) & ~1
    n = f.get('name', '?')
    for v, m, z in lib:
        if v <= a < v + z: return m, '%s+%x' % (m, a - v)
    return (b.get('name') if b is not None else 'game' if 0x140000000 <= a < 0x14a000000 else '?'), n
T = collections.Counter(); B = collections.Counter(); F = collections.Counter(); TB = collections.defaultdict(collections.Counter); C = collections.Counter(); H = collections.Counter(); S = collections.Counter()
for _, e in E.iterparse(sys.argv[1]):
    if 'id' in e.attrib: ids[e.get('id')] = e
    if e.tag != 'row': continue
    p = r(e.find('process'))
    w = int(r(e.find('weight')).text) / 1e6
    pn = p.get('fmt') if p is not None else '?'
    H[pn.split(' (')[0]] += w
    if not pn.startswith('AotTest'): continue
    t = r(e.find('thread')).get('fmt').split(' (AotTest')[0]
    c = r(e.find('core')); C[c.get('fmt') if c is not None else '?'] += w
    bt = r(e.find('tagged-backtrace')) if e.find('tagged-backtrace') is not None else r(e.find('backtrace'))
    if bt is not None and bt.find('backtrace') is not None: bt = r(bt.find('backtrace'))
    fr = [r(x) for x in bt.findall('frame')] if bt is not None else []
    b, n = name(fr[0]) if fr else ('?', '?')
    T[t] += w; B[b] += w; F[b, n] += w; TB[t][b] += w
    S[' < '.join(name(x)[1][:44] for x in fr[:5])] += w
A = sum(T.values()) or 1
print('processes', [(k, round(v)) for k, v in H.most_common(6)]); print('game total %.0f ms' % A); print('cores', C.most_common(8))
for h, c, n in (('THREADS', T, 16), ('LIBRARIES', B, 24), ('FUNCTIONS', F, 45), ('STACKS', S, 25)):
    print('==', h)
    for k, v in c.most_common(n): print('  %5.1f%%  %s%s' % (100 * v / A, k if isinstance(k, str) else ' '.join(k), '  ' + str([(a, round(100 * x / v)) for a, x in TB[k].most_common(4)]) if h == 'THREADS' else ''))
