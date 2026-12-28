// Reference side: load the same registers and run Palworld's original instructions.
.text
.globl _x64_enter, _x64_abort
// void x64_enter(regs*)   regs: 0 gregs[16], 128 xmm[16], 384 rip, 392 host rsp
_x64_enter:
  pushq %rbp; pushq %rbx; pushq %r12; pushq %r13; pushq %r14; pushq %r15
  subq $8, %rsp
  movq %rsp, 392(%rdi)
  movq %rdi, _x64_cur(%rip)
  movq %rdi, %rbx
  movq _x64_guestgs(%rip), %rdi
  callq _x64_setgs
  movq %rbx, %rdi
  .irp n,0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15
  movups 128+16*\n(%rdi), %xmm\n
  .endr
  ldmxcsr _x64_mxcsr(%rip)
  movq 0(%rdi), %rax; movq 8(%rdi), %rcx; movq 16(%rdi), %rdx; movq 24(%rdi), %rbx
  movq 32(%rdi), %rsp; movq 40(%rdi), %rbp; movq 48(%rdi), %rsi
  movq 64(%rdi), %r8; movq 72(%rdi), %r9; movq 80(%rdi), %r10; movq 88(%rdi), %r11
  movq 96(%rdi), %r12; movq 104(%rdi), %r13; movq 112(%rdi), %r14; movq 120(%rdi), %r15
  pushq 384(%rdi)
  movq 56(%rdi), %rdi
  cld
  retq
.globl _x64_exit
_x64_exit:                        // the test's return address leads here
  movq %rax, _x64_tmp(%rip)
  movq _x64_cur(%rip), %rax
  movq %rcx, 8(%rax); movq %rdx, 16(%rax); movq %rbx, 24(%rax); movq %rsp, 32(%rax); movq %rbp, 40(%rax)
  movq %rsi, 48(%rax); movq %rdi, 56(%rax); movq %r8, 64(%rax); movq %r9, 72(%rax); movq %r10, 80(%rax); movq %r11, 88(%rax)
  movq %r12, 96(%rax); movq %r13, 104(%rax); movq %r14, 112(%rax); movq %r15, 120(%rax)
  .irp n,0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15
  movups %xmm\n, 128+16*\n(%rax)
  .endr
  movq _x64_tmp(%rip), %rcx
  movq %rcx, 0(%rax)
_x64_abort:
  movq _x64_cur(%rip), %rax
  movq 392(%rax), %rsp
  movq _x64_hostgs(%rip), %rdi
  subq $8, %rsp
  callq _x64_setgs
  addq $8, %rsp
  cld
  ldmxcsr _x64_mxcsr(%rip)
  addq $8, %rsp
  popq %r15; popq %r14; popq %r13; popq %r12; popq %rbx; popq %rbp
  retq
.globl _x64_setgs
_x64_setgs:
  movq %rdi, _x64_nowgs(%rip)
  movl $0x3000003, %eax
  syscall
  retq
.data
.p2align 4
.globl _x64_cur
_x64_cur: .quad 0
_x64_tmp: .quad 0
.globl _x64_nowgs
_x64_nowgs: .quad 0
_x64_mxcsr: .long 0x1f80
