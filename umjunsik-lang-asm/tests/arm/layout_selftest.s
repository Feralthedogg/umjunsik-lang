.include "constants.inc"
.include "um_ir.inc"

.section __TEXT,__text,regular,pure_instructions
.p2align 2
.globl _start
.extern _um_layout_f23
.extern _um_layout_f23_last_stats
.extern _um_layout_f23_petersen_selftest
.extern _um_layout_f23_debug_get_certificate
.extern _um_layout_f23_debug_validate_certificate

// Exercise the built-in exact 2-of-8 provider on a two-block SCC. Baseline
// placement strictly improves this CFG as [0, 2, 1, 3], forcing block zero's
// nonzero successor to become fallthrough and therefore testing inversion.
_start:
    LOAD_ADDR x0, Ltest_ir
    mov     x1, #4
    LOAD_ADDR x2, Ltest_lines
    mov     x3, #4
    mov     x4, #0
    mov     x5, #0
    bl      _um_layout_f23
    cbz     x0, Lselftest_fail_1
    mov     x19, x0
    mov     x20, x1
    bl      _um_layout_f23_last_stats
    cmp     x0, #4                 // Four basic blocks.
    b.ne    Lselftest_fail_2
    cmp     x1, #5                 // Five distinct directed CFG edges.
    b.ne    Lselftest_fail_3
    cmp     x2, #2                 // Both SCC edges have exact-two masks.
    b.ne    Lselftest_fail_4
    cmp     x4, x3                 // This fixture must improve strictly.
    b.ls    Lselftest_fail_5
    cmp     x5, #1
    b.ne    Lselftest_fail_6
    cmp     x6, #8                 // Baseline plus all eight centered starts.
    b.ne    Lselftest_fail_7
    cmp     x20, #5                 // Instrumented jumps retain edge identity.
    b.ne    Lselftest_fail_8
    ldr     w7, [x19]
    cmp     w7, #UMIR_SKIP_ZERO    // Branch repair inverted the first test.
    b.ne    Lselftest_fail_9
    // A second strongly connected fixture has projected undirected degrees
    // 3 and 4, so it cannot pass through the former 2-regular-only provider.
    LOAD_ADDR x0, Lgeneral_ir
    mov     x1, #4
    LOAD_ADDR x2, Lgeneral_lines
    mov     x3, #4
    mov     x4, #0
    mov     x5, #0
    bl      _um_layout_f23
    cbz     x0, Lselftest_fail_10
    bl      _um_layout_f23_last_stats
    cmp     x0, #4
    b.ne    Lselftest_fail_11
    cmp     x1, #7
    b.ne    Lselftest_fail_12
    cmp     x2, #7                 // Every non-self SCC edge was projected.
    b.ne    Lselftest_fail_13
    cmp     x4, x3
    b.lo    Lselftest_fail_14
    cmp     x6, #8
    b.ne    Lselftest_fail_15
    bl      _um_layout_f23_petersen_selftest
    cbz     x0, Lselftest_fail_16
    LOAD_ADDR x0, Lself_ir
    mov     x1, #3
    LOAD_ADDR x2, Lself_lines
    mov     x3, #3
    mov     x4, #0
    mov     x5, #0
    bl      _um_layout_f23
    cbz     x0, Lselftest_fail_17
    bl      _um_layout_f23_last_stats
    cmp     x0, #3
    b.ne    Lselftest_fail_17
    cmp     x1, #3
    b.ne    Lselftest_fail_17
    cmp     x2, #1                 // The self edge is a one-edge circuit.
    b.ne    Lselftest_fail_17
    cmp     x6, #8
    b.ne    Lselftest_fail_17
    b       Lselftest_regressions
    b       Lselftest_exit
Lselftest_fail_17:
    mov     x0, #17
    b       Lselftest_exit
Lselftest_fail_16:
    mov     x0, #16
    b       Lselftest_exit
Lselftest_fail_15:
    mov     x0, #15
    b       Lselftest_exit
Lselftest_fail_14:
    mov     x0, #14
    b       Lselftest_exit
Lselftest_fail_13:
    mov     x0, #13
    b       Lselftest_exit
Lselftest_fail_12:
    mov     x0, #12
    b       Lselftest_exit
Lselftest_fail_11:
    mov     x0, #11
    b       Lselftest_exit
Lselftest_fail_10:
    mov     x0, #10
    b       Lselftest_exit
Lselftest_fail_9:
    mov     x0, #9
    b       Lselftest_exit
Lselftest_fail_8:
    mov     x0, #8
    b       Lselftest_exit
Lselftest_fail_7:
    mov     x0, #7
    b       Lselftest_exit
Lselftest_fail_6:
    mov     x0, #6
    b       Lselftest_exit
Lselftest_fail_5:
    mov     x0, #5
    b       Lselftest_exit
Lselftest_fail_4:
    add     x0, x7, #20
    b       Lselftest_exit
Lselftest_fail_3:
    mov     x0, #3
    b       Lselftest_exit
Lselftest_fail_2:
    mov     x0, #2
    b       Lselftest_exit
Lselftest_fail_1:
    mov     x0, #1
Lselftest_exit:
    mov     x16, #SYS_EXIT
    svc     #0x80
    brk     #0

.section __DATA,__data
.p2align 3
// B0: nonzero -> B2, zero -> B1.
// B1: -> exit.
// B2: nonzero -> B0, zero -> exit.
Ltest_ir:
    .long UMIR_SKIP_NONZERO, 1
    .quad 2, 0, 0
    .long UMIR_JUMP_IR, 2
    .quad 3, 0, 0
    .long UMIR_SKIP_NONZERO, 3
    .quad 0, 0, 0
    .long UMIR_EXIT, 4
    .quad 0, 0, 0
Ltest_lines:
    .quad 0, 1, 2, 3

// Semantic inverse of Ltest_ir's first conditional.
// B0: zero -> B2, nonzero -> B1.
Lskipzero_ir:
    .long UMIR_SKIP_ZERO, 1
    .quad 2, 0, 0
    .long UMIR_JUMP_IR, 2
    .quad 3, 0, 0
    .long UMIR_SKIP_NONZERO, 3
    .quad 0, 0, 0
    .long UMIR_EXIT, 4
    .quad 0, 0, 0
Lskipzero_lines:
    .quad 0, 1, 2, 3

// Strongly connected graph with edges:
// 0->{1,2}, 1->{2,3}, 2->{3,0}, 3->0.
// Its undirected degrees are (4,3,4,3), requiring general cubicization.
Lgeneral_ir:
    .long UMIR_SKIP_NONZERO, 1
    .quad 2, 0, 0
    .long UMIR_SKIP_NONZERO, 2
    .quad 3, 0, 0
    .long UMIR_SKIP_NONZERO, 3
    .quad 0, 0, 0
    .long UMIR_JUMP_IR, 4
    .quad 0, 0, 0
Lgeneral_lines:
    .quad 0, 1, 2, 3

Lself_ir:
    .long UMIR_SKIP_NONZERO, 1
    .quad 0, 0, 0
    .long UMIR_JUMP_IR, 2
    .quad 2, 0, 0
    .long UMIR_EXIT, 3
    .quad 0, 0, 0
Lself_lines:
    .quad 0, 1, 2

// Dedicated certificate-corruption fixture.  Its edge occurrence order is:
// 0: 0->2 (eligible), 1: 0->1 (bridge), 2: 1->3 (bridge),
// 3: 2->0 (eligible), 4: 2->3 (bridge).
Lcert_ir:
    .long UMIR_SKIP_NONZERO, 1
    .quad 2, 0, 0
    .long UMIR_JUMP_IR, 2
    .quad 3, 0, 0
    .long UMIR_SKIP_NONZERO, 3
    .quad 0, 0, 0
    .long UMIR_EXIT, 4
    .quad 0, 0, 0
Lcert_lines:
    .quad 0, 1, 2, 3
Lcert_masks:
    .space 8
Lcert_covered:
    .space 8

// Seeded hard case from the deterministic layout corpus.  Its 47 directed
// occurrences force cycle-space search to consume F23_SOLVER_BUDGET.
Lbudget_ir:
    .long UMIR_SKIP_NONZERO, 1
    .quad 10, 0, 0
    .long UMIR_SKIP_NONZERO, 2
    .quad 5, 0, 0
    .long UMIR_SKIP_NONZERO, 3
    .quad 22, 0, 0
    .long UMIR_SKIP_NONZERO, 4
    .quad 2, 0, 0
    .long UMIR_SKIP_NONZERO, 5
    .quad 1, 0, 0
    .long UMIR_SKIP_NONZERO, 6
    .quad 15, 0, 0
    .long UMIR_SKIP_NONZERO, 7
    .quad 16, 0, 0
    .long UMIR_SKIP_NONZERO, 8
    .quad 0, 0, 0
    .long UMIR_SKIP_NONZERO, 9
    .quad 20, 0, 0
    .long UMIR_SKIP_NONZERO, 10
    .quad 6, 0, 0
    .long UMIR_SKIP_NONZERO, 11
    .quad 18, 0, 0
    .long UMIR_SKIP_NONZERO, 12
    .quad 10, 0, 0
    .long UMIR_SKIP_NONZERO, 13
    .quad 14, 0, 0
    .long UMIR_SKIP_NONZERO, 14
    .quad 9, 0, 0
    .long UMIR_SKIP_NONZERO, 15
    .quad 2, 0, 0
    .long UMIR_SKIP_NONZERO, 16
    .quad 8, 0, 0
    .long UMIR_SKIP_NONZERO, 17
    .quad 22, 0, 0
    .long UMIR_SKIP_NONZERO, 18
    .quad 23, 0, 0
    .long UMIR_SKIP_NONZERO, 19
    .quad 14, 0, 0
    .long UMIR_SKIP_NONZERO, 20
    .quad 16, 0, 0
    .long UMIR_SKIP_NONZERO, 21
    .quad 21, 0, 0
    .long UMIR_SKIP_NONZERO, 22
    .quad 20, 0, 0
    .long UMIR_SKIP_NONZERO, 23
    .quad 18, 0, 0
    .long UMIR_JUMP_IR, 24
    .quad 0, 0, 0
Lbudget_lines:
    .quad 0, 1, 2, 3, 4, 5, 6, 7
    .quad 8, 9, 10, 11, 12, 13, 14, 15
    .quad 16, 17, 18, 19, 20, 21, 22, 23

.section __TEXT,__text,regular,pure_instructions
.p2align 2
Lselftest_regressions:
    // The inverse source opcode must normalize its semantic successors before
    // repair.  The same placement emits SKIP_NONZERO, not a second SKIP_ZERO.
    LOAD_ADDR x0, Lskipzero_ir
    mov     x1, #4
    LOAD_ADDR x2, Lskipzero_lines
    mov     x3, #4
    mov     x4, #0
    mov     x5, #0
    bl      _um_layout_f23
    cbz     x0, Lselftest_fail_18
    cmp     x1, #5
    b.ne    Lselftest_fail_18
    ldr     w7, [x0]
    cmp     w7, #UMIR_SKIP_NONZERO
    b.ne    Lselftest_fail_18

    // This seeded hard case used to spend unbounded time in cycle-space
    // search. It must discard the partial certificate at the shared budget.
    LOAD_ADDR x0, Lbudget_ir
    mov     x1, #24
    LOAD_ADDR x2, Lbudget_lines
    mov     x3, #24
    mov     x4, #0
    mov     x5, #0
    bl      _um_layout_f23
    cbz     x0, Lselftest_fail_19
    cbnz    x2, Lselftest_fail_19
    bl      _um_layout_f23_last_stats
    cmp     x0, #24
    b.ne    Lselftest_fail_20
    cmp     x1, #47
    b.ne    Lselftest_fail_21
    cbnz    x2, Lselftest_fail_22
    cbnz    x6, Lselftest_fail_23
    cmp     x7, #7
    b.ne    Lselftest_fail_24

    // Capture a clean certificate through the read-only debug ABI.  The same
    // validator gates production and every corruption below.
    LOAD_ADDR x0, Lcert_ir
    mov     x1, #4
    LOAD_ADDR x2, Lcert_lines
    mov     x3, #4
    mov     x4, #0
    mov     x5, #0
    bl      _um_layout_f23
    cbz     x0, Lselftest_fail_25
    cbnz    x2, Lselftest_fail_25
    bl      _um_layout_f23_last_stats
    cmp     x1, #5
    b.ne    Lselftest_fail_25
    cmp     x2, #2
    b.ne    Lselftest_fail_25

    LOAD_ADDR x0, Lcert_masks
    LOAD_ADDR x1, Lcert_covered
    mov     x2, #8
    bl      _um_layout_f23_debug_get_certificate
    cmp     x0, #5
    b.ne    Lselftest_fail_26
    cmp     x1, #1
    b.ne    Lselftest_fail_26
    LOAD_ADDR x0, Lcert_masks
    LOAD_ADDR x1, Lcert_covered
    mov     x2, #5
    bl      _um_layout_f23_debug_validate_certificate
    cbz     x0, Lselftest_fail_27
    cmp     x1, #2
    b.ne    Lselftest_fail_27

    // One-bit and three-bit masks violate exact-two multiplicity.
    LOAD_ADDR x0, Lcert_masks
    LOAD_ADDR x1, Lcert_covered
    mov     x2, #8
    bl      _um_layout_f23_debug_get_certificate
    LOAD_ADDR x9, Lcert_masks
    mov     w10, #0x01
    strb    w10, [x9]
    mov     x0, x9
    LOAD_ADDR x1, Lcert_covered
    mov     x2, #5
    bl      _um_layout_f23_debug_validate_certificate
    cbnz    x0, Lselftest_fail_28

    LOAD_ADDR x0, Lcert_masks
    LOAD_ADDR x1, Lcert_covered
    mov     x2, #8
    bl      _um_layout_f23_debug_get_certificate
    LOAD_ADDR x9, Lcert_masks
    mov     w10, #0x07
    strb    w10, [x9]
    mov     x0, x9
    LOAD_ADDR x1, Lcert_covered
    mov     x2, #5
    bl      _um_layout_f23_debug_validate_certificate
    cbnz    x0, Lselftest_fail_29

    // A different but still exact-two mask on one side of the two-edge cycle
    // must be rejected by the independently accumulated layer parity.
    LOAD_ADDR x0, Lcert_masks
    LOAD_ADDR x1, Lcert_covered
    mov     x2, #8
    bl      _um_layout_f23_debug_get_certificate
    LOAD_ADDR x9, Lcert_masks
    ldrb    w10, [x9]
    cmp     w10, #0x03
    mov     w11, #0x03
    mov     w12, #0x05
    csel    w10, w12, w11, eq
    strb    w10, [x9]
    mov     x0, x9
    LOAD_ADDR x1, Lcert_covered
    mov     x2, #5
    bl      _um_layout_f23_debug_validate_certificate
    cbnz    x0, Lselftest_fail_30

    // Eligibility is recomputed from SCCs: hiding an eligible occurrence or
    // assigning a nonzero mask to an SCC bridge must both fail.
    LOAD_ADDR x0, Lcert_masks
    LOAD_ADDR x1, Lcert_covered
    mov     x2, #8
    bl      _um_layout_f23_debug_get_certificate
    LOAD_ADDR x9, Lcert_covered
    strb    wzr, [x9]
    LOAD_ADDR x0, Lcert_masks
    mov     x1, x9
    mov     x2, #5
    bl      _um_layout_f23_debug_validate_certificate
    cbnz    x0, Lselftest_fail_31

    LOAD_ADDR x0, Lcert_masks
    LOAD_ADDR x1, Lcert_covered
    mov     x2, #8
    bl      _um_layout_f23_debug_get_certificate
    LOAD_ADDR x9, Lcert_masks
    mov     w10, #0x03
    strb    w10, [x9, #1]
    mov     x0, x9
    LOAD_ADDR x1, Lcert_covered
    mov     x2, #5
    bl      _um_layout_f23_debug_validate_certificate
    cbnz    x0, Lselftest_fail_32

    mov     x0, #0
    b       Lselftest_exit
Lselftest_fail_32:
    mov     x0, #32
    b       Lselftest_exit
Lselftest_fail_31:
    mov     x0, #31
    b       Lselftest_exit
Lselftest_fail_30:
    mov     x0, #30
    b       Lselftest_exit
Lselftest_fail_29:
    mov     x0, #29
    b       Lselftest_exit
Lselftest_fail_28:
    mov     x0, #28
    b       Lselftest_exit
Lselftest_fail_27:
    mov     x0, #27
    b       Lselftest_exit
Lselftest_fail_26:
    mov     x0, #26
    b       Lselftest_exit
Lselftest_fail_25:
    mov     x0, #25
    b       Lselftest_exit
Lselftest_fail_24:
    mov     x0, #24
    b       Lselftest_exit
Lselftest_fail_23:
    mov     x0, #23
    b       Lselftest_exit
Lselftest_fail_22:
    mov     x0, #22
    b       Lselftest_exit
Lselftest_fail_21:
    mov     x0, #21
    b       Lselftest_exit
Lselftest_fail_20:
    mov     x0, #20
    b       Lselftest_exit
Lselftest_fail_19:
    mov     x0, #19
    b       Lselftest_exit
Lselftest_fail_18:
    mov     x0, #18
    b       Lselftest_exit
