#!/usr/bin/env python3
"""build.py in.gvas out.gvas plan.txt   Adds buildings to the Level save of your own test world.
plan.txt, one a line: MapObjectId x y z yaw_deg   (the game's units, cm). A chest that is in the save already serves as the pattern."""
import math, os, struct, sys, uuid
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gvas
LEAF = ('DateTime', 'Guid', 'Vector', 'Quat', 'Rotator', 'LinearColor', 'Timespan')
def st(s): s = s.encode('latin1') + b'\0'; return struct.pack('<i', len(s)) + s
def read(b, p, end):
    """-> (offset after "None", list of [name, type, head bytes, value]); value is bytes, or such a list for a structure"""
    r = gvas.R(b, p); out = []
    while True:
        k = r.s()
        if k == 'None': return r.p, out
        t = r.s(); size = r.q(); h = r.p; sub = None
        if t == 'StructProperty': sub = r.s(); r.p += 16
        elif t in ('EnumProperty', 'ByteProperty', 'ArrayProperty', 'SetProperty'): r.s()
        elif t == 'MapProperty': r.s(); r.s()
        elif t == 'BoolProperty': r.p += 1
        r.guid(); head = bytes(b[h:r.p])
        out.append([k, t, head, read(b, r.p, r.p + size)[1] if t == 'StructProperty' and sub not in LEAF else bytes(b[r.p:r.p + size])]); r.p += size
def write(l):
    o = b''
    for k, t, head, v in l:
        v = write(v) if isinstance(v, list) else v; o += st(k) + st(t) + struct.pack('<q', len(v)) + head + v
    return o + st('None')
def at(l, path):
    for k in path.split('.'): e = [x for x in l if x[0] == k][0]; l = e[3]
    return e
def raw(v): return struct.pack('<i', len(v)) + v
def make(pattern, name, x, y, z, yaw):
    b = write(pattern); n = read(b, 0, len(b))[1]; one, two = uuid.uuid4().bytes, uuid.uuid4().bytes
    own = gvas.R(at(n, 'MapObjectId')[3]).s(); at(n, 'MapObjectId')[3] = st(name); m = bytearray(at(n, 'Model.RawData')[3][4:]); a = math.radians(yaw) / 2
    m[0:16] = one; m[16:32] = two; struct.pack_into('<2i', m, 64, 5000, 5000)      # ids; strength now and at most
    struct.pack_into('<10d', m, 72, 0, 0, math.sin(a), math.cos(a), x, y, z, 1, 1, 1); m[168:184] = bytes(16)      # not from a spawner of the level
    at(n, 'Model.RawData')[3] = raw(bytes(m)); c = at(n, 'ConcreteModel.RawData')
    if name == own: c[3] = raw(two + one + c[3][36:])          # another one of the pattern's own sort keeps its contents
    else: c[3] = raw(two + one + bytes(9)); at(n, 'ConcreteModel.ModuleMap')[3] = bytes(8)
    return write(n)
if __name__ == '__main__':
    b = open(sys.argv[1], 'rb').read(); E = {e[0]: e for e in gvas.props(b, gvas.header(b), len(b))}
    w, e = E['worldSaveData'], E['worldSaveData.MapObjectSaveData']; end = e[2] + e[3]
    r = gvas.R(b, e[2]); n = r.i(); r.s(); r.s(); q = r.p; r.q(); r.s(); r.p += 17; first = r.p
    p, pattern = read(b, first, end); assert write(pattern) == b[first:p], 'the pattern does not come out the same'
    new = [make(pattern, a[0], *map(float, a[1:5])) for a in (l.split() for l in open(sys.argv[3])) if len(a) >= 5]; add = b''.join(new)
    o = bytearray(b[:end] + add + b[end:]); struct.pack_into('<i', o, e[2], n + len(new))
    def grow(at_, old): assert struct.unpack_from('<q', o, at_)[0] == old, 'size not where expected'; struct.pack_into('<q', o, at_, old + len(add))
    grow(q, end - first)
    grow(e[2] - 1 - len(st('StructProperty')) - 8, e[3])                       # ... size, inner type, flag, value
    grow(w[2] - 1 - 16 - len(st(w[4][0])) - 8, w[3])
    open(sys.argv[2], 'wb').write(o); L = {x[0]: x for x in gvas.props(o, gvas.header(o), len(o))}
    assert len(L) == len(E); print('%d objects were there, %d added, %d bytes' % (n, len(new), len(o)))
