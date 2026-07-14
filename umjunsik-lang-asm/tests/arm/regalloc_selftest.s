.include "constants.inc"
.include "um_ir.inc"

.section __TEXT,__text,regular,pure_instructions
.p2align 2
.globl _start
.extern _um_allocate_global_registers
.extern _um_lookup_promoted_variable
.extern _um_regalloc_count

// Verify block-volume weighting, stable ties, Top-7, and cold fallback.
_start:
    LOAD_ADDR x0, Lselftest_ir
    mov     x1, #10
    mov     x2, #8
    LOAD_ADDR x3, Lselftest_profile
    mov     x4, #64
    bl      _um_allocate_global_registers
    cbnz    x0, Lselftest_fail
    LOAD_ADDR x9, _um_regalloc_count
    ldr     x10, [x9]
    cmp     x10, #7
    b.ne    Lselftest_fail
    mov     x0, #8
    bl      _um_lookup_promoted_variable
    cmp     x0, #20
    b.ne    Lselftest_fail
    mov     x0, #6
    bl      _um_lookup_promoted_variable
    cmp     x0, #26
    b.ne    Lselftest_fail
    mov     x0, #7
    bl      _um_lookup_promoted_variable
    cbnz    x0, Lselftest_fail
    mov     x0, #0
    b       Lselftest_exit
Lselftest_fail:
    mov     x0, #1
Lselftest_exit:
    mov     x16, #SYS_EXIT
    svc     #0x80
    brk     #0

.section __DATA,__data
.p2align 3
Lselftest_ir:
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
    .long UMIR_LOAD, 1
    .quad 6, 0, 0
    .long UMIR_LOAD, 1
    .quad 7, 0, 0
    .long UMIR_DROP, 1
    .quad 0, 1, 0
    .long UMIR_LOAD, 2
    .quad 8, 0, 0
    .long UMIR_DROP, 2
    .quad 0, 2, 0

Lselftest_profile:
    .zero 24
    .long 2, 0
    .quad 0, 1
    .quad 0, 100
