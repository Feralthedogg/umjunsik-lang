.include "constants.inc"
.include "um_ir.inc"

.equ OPTIMIZER_MAX_ROUNDS,  32

.section __TEXT,__text,regular,pure_instructions
.p2align 2
.globl _um_optimize_ir
.extern _um_alloc
.extern _um_memset

// Optimize one in-memory Um IR program to a fixed point.
// x0=IR, x1=count, x2=line-to-IR map, x3=line count.
// Returns the compacted instruction count, or -1 on allocation failure.
_um_optimize_ir:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    stp     x25, x26, [sp, #-16]!
    stp     x27, x28, [sp, #-16]!
    mov     x19, x0
    mov     x20, x1
    mov     x21, x2
    mov     x22, x3
    LOAD_ADDR x9, Lo_ir
    str     x19, [x9]
    LOAD_ADDR x9, Lo_count
    str     x20, [x9]
    LOAD_ADDR x9, Lo_lines
    str     x21, [x9]
    LOAD_ADDR x9, Lo_line_count
    str     x22, [x9]

    // Find the static variable range needed by propagation and store DCE.
    mov     x23, #0
    mov     x24, #0
Lopt_scan_variables:
    cmp     x24, x20
    b.hs    Lopt_allocate
    add     x9, x19, x24, lsl #5
    ldr     w10, [x9]
    cmp     w10, #UMIR_LOAD
    b.eq    1f
    cmp     w10, #UMIR_STORE
    b.ne    2f
1:
    ldr     x11, [x9, #8]
    cmp     x11, x23
    csel    x23, x11, x23, hi
2:
    add     x24, x24, #1
    b       Lopt_scan_variables

Lopt_allocate:
    add     x23, x23, #1
    LOAD_ADDR x9, Lo_var_count
    str     x23, [x9]
    add     x24, x20, #1

    // Per-instruction byte maps.
    mov     x0, x24
    bl      _um_alloc
    cbz     x0, Lopt_alloc_fail
    LOAD_ADDR x9, Lo_reachable
    str     x0, [x9]
    mov     x0, x24
    bl      _um_alloc
    cbz     x0, Lopt_alloc_fail
    LOAD_ADDR x9, Lo_targets
    str     x0, [x9]
    mov     x0, x24
    bl      _um_alloc
    cbz     x0, Lopt_alloc_fail
    LOAD_ADDR x9, Lo_stack_known
    str     x0, [x9]
    mov     x0, x24
    bl      _um_alloc
    cbz     x0, Lopt_alloc_fail
    LOAD_ADDR x9, Lo_stack_pure
    str     x0, [x9]

    // Per-instruction/index 64-bit maps.
    lsl     x25, x24, #3
    mov     x0, x25
    bl      _um_alloc
    cbz     x0, Lopt_alloc_fail
    LOAD_ADDR x9, Lo_remap
    str     x0, [x9]
    lsl     x0, x25, #1
    bl      _um_alloc
    cbz     x0, Lopt_alloc_fail
    LOAD_ADDR x9, Lo_work
    str     x0, [x9]
    mov     x0, x25
    bl      _um_alloc
    cbz     x0, Lopt_alloc_fail
    LOAD_ADDR x9, Lo_stack_values
    str     x0, [x9]
    mov     x0, x25
    bl      _um_alloc
    cbz     x0, Lopt_alloc_fail
    LOAD_ADDR x9, Lo_stack_anchors
    str     x0, [x9]

    // Per-variable maps.
    mov     x0, x23
    bl      _um_alloc
    cbz     x0, Lopt_alloc_fail
    LOAD_ADDR x9, Lo_variable_used
    str     x0, [x9]
    lsl     x26, x23, #3
    mov     x0, x26
    bl      _um_alloc
    cbz     x0, Lopt_alloc_fail
    LOAD_ADDR x9, Lo_variable_version
    str     x0, [x9]
    mov     x0, x26
    bl      _um_alloc
    cbz     x0, Lopt_alloc_fail
    LOAD_ADDR x9, Lo_variable_value
    str     x0, [x9]
    mov     x0, x26
    bl      _um_alloc
    cbz     x0, Lopt_alloc_fail
    LOAD_ADDR x9, Lo_last_store
    str     x0, [x9]
    mov     x0, x26
    bl      _um_alloc
    cbz     x0, Lopt_alloc_fail
    LOAD_ADDR x9, Lo_last_store_version
    str     x0, [x9]

    mov     x27, #0
Lopt_round:
    LOAD_ADDR x9, Lo_changed
    str     xzr, [x9]
    bl      _o_mark_targets
    bl      _o_constant_propagation
    bl      _o_fold_algebra
    bl      _o_fold_branches
    bl      _o_canonicalize_jumps
    bl      _o_dead_stores
    bl      _o_eliminate_pure_drops
    bl      _o_reachability
    bl      _o_compact
    add     x27, x27, #1
    cmp     x27, #OPTIMIZER_MAX_ROUNDS
    b.hs    Lopt_success
    LOAD_ADDR x9, Lo_changed
    ldr     x10, [x9]
    cbnz    x10, Lopt_round

Lopt_success:
    LOAD_ADDR x9, Lo_count
    ldr     x0, [x9]
    b       Lopt_return
Lopt_alloc_fail:
    mov     x0, #-1
Lopt_return:
    ldp     x27, x28, [sp], #16
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Set the global changed flag.
_o_changed:
    LOAD_ADDR x9, Lo_changed
    mov     x10, #1
    str     x10, [x9]
    ret

// Mark every current control-flow destination.
_o_mark_targets:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    LOAD_ADDR x9, Lo_targets
    ldr     x19, [x9]
    LOAD_ADDR x9, Lo_count
    ldr     x20, [x9]
    mov     x0, x19
    mov     x1, #0
    add     x2, x20, #1
    bl      _um_memset
    LOAD_ADDR x9, Lo_ir
    ldr     x21, [x9]
    mov     x22, #0
1:
    cmp     x22, x20
    b.hs    5f
    add     x9, x21, x22, lsl #5
    ldr     w10, [x9]
    cmp     w10, #UMIR_JUMP
    b.ne    2f
    ldr     x11, [x9, #8]
    LOAD_ADDR x12, Lo_lines
    ldr     x12, [x12]
    ldr     x11, [x12, x11, lsl #3]
    b       4f
2:
    cmp     w10, #UMIR_JUMP_IR
    b.eq    3f
    cmp     w10, #UMIR_SKIP_NONZERO
    b.ne    4f
3:
    ldr     x11, [x9, #8]
4:
    cmp     w10, #UMIR_JUMP
    b.eq    6f
    cmp     w10, #UMIR_JUMP_IR
    b.eq    6f
    cmp     w10, #UMIR_SKIP_NONZERO
    b.ne    7f
6:
    cmp     x11, x20
    b.hi    7f
    mov     w12, #1
    strb    w12, [x19, x11]
7:
    add     x22, x22, #1
    b       1b
5:
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Propagate constant variable values inside conservative straight-line blocks.
_o_constant_propagation:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    stp     x25, x26, [sp, #-16]!
    stp     x27, x28, [sp, #-16]!
    LOAD_ADDR x9, Lo_ir
    ldr     x19, [x9]
    LOAD_ADDR x9, Lo_count
    ldr     x20, [x9]
    LOAD_ADDR x9, Lo_targets
    ldr     x21, [x9]
    LOAD_ADDR x9, Lo_variable_version
    ldr     x22, [x9]
    LOAD_ADDR x9, Lo_variable_value
    ldr     x23, [x9]
    LOAD_ADDR x9, Lo_stack_known
    ldr     x24, [x9]
    LOAD_ADDR x9, Lo_stack_values
    ldr     x25, [x9]
    LOAD_ADDR x9, Lo_var_count
    ldr     x28, [x9]
    mov     x0, x22
    mov     x1, #0
    lsl     x2, x28, #3
    bl      _um_memset
    mov     x26, #1                 // block version
    mov     x27, #0                 // abstract stack depth
    ldrb    w9, [x21]
    cbnz    w9, 2f
    mov     x9, #0
1:
    cmp     x9, x28
    b.hs    2f
    str     x26, [x22, x9, lsl #3]
    str     xzr, [x23, x9, lsl #3]
    add     x9, x9, #1
    b       1b
2:
    mov     x28, #0                 // instruction index

Lprop_loop:
    cmp     x28, x20
    b.hs    Lprop_done
    ldrb    w9, [x21, x28]
    cbz     w9, 1f
    add     x26, x26, #1
    mov     x27, #0
1:
    add     x9, x19, x28, lsl #5
    ldr     w10, [x9]
    cbz     w10, Lprop_next
    cmp     w10, #UMIR_CONST
    b.ne    Lprop_load
    mov     w11, #1
    strb    w11, [x24, x27]
    ldr     x11, [x9, #8]
    str     x11, [x25, x27, lsl #3]
    add     x27, x27, #1
    b       Lprop_next

Lprop_load:
    cmp     w10, #UMIR_LOAD
    b.ne    Lprop_read
    ldr     x11, [x9, #8]
    ldr     x12, [x22, x11, lsl #3]
    cmp     x12, x26
    b.ne    2f
    mov     w10, #UMIR_CONST
    str     w10, [x9]
    ldr     x12, [x23, x11, lsl #3]
    str     x12, [x9, #8]
    mov     w13, #1
    strb    w13, [x24, x27]
    str     x12, [x25, x27, lsl #3]
    bl      _o_changed
    b       3f
2:
    strb    wzr, [x24, x27]
3:
    add     x27, x27, #1
    b       Lprop_next

Lprop_read:
    cmp     w10, #UMIR_READ
    b.ne    Lprop_binary
    strb    wzr, [x24, x27]
    add     x27, x27, #1
    b       Lprop_next

Lprop_binary:
    cmp     w10, #UMIR_ADD
    b.eq    4f
    cmp     w10, #UMIR_MUL
    b.ne    Lprop_unary
4:
    cmp     x27, #2
    b.lo    Lprop_reset
    sub     x27, x27, #1
    sub     x11, x27, #1
    ldrb    w12, [x24, x11]
    ldrb    w13, [x24, x27]
    and     w12, w12, w13
    strb    w12, [x24, x11]
    cbz     w12, Lprop_next
    ldr     x14, [x25, x11, lsl #3]
    ldr     x15, [x25, x27, lsl #3]
    cmp     w10, #UMIR_ADD
    b.ne    5f
    add     x14, x14, x15
    b       6f
5:
    mul     x14, x14, x15
6:
    str     x14, [x25, x11, lsl #3]
    b       Lprop_next

Lprop_unary:
    cmp     w10, #UMIR_NEG
    b.eq    7f
    cmp     w10, #UMIR_SHL
    b.eq    7f
    cmp     w10, #UMIR_ZERO
    b.eq    7f
    cmp     w10, #UMIR_ADD_CONST
    b.eq    7f
    cmp     w10, #UMIR_MUL_CONST
    b.ne    Lprop_store
7:
    cbz     x27, Lprop_reset
    sub     x11, x27, #1
    ldrb    w12, [x24, x11]
    cbz     w12, Lprop_next
    ldr     x13, [x25, x11, lsl #3]
    cmp     w10, #UMIR_NEG
    b.ne    8f
    neg     x13, x13
    b       11f
8:
    cmp     w10, #UMIR_SHL
    b.ne    9f
    ldr     x14, [x9, #8]
    lsl     x13, x13, x14
    b       11f
9:
    cmp     w10, #UMIR_ZERO
    b.ne    10f
    mov     x13, #0
    b       11f
10:
    ldr     x14, [x9, #8]
    cmp     w10, #UMIR_ADD_CONST
    b.ne    12f
    add     x13, x13, x14
    b       11f
12:
    mul     x13, x13, x14
11:
    str     x13, [x25, x11, lsl #3]
    b       Lprop_next

Lprop_store:
    cmp     w10, #UMIR_STORE
    b.ne    Lprop_sink
    cbz     x27, Lprop_reset
    sub     x27, x27, #1
    ldr     x11, [x9, #8]
    ldrb    w12, [x24, x27]
    cbz     w12, 13f
    str     x26, [x22, x11, lsl #3]
    ldr     x12, [x25, x27, lsl #3]
    str     x12, [x23, x11, lsl #3]
    b       Lprop_next
13:
    str     xzr, [x22, x11, lsl #3]
    b       Lprop_next

Lprop_sink:
    cmp     w10, #UMIR_PRINT_INT
    b.eq    14f
    cmp     w10, #UMIR_PRINT_CHAR
    b.eq    14f
    cmp     w10, #UMIR_DROP
    b.eq    14f
    cmp     w10, #UMIR_SKIP_NONZERO
    b.eq    15f
    cmp     w10, #UMIR_EXIT
    b.ne    Lprop_control
15:
    add     x26, x26, #1
14:
    cbz     x27, Lprop_reset
    sub     x27, x27, #1
    b       Lprop_next

Lprop_control:
    cmp     w10, #UMIR_JUMP
    b.eq    Lprop_reset
    cmp     w10, #UMIR_JUMP_IR
    b.ne    Lprop_next
Lprop_reset:
    add     x26, x26, #1
    mov     x27, #0
Lprop_next:
    add     x28, x28, #1
    b       Lprop_loop
Lprop_done:
    ldp     x27, x28, [sp], #16
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Replace all active instructions in the inclusive range with NOPs.
_o_nop_range:
    cmp     x0, x1
    b.hi    3f
    LOAD_ADDR x9, Lo_ir
    ldr     x9, [x9]
    mov     x10, #0
1:
    add     x11, x9, x0, lsl #5
    ldr     w12, [x11]
    cbz     w12, 2f
    str     wzr, [x11]
    mov     x10, #1
2:
    add     x0, x0, #1
    cmp     x0, x1
    b.ls    1b
    cbz     x10, 3f
    b       _o_changed
3:
    ret

// Fold constants, apply algebraic identities, and reduce constant arithmetic
// to canonical unary IR instructions.
_o_fold_algebra:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    stp     x25, x26, [sp, #-16]!
    stp     x27, x28, [sp, #-16]!
    LOAD_ADDR x9, Lo_ir
    ldr     x19, [x9]
    LOAD_ADDR x9, Lo_count
    ldr     x20, [x9]
    LOAD_ADDR x9, Lo_targets
    ldr     x21, [x9]
    LOAD_ADDR x9, Lo_stack_known
    ldr     x22, [x9]
    LOAD_ADDR x9, Lo_stack_pure
    ldr     x23, [x9]
    LOAD_ADDR x9, Lo_stack_values
    ldr     x24, [x9]
    LOAD_ADDR x9, Lo_stack_anchors
    ldr     x25, [x9]
    mov     x26, #0                 // abstract stack depth
    mov     x27, #0                 // instruction index

Lfold_loop:
    cmp     x27, x20
    b.hs    Lfold_done
    ldrb    w9, [x21, x27]
    cbz     w9, 1f
    mov     x26, #0
1:
    add     x28, x19, x27, lsl #5
    ldr     w9, [x28]
    cbz     w9, Lfold_next
    cmp     w9, #UMIR_CONST
    b.ne    Lfold_load
    mov     w10, #1
    strb    w10, [x22, x26]
    strb    w10, [x23, x26]
    ldr     x10, [x28, #8]
    str     x10, [x24, x26, lsl #3]
    str     x27, [x25, x26, lsl #3]
    add     x26, x26, #1
    b       Lfold_next

Lfold_load:
    cmp     w9, #UMIR_LOAD
    b.ne    Lfold_read
    strb    wzr, [x22, x26]
    mov     w10, #1
    strb    w10, [x23, x26]
    str     x27, [x25, x26, lsl #3]
    add     x26, x26, #1
    b       Lfold_next

Lfold_read:
    cmp     w9, #UMIR_READ
    b.ne    Lfold_binary
    strb    wzr, [x22, x26]
    strb    wzr, [x23, x26]
    str     x27, [x25, x26, lsl #3]
    add     x26, x26, #1
    b       Lfold_next

Lfold_binary:
    cmp     w9, #UMIR_ADD
    b.eq    Lfold_binary_start
    cmp     w9, #UMIR_MUL
    b.ne    Lfold_unary
Lfold_binary_start:
    cmp     x26, #2
    b.lo    Lfold_reset
    sub     x10, x26, #2            // left stack slot
    sub     x11, x26, #1            // right stack slot
    ldrb    w12, [x22, x10]
    ldrb    w13, [x23, x10]
    and     w12, w12, w13           // foldable left
    ldrb    w13, [x22, x11]
    ldrb    w14, [x23, x11]
    and     w13, w13, w14           // foldable right
    and     w14, w12, w13
    cbnz    w14, Lfold_both_constants
    orr     w14, w12, w13
    cbz     w14, Lfold_binary_unfused
    // Keep a left-only constant in binary form. Source lowering places the
    // additive factor adjustment on the left, and retaining that form avoids
    // moving an unknown/impure right expression across its stack anchor.
    cbz     w13, Lfold_binary_unfused
    b       Lfold_one_constant

    // Preserve abstract information for an unfused binary operation.
Lfold_binary_unfused:
    ldrb    w12, [x22, x10]
    ldrb    w13, [x22, x11]
    and     w12, w12, w13
    strb    w12, [x22, x10]
    ldrb    w13, [x23, x10]
    ldrb    w14, [x23, x11]
    and     w13, w13, w14
    strb    w13, [x23, x10]
    cbz     w12, 2f
    ldr     x13, [x24, x10, lsl #3]
    ldr     x14, [x24, x11, lsl #3]
    ldr     w15, [x28]
    cmp     w15, #UMIR_ADD
    b.ne    3f
    add     x13, x13, x14
    b       4f
3:
    mul     x13, x13, x14
4:
    str     x13, [x24, x10, lsl #3]
2:
    sub     x26, x26, #1
    b       Lfold_next

Lfold_both_constants:
    ldr     x12, [x24, x10, lsl #3]
    ldr     x13, [x24, x11, lsl #3]
    ldr     w14, [x28]
    cmp     w14, #UMIR_ADD
    b.ne    5f
    add     x12, x12, x13
    b       6f
5:
    mul     x12, x12, x13
6:
    ldr     x15, [x25, x10, lsl #3] // retained left anchor
    add     x16, x19, x15, lsl #5
    mov     w17, #UMIR_CONST
    str     w17, [x16]
    str     x12, [x16, #8]
    add     x0, x15, #1
    mov     x1, x27
    bl      _o_nop_range
    sub     x10, x26, #2
    mov     w12, #1
    strb    w12, [x22, x10]
    strb    w12, [x23, x10]
    ldr     x12, [x16, #8]
    str     x12, [x24, x10, lsl #3]
    str     x15, [x25, x10, lsl #3]
    sub     x26, x26, #1
    b       Lfold_next

Lfold_one_constant:
    // x16=1 means the foldable constant is on the left.
    mov     x16, #0
    cbnz    w13, 7f
    mov     x16, #1
    mov     x17, x10
    b       8f
7:
    mov     x17, x11
8:
    ldr     x15, [x24, x17, lsl #3] // constant value
    ldr     x14, [x25, x11, lsl #3] // right expression anchor
    cbz     x16, 9f
    ldr     x0, [x25, x10, lsl #3]
    sub     x1, x14, #1
    b       10f
9:
    mov     x0, x14
    sub     x1, x27, #1
10:
    bl      _o_nop_range
    sub     x10, x26, #2
    sub     x11, x26, #1
    ldr     w12, [x28]
    cmp     w12, #UMIR_ADD
    b.ne    Lfold_constant_mul
    cbnz    x15, Lfold_make_add_const
    // x + 0: remove the operation as well as the constant expression.
    str     wzr, [x28]
    bl      _o_changed
    b       Lfold_copy_other

Lfold_make_add_const:
    mov     w12, #UMIR_ADD_CONST
    str     w12, [x28]
    str     x15, [x28, #8]
    bl      _o_changed
    b       Lfold_update_unary

Lfold_constant_mul:
    cbnz    x15, 11f
    // A pure value multiplied by zero has no observable producer effects.
    // Collapse the whole producer tree to one constant; retain UMIR_ZERO only
    // when the other operand contains READ or another impure operation.
    ldrb    w12, [x23, x10]
    cbz     w12, 30f
    ldr     x16, [x25, x10, lsl #3]
    add     x17, x19, x16, lsl #5
    mov     w12, #UMIR_CONST
    str     w12, [x17]
    str     xzr, [x17, #8]
    add     x0, x16, #1
    mov     x1, x27
    bl      _o_nop_range
    sub     x10, x26, #2
    mov     w12, #1
    strb    w12, [x22, x10]
    strb    w12, [x23, x10]
    str     xzr, [x24, x10, lsl #3]
    str     x16, [x25, x10, lsl #3]
    sub     x26, x26, #1
    b       Lfold_next
30:
    mov     w12, #UMIR_ZERO
    str     w12, [x28]
    b       Lfold_set_unary
11:
    cmp     x15, #1
    b.ne    12f
    str     wzr, [x28]
    bl      _o_changed
    b       Lfold_copy_other
12:
    cmn     x15, #1
    b.ne    13f
    mov     w12, #UMIR_NEG
    str     w12, [x28]
    b       Lfold_set_unary
13:
    cmp     x15, #0
    b.le    Lfold_make_mul_const
    sub     x12, x15, #1
    tst     x12, x15
    b.ne    Lfold_make_mul_const
    clz     x12, x15
    mov     x13, #63
    sub     x12, x13, x12
    mov     w13, #UMIR_SHL
    str     w13, [x28]
    str     x12, [x28, #8]
    b       Lfold_set_unary
Lfold_make_mul_const:
    mov     w12, #UMIR_MUL_CONST
    str     w12, [x28]
    str     x15, [x28, #8]
Lfold_set_unary:
    bl      _o_changed
Lfold_update_unary:
    // Move the nonconstant operand into the result stack slot when needed.
    cbz     x16, 14f
    ldrb    w12, [x22, x11]
    strb    w12, [x22, x10]
    ldrb    w12, [x23, x11]
    strb    w12, [x23, x10]
    ldr     x12, [x24, x11, lsl #3]
    str     x12, [x24, x10, lsl #3]
    ldr     x12, [x25, x11, lsl #3]
    str     x12, [x25, x10, lsl #3]
14:
    // Update a known value through the newly canonical unary operation.
    ldrb    w12, [x22, x10]
    cbz     w12, 15f
    ldr     x13, [x24, x10, lsl #3]
    ldr     w14, [x28]
    cmp     w14, #UMIR_ZERO
    b.ne    16f
    mov     x13, #0
    b       19f
16:
    cmp     w14, #UMIR_NEG
    b.ne    17f
    neg     x13, x13
    b       19f
17:
    cmp     w14, #UMIR_SHL
    b.ne    18f
    ldr     x14, [x28, #8]
    lsl     x13, x13, x14
    b       19f
18:
    cmp     w14, #UMIR_ADD_CONST
    b.ne    20f
    add     x13, x13, x15
    b       19f
20:
    mul     x13, x13, x15
19:
    str     x13, [x24, x10, lsl #3]
15:
    sub     x26, x26, #1
    b       Lfold_next

Lfold_copy_other:
    cbz     x16, 21f
    ldrb    w12, [x22, x11]
    strb    w12, [x22, x10]
    ldrb    w12, [x23, x11]
    strb    w12, [x23, x10]
    ldr     x12, [x24, x11, lsl #3]
    str     x12, [x24, x10, lsl #3]
    ldr     x12, [x25, x11, lsl #3]
    str     x12, [x25, x10, lsl #3]
21:
    sub     x26, x26, #1
    b       Lfold_next

Lfold_unary:
    cmp     w9, #UMIR_NEG
    b.eq    22f
    cmp     w9, #UMIR_SHL
    b.eq    22f
    cmp     w9, #UMIR_ZERO
    b.eq    22f
    cmp     w9, #UMIR_ADD_CONST
    b.eq    22f
    cmp     w9, #UMIR_MUL_CONST
    b.ne    Lfold_sink
22:
    cbz     x26, Lfold_reset
    sub     x10, x26, #1
    ldrb    w11, [x22, x10]
    cbz     w11, Lfold_next
    ldr     x12, [x24, x10, lsl #3]
    cmp     w9, #UMIR_NEG
    b.ne    23f
    neg     x12, x12
    b       27f
23:
    cmp     w9, #UMIR_SHL
    b.ne    24f
    ldr     x13, [x28, #8]
    lsl     x12, x12, x13
    b       27f
24:
    cmp     w9, #UMIR_ZERO
    b.ne    25f
    mov     x12, #0
    b       27f
25:
    ldr     x13, [x28, #8]
    cmp     w9, #UMIR_ADD_CONST
    b.ne    26f
    add     x12, x12, x13
    b       27f
26:
    mul     x12, x12, x13
27:
    str     x12, [x24, x10, lsl #3]
    b       Lfold_next

Lfold_sink:
    cmp     w9, #UMIR_STORE
    b.eq    28f
    cmp     w9, #UMIR_PRINT_INT
    b.eq    28f
    cmp     w9, #UMIR_PRINT_CHAR
    b.eq    28f
    cmp     w9, #UMIR_DROP
    b.eq    28f
    cmp     w9, #UMIR_SKIP_NONZERO
    b.eq    29f
    cmp     w9, #UMIR_EXIT
    b.ne    Lfold_control
29:
    mov     x26, #0
    b       Lfold_next
28:
    cbz     x26, Lfold_reset
    sub     x26, x26, #1
    b       Lfold_next
Lfold_control:
    cmp     w9, #UMIR_JUMP
    b.eq    Lfold_reset
    cmp     w9, #UMIR_JUMP_IR
    b.ne    Lfold_next
Lfold_reset:
    mov     x26, #0
Lfold_next:
    add     x27, x27, #1
    b       Lfold_loop
Lfold_done:
    ldp     x27, x28, [sp], #16
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Fold constant conditional branches after expression folding.
_o_fold_branches:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    LOAD_ADDR x9, Lo_ir
    ldr     x19, [x9]
    LOAD_ADDR x9, Lo_count
    ldr     x20, [x9]
    mov     x21, #0
1:
    cmp     x21, x20
    b.hs    7f
    add     x9, x19, x21, lsl #5
    ldr     w10, [x9]
    cmp     w10, #UMIR_SKIP_NONZERO
    b.ne    6f
    mov     x22, x21
2:
    cbz     x22, 6f
    sub     x22, x22, #1
    add     x11, x19, x22, lsl #5
    ldr     w12, [x11]
    cbz     w12, 2b
    cmp     w12, #UMIR_CONST
    b.ne    6f
    ldr     x13, [x11, #8]
    cbnz    x13, 4f
    mov     x0, x22
    mov     x1, x21
    bl      _o_nop_range
    b       6f
4:
    mov     x0, x22
    sub     x1, x21, #1
    bl      _o_nop_range
    add     x9, x19, x21, lsl #5
    mov     w10, #UMIR_JUMP_IR
    str     w10, [x9]
    bl      _o_changed
6:
    add     x21, x21, #1
    b       1b
7:
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Resolve NOPs and direct jump chains from one old IR index.
_o_resolve_target:
    LOAD_ADDR x9, Lo_ir
    ldr     x9, [x9]
    LOAD_ADDR x10, Lo_count
    ldr     x10, [x10]
    mov     x11, #0
1:
    cmp     x0, x10
    b.hs    5f
    cmp     x11, #64
    b.hs    5f
    add     x12, x9, x0, lsl #5
    ldr     w13, [x12]
    cbnz    w13, 2f
    add     x0, x0, #1
    add     x11, x11, #1
    b       1b
2:
    cmp     w13, #UMIR_JUMP_IR
    b.ne    3f
    ldr     x14, [x12, #8]
    cmp     x14, x0
    b.eq    5f
    mov     x0, x14
    add     x11, x11, #1
    b       1b
3:
    cmp     w13, #UMIR_JUMP
    b.ne    5f
    ldr     x14, [x12, #8]
    LOAD_ADDR x15, Lo_lines
    ldr     x15, [x15]
    ldr     x14, [x15, x14, lsl #3]
    cmp     x14, x0
    b.eq    5f
    mov     x0, x14
    add     x11, x11, #1
    b       1b
5:
    ret

// Convert source-line jumps to direct tail branches and thread jump chains.
_o_canonicalize_jumps:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    LOAD_ADDR x9, Lo_ir
    ldr     x19, [x9]
    LOAD_ADDR x9, Lo_count
    ldr     x20, [x9]
    LOAD_ADDR x9, Lo_lines
    ldr     x21, [x9]
    mov     x22, #0
1:
    cmp     x22, x20
    b.hs    8f
    add     x23, x19, x22, lsl #5
    ldr     w9, [x23]
    cmp     w9, #UMIR_JUMP
    b.ne    2f
    ldr     x10, [x23, #8]
    ldr     x10, [x21, x10, lsl #3]
    mov     w11, #UMIR_JUMP_IR
    str     w11, [x23]
    str     x10, [x23, #8]
    bl      _o_changed
    mov     w9, #UMIR_JUMP_IR
2:
    cmp     w9, #UMIR_JUMP_IR
    b.eq    3f
    cmp     w9, #UMIR_SKIP_NONZERO
    b.ne    7f
3:
    ldr     x24, [x23, #8]
    mov     x0, x24
    bl      _o_resolve_target
    cmp     x0, x24
    b.eq    4f
    str     x0, [x23, #8]
    mov     x24, x0
    bl      _o_changed
4:
    add     x10, x22, #1
    cmp     x24, x10
    b.ne    7f
    ldr     w9, [x23]
    cmp     w9, #UMIR_JUMP_IR
    b.ne    6f
    str     wzr, [x23]
    bl      _o_changed
    b       7f
6:
    mov     w9, #UMIR_DROP
    str     w9, [x23]
    bl      _o_changed
7:
    add     x22, x22, #1
    b       1b
8:
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Eliminate globally unread stores and stores overwritten in one basic block.
_o_dead_stores:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    stp     x25, x26, [sp, #-16]!
    stp     x27, x28, [sp, #-16]!
    LOAD_ADDR x9, Lo_ir
    ldr     x19, [x9]
    LOAD_ADDR x9, Lo_count
    ldr     x20, [x9]
    LOAD_ADDR x9, Lo_variable_used
    ldr     x21, [x9]
    LOAD_ADDR x9, Lo_var_count
    ldr     x22, [x9]
    mov     x0, x21
    mov     x1, #0
    mov     x2, x22
    bl      _um_memset

    mov     x23, #0
1:
    cmp     x23, x20
    b.hs    2f
    add     x9, x19, x23, lsl #5
    ldr     w10, [x9]
    cmp     w10, #UMIR_LOAD
    b.ne    3f
    ldr     x11, [x9, #8]
    mov     w12, #1
    strb    w12, [x21, x11]
3:
    add     x23, x23, #1
    b       1b

2:
    mov     x23, #0
4:
    cmp     x23, x20
    b.hs    5f
    add     x9, x19, x23, lsl #5
    ldr     w10, [x9]
    cmp     w10, #UMIR_STORE
    b.ne    6f
    ldr     x11, [x9, #8]
    ldrb    w12, [x21, x11]
    cbnz    w12, 6f
    mov     w12, #UMIR_DROP
    str     w12, [x9]
    bl      _o_changed
6:
    add     x23, x23, #1
    b       4b

5:
    LOAD_ADDR x9, Lo_last_store
    ldr     x24, [x9]
    LOAD_ADDR x9, Lo_last_store_version
    ldr     x25, [x9]
    LOAD_ADDR x9, Lo_targets
    ldr     x26, [x9]
    mov     x0, x25
    mov     x1, #0
    lsl     x2, x22, #3
    bl      _um_memset
    mov     x27, #1                 // block version
    mov     x28, #0
7:
    cmp     x28, x20
    b.hs    14f
    ldrb    w9, [x26, x28]
    cbz     w9, 8f
    add     x27, x27, #1
8:
    add     x9, x19, x28, lsl #5
    ldr     w10, [x9]
    cmp     w10, #UMIR_LOAD
    b.ne    9f
    ldr     x11, [x9, #8]
    str     xzr, [x25, x11, lsl #3]
    b       13f
9:
    cmp     w10, #UMIR_STORE
    b.ne    11f
    ldr     x11, [x9, #8]
    ldr     x12, [x25, x11, lsl #3]
    cmp     x12, x27
    b.ne    10f
    ldr     x13, [x24, x11, lsl #3]
    add     x13, x19, x13, lsl #5
    mov     w14, #UMIR_DROP
    str     w14, [x13]
    bl      _o_changed
10:
    str     x28, [x24, x11, lsl #3]
    str     x27, [x25, x11, lsl #3]
    b       13f
11:
    cmp     w10, #UMIR_JUMP
    b.eq    12f
    cmp     w10, #UMIR_JUMP_IR
    b.eq    12f
    cmp     w10, #UMIR_SKIP_NONZERO
    b.eq    12f
    cmp     w10, #UMIR_EXIT
    b.ne    13f
12:
    add     x27, x27, #1
13:
    add     x28, x28, #1
    b       7b
14:
    ldp     x27, x28, [sp], #16
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Remove a complete pure expression whose only consumer is DROP.
_o_eliminate_pure_drops:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    stp     x25, x26, [sp, #-16]!
    LOAD_ADDR x9, Lo_ir
    ldr     x19, [x9]
    LOAD_ADDR x9, Lo_count
    ldr     x20, [x9]
    LOAD_ADDR x9, Lo_targets
    ldr     x21, [x9]
    mov     x22, #0
1:
    cmp     x22, x20
    b.hs    12f
    add     x9, x19, x22, lsl #5
    ldr     w10, [x9]
    cmp     w10, #UMIR_DROP
    b.ne    11f
    mov     x23, #1                 // values required while scanning backward
    mov     x24, #1                 // expression is pure
    mov     x25, x22
2:
    cbz     x25, 10f
    sub     x25, x25, #1
    add     x9, x19, x25, lsl #5
    ldr     w10, [x9]
    cbz     w10, 2b
    cmp     w10, #UMIR_CONST
    b.eq    3f
    cmp     w10, #UMIR_LOAD
    b.eq    3f
    cmp     w10, #UMIR_READ
    b.ne    4f
    mov     x24, #0
3:
    subs    x23, x23, #1
    b.eq    8f
    b       7f
4:
    cmp     w10, #UMIR_ADD
    b.eq    5f
    cmp     w10, #UMIR_MUL
    b.ne    6f
5:
    add     x23, x23, #1
    b       7f
6:
    cmp     w10, #UMIR_NEG
    b.eq    7f
    cmp     w10, #UMIR_SHL
    b.eq    7f
    cmp     w10, #UMIR_ZERO
    b.eq    7f
    cmp     w10, #UMIR_ADD_CONST
    b.eq    7f
    cmp     w10, #UMIR_MUL_CONST
    b.ne    10f
7:
    ldrb    w11, [x21, x25]
    cbnz    w11, 10f
    b       2b
8:
    cbz     x24, 10f
    mov     x0, x25
    mov     x1, x22
    bl      _o_nop_range
10:
11:
    add     x22, x22, #1
    b       1b
12:
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Mark all IR instructions reachable from entry using an explicit worklist.
_o_reachability:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    stp     x25, x26, [sp, #-16]!
    LOAD_ADDR x9, Lo_ir
    ldr     x19, [x9]
    LOAD_ADDR x9, Lo_count
    ldr     x20, [x9]
    LOAD_ADDR x9, Lo_reachable
    ldr     x21, [x9]
    LOAD_ADDR x9, Lo_work
    ldr     x22, [x9]
    mov     x0, x21
    mov     x1, #0
    add     x2, x20, #1
    bl      _um_memset
    mov     x23, #0                 // worklist size
    cbz     x20, Lreach_done
    str     xzr, [x22]
    mov     x23, #1

Lreach_pop:
    cbz     x23, Lreach_done
    sub     x23, x23, #1
    ldr     x24, [x22, x23, lsl #3]
    cmp     x24, x20
    b.hi    Lreach_pop
    ldrb    w9, [x21, x24]
    cbnz    w9, Lreach_pop
    mov     w9, #1
    strb    w9, [x21, x24]
    cmp     x24, x20
    b.eq    Lreach_pop
    add     x25, x19, x24, lsl #5
    ldr     w9, [x25]
    cmp     w9, #UMIR_EXIT
    b.eq    Lreach_pop
    cmp     w9, #UMIR_JUMP_IR
    b.ne    1f
    ldr     x10, [x25, #8]
    str     x10, [x22, x23, lsl #3]
    add     x23, x23, #1
    b       Lreach_pop
1:
    cmp     w9, #UMIR_JUMP
    b.ne    2f
    ldr     x10, [x25, #8]
    LOAD_ADDR x11, Lo_lines
    ldr     x11, [x11]
    ldr     x10, [x11, x10, lsl #3]
    str     x10, [x22, x23, lsl #3]
    add     x23, x23, #1
    b       Lreach_pop
2:
    cmp     w9, #UMIR_SKIP_NONZERO
    b.ne    3f
    ldr     x10, [x25, #8]
    str     x10, [x22, x23, lsl #3]
    add     x23, x23, #1
3:
    add     x10, x24, #1
    str     x10, [x22, x23, lsl #3]
    add     x23, x23, #1
    b       Lreach_pop

Lreach_done:
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Remove NOP and unreachable instructions, then remap every IR destination.
_o_compact:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    stp     x25, x26, [sp, #-16]!
    stp     x27, x28, [sp, #-16]!
    LOAD_ADDR x9, Lo_ir
    ldr     x19, [x9]
    LOAD_ADDR x9, Lo_count
    ldr     x20, [x9]
    LOAD_ADDR x9, Lo_reachable
    ldr     x21, [x9]
    LOAD_ADDR x9, Lo_remap
    ldr     x22, [x9]
    mov     x23, #0                 // old index
    mov     x24, #0                 // new count

Lcompact_copy:
    cmp     x23, x20
    b.hs    Lcompact_map_end
    str     x24, [x22, x23, lsl #3]
    ldrb    w9, [x21, x23]
    cbz     w9, Lcompact_skip
    add     x10, x19, x23, lsl #5
    ldr     w11, [x10]
    cbz     w11, Lcompact_skip
    add     x12, x19, x24, lsl #5
    ldp     x13, x14, [x10]
    ldp     x15, x16, [x10, #16]
    stp     x13, x14, [x12]
    stp     x15, x16, [x12, #16]
    add     x24, x24, #1
Lcompact_skip:
    add     x23, x23, #1
    b       Lcompact_copy

Lcompact_map_end:
    str     x24, [x22, x20, lsl #3]
    cmp     x24, x20
    b.eq    1f
    bl      _o_changed
1:
    // Direct branch operands still contain old indices.
    mov     x25, #0
2:
    cmp     x25, x24
    b.hs    4f
    add     x9, x19, x25, lsl #5
    ldr     w10, [x9]
    cmp     w10, #UMIR_JUMP_IR
    b.eq    3f
    cmp     w10, #UMIR_SKIP_NONZERO
    b.ne    5f
3:
    ldr     x11, [x9, #8]
    cmp     x11, x20
    csel    x11, x11, x20, ls
    ldr     x11, [x22, x11, lsl #3]
    str     x11, [x9, #8]
5:
    add     x25, x25, #1
    b       2b

4:
    // Source-line maps use the same old-index to next-live-index mapping.
    LOAD_ADDR x9, Lo_lines
    ldr     x26, [x9]
    LOAD_ADDR x9, Lo_line_count
    ldr     x27, [x9]
    mov     x28, #0
6:
    cmp     x28, x27
    b.hs    7f
    ldr     x10, [x26, x28, lsl #3]
    cmp     x10, x20
    csel    x10, x10, x20, ls
    ldr     x10, [x22, x10, lsl #3]
    str     x10, [x26, x28, lsl #3]
    add     x28, x28, #1
    b       6b
7:
    LOAD_ADDR x9, Lo_count
    str     x24, [x9]
    ldp     x27, x28, [sp], #16
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

.section __DATA,__data
.p2align 3
Lo_ir:                    .quad 0
Lo_count:                 .quad 0
Lo_lines:                 .quad 0
Lo_line_count:            .quad 0
Lo_var_count:             .quad 0
Lo_changed:               .quad 0
Lo_reachable:             .quad 0
Lo_targets:               .quad 0
Lo_remap:                 .quad 0
Lo_work:                  .quad 0
Lo_stack_known:           .quad 0
Lo_stack_pure:            .quad 0
Lo_stack_values:          .quad 0
Lo_stack_anchors:         .quad 0
Lo_variable_used:         .quad 0
Lo_variable_version:      .quad 0
Lo_variable_value:        .quad 0
Lo_last_store:            .quad 0
Lo_last_store_version:    .quad 0
