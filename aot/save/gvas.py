"""Enough of Unreal's save format to list and change properties in place."""
import struct
class R:
    def __init__(s, b, p=0): s.b, s.p = b, p
    def i(s): v = struct.unpack_from('<i', s.b, s.p)[0]; s.p += 4; return v
    def q(s): v = struct.unpack_from('<q', s.b, s.p)[0]; s.p += 8; return v
    def s(s):
        n = s.i()
        if n < 0: v = s.b[s.p:s.p - 2 * n - 2].decode('utf-16-le'); s.p -= 2 * n
        else: v = s.b[s.p:s.p + max(n - 1, 0)].decode('latin1'); s.p += n
        return v
    def guid(s):
        s.p += 1
        if s.b[s.p - 1]: s.p += 16
def header(b):
    """offset of the first property"""
    r = R(b, 4); v = r.i(); r.p += 4 + (4 if v >= 3 else 0) + 10; r.s(); r.i(); n = r.i(); r.p += 20 * n; r.s(); return r.p
def props(b, p, end, path=''):
    """yields (path, type, value offset, value size, extra) and returns after "None" """
    r = R(b, p)
    while r.p < end:
        n = r.s()
        if n in ('None', ''): break
        t = r.s(); size = r.q(); x = ()
        if t == 'StructProperty': x = (r.s(),); r.p += 16
        elif t in ('EnumProperty', 'ByteProperty', 'ArrayProperty', 'SetProperty'): x = (r.s(),)
        elif t == 'MapProperty': x = (r.s(), r.s())
        elif t == 'BoolProperty': x = (r.p,); r.p += 1
        r.guid(); yield path + n, t, r.p, size, x
        if t == 'StructProperty' and x[0] not in ('DateTime', 'Guid', 'Vector', 'Quat', 'Rotator', 'LinearColor', 'Timespan'):
            yield from props(b, r.p, r.p + size, path + n + '.')
        r.p += size
def show(b, e):
    p, t, o, n, x = e
    v = {'IntProperty': '<i', 'FloatProperty': '<f', 'Int64Property': '<q'}.get(t)
    if v: return struct.unpack_from(v, b, o)[0]
    if t == 'BoolProperty': return bool(b[x[0]])
    if t in ('EnumProperty', 'NameProperty', 'StrProperty'): return R(b, o).s()
    return '%s %d bytes %s' % (t, n, x)
