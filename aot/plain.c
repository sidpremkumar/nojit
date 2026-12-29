// Swaps the "ordered" loads and stores the translator emits (ldapur/stlur) for plain ones (ldur/stur), in one recorded block.
// Why: on Apple chips a plain store followed by a load of the same place costs nothing (the chip forwards the value);
// the ordered kind breaks that and costs about 5 cycles each time. x64 code spills to the stack constantly.
// Risk: x64 promises an order between threads that plain ARM loads and stores do not. Lock-prefixed x64 instructions keep
// their real atomic translations; only plain mov loses the order. PLAIN=0 builds without this.
// Only words reached by following the code from its entries are touched: blocks hold data too (exit stubs, the tail).
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

// code: the block, n words. entries: byte offsets where it can be entered. mode: 1 loads, 2 stores, 3 both.
// seen: n bytes of scratch. Returns how many instructions were changed.
long plain_block(uint32_t* code, long n, const uint64_t* entries, long ne, int mode, uint8_t* seen, long* stack) {
  long changed = 0, sp = 0;
  memset(seen, 0, n);
  long tail = n;
  if (n > 0 && (code[0] >> 16) == 0 && (code[0] & 3) == 0 && code[0] / 4 <= (uint64_t)n) tail = code[0] / 4;   // first word: where the tail data starts
  #define PUSH(i) do { long _i = (i); if (_i > 0 && _i < tail && !seen[_i]) { seen[_i] = 1; stack[sp++] = _i; } } while (0)
  PUSH(1);
  for (long k = 0; k < ne; k++) if (!(entries[k] & 3)) PUSH((long)(entries[k] / 4));
  while (sp) {
    long i = stack[--sp];
    for (;;) {
      uint32_t w = code[i];
      if ((w & 0x3fe00c00) == 0x19400000 && (w & 0x00200000) == 0) { if (mode & 1) { code[i] = (w & ~0x3fe00c00u) | 0x38400000; changed++; } }
      else if ((w & 0x3fe00c00) == 0x19000000) { if (mode & 2) { code[i] = (w & ~0x3fe00c00u) | 0x38000000; changed++; } }
      else if ((w & 0x3ffffc00) == 0x38bfc000) { if (mode & 1) { code[i] = (w & 0xc00003ffu) | 0x38400000; changed++; } }   // ldapr -> ldur #0
      else if ((w & 0x3ffffc00) == 0x089ffc00) { if (mode & 2) { code[i] = (w & 0xc00003ffu) | 0x38000000; changed++; } }   // stlr -> stur #0
      long next = i + 1;
      if ((w & 0x7c000000) == 0x14000000) {                         // b, bl
        long t = i + ((int32_t)(w << 6) >> 6);
        PUSH(t);
        if (!(w >> 31)) break;                                      // b: nothing falls through
      } else if ((w & 0xff000010) == 0x54000000 || (w & 0x7e000000) == 0x34000000) {   // b.cond, cbz/cbnz
        PUSH(i + ((int32_t)(w << 8) >> 13));
      } else if ((w & 0x7e000000) == 0x36000000) {                  // tbz/tbnz
        PUSH(i + ((int32_t)(w << 13) >> 18));
      } else if ((w & 0xfffffc1f) == 0xd61f0000 || (w & 0xfffffc1f) == 0xd65f0000) {   // br, ret
        break;
      } else if ((w & 0xfffffc1f) == 0xd63f0000) {                  // blr: an exit stub is "ldr xN, literal; blr xN; data"
        uint32_t p = i > 0 ? code[i - 1] : 0;
        if ((p & 0xff000000) == 0x58000000 && (p & 31) == ((w >> 5) & 31)) break;
      } else if ((w >> 16) == 0 || (w & 0xffe0001f) == 0xd4200000) { // udf, brk
        break;
      }
      if (next >= tail || seen[next]) break;
      seen[next] = 1; i = next;
    }
  }
  return changed;
}
