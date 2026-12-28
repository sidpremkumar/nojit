#!/usr/bin/env python3
"""Set how fast the x86 time-stamp counter runs in translated code that is already recorded.

usage: tsc.py SHIFT file.rec... [--from LOW --to HIGH]

The phone's counter ticks at 24 MHz; a PC's at a few GHz. FEX can shift what RDTSC returns left by SHIFT bits
(FEX_MADEIRA_TSCSCALE), and that shift is part of the translated code. This rewrites the two instructions after
every counter read, so all pieces of one program agree whichever translator run made them, and so a shift can
be tried without translating again. Only blocks with a start address in [LOW, HIGH) are touched."""
import struct, sys

def main():
    args = sys.argv[1:]
    low, high = 0, 1 << 64
    if '--from' in args:
        i = args.index('--from'); low = int(args[i + 1], 16); del args[i:i + 2]
    if '--to' in args:
        i = args.index('--to'); high = int(args[i + 1], 16); del args[i:i + 2]
    shift = int(args[0])
    assert 0 <= shift < 32
    for name in args[1:]:
        data = bytearray(open(name, 'rb').read())
        pos = done = same = odd = 0
        while pos < len(data):
            rip, size, count = struct.unpack_from('<QQQ', data, pos)
            code = pos + 24 + 16 * count
            if low <= rip < high:
                for at in range(code, code + size - 8, 4):
                    w, lo, hi = struct.unpack_from('<III', data, at)
                    if w & 0xffffffe0 != 0xd53be040:      # mrs xN, CNTVCT_EL0
                        continue
                    n = w & 31
                    # low half: mov wD, wN  or  lsl wD, wN, #s      high half: lsr xH, xN, #(32 - s)
                    is_mov = lo & 0xffe0ffe0 == 0x2a0003e0 and (lo >> 16) & 31 == n
                    is_lsl = lo & 0xffc00000 == 0x53000000 and (lo >> 5) & 31 == n and ((lo >> 10) & 63) + 1 == (lo >> 16) & 63
                    is_lsr = hi & 0xffc0fc00 == 0xd340fc00 and (hi >> 5) & 31 == n
                    if not ((is_mov or is_lsl) and is_lsr):
                        odd += 1
                        continue
                    d, h = lo & 31, hi & 31
                    new_lo = 0x2a0003e0 | n << 16 | d if not shift else 0x53000000 | (32 - shift) << 16 | (31 - shift) << 10 | n << 5 | d
                    new_hi = 0xd340fc00 | (32 - shift) << 16 | n << 5 | h
                    if (new_lo, new_hi) == (lo, hi):
                        same += 1
                    else:
                        struct.pack_into('<II', data, at + 4, new_lo, new_hi)
                        done += 1
            pos = code + size
        if done:
            open(name, 'wb').write(data)
        print('%s: %d counter reads changed to shift %d, %d already so, %d of another shape left alone' % (name, done, shift, same, odd))

main()
