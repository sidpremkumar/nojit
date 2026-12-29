// Swaps the "ordered" loads and stores the translator emits (ldapur/stlur) for plain ones (ldur/stur), in one recorded block.
// Why: on Apple chips a plain store followed by a load of the same place costs nothing (the chip forwards the value);
// the ordered kind breaks that and costs about 5 cycles each time. x64 code spills to the stack constantly.
// Risk: x64 promises an order between threads that plain ARM loads and stores do not. Lock-prefixed x64 instructions keep
// their real atomic translations; only plain mov loses the order. PLAIN=0 builds without this.
// Only words reached by following the code from its entries are touched: blocks hold data too (exit stubs, the tail).
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

// Short addresses. The translator works an address out into a spare register and then loads or stores through it:
//   add x6, x20, #0x118 ; ldur x26, [x6]          or          mov w6, #0x10d0 ; add x6, x29, x6 ; ldur x27, [x6]
// The load can name the address itself (ldr x26, [x20, #0x118]) and then no longer waits for the add. The add stays, so the
// spare register holds what it held; only the load or store changes. Never when something jumps to the load, or between.
static int unscaled0(uint32_t w, unsigned t) {      // ldur/stur family through [xT] with no offset; not a prefetch
  if ((w & 0x3b200c00) != 0x38000000 || ((w >> 5) & 31) != t || ((w >> 12) & 0x1ff)) return 0;
  if ((w >> 30) == 3 && !(w & (1u << 26)) && ((w >> 22) & 3) == 2) return 0;
  return 1;
}
static uint32_t with_offset(uint32_t w, unsigned base, uint64_t imm) {      // 0: cannot be written that way
  unsigned v = (w >> 26) & 1, opc = (w >> 22) & 3, size = w >> 30, scale = (v && (opc & 2)) ? 4 : size;
  if (v && (opc & 2) && size) return 0;
  if (!(imm & ((1ull << scale) - 1)) && (imm >> scale) <= 4095) return (w & 0xc4c0001fu) | 0x39000000u | (uint32_t)(imm >> scale) << 10 | base << 5;
  if (imm < 256) return (w & ~0x001ff3e0u) | (uint32_t)imm << 12 | base << 5;
  return 0;
}
static long fold(uint32_t* code, long tail, const uint8_t* seen) {
  long n = 0;
  for (long i = 1; i + 1 < tail; i++) {
    if (!(seen[i] & 1) || seen[i + 1] != 1) continue;
    uint32_t a = code[i], b = code[i + 1];
    unsigned t = a & 31;
    if (t == 31) continue;
    if ((a & 0xffc00000) == 0x91000000) {                          // add xT, xN, #imm
      unsigned base = (a >> 5) & 31;
      if (base == t || base == 31 || !unscaled0(b, t)) continue;
      uint32_t w = with_offset(b, base, (a >> 10) & 0xfff);
      if (w) { code[i + 1] = w; n++; }
    } else if ((a & 0xffe00000) == 0x52800000 && i + 2 < tail && seen[i + 2] == 1) {   // mov wT, #imm ; add xT, xB, xT
      unsigned base;
      if ((b & 0xffe0fc1f) == (0x8b000000u | t << 16 | t)) base = (b >> 5) & 31;
      else if ((b & 0xffe0ffff) == (0x8b000000u | t << 5 | t) ) base = (b >> 16) & 31;
      else continue;
      if (base == t || base == 31 || !unscaled0(code[i + 2], t)) continue;
      uint32_t w = with_offset(code[i + 2], base, (a >> 5) & 0xffff);
      if (w) { code[i + 2] = w; n++; }
    }
  }
  return n;
}

// code: the block, n words. entries: byte offsets where it can be entered. mode: 1 loads, 2 stores, 4 short addresses (see fold).
// seen: n bytes of scratch. Returns how many instructions were changed.
long plain_block(uint32_t* code, long n, const uint64_t* entries, long ne, int mode, uint8_t* seen, long* stack) {
  long changed = 0, sp = 0;
  memset(seen, 0, n);
  long tail = n;
  if (n > 0 && (code[0] >> 16) == 0 && (code[0] & 3) == 0 && code[0] / 4 <= (uint64_t)n) tail = code[0] / 4;   // first word: where the tail data starts
  // seen: 1 reached, 2 something jumps here
  #define PUSH(i) do { long _i = (i); if (_i > 0 && _i < tail) { if (!(seen[_i] & 1)) stack[sp++] = _i; seen[_i] |= 3; } } while (0)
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
      if (next >= tail || (seen[next] & 1)) break;
      seen[next] |= 1; i = next;
    }
  }
  if (mode & 4) changed += fold(code, tail, seen);
  return changed;
}
