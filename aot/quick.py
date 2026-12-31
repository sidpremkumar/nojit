"""Puts short native versions (quick.S) in front of a few Windows functions that games call millions of times a second:
TlsGetValue, RtlEnterCriticalSection, RtlLeaveCriticalSection, memcpy/memmove, memset, three reader-writer lock calls. Without this each call leaves the
translated code for the system library's own ARM code and comes back through the dispatcher, which costs far more than
the function. The native version handles the common case and jumps to the real one for the rest. Called by record.py
for a library about to be made. QUICK=0 builds without, QUICK=tls,enter picks some, QUICK_AB=1 (or QUICK_AB=copy,swt for some) adds a switch for an on/off test inside one run."""
import os, struct, subprocess, tempfile, glob, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
# library: {export: routine}
WANT = {'kernelbase.dll': {'TlsGetValue': 'tls', 'SwitchToThread': 'swt'},
        'ntdll.dll': {'RtlEnterCriticalSection': 'enter', 'RtlLeaveCriticalSection': 'leave', 'RtlAcquireSRWLockShared': 'srws',
                      'RtlReleaseSRWLockShared': 'srwr', 'RtlAcquireSRWLockExclusive': 'srwx'},
        'ucrtbase.dll': {'memcpy': 'copy', 'memmove': 'copy', 'memset': 'fill'},
        'vcruntime140.dll': {'memcpy': 'copy', 'memmove': 'copy', 'memset': 'fill'}}
MOV_RAX_RSP, ADD_X6 = 0xaa1703e8, 0x91008106      # how the entry of a system function starts once translated

def exports(path):
    from pe import PE
    p = PE(path); img = p.image; rva = p.dirs[0][0]
    if not rva: return {}
    names, = struct.unpack_from('<I', img, rva + 24); funcs, namep, ords = struct.unpack_from('<3I', img, rva + 28)
    out = {}
    for i in range(names):
        n = struct.unpack_from('<I', img, namep + 4 * i)[0]
        out[bytes(img[n:img.index(b'\0', n)]).decode()] = struct.unpack_from('<I', img, funcs + 4 * struct.unpack_from('<H', img, ords + 2 * i)[0])[0]
    return out

def routines():
    with tempfile.TemporaryDirectory() as t:
        subprocess.run(['xcrun', 'clang', '-target', 'arm64-apple-macos14', '-c', HERE + '/quick.S', '-o', t + '/o'], check=True)
        names = subprocess.run(['xcrun', 'nm', t + '/o'], capture_output=True, text=True, check=True).stdout
        raw = subprocess.run(['xcrun', 'otool', '-X', '-t', t + '/o'], capture_output=True, text=True, check=True).stdout
    words = [int(w, 16) for line in raw.splitlines() for w in line.split()[1:]]
    at = {l.split()[2][1:]: int(l.split()[0], 16) // 4 for l in names.splitlines() if len(l.split()) == 3}
    return {n: words[at[n]:at[n + '_end']] for n in ('tls', 'enter', 'leave', 'copy', 'fill', 'srws', 'srwr', 'srwx', 'swt', 'gate')}

def apply(out, index, size, pe_dir):
    """out: the open .code file (r+b), index: guest address -> place, size: end of the code. Returns the new end and what was done."""
    pick = os.environ.get('QUICK', '') or 'tls,enter,leave,copy,fill,srws,srwr,srwx'      # swt measured as no gain: only when asked for
    if pick == '0': return size, []
    done, code = [], None
    for path in sorted(glob.glob(os.path.join(pe_dir, '*'))):
        want = WANT.get(os.path.basename(path).lower())
        if not want: continue
        ex = exports(path); rv = {n: ex[n] for n in want if n in ex}
        # where the library is loaded: the address at which most of its exported functions are in this code file
        cand = {g - r for r in rv.values() for g in index if not (g - r) & 0xfff}
        score = sorted(((sum(b + r in index for r in ex.values()), b) for b in cand), reverse=True)
        if not score or score[0][0] < 20 or (len(score) > 1 and score[1][0] == score[0][0]): continue
        bases = [score[0][1]]; rv = {n: r for n, r in rv.items() if bases[0] + r in index}
        for name in rv:
            routine = want[name]
            if not routine or (pick and routine not in pick.split(',')): continue
            g = bases[0] + rv[name]; out.seek(index[g]); W = struct.unpack('<12I', out.read(48))
            at = next((i for i in range(11) if W[i] == MOV_RAX_RSP and W[i + 1] == ADD_X6), None)
            if at is None: continue
            code = code or routines(); c = code[routine]
            ab = os.environ.get('QUICK_AB', '')
            if ab == '1' or routine in ab.split(','): c = code['gate'] + [0x35000009 | (len(c) + 1) << 5] + c      # cbnz w9, the real one
            h = index[g] + 4 * at; p = size + -size % 16
            if p + 4 * len(c) + 8 - h >= 1 << 27: continue
            jump = lambda a, b: 0x14000000 | (b - a) >> 2 & 0x3ffffff
            out.seek(p); out.write(struct.pack('<%dI' % (len(c) + 2), *c, W[at], jump(p + 4 * len(c) + 4, h + 4)))
            out.seek(h); out.write(struct.pack('<I', jump(h, p))); size = p + 4 * len(c) + 8
            done.append('%s %s has a native version in front' % (os.path.basename(path), name))
    return size, done
