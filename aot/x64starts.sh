#!/bin/bash
# Find the starting points of every x64 library that has a fixed address (the game's slot table,
# games/<id>/x64slots.json), once each, and join them into one list of full addresses.
# usage: [GAME=<id>] x64starts.sh folder out.bin
cd "$(dirname "$0")/.."; source aot/game.sh.inc || exit 1; C=$GAME_X64CACHE; mkdir -p $C
find "$1" -iname '*.dll' ! -path '*swiftshader*' -print0 | xargs -0 -P 4 -n 1 bash -c '
  n=$(basename "$0" | tr A-Z a-z); grep -q "\"$n\"" "$SLOTS_FILE" || exit 0
  [ -s "'$C'/$n.bin" ] && exit 0
  python3 aot/rebase.py "$0" "'$C'/$n.moved" 140000000 && perl -e "alarm shift; exec @ARGV" 200 build/aot/coverage "'$C'/$n.moved" 0 3 /dev/null "'$C'/$n.tmp" > "'$C'/$n.log" 2>&1 && mv "'$C'/$n.tmp" "'$C'/$n.bin" || echo "no starting points for $n"; rm -f "'$C'/$n.moved"'
python3 - "$2" "$1" <<'P'
import json, os, struct, sys
sys.path.insert(0, 'aot'); from pe import PE
out = set(); slots = json.load(open(os.environ['SLOTS_FILE']))
for n, (va, size) in slots.items():
    f = '%s/%s.bin' % (os.environ['GAME_X64CACHE'], n)
    if os.path.exists(f):
        d = open(f, 'rb').read()
        out |= {va + r for r in struct.unpack('<%dI' % (len(d) // 4), d) if r < size}
# Microsoft's switch statements jump through tables of addresses (from the start of the file) kept in
# the code itself. The coverage tool drops targets it has already seen inside a larger piece, but a
# jump through a table needs each one as a starting point of its own.
files = {f.lower(): os.path.join(d, f) for d, _, fs in os.walk(sys.argv[2]) for f in fs if f.lower() in slots and 'swiftshader' not in d}
before = len(out)
for n, path in files.items():
    va, size = slots[n]
    p = PE(path); img = p.image
    exp, expsize = p.dirs[0]   # functions found by name have no other trace of being one
    if exp:
        for i in range(p.u32(exp + 20)):
            f = p.u32(p.u32(exp + 28) + 4 * i)
            if f and not exp <= f < exp + expsize: out.add(va + f)
    at, length = p.dirs[3]
    fn = [(p.u32(r), p.u32(r + 4)) for r in range(at, at + length - 11, 12) if p.u32(r)]
    if not fn: continue
    lo, hi = fn[0][0], max(e for _, e in fn)
    w = memoryview(bytes(img[lo & ~3:(hi + 0x1000) & ~3])).cast('I')
    near = lambda v, i: lo <= v < hi and -0x10000 < v - (lo & ~3) - 4 * i < 0x10000
    for i in range(1, len(w) - 1):
        if near(w[i], i) and (near(w[i - 1], i - 1) or near(w[i + 1], i + 1)):
            out.add(va + w[i])
print(len(out) - before, 'more from exports and switch tables')
open(sys.argv[1], 'wb').write(struct.pack('<%dQ' % len(out), *sorted(out)))
print(len(out), 'starting points in the program\'s own libraries')
P
