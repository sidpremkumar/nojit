#!/usr/bin/env python3
"""Find every Windows library a program loads at start, and copy them to a folder.

usage: closure.py program.exe outdir [extra.dll ...]
Wine libraries come from our own ARM64EC build; Madeira's shipped ones fill the gaps and
supply its graphics layer. Prints the program's own x64 libraries, which need translating."""
import glob, os, shutil, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from pe import PE

root = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
built = {os.path.basename(f).lower(): f for f in glob.glob(root + '/vendor/madeira-src/wine/build-arm64ec/dlls/*/arm64ec-windows/*')}
shipped = {os.path.basename(f).lower(): f for f in glob.glob(root + '/vendor/madeira-src/app/Madeira/arm64ec-windows/*')}
built.update((os.path.basename(f).lower(), f) for f in glob.glob(root + '/build/steam/*.dll'))   # our Steam host
GRAPHICS = ('d3d9.dll', 'd3d10core.dll', 'd3d11.dll', 'd3d12.dll', 'd3d12core.dll', 'dxgi.dll', 'winemetal.dll')

def imports(p):
    r = p.dirs[1][0]
    while r and p.u32(r + 12):
        yield p.cstr(p.u32(r + 12)).lower()
        r += 20

def api_sets():
    p = PE(built['apisetschema.dll'])
    b = next(s for s in p.sections if s[0] == '.apiset')[1]
    out = {}
    for i in range(p.u32(b + 12)):
        e = b + p.u32(b + 16) + 24 * i
        v = b + p.u32(e + 16)
        if p.u32(e + 20):
            text = lambda at, n: bytes(p.image[b + at:b + at + n]).decode('utf-16le').lower()
            out[text(p.u32(e + 4), p.u32(e + 12))] = text(p.u32(v + 12), p.u32(v + 16))
    return out

sets = api_sets()
exe, out, extra = sys.argv[1], sys.argv[2], [x.lower() for x in sys.argv[3:]]
own = {f.lower(): os.path.join(r, f) for r, _, fs in os.walk(os.path.dirname(exe)) for f in fs}
todo, chosen, theirs, missing = list(imports(PE(exe))) + extra, {}, set(), set()
while todo:
    n = todo.pop()
    if n.startswith(('api-ms-', 'ext-ms-')):
        n = sets.get(n[:-4].rsplit('-', 1)[0], n)
    if n in chosen or n in theirs or n in missing:
        continue
    src = shipped.get(n) if n in GRAPHICS else built.get(n) or shipped.get(n)
    if src:
        chosen[n] = src
        todo += imports(PE(src))
    elif n in own:
        theirs.add(n)
        todo += imports(PE(own[n]))
    else:
        missing.add(n)
os.makedirs(out, exist_ok=True)
for n, src in chosen.items():
    shutil.copyfile(src, os.path.join(out, n))
print(len(chosen), 'Windows files;', 'from Madeira:', *sorted(n for n, s in chosen.items() if 'app/Madeira' in s))
print("program's own:", *sorted(theirs), '| missing:', *sorted(missing))
