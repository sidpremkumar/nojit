// Short native versions of a few Windows functions that games call millions of times a second. Each sits in front of the
// translated entry of the function (quick.py) and handles the common case in the translated code's own registers; anything
// else falls through to NAME_end, where quick.py puts the instruction it replaced and a jump back, so the real function runs.
// Registers as the translator keeps them: rcx x0, rdx x1, r8 x2, r9 x3, r10 x4, r11 x5, rax x8, rsp x23, state x28;
// x6 and x9-x12 are free between blocks. The thread block (gs base) is at [x28, #0x3e0].
// Semantics follow wine/dlls/kernelbase/thread.c, wine/dlls/ntdll/sync.c and memmove/memset.
.text
.macro back                      // what a translated `ret` does: pop the address, look it up, go
    ldr x6, [x23], #8
    ldp x12, x11, [x28, #0xa0]
    and x11, x11, x6, lsl #5
    add x12, x12, x11
    ldp x11, x10, [x12]
    sub x10, x10, x6
    cbnz x10, 1f
    cbnz x11, 3f
1:  ldp x11, x10, [x12, #0x10]
    sub x10, x10, x6
    cbnz x10, 2f
    cbnz x11, 3f
2:  ldr x11, [x28, #0xab8]
    str x6, [x28, #0x18]
3:  ret x11
.endm

.globl _tls, _tls_end            // TlsGetValue(index): slots 0-63 only
_tls:
    cmp w0, #64
    b.hs _tls_end
    ldr x9, [x28, #0x3e0]
    str wzr, [x9, #0x68]         // SetLastError(0)
    add x9, x9, #0x1000
    add x9, x9, #0x480
    ldr x8, [x9, w0, uxtw #3]
    back
_tls_end:

.globl _enter, _enter_end        // RtlEnterCriticalSection(crit): free, or already ours
_enter:
    ldr x9, [x28, #0x3e0]
    ldr w9, [x9, #0x48]          // this thread's id
    add x11, x0, #8
    mov w12, #-1
    casal w12, wzr, [x11]        // LockCount -1 -> 0
    cmn w12, #1
    b.ne 4f
    str x9, [x0, #0x10]
    mov w10, #1
    str w10, [x0, #0xc]
    mov x8, #0
    back
4:  ldr x10, [x0, #0x10]
    cmp x10, x9
    b.ne _enter_end
    mov w10, #1
    ldaddal w10, w10, [x11]
    ldr w10, [x0, #0xc]
    add w10, w10, #1
    str w10, [x0, #0xc]
    mov x8, #0
    back
_enter_end:

.globl _leave, _leave_end        // RtlLeaveCriticalSection(crit): nobody waiting, or one level of several
_leave:
    add x11, x0, #8
    ldr w10, [x0, #0xc]
    subs w10, w10, #1
    b.ne 5f
    ldr w12, [x11]
    cbnz w12, _leave_end         // somebody waits: the real one wakes them
    ldr x9, [x0, #0x10]
    str wzr, [x0, #0xc]
    str xzr, [x0, #0x10]
    mov w10, #-1
    casal w12, w10, [x11]        // LockCount 0 -> -1
    cbnz w12, 6f
    mov x8, #0
    back
6:  mov w10, #1                  // a waiter came in between: put it back as it was
    str w10, [x0, #0xc]
    str x9, [x0, #0x10]
    b _leave_end
5:  b.lt _leave_end
    str w10, [x0, #0xc]
    mov w10, #-1
    ldaddal w10, w10, [x11]
    mov x8, #0
    back
_leave_end:

.globl _copy, _copy_end          // memcpy/memmove(dst, src, n), forward copies
_copy:
    cmp x2, #16
    b.hi 7f
    mov x8, x0
    cmp x2, #8
    b.lo 8f
    ldr x9, [x1]
    add x10, x1, x2
    ldur x10, [x10, #-8]
    add x11, x0, x2
    str x9, [x0]
    stur x10, [x11, #-8]
    back
8:  tbz x2, #2, 9f
    ldr w9, [x1]
    add x10, x1, x2
    ldur w10, [x10, #-4]
    add x11, x0, x2
    str w9, [x0]
    stur w10, [x11, #-4]
    back
9:  cbz x2, 10f
    ldrb w9, [x1]
    lsr x10, x2, #1
    ldrb w11, [x1, x10]
    add x12, x1, x2
    ldurb w12, [x12, #-1]
    strb w9, [x0]
    strb w11, [x0, x10]
    add x9, x0, x2
    sturb w12, [x9, #-1]
10: back
7:  sub x9, x0, x1
    cmp x9, x2
    b.lo _copy_end               // dst inside the source: backwards copy, the real one does it
    mov x8, x0
    add x10, x1, x2
    ldp x4, x5, [x10, #-16]      // the last 16 bytes, read before anything is written
    add x11, x0, x2
    mov x10, x0
    cmp x2, #64
    b.lo 19f
17: ldp x9, x12, [x1]
    ldp x3, x6, [x1, #16]
    stp x9, x12, [x10]
    stp x3, x6, [x10, #16]
    ldp x9, x12, [x1, #32]
    ldp x3, x6, [x1, #48]
    stp x9, x12, [x10, #32]
    stp x3, x6, [x10, #48]
    add x1, x1, #64
    add x10, x10, #64
    sub x2, x2, #64
    cmp x2, #64
    b.hs 17b
19: cmp x2, #16
    b.ls 18f
11: ldp x9, x12, [x1], #16
    stp x9, x12, [x10], #16
    sub x2, x2, #16
    cmp x2, #16
    b.hi 11b
18: stp x4, x5, [x11, #-16]
    back
_copy_end:

.globl _fill, _fill_end          // memset(dst, byte, n)
_fill:
    mov x8, x0
    and x9, x1, #0xff
    mov x10, #0x0101010101010101
    mul x9, x9, x10
    cmp x2, #16
    b.hi 12f
    cmp x2, #8
    b.lo 13f
    add x10, x0, x2
    str x9, [x0]
    stur x9, [x10, #-8]
    back
13: tbz x2, #2, 14f
    add x10, x0, x2
    str w9, [x0]
    stur w9, [x10, #-4]
    back
14: cbz x2, 15f
    lsr x10, x2, #1
    strb w9, [x0]
    strb w9, [x0, x10]
    add x10, x0, x2
    sturb w9, [x10, #-1]
15: back
12: add x11, x0, x2
    mov x10, x0
    cmp x2, #64
    b.lo 21f
20: stp x9, x9, [x10]
    stp x9, x9, [x10, #16]
    stp x9, x9, [x10, #32]
    stp x9, x9, [x10, #48]
    add x10, x10, #64
    sub x2, x2, #64
    cmp x2, #64
    b.hs 20b
21: cmp x2, #16
    b.ls 22f
16: stp x9, x9, [x10], #16
    sub x2, x2, #16
    cmp x2, #16
    b.hi 16b
22: stp x9, x9, [x11, #-16]
    back
_fill_end:

// Reader-writer locks (wine/dlls/ntdll/sync.c): one 32-bit word, low half = exclusive waiters * 2 + (held exclusive),
// high half = owners. Only the cases with nobody to wake and nobody to wait for; a failed swap goes to the real one.
.globl _srws, _srws_end          // RtlAcquireSRWLockShared(lock): no exclusive holder or waiter
_srws:
    ldr w9, [x0]
    tst w9, #0xffff
    b.ne _srws_end
    add w10, w9, #0x10, lsl #12
    mov w11, w9
    casal w11, w10, [x0]
    cmp w11, w9
    b.ne _srws_end
    back
_srws_end:

.globl _srwr, _srwr_end          // RtlReleaseSRWLockShared(lock): held shared, no exclusive waiter
_srwr:
    ldr w9, [x0]
    tst w9, #0xffff
    b.ne _srwr_end
    lsr w10, w9, #16
    cbz w10, _srwr_end
    sub w10, w9, #0x10, lsl #12
    mov w11, w9
    casal w11, w10, [x0]
    cmp w11, w9
    b.ne _srwr_end
    back
_srwr_end:

.globl _srwx, _srwx_end          // RtlAcquireSRWLockExclusive(lock): completely free
_srwx:
    ldr w9, [x0]
    cbnz w9, _srwx_end
    mov w10, #0x10001
    mov w11, #0
    casal w11, w10, [x0]
    cbnz w11, _srwx_end
    back
_srwx_end:

// SwitchToThread(): a thread that yields in a loop asks the system every time, which costs far more than the wait it wants.
// Seven calls of eight wait a moment here; the eighth goes to the real one, which also keeps its rule that puts a thread
// to sleep after a long run of yields. The count is in a spare field of the thread block (UserReserved[0]).
.globl _swt, _swt_end
_swt:
    ldr x9, [x28, #0x3e0]
    ldr w10, [x9, #0xe8]
    add w10, w10, #1
    str w10, [x9, #0xe8]
    tst w10, #7
    b.eq _swt_end
    mov w10, #24
23: isb
    subs w10, w10, #1
    b.ne 23b
    mov x8, #1
    back
_swt_end:

// For an on/off test inside one run (QUICK_AB=1): quick.py puts this and a branch in front of every routine above. The
// spare field at 0x2d0 of the process block is set by the runtime (MADEIRA_QUICK_AB=1, MADEIRA_AB=threads) while "off".
.globl _gate, _gate_end
_gate:
    ldr x9, [x28, #0x3e0]
    ldr x9, [x9, #0x60]
    ldr w9, [x9, #0x2d0]
_gate_end:
