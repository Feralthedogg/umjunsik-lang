.include "constants.inc"
.include "um_ir.inc"

.equ UM_REGALLOC_LIMIT, 7

.section __TEXT,__text,regular,pure_instructions
.p2align 2
.globl _um_allocate_global_registers
.globl _um_lookup_promoted_variable
.extern _um_alloc
.extern _um_memset

// Return one validated UMPGO record count.
// x0=data, x1=size, x2=one-based marker.
Lregalloc_profile_count:
    mov     x9, x0
    mov     x0, #0
    cbz     x9, 1f
    cmp     x1, #32
    b.lo    1f
    cbz     x2, 1f
    ldr     w10, [x9, #24]
    cmp     x2, x10
    b.hi    1f
    sub     x11, x2, #1
    lsl     x11, x11, #4
    add     x11, x11, #40
    add     x10, x11, #8
    cmp     x10, x1
    b.hi    1f
    ldr     x0, [x9, x11]
1:
    ret

// Select the hottest global variables for permanent x20-x26 promotion.
// x0=IR, x1=count, x2=max variable, x3=UMPGO data, x4=UMPGO size.
// Collected profile counts are added to a one-count static prior per block.
_um_allocate_global_registers:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    stp     x25, x26, [sp, #-16]!
    stp     x27, x28, [sp, #-16]!
    sub     sp, sp, #32
    mov     x19, x0
    mov     x20, x1
    mov     x21, x2
    mov     x22, x3
    mov     x23, x4

    LOAD_ADDR x9, _um_regalloc_count
    str     xzr, [x9]
    LOAD_ADDR x9, _um_regalloc_ids
    stp     xzr, xzr, [x9]
    stp     xzr, xzr, [x9, #16]
    stp     xzr, xzr, [x9, #32]
    str     xzr, [x9, #48]

    adds    x25, x21, #1
    b.cs    Lregalloc_fail
    lsr     x9, x25, #61
    cbnz    x9, Lregalloc_fail
    lsl     x26, x25, #3
    mov     x0, x26
    bl      _um_alloc
    cbz     x0, Lregalloc_fail
    mov     x24, x0
    mov     x1, #0
    mov     x2, x26
    bl      _um_memset

    // An all-zero sidecar is a static template. Collected edge volume is added
    // to a one-count prior so an unrepresentative run cannot erase structure.
    str     xzr, [sp]
    cbz     x22, Lregalloc_blocks_begin
    cmp     x23, #32
    b.lo    Lregalloc_blocks_begin
    ldr     w26, [x22, #24]
    mov     x25, #0
Lregalloc_profile_scan:
    cmp     x25, x26
    b.hs    Lregalloc_blocks_begin
    lsl     x9, x25, #4
    add     x9, x9, #40
    add     x10, x9, #8
    cmp     x10, x23
    b.hi    Lregalloc_blocks_begin
    ldr     x10, [x22, x9]
    cbnz    x10, Lregalloc_profile_active
    add     x25, x25, #1
    b       Lregalloc_profile_scan
Lregalloc_profile_active:
    mov     x9, #1
    str     x9, [sp]

    // Layout stores outgoing edge markers on the final IR of each block.
Lregalloc_blocks_begin:
    mov     x25, #0
Lregalloc_block_loop:
    cmp     x25, x20
    b.hs    Lregalloc_select
    mov     x26, x25
Lregalloc_find_block_end:
    cmp     x26, x20
    b.hs    Lregalloc_unmarked_tail
    add     x9, x19, x26, lsl #5
    ldr     x10, [x9, #UMIR_PGO_EDGE0_OFFSET]
    ldr     x11, [x9, #UMIR_PGO_EDGE1_OFFSET]
    orr     x12, x10, x11
    cbnz    x12, Lregalloc_marked_end
    add     x26, x26, #1
    b       Lregalloc_find_block_end

Lregalloc_unmarked_tail:
    str     x26, [sp, #8]
    mov     x9, #1
    str     x9, [sp, #16]
    b       Lregalloc_scan_block

Lregalloc_marked_end:
    add     x26, x26, #1
    str     x26, [sp, #8]
    mov     x9, #1
    str     x9, [sp, #16]
    ldr     x9, [sp]
    cbz     x9, Lregalloc_scan_block
    str     x11, [sp, #24]
    mov     x0, x22
    mov     x1, x23
    mov     x2, x10
    bl      Lregalloc_profile_count
    ldr     x9, [sp, #16]
    adds    x9, x9, x0
    b.cc    1f
    mov     x9, #-1
1:
    str     x9, [sp, #16]
    mov     x0, x22
    mov     x1, x23
    ldr     x2, [sp, #24]
    bl      Lregalloc_profile_count
    ldr     x9, [sp, #16]
    adds    x9, x9, x0
    b.cc    1f
    mov     x9, #-1
1:
    str     x9, [sp, #16]

Lregalloc_scan_block:
    mov     x26, x25
Lregalloc_scan_access:
    ldr     x9, [sp, #8]
    cmp     x26, x9
    b.hs    Lregalloc_next_block
    add     x10, x19, x26, lsl #5
    ldr     w11, [x10, #UMIR_OPCODE_OFFSET]
    cmp     w11, #UMIR_LOAD
    b.eq    Lregalloc_count_access
    cmp     w11, #UMIR_STORE
    b.ne    Lregalloc_next_access
Lregalloc_count_access:
    ldr     x12, [x10, #UMIR_OPERAND0_OFFSET]
    cbz     x12, Lregalloc_next_access
    cmp     x12, x21
    b.hi    Lregalloc_next_access
    ldr     x13, [sp, #16]
    cbz     x13, Lregalloc_next_access
    ldr     x14, [x24, x12, lsl #3]
    adds    x14, x14, x13
    b.cc    1f
    mov     x14, #-1
1:
    str     x14, [x24, x12, lsl #3]
Lregalloc_next_access:
    add     x26, x26, #1
    b       Lregalloc_scan_access
Lregalloc_next_block:
    ldr     x25, [sp, #8]
    b       Lregalloc_block_loop

    // Repeated maximum extraction is exact, bounded by seven, and stable:
    // ascending scans make the smaller variable ID win equal scores.
Lregalloc_select:
    mov     x28, #0
Lregalloc_select_slot:
    cmp     x28, #UM_REGALLOC_LIMIT
    b.hs    Lregalloc_success
    mov     x26, #0
    mov     x27, #0
    mov     x25, #1
Lregalloc_select_scan:
    cmp     x25, x21
    b.hi    Lregalloc_select_found
    ldr     x10, [x24, x25, lsl #3]
    cmp     x10, x27
    b.ls    1f
    mov     x27, x10
    mov     x26, x25
1:
    add     x25, x25, #1
    b       Lregalloc_select_scan
Lregalloc_select_found:
    cbz     x26, Lregalloc_success
    LOAD_ADDR x9, _um_regalloc_ids
    str     x26, [x9, x28, lsl #3]
    str     xzr, [x24, x26, lsl #3]
    add     x28, x28, #1
    LOAD_ADDR x9, _um_regalloc_count
    str     x28, [x9]
    b       Lregalloc_select_slot

Lregalloc_success:
    mov     x0, #0
    b       Lregalloc_return
Lregalloc_fail:
    mov     x0, #1
Lregalloc_return:
    add     sp, sp, #32
    ldp     x27, x28, [sp], #16
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Return the assigned generated register number (x20-x26), or zero.
_um_lookup_promoted_variable:
    LOAD_ADDR x9, _um_regalloc_count
    ldr     x10, [x9]
    LOAD_ADDR x9, _um_regalloc_ids
    mov     x11, #0
1:
    cmp     x11, x10
    b.hs    3f
    ldr     x12, [x9, x11, lsl #3]
    cmp     x12, x0
    b.eq    2f
    add     x11, x11, #1
    b       1b
2:
    add     x0, x11, #20
    ret
3:
    mov     x0, #0
    ret

.section __DATA,__data
.p2align 3
.globl _um_regalloc_count
.globl _um_regalloc_ids
_um_regalloc_count: .quad 0
_um_regalloc_ids:   .space 56
