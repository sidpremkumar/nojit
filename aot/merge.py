#!/usr/bin/env python3
"""Put a new translation of a program together with an older one that covers more.

usage: merge.py old-folder new-folder out-folder first last [hot.txt]
Code between the guest addresses first and last comes from new-folder where it has it, all else from old-folder. It is written to
out-folder/rec as game0.rec, game1.rec, ... of at most 110 MB, so that every jump inside one is a plain branch and the pieces added at its
end can be reached, in address order, but with the blocks named in hot.txt (busiest first) at the front of the first.
Blocks of the older one that can be entered in places where the new one cannot go to zold.rec, the last library asked: a backup, so
that a jump nobody foresaw still finds code."""
import glob, mmap, os, struct, sys
old, new, out, first, last = *sys.argv[1:4], int(sys.argv[4], 16), int(sys.argv[5], 16)
LIMIT = 110 << 20

def read(folder):
    for path in sorted(glob.glob(folder + '/rec/*.rec')):
        f = open(path, 'rb'); m = mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ); p = 0
        while p + 24 <= len(m):
            rip, size, count = struct.unpack_from('<3Q', m, p); q = p + 24 + 16 * count + ((size + 7) & ~7)
            if not rip or q > len(m): break
            yield os.path.basename(path)[:-4], rip, m, p, q
            p = q

os.makedirs(out + '/rec', exist_ok=True)
assert not glob.glob(out + '/rec/*'), out + '/rec is not empty'
game, other = {}, {}
for _, rip, m, p, q in read(new):
    if first <= rip < last: game.setdefault(rip, (m, p, q))
fresh = len(game); seen = set(); backup = back = 0
places = lambda m, p: struct.unpack_from('<%dQ' % (2 * struct.unpack_from('<Q', m, p + 16)[0]), m, p + 24)[::2]
enter = set(); [enter.update(places(m, p)) for m, p, q in game.values()]
zold = open(out + '/rec/zold.rec', 'wb')
for name, rip, m, p, q in read(old):
    if first <= rip < last:
        if name == 'zold': continue
        if rip not in enter: game.setdefault(rip, (m, p, q)); enter.update(places(m, p))
        elif not enter.issuperset(places(m, p)): zold.write(m[p:q]); backup += 1; back += q - p
    elif rip not in seen: seen.add(rip); other.setdefault('extra' if name.startswith('game') else name, []).append((m, p, q))
for name, L in other.items():
    with open('%s/rec/%s.rec' % (out, name), 'wb') as f:
        for m, p, q in L: f.write(m[p:q])
hot = [int(l.split()[0], 16) for l in open(sys.argv[6])] if len(sys.argv) > 6 else []
hot = [h for h in dict.fromkeys(hot) if h in game]
def leads(rip):                                           # where a block jumps to and calls (see aot/link.cpp)
    m, p, q = game[rip]; size, count = struct.unpack_from('<2Q', m, p + 8); c = p + 24 + 16 * count; w = m[c:c + size]; at = -1
    while (at := w.find(b'\x02\0\0\x14', at + 1)) >= 0:
        if not at & 3 and at + 32 <= len(w):
            a, _, b = struct.unpack_from('<3I', w, at + 4)
            if a & 0xfffffc1f == 0xd61f0000 and b & 0xfffffc1f == 0xd63f0000: yield struct.unpack_from('<Q', w, at + 24)[0]
order, have, room = list(hot), set(hot), 50 << 20         # then what those call, and what that calls, so the calls stay inside one library
level = hot
while level and room > 0:
    level = [t for h in level for t in leads(h) if t in game and not (t in have or have.add(t))]
    for i, t in enumerate(level):
        room -= game[t][2] - game[t][1]
        if room <= 0: have -= set(level[i:]); level = level[:i]; break
    order += level
near = len(order); order += sorted(set(game) - have)
n = size = 0; f = open(out + '/rec/game%02d.rec' % n, 'wb')
for rip in order:
    m, p, q = game[rip]; z = struct.unpack_from('<Q', m, p + 8)[0]; z += -z % 16
    if size + z > LIMIT: f.close(); n += 1; size = 0; f = open(out + '/rec/game%02d.rec' % n, 'wb')
    f.write(m[p:q]); size += z
f.close(); zold.close(); print('backup: %d pieces, %d MB' % (backup, back >> 20))
print('%d new pieces, %d old ones of the program, %d of other files; %d busy ones first and %d they lead to; %d libraries' % (fresh, len(game) - fresh, len(seen), len(hot), near - len(hot), n + 2 + len(other)))
