"""Minimal PE32+ reader used by the DLL converter (no third-party modules)."""
import struct

class PE:
    def __init__(self, path):
        d = self.d = open(path, 'rb').read()
        pe = struct.unpack_from('<I', d, 0x3c)[0]
        self.machine, nsec = struct.unpack_from('<HH', d, pe + 4)
        optsz = struct.unpack_from('<H', d, pe + 20)[0]
        opt = pe + 24
        assert struct.unpack_from('<H', d, opt)[0] == 0x20b, 'not PE32+'
        self.entry = struct.unpack_from('<I', d, opt + 16)[0]
        self.base = struct.unpack_from('<Q', d, opt + 24)[0]
        self.align = struct.unpack_from('<I', d, opt + 32)[0]
        self.size = struct.unpack_from('<I', d, opt + 56)[0]
        self.hdrsize = struct.unpack_from('<I', d, opt + 60)[0]
        self.dirs = [struct.unpack_from('<II', d, opt + 112 + 8 * i) for i in range(16)]
        self.sections = []
        for i in range(nsec):
            o = opt + optsz + 40 * i
            name = d[o:o + 8].rstrip(b'\0').decode()
            vsz, va, rsz, rp = struct.unpack_from('<IIII', d, o + 8)
            flags = struct.unpack_from('<I', d, o + 36)[0]
            self.sections.append((name, va, vsz or rsz, rp, rsz, flags))
        img = self.image = bytearray(self.size)
        img[:self.hdrsize] = d[:self.hdrsize]
        for _, va, vsz, rp, rsz, _ in self.sections:
            n = min(vsz, rsz)
            img[va:va + n] = d[rp:rp + n]

    def u16(self, r): return struct.unpack_from('<H', self.image, r)[0]
    def u32(self, r): return struct.unpack_from('<I', self.image, r)[0]
    def u64(self, r): return struct.unpack_from('<Q', self.image, r)[0]
    def cstr(self, r): return bytes(self.image[r:self.image.index(0, r)]).decode('latin-1')

    def native_ranges(self):
        """Ranges holding ARM code in a mixed ARM64EC file, or None for a plain ARM64 one.
        The rest of its code sections is x64, which must not be touched."""
        r, n = self.dirs[10]
        meta = self.u64(r + 200) if r and n > 200 and self.u32(r) > 200 else 0
        if not meta:
            return None
        m = meta - self.base
        at, count = self.u32(m + 4), self.u32(m + 8)
        out = []
        for i in range(count):
            start, length = self.u32(at + 8 * i), self.u32(at + 8 * i + 4)
            if start & 3 != 2:
                out.append((start & ~3, (start & ~3) + length))
        return out

    def relocs(self):
        r, n = self.dirs[5]
        end = r + n
        while r and r < end:
            page, sz = self.u32(r), self.u32(r + 4)
            if not sz:
                break
            for i in range((sz - 8) // 2):
                e = self.u16(r + 8 + 2 * i)
                if e >> 12:
                    yield page + (e & 0xfff), e >> 12
            r += sz

    def imports(self):
        """(dll, name_or_ordinal, iat_rva) for normal and delay imports."""
        for idx in (1, 13):
            r = self.dirs[idx][0]
            while r:
                if idx == 1:
                    ilt, name, iat = self.u32(r), self.u32(r + 12), self.u32(r + 16)
                    step = 20
                else:
                    name, iat, ilt = self.u32(r + 4), self.u32(r + 12), self.u32(r + 16)
                    step = 32
                if not name:
                    break
                dll = self.cstr(name).lower()
                t = ilt or iat
                i = 0
                while self.u64(t + 8 * i):
                    v = self.u64(t + 8 * i)
                    yield dll, (v & 0xffff if v >> 63 else self.cstr((v & 0x7fffffff) + 2)), iat + 8 * i
                    i += 1
                r += step

    def exports(self):
        """{name or ordinal: rva or 'DLL.Name' forwarder}."""
        r, n = self.dirs[0]
        out = {}
        if not r:
            return out
        obase, nfun, nname = self.u32(r + 16), self.u32(r + 20), self.u32(r + 24)
        funs, names, ords = self.u32(r + 28), self.u32(r + 32), self.u32(r + 36)
        def val(i):
            v = self.u32(funs + 4 * i)
            return self.cstr(v) if r <= v < r + n else v
        for i in range(nfun):
            if self.u32(funs + 4 * i):
                out[obase + i] = val(i)
        for i in range(nname):
            out[self.cstr(self.u32(names + 4 * i))] = val(self.u16(ords + 2 * i))
        return out
