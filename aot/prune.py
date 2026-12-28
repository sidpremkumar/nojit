#!/usr/bin/env python3
"""Drop recorded code for Windows libraries that were rebuilt: it jumps to where functions used to be.

usage: prune.py folder     (folder/rec/*.rec, folder/pe, folder/dll/dlls.h)
Code of the Windows libraries is kept in rec/win.rec, apart from the big recordings of the game."""
import glob, hashlib, json, os, re, struct, sys
O = sys.argv[1]
mods = {n: (int(a, 16), int(z, 16)) for a, n, z in re.findall(r'^\{0x([0-9a-f]+)ull,"([^"]+)",0x([0-9a-f]+)ull\}', open(O + '/dll/dlls.h').read(), re.M)}
now = {n: hashlib.sha256(open('%s/pe/%s' % (O, n), 'rb').read()).hexdigest() + ' %x' % va for n, (va, _) in mods.items()}
path = O + '/pe-hashes.json'
before = json.load(open(path)) if os.path.exists(path) else {}
changed = [mods[n] for n in now if before.get(n) != now[n]]
ARENA = (0x160000000, 0x178000000)

def split(f, drop):
    """Rewrite f without the arena's records; return those worth keeping."""
    d, at, keep, win, n = open(f, 'rb').read(), 0, [], [], 0
    start = 0
    while at + 24 <= len(d):
        rip, size, count = struct.unpack_from('<QQQ', d, at)
        end = at + 24 + 16 * count + ((size + 7) & ~7)
        if ARENA[0] <= rip < ARENA[1]:
            keep.append((start, at)); start = end
            if any(a <= rip < a + z for a, z in drop):
                n += 1
            else:
                win.append(d[at:end])
        at = end
    if start and not f.endswith('/win.rec'):
        with open(f + '.new', 'wb') as o:
            for a, b in keep + [(start, at)]:
                o.write(d[a:b])
        os.replace(f + '.new', f)
    return win, n, start

if changed or not before:
    total, dropped = [], 0
    for f in sorted(glob.glob(O + '/rec/*.rec')):
        win, n, touched = split(f, changed)
        total += win; dropped += n
    seen, out = set(), []
    for r in total:
        rip = struct.unpack_from('<Q', r)[0]
        if rip not in seen:
            seen.add(rip); out.append(r)
    os.makedirs(O + '/rec', exist_ok=True)
    if out:
        open(O + '/rec/win.rec', 'wb').write(b''.join(out))
    elif os.path.exists(O + '/rec/win.rec'):
        os.remove(O + '/rec/win.rec')
    print('%d libraries changed: dropped %d recorded blocks, kept %d' % (len(changed), dropped, len(out)))
# Values recorded for a rebuilt library, or pointing into one, are positions in the old file. (A library that
# only moved keeps its values: they are offsets.)
rebuilt = {n for n in now if n in before and before[n].split()[0] != now[n].split()[0]}
path_b = O + '/binds.json'
if rebuilt and os.path.exists(path_b):
    binds = json.load(open(path_b))
    left = {k: v for k, v in binds.items() if k.split('+')[0] not in rebuilt and v.split('+')[0] not in rebuilt}
    if len(left) != len(binds):
        json.dump(left, open(path_b, 'w'), indent=0, sort_keys=True)
        print('dropped %d recorded values of rebuilt libraries' % (len(binds) - len(left)))
json.dump(now, open(path, 'w'), indent=0, sort_keys=True)
