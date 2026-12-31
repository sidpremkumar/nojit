#!/usr/bin/env python3
"""Collect the emulator's generated code from a run on the phone, ready to be signed in.

usage: record.py folder [name]            add folder/blocks.new to folder/rec/name.rec (default: new, small so that a round only sends little)
                                          and the dispatcher page in folder/wine-log.txt to folder/dyn.bin
       record.py --library in.rec out     write out.code and out.index for a signed library

A recording is a run of {address, code size, entry count, {address, offset}..., code}, 8-byte fields."""
import bisect, glob, json, os, re, struct, sys

PG = 0x4000

NOP, DMB, DMB_LD = 0xd503201f, 0xd5033bbf, 0xd5033dbf

def patch(code, at):
    """What FEX writes over a load or store that faulted unaligned (Utils/ArchHelpers/Arm64.cpp):
    a plain load or store and a barrier in the padding beside it. Returns 1 if this one was done; if there is
    no padding (code made with FEX_HALFBARRIERTSOENABLED=0), the instructions that have to go somewhere else."""
    if at + 4 > len(code) or at < 4:
        return 0
    i, = struct.unpack_from('<I', code, at)
    size, regs = i & 0xc0000000, i & 0x3ff
    acquire, release = i & 0x3ffffc00, i & 0x3fe00c00
    if acquire in (0x38bfc000, 0x08dffc00):      # ldapr, ldar
        new, barrier, beside = 0x387f6800 | size | regs, DMB_LD, at + 4
    elif acquire == 0x089ffc00:                  # stlr
        new, barrier, beside = 0x383f6800 | size | regs, DMB, at - 4
    elif release == 0x19400000:                  # ldapur
        new, barrier, beside = 0x38400000 | size | regs | (i & 0x1ff000), DMB_LD, at + 4
    elif release == 0x19000000:                  # stlur
        new, barrier, beside = 0x38000000 | size | regs | (i & 0x1ff000), DMB, at - 4
    else:
        return 0
    if beside + 4 > len(code) or struct.unpack_from('<I', code, beside)[0] != NOP:
        return (new, barrier) if beside > at else (barrier, new)
    struct.pack_into('<I', code, at, new)
    struct.pack_into('<I', code, beside, barrier)
    return 1

def unasked(code, entries, rip):
    """Every place code can be entered asks whether the thread should pause. Where a call comes back to, the function
    called has just asked: leave it out there. (A loop always goes through a function's start or a jump back, which ask.)
    Both kinds of call count: to a known function (bl) and through a pointer (blr x11, after the table lookup)."""
    n = 0
    for guest, off in zip(entries[::2], entries[1::2]):
        if guest == rip or off < 4 or off + 20 > len(code): continue
        w = struct.unpack_from('<6I', code, off - 4)
        if (w[0] >> 26 == 0x25 or w[0] == 0xd63f0160) and w[1] & 0x9f00001f == 0x1000000a and w[2] == 0xf900038a and w[3] == 0xb945338b and w[4] == 0x3400004b and w[5] == 0xd4395fc0:
            struct.pack_into('<3I', code, off + 8, NOP, NOP, NOP); n += 1
    return n

def unmarked(code, entries, rip):
    """EXPERIMENT (MARK=0), not safe to ship as is: every place code can be entered first writes down which block it is
    (adr x10, header ; str x10, [x28]) so that a fault can be traced back to the x64 address. Leave it out everywhere but
    at the block's own start, to measure what it costs."""
    n = 0
    for guest, off in zip(entries[::2], entries[1::2]):
        if guest == rip or off + 8 > len(code) or off & 3: continue
        w = struct.unpack_from('<2I', code, off)
        if w[0] & 0x9f00001f == 0x1000000a and w[1] == 0xf900038a:
            struct.pack_into('<2I', code, off, NOP, NOP); n += 1
    return n

# The table lookup the translator puts before every call through a pointer, then the call: 14 instructions.
LOOKUP = (0xa94a2f8c, 0x8a06156b, 0x8b0b018c, 0xa940298b, 0xcb06014a, 0xb500004a, 0xb50000eb,
          0xa941298b, 0xcb06014a, 0xb500004a, 0xb500006b, 0xf9455f8b, 0xf9000f86, 0xd63f0160)

def direct_calls(out, index, where, pos, path, name):
    """A call through a pointer looks the address up in a table and jumps to what it finds. Many such calls go to the same
    function nearly every time (build/<game>/direct.json, measured on the phone with MADEIRA_SITES and build/pg-dl/sites.py).
    Those compare the address with the usual one and call it directly: 6 instructions for 8, no table read, and the processor
    knows where it is going before the address is even loaded. Any other address takes the lookup as before, from a copy at
    the end of the library. The call stays at the same place, so the return lands where it did. DIRECT=0 leaves it out."""
    if not os.path.exists(path) or os.environ.get('DIRECT') == '0':
        return 0, pos
    n = 0
    for rip, off, to, *_ in json.load(open(path)).get(name, []):
        rip, to = int(rip, 16), int(to, 16)
        if rip not in where or to not in index or to >> 48:
            continue
        at = where[rip] + off - 13 * 4
        out.seek(at)
        if struct.unpack('<14I', out.read(56)) != LOOKUP:
            continue
        call, target = at + 13 * 4, index[to]
        if abs(target - call) >= 1 << 27 or pos + 64 - at >= 1 << 27:
            continue
        out.seek(at)
        out.write(struct.pack('<14I',
            0xd280000a | (to & 0xffff) << 5, 0xf2a0000a | (to >> 16 & 0xffff) << 5, 0xf2c0000a | (to >> 32 & 0xffff) << 5,   # x10 = the usual address
            0xcb06014a,                                              # sub x10, x10, x6
            0xb400012a,                                              # cbz x10, the call below
            0x14000000 | (pos - at - 20) >> 2,                       # b the copy of the lookup
            *[0xd4200000] * 7,                                       # never reached
            0x94000000 | (target - call) >> 2 & 0x3ffffff))          # bl the usual function
        out.seek(pos)
        out.write(struct.pack('<16I', *LOOKUP, 0xd4200000, 0xd4200000))   # the lookup and its call; the function returns to the place above
        pos += 64
        n += 1
    return n, pos

YIELD = struct.pack('<I', 0xd503203f)
SPIN_ROOM = 64
def spins(d, code, size):
    """Where a block spins: the places of its `yield`, which is what the translator makes of x86 `pause`. With SPIN=1 each
    of them gives the core to another thread that wants it (swtch_pri) in place of spinning on: a game's spin loops assume
    more cores than threads, and on a phone the thread they wait for is often the one without a core. Empty unless SPIN=1.
    SPIN=wfe makes each a low-power wait instead (SPIN=wfe-ab: behind the switch of an on/off test)."""
    out = []
    if os.environ.get('SPIN', 'wfe') not in ('1', 'wfe', 'wfe-ab'):
        return out
    at = d.find(YIELD, code, code + size)
    while at >= 0:
        if not (at - code) & 3:
            out.append(at - code)
        at = d.find(YIELD, at + 1, code + size)
    return out

def spin_island(body, where, room):
    """Code for the room after a block: save what the call changes, swtch_pri(0), restore, jump back behind the yield at `where`."""
    out = b''
    for n, at in enumerate(where):
        here = len(body) + -len(body) % 16 + n * SPIN_ROOM
        struct.pack_into('<I', body, at, 0x14000000 | (here - at) >> 2)
        isl = [0xa9bd07e0, 0xa90147f0, 0xd53b4211, 0xf90013f1, 0xd2800000, 0x92800750, 0xd4001001, 0xf94013f1, 0xd51b4211, 0xa94147f0, 0xa8c307e0]
        if os.environ.get('SPIN', 'wfe') == 'wfe':       # wait in low power (wfe comes back after about a microsecond at most) in place of spinning
            isl = [0xd503205f]
        if os.environ.get('SPIN', 'wfe') == 'wfe-ab':    # the same behind the switch of an on/off test (aot/quick.S, gate): off = yield as before
            isl = [0xa9bf47f0, 0xf941f390, 0xf9403210, 0xb942d210, 0x35000070, 0xd503205f, 0x14000002, 0xd503203f, 0xa8c147f0]
        isl.append(0x14000000 | (at + 4 - (here + 4 * len(isl))) >> 2 & 0x3ffffff)
        out += struct.pack('<%dI' % len(isl), *isl) + bytes(SPIN_ROOM - 4 * len(isl))
    return out

def layout(d):
    """The records of a recording as its library holds them: (place in the library, record).
    HOT=file (one block address in hex per line, aot/ios/hotscan.py prints such a list from a run with MADEIRA_HOTSCAN=1)
    puts those blocks first, next to each other in address order, so the code that runs every frame shares pages."""
    done, pos, recs = set(), 0, []
    for r in records(d):
        if r[0] not in done:
            done.add(r[0])
            recs.append(r)
    hot = os.environ.get('HOT')
    if hot and os.path.exists(hot):
        hot = {int(l.split()[0], 16) for l in open(hot) if l.strip()}
        recs = sorted((r for r in recs if r[0] in hot), key=lambda r: r[0]) + [r for r in recs if r[0] not in hot]
    for r in recs:
        yield pos, r
        pos += r[3] + -r[3] % 16 + SPIN_ROOM * len(spins(d, r[2], r[3]))

def records(d, at=0, end=None):
    end = len(d) if end is None else min(end, len(d))
    while at + 24 <= end:
        rip, size, count = struct.unpack_from('<QQQ', d, at)
        code = at + 24 + 16 * count
        after = code + ((size + 7) & ~7)
        if not rip or after > end:                               # cut off while being written
            break
        yield rip, at, code, size, struct.unpack_from('<%dQ' % (2 * count), d, at + 24), after
        at = after

if sys.argv[1] == '--library':
    d = open(sys.argv[2], 'rb').read()
    index, done, pos, patched, asked, aside, where = {}, set(), 0, 0, 0, [], {}
    unmarks = spun = 0
    path = os.path.join(os.path.dirname(sys.argv[2]), '..', 'unaligned.json')
    fixes = json.load(open(path)) if os.path.exists(path) else {}
    # Plain loads and stores in place of the ordered ones the translator emits (aot/plain.c): about a tenth faster on Apple chips.
    # PLAIN=0 keeps the code as recorded (try that first if a game misbehaves between threads), 1 only loads, 2 only stores, 3 both,
    # 7 (default) also lets a load or store name its address itself in place of waiting for the add before it.
    plain_mode, plained = int(os.environ.get('PLAIN', '7')), 0
    if plain_mode:
        import ctypes, subprocess, tempfile
        lib = os.path.join(tempfile.gettempdir(), 'aot-plain-%d.dylib' % os.getpid())
        subprocess.run(['xcrun', 'clang', '-O2', '-dynamiclib', os.path.join(os.path.dirname(os.path.abspath(__file__)), 'plain.c'), '-o', lib], check=True)
        _pl = ctypes.CDLL(lib).plain_block; _pl.restype = ctypes.c_long; os.unlink(lib)
        def plain(body, e):
            n = len(body) // 4
            offs = (ctypes.c_uint64 * (len(e) // 2))(*e[1::2])
            return _pl((ctypes.c_char * len(body)).from_buffer(body), n, offs, len(offs), plain_mode, ctypes.create_string_buffer(n), (ctypes.c_long * (n + 1))())
    with open(sys.argv[3] + '.code', 'wb') as out:
        for pos, (rip, _, code, size, e, _) in layout(d):
            done.add(rip)
            where[rip] = pos
            for guest, off in zip(e[::2], e[1::2]):
                index.setdefault(guest, pos + off)
            body = bytearray(d[code:code + size])
            for at in fixes.get('%x' % rip, []):
                did = patch(body, at)
                patched += bool(did)
                if did and did != 1:
                    aside.append((pos + at, did))
            if os.environ.get('ASK') != '1':
                asked += unasked(body, e, rip)
            if plain_mode:
                plained += plain(body, e)
            if os.environ.get('MARK') == '0':
                unmarks += unmarked(body, e, rip)
            sp = spins(d, code, size)
            tail = spin_island(body, sp, SPIN_ROOM) if sp else b''
            spun += len(sp)
            out.write(body + bytes(-size % 16) + tail)
        pos = out.tell()
    try:
        import faster   # optional hand-tuned loops for one game; not part of the public repo
    except ImportError:
        class faster:
            @staticmethod
            def apply(*a, **k): return 0
    with open(sys.argv[3] + '.code', 'r+b') as out:
        # Unaligned ones with no room beside them: a jump to the end of the library, where there is, and back.
        for at, two in aside:
            if pos + 12 - at < 1 << 27:
                out.seek(pos)
                out.write(struct.pack('<3I', *two, 0x14000000 | (at + 4 - pos - 8) >> 2 & 0x3ffffff))
                out.seek(at)
                out.write(struct.pack('<I', 0x14000000 | (pos - at) >> 2))
                pos += 12
            else:
                patched -= 1
        direct, pos = direct_calls(out, index, where, pos, os.path.join(os.path.dirname(sys.argv[2]), '..', 'direct.json'), os.path.basename(sys.argv[2]))
        pos, extra = faster.apply(out, index, pos)
        import quick
        pos, more = quick.apply(out, index, pos, os.path.join(os.path.dirname(sys.argv[2]), '..', 'pe'))
        extra = (extra or []) + more
        out.seek(pos)
        out.write(bytes(-pos % PG))
    for e in extra:
        print('%s: %s' % (os.path.basename(sys.argv[2]), e))
    flat = [v for item in sorted(index.items()) for v in item]
    open(sys.argv[3] + '.index', 'wb').write(struct.pack('<%dQ' % len(flat), *flat))
    print('%s: %d blocks, %d addresses, %d MB, %d unaligned sites, %d pause checks left out, %d made plain, %d direct calls, %d markers left out, %d spin waits that give up the core' % (os.path.basename(sys.argv[2]), len(done), len(index), pos >> 20, patched, asked, plained, direct, unmarks, spun))
    sys.exit()

folder, name = sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else 'new'

# the dispatcher, a single generated page that the emulator logs
path = os.path.join(folder, 'dyn.bin')
old = open(path, 'rb').read() if os.path.exists(path) else b''
code = bytearray(PG)
for off, hexes in re.findall(r'\[disp-hex\] ([0-9a-f]+) ([0-9a-f]+)', open(folder + '/wine-log.txt', errors='replace').read()):
    at, b = int(off, 16), b''.join(int(hexes[i:i + 8], 16).to_bytes(4, 'little') for i in range(0, len(hexes), 8))
    if at + len(b) <= PG:                                        # later pages hold pointers
        code[at:at + len(b)] = b
new_page = any(code) and bytes(code) not in [old[i:i + PG] for i in range(0, len(old), PG)]
if new_page:
    open(path, 'wb').write(old + bytes(code))

# instructions that faulted unaligned: remember them by guest address and offset in the block,
# before anything below changes the recordings the run's libraries were made from
log = open(folder + '/wine-log.txt', errors='replace').read()
sites = {}
for lib, off in re.findall(r'\[ua-site\] (\d+) ([0-9a-f]+)', log):
    sites.setdefault(int(lib), set()).add(int(off, 16))
new_sites = 0
if sites:
    path = os.path.join(folder, 'unaligned.json')
    fixes = {k: set(v) for k, v in json.load(open(path)).items()} if os.path.exists(path) else {}
    recs = sorted(glob.glob(folder + '/rec/*.rec'))          # library n is the n-th, as pc-build.sh numbers them
    for n, offs in sites.items():
        if n >= len(recs):
            continue
        d = open(recs[n], 'rb').read()
        blocks = [(pos, r[0], r[3]) for pos, r in layout(d)]
        starts = [b[0] for b in blocks]
        for off in offs:
            i = bisect.bisect_right(starts, off) - 1
            pos, rip, size = blocks[i]
            have = fixes.setdefault('%x' % rip, set())
            if off - pos < size and off - pos not in have:
                have.add(off - pos)
                new_sites += 1
    json.dump({k: sorted(v) for k, v in fixes.items()}, open(path, 'w'))
    print('unaligned sites: %d new' % new_sites)

# the fingerprint of code a program unpacks itself; if it changed, what was recorded for it is void
got = re.findall(r'\[aot\] unpacked code fingerprint ([0-9a-f]+), expected ([0-9a-f]+)', open(folder + '/wine-log.txt', errors='replace').read())
if got and got[-1][0] != got[-1][1]:
    new_page = True
    open(folder + '/unpacked.txt', 'w').write(got[-1][0])
    for f in glob.glob(folder + '/rec/*.rec'):
        if os.path.getsize(f) < 200 << 20:
            d = open(f, 'rb').read()
            keep = [d[r[1]:r[5]] for r in records(d) if not 0x7150000000 <= r[0] < 0x7150038000]
            open(f, 'wb').write(b''.join(keep))
    print('unpacked code: new fingerprint', got[-1][0])

# values the loader could not write (see signed_bind in Wine's loader.c), as library+offset
log = open(folder + '/wine-log.txt', errors='replace').read()
new_binds = 0
if '[bind] ' in log:
    mods = [(int(a, 16), n, int(z, 16)) for a, n, z in re.findall(r'\{0x([0-9a-f]+)ull,"([^"]+)",0x([0-9a-f]+)ull\}', open(folder + '/dll/dlls.h').read())]
    def place(v):
        return next(('%s+%x' % (n, v - a) for a, n, z in mods if a <= v < a + z), '+%x' % v)
    path = folder + '/binds.json'
    binds = json.load(open(path)) if os.path.exists(path) else {}
    last = {place(int(a, 16)): place(int(b, 16)) for a, b in re.findall(r'\[bind\] ([0-9A-Fa-f]+) ([0-9A-Fa-f]+)', log)}
    for slot, target in last.items():
        if target.startswith('+') and target != '+0':
            print('  outside every library:', slot, target)
        elif target != '+0' and binds.get(slot) != target:
            binds[slot] = target
            new_binds += 1
    json.dump(binds, open(path, 'w'), indent=0, sort_keys=True)

d = open(folder + '/blocks.new', 'rb').read()
used, finished, progress = struct.unpack_from('<QQQ', d)
if used > len(d):
    print('recording file was too small, raise RECORD_MB', file=sys.stderr)
found, seen = [], set()
for r in records(d, 32, used):                        # the same block can be translated twice
    if r[0] not in seen:
        seen.add(r[0])
        found.append(r)
if found:
    os.makedirs(folder + '/rec', exist_ok=True)
    with open('%s/rec/%s.rec' % (folder, name), 'ab') as out:
        for r in found:
            out.write(d[r[1]:r[5]])
print('recorded %d new block(s), %d new bind(s), %d list(s) finished%s' % (len(found), new_binds, finished, ', new dispatcher page' if new_page else ''))
sys.exit(0 if found or new_page or new_binds or new_sites else 3)                          # 3: nothing new
