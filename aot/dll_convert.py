#!/usr/bin/env python3
"""Turn Windows ARM64 DLLs into data that can be signed into an iOS/macOS binary.

Every DLL gets a fixed address, so relocations and imports are bound here, not
at run time. Code pages go in __TEXT (signed, mapped read+execute); the rest is
copied into ordinary memory. x18 (the Windows thread pointer, which Apple
clobbers) is patched to read the pointer from a thread slot.

usage: dll_convert.py llvm-objdump dlldir outdir root.dll...
"""
import collections, hashlib, json, os, re, struct, subprocess, sys
from pe import PE

PG = 0x4000
ARENA = 0x160000000
ARENA_END = 0x178000000
TEB_KEY = 400                      # pthread key the loader claims for the TEB
BRK = 0xd4200000

objdump, dlldir, out = sys.argv[1:4]
CACHE = os.path.join(os.path.dirname(os.path.abspath(__file__)), '../build/x18cache')
os.makedirs(CACHE, exist_ok=True)
have = {f.lower(): f for f in os.listdir(dlldir)}

def real(dll):
    return 'ucrtbase.dll' if dll.startswith('api-ms-win-crt') else dll

# ---- dependency closure ------------------------------------------------------
mods, todo = {}, []
for a in sys.argv[4:]:
    if '/' in a:                      # a program outside the DLL folder
        have[os.path.basename(a).lower()] = os.path.abspath(a)
        a = os.path.basename(a)
    todo.append(a.lower())
while todo:
    n = real(todo.pop())
    if n in mods or n not in have:
        continue
    p = mods[n] = PE(os.path.join(dlldir, have[n]))
    p.exp = p.exports()
    p.native = p.native_ranges()          # read before the image is relocated
    todo += [d for d, _, _ in p.imports()]
    todo += [v.rsplit('.', 1)[0].lower() + '.dll' for v in p.exp.values() if isinstance(v, str)]

# ---- x18 sites ---------------------------------------------------------------
def x18_sites(name, p):
    # Disassembling is most of this script's time, so the lines that matter are kept per file content.
    path = os.path.join(dlldir, have[name])
    kept = os.path.join(CACHE, hashlib.sha256(open(path, 'rb').read()).hexdigest())
    if not os.path.exists(kept):
        text = subprocess.run([objdump, '-d', '--no-show-raw-insn', path], capture_output=True, text=True, check=True).stdout
        with open(kept + '.new', 'w') as f:
            f.write(''.join(l + '\n' for l in text.splitlines() if re.search(r'\b[xw]18\b', l)))
        os.replace(kept + '.new', kept)
    for line in open(kept):
        m = re.match(r'\s*([0-9a-f]+):\s+(.*)', line)
        if m and re.search(r'\b[xw]18\b', m.group(2)):
            yield int(m.group(1), 16) - p.base, m.group(2).split()

def teb_into(r):
    return [0xd53bd060 | r,                              # mrs  xr, tpidrro_el0
            0x927df000 | r << 5 | r,                     # and  xr, xr, #~7
            0xf9400000 | TEB_KEY << 10 | r << 5 | r]     # ldr  xr, [xr, #key*8]

def rewrite(word, asm):
    """Replacement instructions for one x18 user, or None if not understood."""
    op, args = asm[0], ' '.join(asm[1:])
    rd, rn, rm = word & 31, word >> 5 & 31, word >> 16 & 31
    used = {int(x) for x in re.findall(r'\b[xw](\d+)\b', args)}
    # Saving and restoring x18 around a call means nothing here: push zero, pop to nowhere.
    if (op == 'str' and re.fullmatch(r'x18, \[sp, #-0x10\]!', args)) or (op == 'ldr' and re.fullmatch(r'x18, \[sp\], #0x10', args)):
        return [word | 31]
    if op == 'mov' and re.fullmatch(r'x\d+, x18', args):
        return teb_into(rd)
    in_base = re.search(r'\[x18\b', args) is not None
    if op == 'add' and rn == 18 and rm != 18:
        field, gpr_dest = 5, rd != rm and rd != 31
    elif op.startswith(('ldr', 'ldur')) and in_base and rn == 18:
        field = 5
        gpr_dest = args[0] in 'xw' and rd != 31 and not (args.count('x%d' % rd) + args.count('w%d' % rd) > 1)
    elif op.startswith(('ldr', 'ldur', 'ldp', 'str', 'stur', 'stp')) and in_base and rn == 18:
        field, gpr_dest = 5, False
    elif op in ('str', 'stp') and not in_base and rd == 18:
        field, gpr_dest = 0, False
    elif op == 'stp' and not in_base and word >> 10 & 31 == 18:
        field, gpr_dest = 10, False
    elif op == 'cmp' and not in_base and rm == 18:
        field, gpr_dest = 16, False
    elif op == 'cmp' and not in_base and rn == 18:
        field, gpr_dest = 5, False
    elif op == 'adds' and rn == 18 and rm != 18:
        field, gpr_dest = 5, False
    else:
        return None
    if not in_base and field == 5 and op not in ('add', 'adds', 'cmp'):
        return None
    if '!' in args or re.search(r'\], #', args):
        return None                                      # writeback to x18
    patched = lambda r: (word & ~(31 << field)) | r << field
    if gpr_dest:
        return teb_into(rd) + [patched(rd)]
    s = next(r for r in (16, 17, 15, 14, 13) if r not in used)
    return ([0xf81f03e0 | s]                             # stur xs, [sp, #-16]
            + teb_into(s) + [patched(s),
            0xf85f03e0 | s])                             # ldur xs, [sp, #-16]

def branch(src, dst):
    off = (dst - src) // 4
    assert -(1 << 25) <= off < (1 << 25)
    return 0x14000000 | (off & 0x3ffffff)

# ---- layout, patch -----------------------------------------------------------
stats = collections.Counter()
# Every library keeps its address from the previous build, and so its recorded code. New ones, and
# ones that have outgrown their place, go after the last.
try:
    before = {n: int(a, 16) for a, n in re.findall(r'\{(0x[0-9a-f]+)ull,"([^"]+)"', open(out + '/dlls.h').read())}
    before = {n: a for n, a in before.items() if ARENA <= a < ARENA_END}
except FileNotFoundError:
    before = {}
order = sorted(before.values())
room = dict(zip(order, order[1:]))
cursor, moved = ARENA, []
if before:
    cursor += int(re.search(r'#define DLL_ARENA_SIZE (0x[0-9a-f]+)', open(out + '/dlls.h').read()).group(1), 16)
    room[order[-1]] = cursor
for n in sorted(mods, key=lambda n: (before.get(n, ARENA_END), n)):
    p = mods[n]
    stubs_at = (p.size + PG - 1) // PG * PG
    stubs = []
    exec_ranges = [(va, va + vsz) for _, va, vsz, _, _, f in p.sections if f & 0x20000000]
    native = p.native
    # Hand-written "read the TEB from a thread slot" code carries a placeholder slot
    # that Madeira patches in memory; signed code has to carry the real one.
    for va, ve in [(va, va + vsz) for _, va, vsz, _, _, f in p.sections if f & 0x20000000]:
        for at in range(va, ve - 8, 4):
            a, b, c = p.u32(at), p.u32(at + 4), p.u32(at + 8)
            r = a & 31
            if a & ~31 == 0xd53bd060 and b == 0x927df000 | r << 5 | r and c & 0xffc003ff == 0xf9400000 | r << 5 | r:
                struct.pack_into('<I', p.image, at + 8, 0xf9400000 | TEB_KEY << 10 | r << 5 | r)
                stats['TEB slot set'] += 1
    for rva, asm in x18_sites(n, p):
        if native is not None and not any(a <= rva < b for a, b in native):
            continue
        if not any(a <= rva < b for a, b in exec_ranges):
            continue
        word = p.u32(rva)
        if word & 0x7e00001f == 0x34000012:              # cbz/cbnz x18: a branch, so its target moves too
            at = stubs_at + 4 * len(stubs)
            imm = word >> 5 & 0x7ffff
            target = rva + 4 * (imm - (imm >> 18 << 19))
            s = 16
            new = [0xf81f03e0 | s] + teb_into(s)
            test = (word & 0xff000000) | 3 << 5 | s      # cbz xs, +3
            new += [test, 0xf85f03e0 | s, 0, 0xf85f03e0 | s, 0]
            n0 = len(new)
            new[n0 - 3] = branch(at + 4 * (n0 - 3), rva + 4)
            new[n0 - 1] = branch(at + 4 * (n0 - 1), target)
            struct.pack_into('<I', p.image, rva, branch(rva, at))
            stubs += new
            stats['x18 patched'] += 1
            continue
        new = rewrite(word, asm)
        if new is None:
            stats['x18 not understood'] += 1
            struct.pack_into('<I', p.image, rva, BRK)
            print('  unhandled', n, hex(rva), ' '.join(asm), file=sys.stderr)
            continue
        at = stubs_at + 4 * len(stubs)
        struct.pack_into('<I', p.image, rva, branch(rva, at))
        new.append(branch(at + 4 * len(new), rva + 4))
        stubs += new
        stats['x18 patched'] += 1
    stubs.append(BRK)                                    # "missing import" target
    p.full = bytearray(stubs_at + (4 * len(stubs) + PG - 1) // PG * PG)
    p.va = before.get(n)
    if p.va is None or p.va + len(p.full) + PG > room[p.va]:
        p.va = cursor
        cursor += len(p.full) + PG
        moved.append(n)
    p.missing = p.va + stubs_at + 4 * (len(stubs) - 1)
    blob = struct.pack('<%dI' % len(stubs), *stubs)
    p.stubs_at, p.stubs = stubs_at, blob
assert cursor <= ARENA_END
if before and moved:
    print('  moved to the end:', *moved)

# ---- relocate and bind -------------------------------------------------------
def lookup(dll, sym, depth=0):
    m = mods.get(real(dll))
    if m is None or sym not in m.exp or depth > 8:
        return None
    v = m.exp[sym]
    if isinstance(v, int):
        return m.va + v
    mod, name = v.rsplit('.', 1)
    return lookup(mod.lower() + '.dll', int(name[1:]) if name.startswith('#') else name, depth + 1)

# Written by record.py: slots in pages shared by code and data, which can't be filled in on the phone.
_binds = os.path.join(sys.argv[3], '..', 'binds.json')
binds = json.load(open(_binds)) if os.path.exists(_binds) else {}
for n, p in mods.items():
    delta = p.va - p.base
    for rva, kind in p.relocs():
        assert kind == 10, (n, kind)
        struct.pack_into('<Q', p.image, rva, (p.u64(rva) + delta) & (1 << 64) - 1)
    for dll, sym, iat in list(p.imports()):
        t = lookup(dll, sym)
        if not t:
            print('  missing', n, '->', dll, sym, file=sys.stderr)
        stats['imports bound' if t else 'imports missing'] += 1
        struct.pack_into('<Q', p.image, iat, t or p.missing)
    for slot, target in binds.items():                           # values only the phone could tell us
        mod, rva = slot.split('+')
        if mod == n:
            t_mod, t_rva = target.split('+')
            struct.pack_into('<Q', p.image, int(rva, 16), (mods[t_mod].va if t_mod else 0) + int(t_rva, 16))
    p.full[:p.size] = p.image
    p.full[p.stubs_at:p.stubs_at + len(p.stubs)] = p.stubs

# ---- emit --------------------------------------------------------------------
text, data, segs = bytearray(), bytearray(), []
for n in sorted(mods):
    p = mods[n]
    kind = {}
    for _, va, vsz, _, _, f in p.sections:
        for pg in range(va // PG, (va + vsz + PG - 1) // PG):
            kind[pg] = kind.get(pg, 0) | (1 if f & 0x20000000 else 0) | (2 if f & 0x80000000 else 0)
    for pg in range(p.stubs_at // PG, len(p.full) // PG):
        kind[pg] = 1
    assert 3 not in kind.values(), n + ': page both writable and executable'
    for pg in range(len(p.full) // PG):
        k = kind.get(pg, 0)
        chunk = p.full[pg * PG:(pg + 1) * PG]
        blob = text if k == 1 else data
        va = p.va + pg * PG
        if segs and segs[-1][0] + segs[-1][1] == va and segs[-1][2] == k:
            segs[-1][1] += PG
        else:
            segs.append([va, PG, k, len(blob)])
        blob += chunk

os.makedirs(out, exist_ok=True)
open(out + '/text.bin', 'wb').write(text)
open(out + '/data.bin', 'wb').write(data)
with open(out + '/blobs.S', 'w') as f:
    f.write('.section __TEXT,__dllcode,regular,pure_instructions\n.p2align 14\n'
            '.globl _dll_text\n_dll_text:\n.incbin "%s/text.bin"\n'
            '.section __DATA,__dlldata\n.p2align 14\n.globl _dll_data\n_dll_data:\n'
            '.incbin "%s/data.bin"\n' % (os.path.abspath(out), os.path.abspath(out)))

# symbols the test calls
WANT = [('kernel32.dll', s) for s in ('SetLastError', 'GetLastError', 'GetCurrentThreadId', 'lstrlenW', 'MulDiv')] + \
       [('ucrtbase.dll', s) for s in ('strlen', 'memcpy', 'sin', 'pow', 'qsort', 'atoi', 'strtod', 'toupper')] + \
       [('ntdll.dll', s) for s in ('RtlComputeCrc32', 'RtlUTF8ToUnicodeN', 'RtlGetLastWin32Error', 'RtlCreateHeap', '__wine_syscall_dispatcher', '__wine_unix_call_dispatcher')] + \
       [('kernel32.dll', s) for s in ('HeapAlloc', 'GetProcessHeap', 'VirtualAlloc', 'VirtualFree')] + \
       [('d3d11.dll', 'D3D11CreateDevice'), ('dxgi.dll', 'CreateDXGIFactory1')]
with open(out + '/dlls.h', 'w') as f:
    f.write('#define DLL_ARENA 0x%xull\n#define DLL_ARENA_SIZE 0x%xull\n#define DLL_TEB_KEY %d\n' %
            (ARENA, cursor - ARENA, TEB_KEY))
    f.write('#define DLL_COUNT %d\n' % len(mods))
    f.write('static const struct { unsigned long long va, size; int kind; unsigned long long off; } dll_segs[] = {\n')
    for va, size, k, off in segs:
        f.write('{0x%xull,0x%xull,%d,0x%xull},\n' % (va, size, k, off))
    f.write('};\n')
    f.write('static const struct { unsigned long long va; const char* name; unsigned long long image; } dll_mods[] = {\n')
    for n in sorted(mods, key=lambda n: mods[n].va):
        f.write('{0x%xull,"%s",0x%xull},\n' % (mods[n].va, n, mods[n].stubs_at))
    f.write('};\n')
    if 'ucrtbase.dll' in mods and mods['ntdll.dll'].native is None:   # the DLL test's needs
        for dll, sym in WANT:
            a = lookup(dll, sym)
            f.write('#define A_%s 0x%xull\n' % (sym, a or 0))
        n = mods['ucrtbase.dll']
        nt = mods['ntdll.dll']
        for s in ('NtAllocateVirtualMemory', 'NtFreeVirtualMemory', 'NtProtectVirtualMemory', 'NtQuerySystemInformation'):
            w = nt.u32(nt.exp[s])
            assert w & 0xffe0001f == 0xd2800008, (s, hex(w))        # mov x8, #id
            f.write('#define SYS_%s %d\n' % (s, w >> 5 & 0xffff))

print('dlls %d  signed code %.1f MB  data %.1f MB' % (len(mods), len(text) / 1e6, len(data) / 1e6))
for k, v in sorted(stats.items()):
    print('  %s: %d' % (k, v))
