#!/usr/bin/env python3
"""Give every x64 library of a program a fixed address, so its translated code can be signed.

usage: x64slots.py folder out.h     (folder: searched with everything below it)
Slots are handed out by name and never change once given. They are kept in the game's folder:
SLOTS_FILE, as aot/game.sh.inc sets it, or games/$GAME/x64slots.json (GAME defaults to palworld).
SLOTS_SKIP="a.dll b.dll": more libraries to leave out."""
import json, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from pe import PE

START, END, STEP = 0x7130000000, 0x7150000000, 0x10000   # free on the phone, above the emulator's own area
SKIP = {'libcef.dll', 'd3dcompiler_47.dll', 'd3d12core.dll'} | set(os.environ.get('SLOTS_SKIP', '').lower().split())   # too big, or Wine has its own
saved = os.environ.get('SLOTS_FILE') or os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'games', os.environ.get('GAME', 'palworld'), 'x64slots.json')
slots = json.load(open(saved)) if os.path.exists(saved) else {}
sizes = {}
for r, _, fs in os.walk(sys.argv[1]):
    if 'swiftshader' in r.lower() or '/bin/cef' in r.lower():
        continue
    for f in fs:
        n = f.lower()
        if n.endswith('.dll') and n not in SKIP:
            try:
                p = PE(os.path.join(r, f))
            except Exception:
                continue            # 32-bit
            if p.u16(p.u32(0x3c) + 4) == 0x8664:
                sizes[n] = max(sizes.get(n, 0), p.size)
at = max([START] + [v + s for v, s in slots.values()])
for n in sorted(sizes):
    size = -(-sizes[n] // STEP) * STEP
    if n not in slots or slots[n][1] < size:
        slots[n] = [at, size]
        at += size
assert at <= END, 'slots full'
json.dump(slots, open(saved, 'w'), indent=0, sort_keys=True)
with open(sys.argv[2], 'w') as o:
    o.write('static const struct { uint64_t va, size; const char *name; } x64_mods[] = {\n')
    for n, (v, s) in sorted(slots.items(), key=lambda x: x[1]):
        o.write('{%#xull,%#xull,"%s"},\n' % (v, s, n))
    o.write('};\n#define X64_FIRST %#xull\n#define X64_END %#xull\n' % (START, END))
print(len(slots), 'x64 libraries have fixed addresses, up to', hex(at))
