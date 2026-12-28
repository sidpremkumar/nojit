#!/usr/bin/env python3
"""List the addresses the emulator should translate up front, all in one run.

usage: starts.py program.exe pe-folder|- dlls.h|- out.bin [trigger|0 [starts32.bin [x64starts.bin]]]   (count, trigger address, addresses; 8 bytes each)

- every function of the x64 program, from its own function table
- every x64 forwarding stub exported by the ARM64EC Windows files; the emulator skips files
  that aren't loaded. Those files sit at fixed addresses, so their stubs are the same for every program."""
import os, re, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from pe import PE

exe, folder, header, out = sys.argv[1:5]
trigger = int(sys.argv[5], 16) if len(sys.argv) > 5 else 0   # 0: the first x64 code to run at all
p = PE(exe)
at, size = p.dirs[3]
starts = {p.base + p.entry} | {p.base + p.u32(r) for r in range(at, at + size - 11, 12) if p.u32(r)}
# The coverage tool also finds functions with no table entry (through pointers) and switch targets.
if len(sys.argv) > 6:
    found = open(sys.argv[6], 'rb').read()
    starts |= {p.base + r for r in struct.unpack('<%dI' % (len(found) // 4), found)}
print(len(starts), 'starting points in the program')
for extra in sys.argv[7:]:                                   # full addresses: its own libraries (aot/x64starts.sh), aot/missing.py
    more = open(extra, 'rb').read()
    starts |= set(struct.unpack('<%dQ' % (len(more) // 8), more))

for va, name in [] if header == '-' else re.findall(r'\{\s*(0x[0-9a-f]+)[ul]*,\s*"([^"]+)"', open(header).read(), re.I):
    d = PE(os.path.join(folder, name))
    cfg = d.dirs[10][0]
    if not cfg or d.u32(cfg) <= 200 or not d.u64(cfg + 200):     # not a mixed ARM64EC file
        continue
    m = d.u64(cfg + 200) - d.base
    table, count = d.u32(m + 4), d.u32(m + 8)
    x64 = [(d.u32(table + 8 * i) & ~3, d.u32(table + 8 * i + 4)) for i in range(count) if d.u32(table + 8 * i) & 3 == 2]
    exp, expsize = d.dirs[0]
    funcs = [d.u32(d.u32(exp + 28) + 4 * i) for i in range(d.u32(exp + 20))]
    stubs = {int(va, 16) + f for f in funcs if f and not exp <= f < exp + expsize and any(a <= f < a + n for a, n in x64)}
    # Stubs nobody exports: delay-load ones (lea rax, slot; jmp helper), and whatever a pointer in the file leads to.
    for a, n in x64:
        stubs |= {int(va, 16) + a + m.start() for m in re.finditer(rb'(?=\x48\x8d\x05....\xe9)', bytes(d.image[a:a + n]), re.S)}
    # Windows' system-call entries: programs (Valve's client) run them piece by piece, so each
    # instruction after the test needs to be a starting point too.
    for a, n in x64:
        for m in re.finditer(rb'(?=\x4c\x8b\xd1\xb8....\xf6\x04\x25\x08\x03\xfe\x7f\x01\x75\x03\x0f\x05\xc3\xcd\x2e\xc3)', bytes(d.image[a:a + n]), re.S):
            stubs |= {int(va, 16) + a + m.start() + i for i in (8, 16, 18, 20, 21, 23)}
    at, end = d.dirs[5][0], sum(d.dirs[5])
    while at and at + 8 <= end and d.u32(at + 4) >= 8:
        for i in range(at + 8, at + d.u32(at + 4), 2):
            if d.u16(i) >> 12 == 10:
                target = d.u64(d.u32(at) + (d.u16(i) & 0xfff)) - d.base
                if any(a <= target < a + n for a, n in x64):
                    stubs.add(int(va, 16) + target)
        at += d.u32(at + 4)
    starts |= stubs
starts = sorted(starts)
print(len(starts), 'addresses with the Windows stubs')
open(out, 'wb').write(struct.pack('<QQ%dQ' % len(starts), len(starts), trigger, *starts))
