#!/usr/bin/env python3
"""Make every instruction of some functions a starting point. The C runtime's copy and fill
routines jump to computed places inside themselves, which the start finder cannot see, so each
place used to cost a round of its own.

usage: inside.py steam-folder out.bin address...   (full addresses; adds to out.bin)
Every library with a fixed address is searched for the same function bytes as at each address."""
import glob, json, os, re, struct, subprocess, sys
here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
from pe import PE
objdump = glob.glob(here + '/../vendor/madeira-src/toolchains/llvm-mingw-*-universal/bin/llvm-objdump')[0]
slots = json.load(open(os.environ.get('SLOTS_FILE') or os.path.join(here, '..', 'games', os.environ.get('GAME', 'palworld'), 'x64slots.json')))      # the game's slot table
files = {f.lower(): os.path.join(d, f) for d, _, fs in os.walk(sys.argv[1])
         for f in fs if f.lower() in slots and 'swiftshader' not in d}
loaded = {n: PE(f) for n, f in files.items()}

def functions(p):
    at, size = p.dirs[3]
    return [(p.u32(r), p.u32(r + 4)) for r in range(at, at + size - 11, 12) if p.u32(r)]

heads = set()
for a in (int(x, 16) for x in sys.argv[3:]):
    for n, (va, size) in slots.items():
        if va <= a < va + size and n in loaded:
            for lo, hi in functions(loaded[n]):
                if lo <= a - va < hi:
                    heads.add(bytes(loaded[n].image[lo:lo + 48]))
out = set()
if os.path.exists(sys.argv[2]):
    d = open(sys.argv[2], 'rb').read()
    out = set(struct.unpack('<%dQ' % (len(d) // 8), d))
before, hits = len(out), 0
for n, p in loaded.items():
    for lo, hi in functions(p):
        if bytes(p.image[lo:lo + 48]) in heads:
            hits += 1
            text = subprocess.run([objdump, '-d', '--no-show-raw-insn', '--start-address=%#x' % (p.base + lo),
                                   '--stop-address=%#x' % (p.base + hi), files[n]], capture_output=True, text=True).stdout
            out |= {slots[n][0] + int(m, 16) - p.base for m in re.findall(r'^\s*([0-9a-f]+):', text, re.M)}
open(sys.argv[2], 'wb').write(struct.pack('<%dQ' % len(out), *sorted(out)))
print('%d kinds of function, %d copies, %d new starting points' % (len(heads), hits, len(out) - before))
