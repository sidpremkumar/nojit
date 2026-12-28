#!/usr/bin/env python3
"""Every target of every jump table in the game and its fixed-address libraries that isn't recorded yet.
The compiler turns a switch, or a copy routine's choice by size, into
    mov r32, [image base + index*4 + table]    add r, image base    jmp r
so the possible targets can be read from the table instead of being met one per run.

usage: tables.py steam-folder game.exe build-folder out.bin   (out: 8-byte addresses; adds the plain jumps of missing.py)"""
import bisect, glob, json, multiprocessing, os, re, struct, sys
here = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, here)
from pe import PE
import missing
LOAD = re.compile(rb'[\x40-\x4f]?\x8b[\x84\x8c\x94\x9c\xa4\xac\xb4\xbc]([\x80-\xbf])(....)', re.S)   # mov r32, [base + index*4 + disp32]
JUMP = re.compile(rb'\xff[\xe0-\xe7]')

def scan(job):
    path, at = job; p = PE(path); m = p.image; out = set(); tabs = []
    a, size = p.dirs[3]; fs = sorted((p.u32(r), p.u32(r + 4)) for r in range(a, a + size - 11, 12) if p.u32(r)); lo = [f[0] for f in fs]
    for x in LOAD.finditer(m):
        t = struct.unpack('<I', x.group(2))[0]
        if t & 3 or not 0x1000 <= t < len(m) - 4: continue
        k = bisect.bisect_right(lo, x.start()) - 1
        if k < 0 or x.start() >= fs[k][1]: continue
        j = JUMP.search(m, x.end(), min(x.end() + 24, fs[k][1]))
        if j: tabs.append((t, k))
    begins = sorted({t for t, _ in tabs})
    for t, k in tabs:
        i = bisect.bisect_right(begins, t); end = begins[i] if i < len(begins) else len(m) - 3
        # a split function's parts have entries of their own: accept the neighbours too
        a, b = fs[max(k - 2, 0)][0], fs[min(k + 2, len(fs) - 1)][1]
        for q in range(t, min(end, t + 4 * 4096), 4):
            v = p.u32(q)
            if not a <= v < b: break
            out.add(at + v)
    return os.path.basename(path), len(begins), out

if __name__ == '__main__':
    slots = json.load(open(os.environ.get('SLOTS_FILE') or os.path.join(here, '..', 'games', os.environ.get('GAME', 'palworld'), 'x64slots.json')))      # the game's slot table
    files = {f.lower(): os.path.join(d, f) for d, _, fs in os.walk(sys.argv[1]) for f in fs if f.lower() in slots and 'swiftshader' not in d}
    jobs = [(sys.argv[2], 0x140000000)] + [(f, slots[n][0]) for n, f in files.items()]; have, to, want = set(), set(), set()
    with multiprocessing.Pool(4) as pool:
        r = pool.map_async(missing.scan, glob.glob(sys.argv[3] + '/rec/*.rec'), 1)
        for n, tables, o in pool.imap_unordered(scan, jobs, 1): want |= o; print('%-45s %6d tables %7d targets' % (n, tables, len(o))) if len(o) > 400 else None
        for h, t in r.get(): have |= h; to |= t
    plain = {a for a in to - have if 0x140000000 <= a < 0x180000000 or 0x7130000000 <= a < 0x7150038000}
    new = sorted((want - have) | plain); open(sys.argv[4], 'wb').write(struct.pack('<%dQ' % len(new), *new))
    print('%d table targets, %d of them recorded already; %d places to translate' % (len(want), len(want & have), len(new)))
    print('the sound effect that stopped the game is in the list:', 0x713015813e in want)
