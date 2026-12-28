// The only hand-written glue: enter translated code, find the next block, leave again. No code is created at run time.
#include "layout.h"
.section __TEXT,__text,regular,pure_instructions
.globl _aot_enter, _aot_looptop, _aot_linker, _aot_abort, _aot_nohelper
.p2align 4
// void aot_enter(void* frame)
_aot_enter:
  stp x29, x30, [sp, #-176]!
  stp x19, x20, [sp, #16]
  stp x21, x22, [sp, #32]
  stp x23, x24, [sp, #48]
  stp x25, x26, [sp, #64]
  stp x27, x28, [sp, #80]
  stp d8, d9, [sp, #96]
  stp d10, d11, [sp, #112]
  stp d12, d13, [sp, #128]
  stp d14, d15, [sp, #144]
  mrs x1, fpcr
  str x1, [sp, #160]
  mov x28, x0
  mov x1, sp
  str x1, [x28, #OFF_HOSTSP]
  ldr x25, [x28, #OFF_CALLRET]
  ldr w4, [x28, #OFF_NZCV]
  msr nzcv, x4
  mrs x4, fpcr
  orr x4, x4, #6              // SSE rules for scalar results and NaNs
  ldr w7, [x28, #OFF_MXCSR]
  bfxil x4, x7, #6, #1
  msr fpcr, x4
  add x4, x28, #OFF_XMM
  ld1 {v16.2d, v17.2d, v18.2d, v19.2d}, [x4], #64
  ld1 {v20.2d, v21.2d, v22.2d, v23.2d}, [x4], #64
  ld1 {v24.2d, v25.2d, v26.2d, v27.2d}, [x4], #64
  ld1 {v28.2d, v29.2d, v30.2d, v31.2d}, [x4], #64
  ldp x4, x7, [x28, #OFF_GREGS]
  ldp x5, x6, [x28, #OFF_GREGS+16]
  ldp x8, x9, [x28, #OFF_GREGS+32]
  ldp x10, x11, [x28, #OFF_GREGS+48]
  ldp x12, x13, [x28, #OFF_GREGS+64]
  ldp x14, x15, [x28, #OFF_GREGS+80]
  ldp x16, x17, [x28, #OFF_GREGS+96]
  ldp x19, x29, [x28, #OFF_GREGS+112]
  ldp w26, w27, [x28, #OFF_PF]
  b _aot_looptop

// A direct jump whose target was not translated. x0 = { unused, target }
.p2align 4
_aot_linker:
  ldr x0, [x0, #8]
  str x0, [x28, #OFF_RIP]
// Find the translated block for State.rip. Flags must survive.
.p2align 4
_aot_looptop:
  ldr x2, [x28, #OFF_RIP]
  movz x0, #(GUEST_BASE >> 32), lsl #32
  movk x0, #((GUEST_BASE >> 16) & 0xffff), lsl #16
  sub x0, x2, x0
  lsr x1, x0, #28
  cbnz x1, Lleave
  mov w1, #0x79B1
  movk w1, #0x9E37, lsl #16
  mul w1, w0, w1
  lsr w1, w1, #HASH_SHIFT
  adrp x3, _aot_lookup@PAGE
  add x3, x3, _aot_lookup@PAGEOFF
1:
  ldr x30, [x3, w1, uxtw #3]
  cbz x30, Lleave
  sub w20, w30, w0
  cbz w20, 2f
  add w1, w1, #1
  and w1, w1, #HASH_MASK
  b 1b
2:
  lsr x30, x30, #32
  adrp x3, _aot_code@PAGE
  add x3, x3, _aot_code@PAGEOFF
  add x3, x3, x30
  ldp x0, x1, [x28, #OFF_L1PTR]     // remember it for the inline lookup in translated code
  and x1, x1, x2, lsl #4
  add x0, x0, x1
  stp x3, x2, [x0]
  br x3

// Leaving: write the registers back and return to C.
.p2align 4
_aot_nohelper:                       // every helper this runner lacks leads here (an iPhone kills an app that jumps to zero)
  brk #7
_aot_abort:                          // also entered from the signal handler, with every register as it was
Lleave:
  mrs x0, nzcv
  str w0, [x28, #OFF_NZCV]
  str x25, [x28, #OFF_CALLRET]
  stp x4, x7, [x28, #OFF_GREGS]
  stp x5, x6, [x28, #OFF_GREGS+16]
  stp x8, x9, [x28, #OFF_GREGS+32]
  stp x10, x11, [x28, #OFF_GREGS+48]
  stp x12, x13, [x28, #OFF_GREGS+64]
  stp x14, x15, [x28, #OFF_GREGS+80]
  stp x16, x17, [x28, #OFF_GREGS+96]
  stp x19, x29, [x28, #OFF_GREGS+112]
  stp w26, w27, [x28, #OFF_PF]
  add x0, x28, #OFF_XMM
  st1 {v16.2d, v17.2d, v18.2d, v19.2d}, [x0], #64
  st1 {v20.2d, v21.2d, v22.2d, v23.2d}, [x0], #64
  st1 {v24.2d, v25.2d, v26.2d, v27.2d}, [x0], #64
  st1 {v28.2d, v29.2d, v30.2d, v31.2d}, [x0], #64
  ldr x0, [x28, #OFF_HOSTSP]
  mov sp, x0
  ldr x1, [sp, #160]
  msr fpcr, x1
  ldp d14, d15, [sp, #144]
  ldp d12, d13, [sp, #128]
  ldp d10, d11, [sp, #112]
  ldp d8, d9, [sp, #96]
  ldp x27, x28, [sp, #80]
  ldp x25, x26, [sp, #64]
  ldp x23, x24, [sp, #48]
  ldp x21, x22, [sp, #32]
  ldp x19, x20, [sp, #16]
  ldp x29, x30, [sp], #176
  ret

// Palworld's code, translated ahead of time.
.section __GAME,__text,regular,pure_instructions
.globl _aot_code, _aot_code_end
.p2align 14
_aot_code:
  .incbin "code.bin"
_aot_code_end:

.section __DATA_CONST,__const
.globl _aot_lookup, _aot_frame, _aot_tables
.p2align 14
_aot_lookup: .incbin "lookup.bin"
.p2align 4
_aot_frame:  .incbin "frame.bin"
.p2align 4
_aot_tables: .incbin "tables.bin"
