#!/usr/bin/env python3
"""Mark a static library built for the phone as built for the iOS Simulator (same machine code).

usage: retag.py in.a out.a [platform]
platform 7 (default): from iOS to the Simulator; 2: from macOS (a Homebrew library) to iOS."""
import struct, sys

to = int(sys.argv[3]) if len(sys.argv) > 3 else 7
data = bytearray(open(sys.argv[1], 'rb').read())
assert data[:8] == b'!<arch>\n', 'not a static library'
at, changed, other = 8, 0, set()
while at + 60 <= len(data):
    name, size = bytes(data[at:at + 16]), int(data[at + 48:at + 58])
    body = at + 60 + (int(name[3:]) if name.startswith(b'#1/') else 0)
    if data[body:body + 4] == b'\xcf\xfa\xed\xfe':
        cmd_at = body + 32
        for _ in range(struct.unpack_from('<I', data, body + 16)[0]):
            cmd, length = struct.unpack_from('<II', data, cmd_at)
            if cmd == 0x32 and struct.unpack_from('<I', data, cmd_at + 8)[0] in ((2,) if to == 7 else (1,)):   # LC_BUILD_VERSION
                struct.pack_into('<I', data, cmd_at + 8, to)
                changed += 1
            elif cmd in (0x24, 0x25, 0x2f, 0x30):
                other.add(cmd)                                                       # old-style version mark
            cmd_at += length
    at += 60 + size + (size & 1)
open(sys.argv[2], 'wb').write(data)
if other: print(sys.argv[1], 'has old-style version marks', other, file=sys.stderr)
