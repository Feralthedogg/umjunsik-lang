.include "target.inc"
.include "um_ir.inc"

.text
.p2align 4
.globl _start
.extern um_allocate_global_registers
.extern um_lookup_promoted_variable
.extern um_regalloc_count
.extern um_exit

# Verify block-volume weighting, stable ties, Top-5, and cold fallback.
_start:
.ifdef UM_WINDOWS_TARGET
    andq    $-16, %rsp
.endif
    leaq    selftest_ir(%rip), %rdi
    movq    $8, %rsi
    movq    $6, %rdx
    leaq    selftest_profile(%rip), %rcx
    movq    $64, %r8
    call    um_allocate_global_registers
    testl   %eax, %eax
    jnz     .Lselftest_fail
    cmpq    $5, um_regalloc_count(%rip)
    jne     .Lselftest_fail
    movq    $6, %rdi
    call    um_lookup_promoted_variable
    cmpq    $12, %rax
    jne     .Lselftest_fail
    movq    $4, %rdi
    call    um_lookup_promoted_variable
    cmpq    $5, %rax
    jne     .Lselftest_fail
    movq    $5, %rdi
    call    um_lookup_promoted_variable
    testq   %rax, %rax
    jnz     .Lselftest_fail
    xorl    %edi, %edi
    call    um_exit
.Lselftest_fail:
    movl    $1, %edi
    call    um_exit

.data
.p2align 3
selftest_ir:
    .long UMIR_LOAD, 1
    .quad 1, 0, 0
    .long UMIR_LOAD, 1
    .quad 2, 0, 0
    .long UMIR_LOAD, 1
    .quad 3, 0, 0
    .long UMIR_LOAD, 1
    .quad 4, 0, 0
    .long UMIR_LOAD, 1
    .quad 5, 0, 0
    .long UMIR_DROP, 1
    .quad 0, 1, 0
    .long UMIR_LOAD, 2
    .quad 6, 0, 0
    .long UMIR_DROP, 2
    .quad 0, 2, 0

selftest_profile:
    .zero 24
    .long 2, 0
    .quad 0, 1
    .quad 0, 100

.ifndef UM_COFF_TARGET
.section .note.GNU-stack,"",@progbits
.endif
