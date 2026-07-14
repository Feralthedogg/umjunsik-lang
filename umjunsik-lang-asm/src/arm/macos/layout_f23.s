.include "constants.inc"
.include "um_ir.inc"

.equ F23_MAX_IR,              4096
.equ F23_MAX_BLOCKS,           128
.equ F23_EDGE_SIZE,             32
.equ F23_EDGE_SRC,               0
.equ F23_EDGE_DST,               8
.equ F23_EDGE_WEIGHT,           16
.equ F23_EDGE_MASK,             24
.equ F23_EDGE_COVERED,          25
.equ F23_CUBIC_EDGE_U,           0
.equ F23_CUBIC_EDGE_V,           8
.equ F23_CUBIC_EDGE_REAL,       16
.equ F23_WEIGHT_FULL,         1024
.equ F23_WEIGHT_HALF,          512
.equ F23_FACTOR_BASELINE,       16
.equ F23_FACTOR_INSIDE,         19
.equ F23_FACTOR_OUTSIDE,        15
.equ F23_LAYER_COUNT,            8
.equ F23_PGO_HEADER_SIZE,       32
.equ F23_PGO_RECORD_SIZE,       16
.equ F23_PGO_READ_CAPACITY,   8192
.equ F23_PGO_VERSION,            2
.equ F23_FINGERPRINT_SCHEMA,     2
.equ F23_EDGE_SCHEMA,            1
.equ F23_TARGET_ABI,             1  // Darwin/AArch64
.equ F23_FINGERPRINT_FALLBACK,   0
.equ F23_FINGERPRINT_CFG,        1
.equ F23_SOLVER_BUDGET,     4194304
.equ F23_STAGE_BUDGET_EXHAUSTED, 7

.section __TEXT,__text,regular,pure_instructions
.p2align 2
.globl _um_layout_f23
.globl _um_layout_f23_last_stats
.globl _um_layout_f23_petersen_selftest
.globl _um_layout_f23_debug_get_certificate
.globl _um_layout_f23_debug_validate_certificate
.extern _um_alloc
.extern _um_memcpy
.extern _um_memset
.extern _um_read_file
.extern _um_write_file

// Allocate zero-filled storage and publish its address in one state slot.
// This macro is used only by _um_layout_f23, whose allocation fallback label
// deliberately returns the unchanged program.
.macro F23_ALLOC size_reg, state_slot
    mov     x0, \size_reg
    bl      _um_alloc
    cbz     x0, Lf23_return_original
    LOAD_ADDR x9, \state_slot
    str     x0, [x9]
.endm

// Run baseline structural ExtTSP and the verified eight-way F23 ensemble.
// x0=IR, x1=count, x2=line-to-IR map, x3=line count, x4=optional PGO input,
// x5=optional PGO template output. Returns x0=possibly new IR, x1=possibly
// new count, and x2=status. Allocation failure, unsupported CFG structure, or
// a non-improving model score is a safe no-op. Invalid PGO is a hard error.
_um_layout_f23:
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
    LOAD_ADDR x9, Lf_pgo_path
    str     x4, [x9]
    LOAD_ADDR x9, Lf_pgo_template_path
    str     x5, [x9]
    LOAD_ADDR x9, Lf_ir
    str     x19, [x9]
    LOAD_ADDR x9, Lf_count
    str     x20, [x9]
    LOAD_ADDR x9, Lf_lines
    str     x21, [x9]
    LOAD_ADDR x9, Lf_line_count
    str     x22, [x9]
    LOAD_ADDR x9, Lf_block_count
    str     xzr, [x9]
    LOAD_ADDR x9, Lf_edge_count
    str     xzr, [x9]
    LOAD_ADDR x9, Lf_covered_count
    str     xzr, [x9]
    LOAD_ADDR x9, Lf_certificate_valid
    str     xzr, [x9]
    LOAD_ADDR x9, Lp_expected_covered
    str     xzr, [x9]
    LOAD_ADDR x9, Lf_original_score
    str     xzr, [x9]
    LOAD_ADDR x9, Lf_best_score
    str     xzr, [x9]
    LOAD_ADDR x9, Lf_changed
    str     xzr, [x9]
    LOAD_ADDR x9, Lf_f23_runs
    str     xzr, [x9]
    LOAD_ADDR x9, Lf_pgo_status
    str     xzr, [x9]
    LOAD_ADDR x9, Lf_pgo_loaded
    str     xzr, [x9]
    LOAD_ADDR x9, Lf_pgo_template_written
    str     xzr, [x9]
    // One- and two-instruction programs still build a CFG so PGO templates
    // and compatibility checks remain available even when placement is moot.
    cmp     x20, #1
    b.lo    Lf23_return_original
    mov     x9, #F23_MAX_IR
    cmp     x20, x9
    b.hi    Lf23_return_unsupported

    // Instruction-sized tables are allocated before basic-block discovery.
    add     x27, x20, #1
    F23_ALLOC x27, Lf_leaders
    lsl     x28, x27, #3
    F23_ALLOC x28, Lf_instr_block
    F23_ALLOC x28, Lf_block_start
    F23_ALLOC x28, Lf_block_end
    F23_ALLOC x28, Lf_block_size
    F23_ALLOC x28, Lf_identity
    F23_ALLOC x28, Lf_candidate
    F23_ALLOC x28, Lf_best
    F23_ALLOC x28, Lf_position
    F23_ALLOC x28, Lf_succ
    F23_ALLOC x28, Lf_pred
    F23_ALLOC x27, Lf_seen
    F23_ALLOC x28, Lf_new_start
    F23_ALLOC x28, Lf_old_new
    lsl     x28, x27, #6           // At most two CFG edges per block.
    F23_ALLOC x28, Lf_edges
    lsl     x28, x27, #1
    F23_ALLOC x28, Lf_edge_used

    bl      _f23_build_cfg
    cbnz    x0, Lf23_return_unsupported
    bl      _f23_cfg_fingerprint
    LOAD_ADDR x9, Lf_cfg_fingerprint
    str     x0, [x9]

    // Template output exposes the exact identity expected by later profiles.
    LOAD_ADDR x9, Lf_pgo_template_path
    ldr     x10, [x9]
    cbz     x10, 1f
    bl      _f23_write_pgo_template
    cbnz    x0, Lf23_template_error
    LOAD_ADDR x9, Lf_pgo_template_written
    mov     x10, #1
    str     x10, [x9]
1:
    LOAD_ADDR x9, Lf_pgo_path
    ldr     x10, [x9]
    cbz     x10, 2f
    bl      _f23_load_pgo
    cbnz    x0, Lf23_profile_error
    LOAD_ADDR x9, Lf_pgo_loaded
    mov     x10, #1
    str     x10, [x9]
2:
    LOAD_ADDR x9, Lf_block_count
    ldr     x23, [x9]
    cmp     x23, #3
    b.lo    Lf23_return_original
    cmp     x23, #F23_MAX_BLOCKS
    b.hi    Lf23_return_unsupported

    // The bounded transitive-closure SCC implementation keeps this pass
    // deterministic and avoids recursion in the compiler itself.
    mul     x27, x23, x23
    F23_ALLOC x27, Lf_reach
    F23_ALLOC x23, Lf_scc
    lsl     x28, x23, #6           // Eight qword degree tables.
    F23_ALLOC x28, Lf_layer_degree

    // Proof-native provider workspace. For E CFG edges, port-ring
    // cubicization uses at most 2E vertices, 3E edges, and 9E affine bits.
    LOAD_ADDR x9, Lf_edge_count
    ldr     x24, [x9]
    lsl     x27, x24, #3
    F23_ALLOC x27, Lp_real_edges
    lsl     x27, x24, #4
    F23_ALLOC x27, Lp_port_owner
    lsl     x27, x24, #1
    F23_ALLOC x27, Lp_adj_count
    F23_ALLOC x27, Lp_t
    add     x27, x24, x24, lsl #1  // 3E
    lsl     x28, x27, #5
    F23_ALLOC x28, Lp_cubic_edges
    lsl     x28, x24, #5           // 6E qword adjacency entries.
    add     x28, x28, x28, lsr #1
    F23_ALLOC x28, Lp_cubic_adj
    F23_ALLOC x27, Lp_flow
    F23_ALLOC x27, Lp_tree_edge
    lsl     x28, x27, #3
    F23_ALLOC x28, Lp_trail
    lsl     x28, x24, #4
    F23_ALLOC x28, Lp_tree_parent
    F23_ALLOC x28, Lp_tree_parent_edge
    F23_ALLOC x28, Lp_tree_order
    lsl     x28, x24, #1
    F23_ALLOC x28, Lp_tree_seen
    mov     x9, #9
    mul     x27, x24, x9           // 9E affine variables at maximum.
    add     x28, x27, #8
    F23_ALLOC x28, Lp_solution
    lsl     x28, x28, #3
    F23_ALLOC x28, Lp_pivot_cols
    add     x10, x27, #1
    add     x10, x10, #63
    lsr     x10, x10, #6           // Maximum matrix qwords per row.
    add     x11, x27, #3
    mul     x28, x10, x11
    lsl     x28, x28, #3
    F23_ALLOC x28, Lp_matrix

    bl      _f23_make_certificate

    // Identity is the current layout and therefore the semantic fallback.
    LOAD_ADDR x9, Lf_identity
    ldr     x24, [x9]
    LOAD_ADDR x9, Lf_best
    ldr     x25, [x9]
    mov     x26, #0
Lf23_identity_loop:
    cmp     x26, x23
    b.hs    Lf23_identity_done
    str     x26, [x24, x26, lsl #3]
    str     x26, [x25, x26, lsl #3]
    add     x26, x26, #1
    b       Lf23_identity_loop
Lf23_identity_done:
    mov     x0, x24
    bl      _f23_score_order
    LOAD_ADDR x9, Lf_original_score
    str     x0, [x9]
    LOAD_ADDR x9, Lf_best_score
    str     x0, [x9]
    LOAD_ADDR x9, Lf_changed
    str     xzr, [x9]

    // The unperturbed greedy chain layout is the local ExtTSP baseline.
    mov     x0, #-1
    bl      _f23_greedy_order
    LOAD_ADDR x9, Lf_candidate
    ldr     x0, [x9]
    bl      _f23_consider_candidate

    // An exact 2-of-8 certificate is required before any centered run.
    LOAD_ADDR x9, Lf_covered_count
    ldr     x10, [x9]
    cbz     x10, Lf23_candidates_done
    mov     x26, #0
Lf23_candidate_loop:
    cmp     x26, #F23_LAYER_COUNT
    b.hs    Lf23_candidates_done
    mov     x0, x26
    bl      _f23_greedy_order
    LOAD_ADDR x9, Lf_f23_runs
    ldr     x10, [x9]
    add     x10, x10, #1
    str     x10, [x9]
    LOAD_ADDR x9, Lf_candidate
    ldr     x0, [x9]
    bl      _f23_consider_candidate
    add     x26, x26, #1
    b       Lf23_candidate_loop

Lf23_candidates_done:
    LOAD_ADDR x9, Lf_changed
    ldr     x10, [x9]
    cbz     x10, Lf23_return_original
    LOAD_ADDR x9, Lf_best
    ldr     x0, [x9]
    bl      _f23_verify_order
    cbz     x0, Lf23_return_original
    LOAD_ADDR x9, Lf_best
    ldr     x0, [x9]
    bl      _f23_score_order
    LOAD_ADDR x9, Lf_original_score
    ldr     x10, [x9]
    cmp     x0, x10
    b.ls    Lf23_return_original
    bl      _f23_rebuild_ir
    b       Lf23_return

// Unsupported/oversize CFGs deliberately bypass placement and runtime edge
// instrumentation, but automatic PGO still requires a compatible sidecar.
// Publish or validate a zero-edge profile keyed by the complete semantic IR,
// then return the original stream.  This keeps the compiler's unconditional
// runtime-PGO preparation on the safe no-op path.
Lf23_return_unsupported:
    bl      _f23_clear_pgo_markers
    LOAD_ADDR x9, Lf_edge_count
    str     xzr, [x9]
    LOAD_ADDR x9, Lf_covered_count
    str     xzr, [x9]
    LOAD_ADDR x9, Lp_expected_covered
    str     xzr, [x9]
    bl      _f23_fallback_fingerprint
    LOAD_ADDR x9, Lf_cfg_fingerprint
    str     x0, [x9]
    LOAD_ADDR x9, Lf_pgo_template_path
    ldr     x10, [x9]
    cbz     x10, 3f
    bl      _f23_write_pgo_template
    cbnz    x0, Lf23_template_error
    LOAD_ADDR x9, Lf_pgo_template_written
    mov     x10, #1
    str     x10, [x9]
3:
    LOAD_ADDR x9, Lf_pgo_path
    ldr     x10, [x9]
    cbz     x10, Lf23_return_original
    bl      _f23_load_pgo
    cbnz    x0, Lf23_profile_error
    LOAD_ADDR x9, Lf_pgo_loaded
    mov     x10, #1
    str     x10, [x9]

Lf23_return_original:
    mov     x0, x19
    mov     x1, x20
    b       Lf23_return
Lf23_profile_error:
    LOAD_ADDR x9, Lf_pgo_status
    mov     x10, #1
    str     x10, [x9]
    mov     x0, x19
    mov     x1, x20
    b       Lf23_return
Lf23_template_error:
    LOAD_ADDR x9, Lf_pgo_status
    mov     x10, #2
    str     x10, [x9]
    mov     x0, x19
    mov     x1, x20
Lf23_return:
    LOAD_ADDR x9, Lf_pgo_status
    ldr     x2, [x9]
    ldp     x27, x28, [sp], #16
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Fold one 64-bit little-endian word into an FNV-1a accumulator.
// x0=hash, x1=value; returns x0=updated hash.
_f23_hash_u64:
    LOAD_X  x3, 1099511628211
    mov     x2, #8
1:
    and     x4, x1, #0xff
    eor     x0, x0, x4
    mul     x0, x0, x3
    lsr     x1, x1, #8
    subs    x2, x2, #1
    b.ne    1b
    ret

// Remove any partially installed edge indices before returning an unsupported
// stream to native code generation with a zero-edge sidecar.
_f23_clear_pgo_markers:
    LOAD_ADDR x9, Lf_ir
    ldr     x10, [x9]
    LOAD_ADDR x9, Lf_count
    ldr     x11, [x9]
    mov     x12, #0
1:
    cmp     x12, x11
    b.hs    2f
    add     x13, x10, x12, lsl #5
    str     xzr, [x13, #UMIR_PGO_EDGE0_OFFSET]
    str     xzr, [x13, #UMIR_PGO_EDGE1_OFFSET]
    add     x12, x12, #1
    b       1b
2:
    ret

// Hash the canonical optimized, pre-layout IR identity shared by regular CFG
// and uninstrumented fallback profiles. Source lines are diagnostic metadata.
// Operand 1/2 are layout-owned PGO markers and are folded as canonical zeroes.
_f23_semantic_ir_fingerprint:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    LOAD_X  x19, 14695981039346656037
    LOAD_X  x1, 0x554d495250474f32
    mov     x0, x19
    bl      _f23_hash_u64
    mov     x19, x0
    mov     x1, #F23_FINGERPRINT_SCHEMA
    mov     x0, x19
    bl      _f23_hash_u64
    mov     x19, x0
    mov     x1, #F23_PGO_VERSION
    mov     x0, x19
    bl      _f23_hash_u64
    mov     x19, x0
    mov     x1, #UMIR_SCHEMA_VERSION
    mov     x0, x19
    bl      _f23_hash_u64
    mov     x19, x0
    mov     x1, #F23_EDGE_SCHEMA
    mov     x0, x19
    bl      _f23_hash_u64
    mov     x19, x0
    mov     x1, #F23_TARGET_ABI
    mov     x0, x19
    bl      _f23_hash_u64
    mov     x19, x0
    mov     x1, #UMIR_INSTRUCTION_SIZE
    mov     x0, x19
    bl      _f23_hash_u64
    mov     x19, x0
    LOAD_ADDR x9, Lf_count
    ldr     x20, [x9]
    mov     x0, x19
    mov     x1, x20
    bl      _f23_hash_u64
    mov     x19, x0
    LOAD_ADDR x9, Lf_ir
    ldr     x21, [x9]
    mov     x22, #0
1:
    cmp     x22, x20
    b.hs    2f
    mov     x0, x19
    mov     x1, x22
    bl      _f23_hash_u64
    mov     x19, x0
    add     x9, x21, x22, lsl #5
    ldr     w23, [x9, #UMIR_OPCODE_OFFSET]
    mov     x1, x23
    mov     x0, x19
    bl      _f23_hash_u64
    mov     x19, x0
    // Canonicalize the otherwise reserved operand slot to zero.  Only these
    // opcodes give operand 0 semantic meaning before late layout.
    mov     x1, #0
    cmp     w23, #UMIR_CONST
    b.eq    3f
    cmp     w23, #UMIR_LOAD
    b.eq    3f
    cmp     w23, #UMIR_STORE
    b.eq    3f
    cmp     w23, #UMIR_JUMP
    b.eq    3f
    cmp     w23, #UMIR_JUMP_IR
    b.eq    3f
    cmp     w23, #UMIR_SKIP_NONZERO
    b.eq    3f
    cmp     w23, #UMIR_SKIP_ZERO
    b.eq    3f
    cmp     w23, #UMIR_SHL
    b.eq    3f
    cmp     w23, #UMIR_ADD_CONST
    b.eq    3f
    cmp     w23, #UMIR_MUL_CONST
    b.ne    4f
3:
    add     x9, x21, x22, lsl #5
    ldr     x1, [x9, #UMIR_OPERAND0_OFFSET]
4:
    mov     x0, x19
    bl      _f23_hash_u64
    mov     x19, x0
    // Fold both reserved operands explicitly so the v2 record has a fixed
    // five-word shape without depending on installed edge-marker values.
    mov     x1, #0
    mov     x0, x19
    bl      _f23_hash_u64
    mov     x19, x0
    mov     x1, #0
    mov     x0, x19
    bl      _f23_hash_u64
    mov     x19, x0
    add     x22, x22, #1
    b       1b
2:
    mov     x0, x19
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Complete the zero-edge fallback identity with its mode and empty CFG shape.
_f23_fallback_fingerprint:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    bl      _f23_semantic_ir_fingerprint
    mov     x1, #F23_FINGERPRINT_FALLBACK
    bl      _f23_hash_u64
    mov     x1, #0                  // block count
    bl      _f23_hash_u64
    mov     x1, #0                  // edge count
    bl      _f23_hash_u64
    ldp     x29, x30, [sp], #16
    ret

// Hash the optimized pre-layout CFG identity. Static or PGO weights are
// intentionally excluded; block boundaries, sizes, terminators, and every
// directed edge occurrence define compatibility.
_f23_cfg_fingerprint:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    stp     x25, x26, [sp, #-16]!
    bl      _f23_semantic_ir_fingerprint
    mov     x19, x0
    mov     x1, #F23_FINGERPRINT_CFG
    mov     x0, x19
    bl      _f23_hash_u64
    mov     x19, x0
    LOAD_ADDR x9, Lf_block_count
    ldr     x20, [x9]
    mov     x0, x19
    mov     x1, x20
    bl      _f23_hash_u64
    mov     x19, x0
    LOAD_ADDR x9, Lf_edge_count
    ldr     x21, [x9]
    mov     x0, x19
    mov     x1, x21
    bl      _f23_hash_u64
    mov     x19, x0
    LOAD_ADDR x9, Lf_block_start
    ldr     x22, [x9]
    LOAD_ADDR x9, Lf_block_end
    ldr     x23, [x9]
    LOAD_ADDR x9, Lf_block_size
    ldr     x24, [x9]
    LOAD_ADDR x9, Lf_ir
    ldr     x25, [x9]
    mov     x26, #0
1:
    cmp     x26, x20
    b.hs    3f
    mov     x0, x19
    mov     x1, x26
    bl      _f23_hash_u64
    mov     x19, x0
    ldr     x1, [x22, x26, lsl #3]
    mov     x0, x19
    bl      _f23_hash_u64
    mov     x19, x0
    ldr     x1, [x23, x26, lsl #3]
    mov     x0, x19
    bl      _f23_hash_u64
    mov     x19, x0
    ldr     x1, [x24, x26, lsl #3]
    mov     x0, x19
    bl      _f23_hash_u64
    mov     x19, x0
    ldr     x9, [x23, x26, lsl #3]
    sub     x9, x9, #1
    add     x9, x25, x9, lsl #5
    ldr     w1, [x9]
    mov     x0, x19
    bl      _f23_hash_u64
    mov     x19, x0
    add     x26, x26, #1
    b       1b
3:
    LOAD_ADDR x9, Lf_edges
    ldr     x22, [x9]
    mov     x23, #0
4:
    cmp     x23, x21
    b.hs    5f
    mov     x0, x19
    mov     x1, x23
    bl      _f23_hash_u64
    mov     x19, x0
    add     x24, x22, x23, lsl #5
    ldr     x1, [x24, #F23_EDGE_SRC]
    mov     x0, x19
    bl      _f23_hash_u64
    mov     x19, x0
    ldr     x1, [x24, #F23_EDGE_DST]
    mov     x0, x19
    bl      _f23_hash_u64
    mov     x19, x0
    add     x23, x23, #1
    b       4b
5:
    mov     x0, x19
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Write a complete version-two PGO template with zero runtime counts.
// The record order is exactly the directed occurrence order in Lf_edges.
_f23_write_pgo_template:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    LOAD_ADDR x9, Lf_edge_count
    ldr     x19, [x9]
    lsl     x20, x19, #4
    add     x20, x20, #F23_PGO_HEADER_SIZE
    mov     x0, x20
    bl      _um_alloc
    cbz     x0, 4f
    mov     x21, x0
    LOAD_X  x9, 0x0034364f47504d55
    str     x9, [x21]
    mov     w9, #F23_PGO_VERSION
    str     w9, [x21, #8]
    mov     w9, #F23_PGO_HEADER_SIZE
    str     w9, [x21, #12]
    LOAD_ADDR x9, Lf_cfg_fingerprint
    ldr     x10, [x9]
    str     x10, [x21, #16]
    str     w19, [x21, #24]
    mov     w9, #F23_PGO_RECORD_SIZE
    str     w9, [x21, #28]
    LOAD_ADDR x9, Lf_edges
    ldr     x22, [x9]
    mov     x23, #0
1:
    cmp     x23, x19
    b.hs    2f
    add     x9, x21, #F23_PGO_HEADER_SIZE
    add     x9, x9, x23, lsl #4
    str     w23, [x9]
    str     wzr, [x9, #4]
    str     xzr, [x9, #8]
    add     x23, x23, #1
    b       1b
2:
    LOAD_ADDR x9, Lf_pgo_template_path
    ldr     x0, [x9]
    mov     x1, x21
    mov     x2, x20
    mov     x3, #420
    bl      _um_write_file
    b       5f
4:
    mov     x0, #1
5:
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Validate and install a version-two PGO profile. Counts are bounded so all
// centered products and complete ExtTSP scores remain within unsigned 64-bit.
_f23_load_pgo:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    LOAD_ADDR x9, Lf_pgo_path
    ldr     x0, [x9]
    mov     x1, #F23_PGO_READ_CAPACITY
    bl      _um_read_file
    cbz     x0, 8f
    mov     x19, x0
    mov     x20, x1
    cmp     x20, #F23_PGO_HEADER_SIZE
    b.lo    8f
    ldr     x9, [x19]
    LOAD_X  x10, 0x0034364f47504d55
    cmp     x9, x10
    b.ne    8f
    ldr     w9, [x19, #8]
    cmp     w9, #F23_PGO_VERSION
    b.ne    8f
    ldr     w9, [x19, #12]
    cmp     w9, #F23_PGO_HEADER_SIZE
    b.ne    8f
    ldr     w9, [x19, #28]
    cmp     w9, #F23_PGO_RECORD_SIZE
    b.ne    8f
    LOAD_ADDR x9, Lf_cfg_fingerprint
    ldr     x9, [x9]
    ldr     x10, [x19, #16]
    cmp     x9, x10
    b.ne    8f
    LOAD_ADDR x9, Lf_edge_count
    ldr     x21, [x9]
    ldr     w10, [x19, #24]
    cmp     x21, x10
    b.ne    8f
    lsl     x9, x21, #4
    add     x9, x9, #F23_PGO_HEADER_SIZE
    cmp     x20, x9
    b.ne    8f
    LOAD_ADDR x9, Lf_edges
    ldr     x22, [x9]
    mov     x23, #0
    mov     x20, #0
    LOAD_X  x24, 0x000000ffffffffff
1:
    cmp     x23, x21
    b.hs    7f
    add     x9, x19, #F23_PGO_HEADER_SIZE
    add     x9, x9, x23, lsl #4
    ldr     w10, [x9]
    cmp     x10, x23
    b.ne    8f
    ldr     w10, [x9, #4]
    cbnz    w10, 8f
    ldr     x10, [x9, #8]
    cmp     x10, x24
    b.hi    8f
    orr     x20, x20, x10
    add     x23, x23, #1
    b       1b
7:
    cbz     x20, 10f
    mov     x23, #0
11:
    cmp     x23, x21
    b.hs    10f
    add     x9, x19, #F23_PGO_HEADER_SIZE
    add     x9, x9, x23, lsl #4
    ldr     x10, [x9, #8]
    add     x11, x22, x23, lsl #5
    str     x10, [x11, #F23_EDGE_WEIGHT]
    add     x23, x23, #1
    b       11b
10:
    mov     x0, #0
    b       9f
8:
    mov     x0, #1
9:
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Return the last bounded-layout run's structural counters for assembly-only
// regression tests: x0=blocks, x1=edges, x2=covered edges, x3=current score,
// x4=best score, x5=whether a strictly better order was found, x6=number of
// centered candidates actually generated, x7=certificate construction stage.
_um_layout_f23_last_stats:
    LOAD_ADDR x9, Lf_block_count
    ldr     x0, [x9]
    LOAD_ADDR x9, Lf_edge_count
    ldr     x1, [x9]
    LOAD_ADDR x9, Lf_covered_count
    ldr     x2, [x9]
    LOAD_ADDR x9, Lf_original_score
    ldr     x3, [x9]
    LOAD_ADDR x9, Lf_best_score
    ldr     x4, [x9]
    LOAD_ADDR x9, Lf_changed
    ldr     x5, [x9]
    LOAD_ADDR x9, Lf_f23_runs
    ldr     x6, [x9]
    LOAD_ADDR x9, Lp_stage
    ldr     x7, [x9]
    ret

// Return a conservative ARM64 byte-size estimate for one Um IR opcode.
// The score is structural: candidates and the baseline use the same estimate.
_f23_opcode_size:
    cmp     w0, #UMIR_CONST
    b.eq    1f
    cmp     w0, #UMIR_ADD
    b.eq    2f
    cmp     w0, #UMIR_MUL
    b.eq    2f
    cmp     w0, #UMIR_NEG
    b.eq    3f
    cmp     w0, #UMIR_SHL
    b.eq    1f
    cmp     w0, #UMIR_ADD_CONST
    b.eq    1f
    cmp     w0, #UMIR_MUL_CONST
    b.eq    4f
    cmp     w0, #UMIR_DROP
    b.eq    5f
    cmp     w0, #UMIR_ZERO
    b.eq    5f
    cmp     w0, #UMIR_JUMP_IR
    b.eq    5f
    cmp     w0, #UMIR_JUMP
    b.eq    5f
    mov     x0, #8
    ret
1:
    mov     x0, #20
    ret
2:
    mov     x0, #16
    ret
3:
    mov     x0, #12
    ret
4:
    mov     x0, #28
    ret
5:
    mov     x0, #4
    ret

// Build basic blocks, preserve parallel edge identity, and assign static edge
// counts. A full edge gets 1024 units; each arm of a conditional gets 512.
_f23_build_cfg:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    stp     x25, x26, [sp, #-16]!
    stp     x27, x28, [sp, #-16]!
    LOAD_ADDR x9, Lf_ir
    ldr     x19, [x9]
    LOAD_ADDR x9, Lf_count
    ldr     x20, [x9]
    LOAD_ADDR x9, Lf_leaders
    ldr     x21, [x9]
    mov     w9, #1
    strb    w9, [x21]
    mov     x22, #0
Lf23_leader_scan:
    cmp     x22, x20
    b.hs    Lf23_enumerate_blocks
    add     x23, x19, x22, lsl #5
    str     xzr, [x23, #UMIR_PGO_EDGE0_OFFSET]
    str     xzr, [x23, #UMIR_PGO_EDGE1_OFFSET]
    ldr     w24, [x23]
    cmp     w24, #UMIR_JUMP
    b.eq    Lf23_cfg_unsupported
    cmp     w24, #UMIR_JUMP_IR
    b.eq    Lf23_mark_branch
    cmp     w24, #UMIR_SKIP_NONZERO
    b.eq    Lf23_mark_branch
    cmp     w24, #UMIR_SKIP_ZERO
    b.eq    Lf23_mark_branch
    cmp     w24, #UMIR_EXIT
    b.ne    Lf23_leader_next
    b       Lf23_mark_after
Lf23_mark_branch:
    ldr     x25, [x23, #UMIR_OPERAND0_OFFSET]
    cmp     x25, x20
    b.hs    Lf23_cfg_unsupported
    mov     w9, #1
    strb    w9, [x21, x25]
Lf23_mark_after:
    add     x25, x22, #1
    cmp     x25, x20
    b.hs    Lf23_leader_next
    mov     w9, #1
    strb    w9, [x21, x25]
Lf23_leader_next:
    add     x22, x22, #1
    b       Lf23_leader_scan

Lf23_enumerate_blocks:
    LOAD_ADDR x9, Lf_block_start
    ldr     x23, [x9]
    mov     x24, #0
    mov     x22, #0
1:
    cmp     x22, x20
    b.hs    2f
    ldrb    w9, [x21, x22]
    cbz     w9, 3f
    str     x22, [x23, x24, lsl #3]
    add     x24, x24, #1
    cmp     x24, #F23_MAX_BLOCKS
    b.hi    Lf23_cfg_unsupported
3:
    add     x22, x22, #1
    b       1b
2:
    LOAD_ADDR x9, Lf_block_count
    str     x24, [x9]
    cmp     x24, #1
    b.lo    Lf23_cfg_unsupported
    LOAD_ADDR x9, Lf_block_end
    ldr     x25, [x9]
    LOAD_ADDR x9, Lf_instr_block
    ldr     x26, [x9]
    LOAD_ADDR x9, Lf_block_size
    ldr     x27, [x9]
    mov     x28, #0
Lf23_block_metadata:
    cmp     x28, x24
    b.hs    Lf23_build_edges
    ldr     x21, [x23, x28, lsl #3]
    add     x9, x28, #1
    cmp     x9, x24
    b.hs    4f
    ldr     x22, [x23, x9, lsl #3]
    b       5f
4:
    mov     x22, x20
5:
    str     x22, [x25, x28, lsl #3]
    mov     x9, x21
    mov     x10, #0
6:
    cmp     x9, x22
    b.hs    7f
    str     x28, [x26, x9, lsl #3]
    add     x11, x19, x9, lsl #5
    ldr     w0, [x11]
    bl      _f23_opcode_size
    add     x10, x10, x0
    add     x9, x9, #1
    b       6b
7:
    cmp     x10, #1
    csel    x10, x10, xzr, hi
    cbnz    x10, 8f
    mov     x10, #1
8:
    str     x10, [x27, x28, lsl #3]
    add     x28, x28, #1
    b       Lf23_block_metadata

Lf23_build_edges:
    LOAD_ADDR x9, Lf_edge_count
    str     xzr, [x9]
    mov     x28, #0
Lf23_edge_block_loop:
    cmp     x28, x24
    b.hs    Lf23_cfg_success
    ldr     x21, [x25, x28, lsl #3]
    cbz     x21, Lf23_cfg_unsupported
    sub     x21, x21, #1
    add     x22, x19, x21, lsl #5
    ldr     w9, [x22]
    cmp     w9, #UMIR_EXIT
    b.eq    Lf23_edge_next_block
    cmp     w9, #UMIR_JUMP_IR
    b.eq    Lf23_edge_jump
    cmp     w9, #UMIR_SKIP_NONZERO
    b.eq    Lf23_edge_skip
    cmp     w9, #UMIR_SKIP_ZERO
    b.eq    Lf23_edge_skip
    add     x10, x28, #1
    cmp     x10, x24
    b.hs    Lf23_edge_next_block
    mov     x0, x28
    mov     x1, x10
    mov     x2, #F23_WEIGHT_FULL
    bl      _f23_add_edge
    b       Lf23_edge_next_block
Lf23_edge_jump:
    ldr     x10, [x22, #UMIR_OPERAND0_OFFSET]
    ldr     x1, [x26, x10, lsl #3]
    mov     x0, x28
    mov     x2, #F23_WEIGHT_FULL
    bl      _f23_add_edge
    b       Lf23_edge_next_block
Lf23_edge_skip:
    ldr     x10, [x22, #UMIR_OPERAND0_OFFSET]
    ldr     x1, [x26, x10, lsl #3]
    mov     x0, x28
    mov     x2, #F23_WEIGHT_HALF
    bl      _f23_add_edge
    add     x1, x28, #1
    cmp     x1, x24
    b.hs    Lf23_cfg_unsupported
    mov     x0, x28
    mov     x2, #F23_WEIGHT_HALF
    bl      _f23_add_edge
Lf23_edge_next_block:
    add     x28, x28, #1
    b       Lf23_edge_block_loop

Lf23_cfg_success:
    mov     x0, #0
    b       Lf23_cfg_return
Lf23_cfg_unsupported:
    mov     x0, #1
Lf23_cfg_return:
    ldp     x27, x28, [sp], #16
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Append one directed edge without coalescing parallel occurrences.
_f23_add_edge:
    LOAD_ADDR x9, Lf_edge_count
    ldr     x10, [x9]
    LOAD_ADDR x11, Lf_edges
    ldr     x11, [x11]
    add     x11, x11, x10, lsl #5
    str     x0, [x11, #F23_EDGE_SRC]
    str     x1, [x11, #F23_EDGE_DST]
    str     x2, [x11, #F23_EDGE_WEIGHT]
    LOAD_ADDR x12, Lf_block_end
    ldr     x12, [x12]
    ldr     x13, [x12, x0, lsl #3]
    sub     x13, x13, #1
    LOAD_ADDR x12, Lf_ir
    ldr     x12, [x12]
    add     x12, x12, x13, lsl #5
    add     x13, x10, #1
    ldr     x14, [x12, #UMIR_PGO_EDGE0_OFFSET]
    cbnz    x14, 1f
    str     x13, [x12, #UMIR_PGO_EDGE0_OFFSET]
    b       2f
1:
    str     x13, [x12, #UMIR_PGO_EDGE1_OFFSET]
2:
    add     x10, x10, #1
    str     x10, [x9]
    ret

// Consume deterministic abstract operations from the certificate-wide
// budget. x0=cost, returns one when admitted. Exhaustion is sticky and marks
// the provider stage so the caller can fail closed without consulting time.
_p_budget_consume:
    LOAD_ADDR x9, Lp_solver_budget
    ldr     x10, [x9]
    cmp     x10, x0
    b.lo    1f
    sub     x10, x10, x0
    str     x10, [x9]
    mov     x0, #1
    ret
1:
    str     xzr, [x9]
    LOAD_ADDR x9, Lp_solver_exhausted
    mov     x10, #1
    str     x10, [x9]
    LOAD_ADDR x9, Lp_stage
    mov     x10, #F23_STAGE_BUDGET_EXHAUSTED
    str     x10, [x9]
    mov     x0, #0
    ret

// Compute SCCs, construct proof-native certificates for every internal edge,
// and verify exact-two multiplicity plus even projected layer degree.
_f23_make_certificate:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    stp     x25, x26, [sp, #-16]!
    stp     x27, x28, [sp, #-16]!
    LOAD_ADDR x9, Lf_block_count
    ldr     x19, [x9]
    LOAD_ADDR x9, Lf_edge_count
    ldr     x20, [x9]
    LOAD_ADDR x9, Lf_edges
    ldr     x21, [x9]
    LOAD_ADDR x9, Lf_reach
    ldr     x22, [x9]

    // One shared budget covers closure, every component's flow search, and
    // affine elimination. Precharging bounded loop work makes the upper bound
    // independent of wall clock speed and input-specific search luck.
    LOAD_ADDR x9, Lp_solver_budget
    mov     x10, #F23_SOLVER_BUDGET
    str     x10, [x9]
    LOAD_ADDR x9, Lp_solver_exhausted
    str     xzr, [x9]
    mul     x0, x19, x19
    mul     x0, x0, x19
    add     x0, x0, x20
    bl      _p_budget_consume
    cbz     x0, Lf23_certificate_invalid

    // Reflexive directed reachability and every distinct edge occurrence.
    mov     x23, #0
1:
    cmp     x23, x19
    b.hs    2f
    madd    x9, x23, x19, x23
    mov     w10, #1
    strb    w10, [x22, x9]
    add     x23, x23, #1
    b       1b
2:
    mov     x23, #0
3:
    cmp     x23, x20
    b.hs    4f
    add     x9, x21, x23, lsl #5
    ldr     x10, [x9, #F23_EDGE_SRC]
    ldr     x11, [x9, #F23_EDGE_DST]
    madd    x12, x10, x19, x11
    mov     w13, #1
    strb    w13, [x22, x12]
    add     x23, x23, #1
    b       3b

    // Warshall closure, skipping rows that cannot reach the pivot.
4:
    mov     x23, #0                 // k
Lf23_warshall_k:
    cmp     x23, x19
    b.hs    Lf23_assign_scc
    mul     x24, x23, x19           // k row
    mov     x25, #0                 // i
Lf23_warshall_i:
    cmp     x25, x19
    b.hs    Lf23_warshall_next_k
    madd    x9, x25, x19, x23
    ldrb    w10, [x22, x9]
    cbz     w10, Lf23_warshall_next_i
    mul     x26, x25, x19
    mov     x27, #0                 // j
Lf23_warshall_j:
    cmp     x27, x19
    b.hs    Lf23_warshall_next_i
    add     x9, x24, x27
    ldrb    w10, [x22, x9]
    cbz     w10, 5f
    add     x9, x26, x27
    strb    w10, [x22, x9]
5:
    add     x27, x27, #1
    b       Lf23_warshall_j
Lf23_warshall_next_i:
    add     x25, x25, #1
    b       Lf23_warshall_i
Lf23_warshall_next_k:
    add     x23, x23, #1
    b       Lf23_warshall_k

Lf23_assign_scc:
    LOAD_ADDR x9, Lf_scc
    ldr     x23, [x9]
    mov     x0, x23
    mov     x1, #255
    mov     x2, x19
    bl      _um_memset
    mov     x24, #0                 // component id
    mov     x25, #0                 // root
6:
    cmp     x25, x19
    b.hs    Lf23_scc_done
    ldrb    w9, [x23, x25]
    cmp     w9, #255
    b.ne    9f
    mov     x26, #0
7:
    cmp     x26, x19
    b.hs    8f
    madd    x9, x25, x19, x26
    ldrb    w10, [x22, x9]
    cbz     w10, 10f
    madd    x9, x26, x19, x25
    ldrb    w10, [x22, x9]
    cbz     w10, 10f
    strb    w24, [x23, x26]
10:
    add     x26, x26, #1
    b       7b
8:
    add     x24, x24, #1
9:
    add     x25, x25, #1
    b       6b
Lf23_scc_done:
    LOAD_ADDR x9, Lf_scc_count
    str     x24, [x9]
    LOAD_ADDR x9, Lf_covered_count
    str     xzr, [x9]

    // Build a loopless bridgeless cubic port graph for every nontrivial SCC,
    // solve the proof's F2^3 affine compatibility equations, and project the
    // resulting exact layer pairs back to the real directed CFG edges.
    mov     x25, #0                 // component id
Lf23_component_loop:
    cmp     x25, x24
    b.hs    Lf23_verify_certificate
    mov     x0, x25
    bl      _p_build_and_project_component
    cbz     x0, Lf23_certificate_invalid
    add     x25, x25, #1
    b       Lf23_component_loop

Lf23_verify_certificate:
    // Validate against independently derived SCC eligibility.  Neither the
    // provider's covered bits nor its expected-count accumulator are trusted.
    mov     x0, #0                  // use masks stored in the edge records
    mov     x1, #0                  // use covered bits stored in the records
    mov     x2, x20
    bl      _f23_validate_certificate
    cbz     x0, Lf23_certificate_invalid
    LOAD_ADDR x9, Lf_covered_count
    str     x1, [x9]                // publish only the recomputed count
    LOAD_ADDR x9, Lf_certificate_valid
    mov     x10, #1
    str     x10, [x9]

Lf23_certificate_done:
    b       Lf23_certificate_return
Lf23_certificate_invalid:
    // A malformed internal certificate is never consumed by layout search.
    LOAD_ADDR x9, Lf_covered_count
    str     xzr, [x9]
    LOAD_ADDR x9, Lf_certificate_valid
    str     xzr, [x9]
    mov     x25, #0
34:
    cmp     x25, x20
    b.hs    Lf23_certificate_return
    add     x26, x21, x25, lsl #5
    strb    wzr, [x26, #F23_EDGE_MASK]
    strb    wzr, [x26, #F23_EDGE_COVERED]
    add     x25, x25, #1
    b       34b
Lf23_certificate_return:
    ldp     x27, x28, [sp], #16
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Validate one certificate projection without trusting provider bookkeeping.
// x0=optional byte mask array, x1=optional byte covered array, x2=edge count.
// Passing both arrays as zero validates the live edge records.  Returns x0=1
// and x1=the independently recomputed covered count, or x0=x1=0 on failure.
// SCC labels and immutable occurrence endpoints are taken from the last CFG.
_f23_validate_certificate:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    stp     x25, x26, [sp, #-16]!
    stp     x27, x28, [sp, #-16]!
    mov     x19, x0                 // optional masks
    mov     x20, x1                 // optional covered bits
    mov     x21, x2
    orr     x9, x19, x20
    cbz     x9, Lf23_validate_state
    cbz     x19, Lf23_validate_invalid
    cbz     x20, Lf23_validate_invalid

Lf23_validate_state:
    LOAD_ADDR x9, Lf_block_count
    ldr     x22, [x9]
    cbz     x22, Lf23_validate_invalid
    LOAD_ADDR x9, Lf_edge_count
    ldr     x23, [x9]
    cmp     x21, x23
    b.ne    Lf23_validate_invalid
    LOAD_ADDR x9, Lf_scc_count
    ldr     x21, [x9]
    cbz     x21, Lf23_validate_invalid
    LOAD_ADDR x9, Lf_edges
    ldr     x24, [x9]
    cbz     x24, Lf23_validate_invalid
    LOAD_ADDR x9, Lf_scc
    ldr     x25, [x9]
    cbz     x25, Lf23_validate_invalid
    LOAD_ADDR x9, Lf_layer_degree
    ldr     x26, [x9]
    cbz     x26, Lf23_validate_invalid
    mov     x0, x26
    mov     x1, #0
    lsl     x2, x22, #6            // 8 layers * blocks * sizeof(qword)
    bl      _um_memset
    mov     x27, #0
    mov     x28, #0

Lf23_validate_edge:
    cmp     x27, x23
    b.hs    Lf23_validate_parity
    add     x8, x24, x27, lsl #5
    ldr     x9, [x8, #F23_EDGE_SRC]
    ldr     x10, [x8, #F23_EDGE_DST]
    cmp     x9, x22
    b.hs    Lf23_validate_invalid
    cmp     x10, x22
    b.hs    Lf23_validate_invalid
    ldrb    w11, [x25, x9]
    ldrb    w12, [x25, x10]
    cmp     x11, x21
    b.hs    Lf23_validate_invalid
    cmp     x12, x21
    b.hs    Lf23_validate_invalid
    cmp     x11, x12
    cset    x13, eq                 // SCC-derived eligibility
    cbz     x19, Lf23_validate_live_fields
    ldrb    w14, [x19, x27]
    ldrb    w15, [x20, x27]
    b       Lf23_validate_fields_ready
Lf23_validate_live_fields:
    ldrb    w14, [x8, #F23_EDGE_MASK]
    ldrb    w15, [x8, #F23_EDGE_COVERED]
Lf23_validate_fields_ready:
    cmp     x15, x13               // covered iff endpoints share an SCC
    b.ne    Lf23_validate_invalid
    cbnz    x13, Lf23_validate_eligible
    cbnz    x14, Lf23_validate_invalid
    b       Lf23_validate_next_edge

Lf23_validate_eligible:
    mov     x16, x14
    mov     x17, #0
Lf23_validate_popcount:
    cbz     x16, Lf23_validate_popcount_done
    and     x12, x16, #1
    add     x17, x17, x12
    lsr     x16, x16, #1
    b       Lf23_validate_popcount
Lf23_validate_popcount_done:
    cmp     x17, #2
    b.ne    Lf23_validate_invalid
    add     x28, x28, #1
    mov     x11, #0
Lf23_validate_layer:
    cmp     x11, #F23_LAYER_COUNT
    b.hs    Lf23_validate_next_edge
    mov     x12, #1
    lsl     x12, x12, x11
    tst     x14, x12
    b.eq    Lf23_validate_next_layer
    mul     x12, x11, x22
    add     x13, x12, x9
    ldr     x16, [x26, x13, lsl #3]
    add     x16, x16, #1
    str     x16, [x26, x13, lsl #3]
    add     x13, x12, x10
    ldr     x16, [x26, x13, lsl #3]
    add     x16, x16, #1
    str     x16, [x26, x13, lsl #3]
Lf23_validate_next_layer:
    add     x11, x11, #1
    b       Lf23_validate_layer

Lf23_validate_next_edge:
    add     x27, x27, #1
    b       Lf23_validate_edge

Lf23_validate_parity:
    mov     x27, #0
    lsl     x9, x22, #3            // qwords in the layer-degree table
Lf23_validate_parity_loop:
    cmp     x27, x9
    b.hs    Lf23_validate_valid
    ldr     x10, [x26, x27, lsl #3]
    tbnz    x10, #0, Lf23_validate_invalid
    add     x27, x27, #1
    b       Lf23_validate_parity_loop

Lf23_validate_valid:
    mov     x0, #1
    mov     x1, x28
    b       Lf23_validate_return
Lf23_validate_invalid:
    mov     x0, #0
    mov     x1, #0
Lf23_validate_return:
    ldp     x27, x28, [sp], #16
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Copy the last accepted certificate into caller-owned byte arrays.  x0 and
// x1 are mask/covered destinations and x2 is capacity in occurrences.  Returns
// x0=required occurrence count and x1=one only when the complete copy occurred.
_um_layout_f23_debug_get_certificate:
    mov     x3, x0
    mov     x4, x1
    mov     x5, x2
    LOAD_ADDR x9, Lf_certificate_valid
    ldr     x10, [x9]
    cbz     x10, Lf23_debug_get_unavailable
    LOAD_ADDR x9, Lf_edge_count
    ldr     x6, [x9]
    cbz     x3, Lf23_debug_get_short
    cbz     x4, Lf23_debug_get_short
    cmp     x5, x6
    b.lo    Lf23_debug_get_short
    LOAD_ADDR x9, Lf_edges
    ldr     x7, [x9]
    mov     x8, #0
Lf23_debug_get_loop:
    cmp     x8, x6
    b.hs    Lf23_debug_get_done
    add     x9, x7, x8, lsl #5
    ldrb    w10, [x9, #F23_EDGE_MASK]
    strb    w10, [x3, x8]
    ldrb    w10, [x9, #F23_EDGE_COVERED]
    strb    w10, [x4, x8]
    add     x8, x8, #1
    b       Lf23_debug_get_loop
Lf23_debug_get_done:
    mov     x0, x6
    mov     x1, #1
    ret
Lf23_debug_get_short:
    mov     x0, x6
    mov     x1, #0
    ret
Lf23_debug_get_unavailable:
    mov     x0, #0
    mov     x1, #0
    ret

// Validate caller-owned masks/covered bits against the immutable occurrence
// endpoints and SCCs from the last accepted layout.  This is a tail-call into
// the exact validator used by production.  Returns x0=valid, x1=covered count.
_um_layout_f23_debug_validate_certificate:
    cbz     x0, Lf23_debug_validate_invalid
    cbz     x1, Lf23_debug_validate_invalid
    LOAD_ADDR x9, Lf_certificate_valid
    ldr     x10, [x9]
    cbz     x10, Lf23_debug_validate_invalid
    LOAD_ADDR x9, Lf_edge_count
    ldr     x10, [x9]
    cmp     x2, x10
    b.ne    Lf23_debug_validate_invalid
    b       _f23_validate_certificate
Lf23_debug_validate_invalid:
    mov     x0, #0
    mov     x1, #0
    ret

// Cubicize one SCC with one port per real edge incidence, find a nowhere-zero
// F2^3 flow, solve the affine compatibility system, and project the layer pair
// of every real edge back to its original directed CFG occurrence.
// x0=component id; returns one on success or for a trivial component.
_p_build_and_project_component:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    stp     x25, x26, [sp, #-16]!
    stp     x27, x28, [sp, #-16]!
    mov     x19, x0
    LOAD_ADDR x9, Lp_stage
    mov     x10, #1
    str     x10, [x9]
    LOAD_ADDR x9, Lp_component_id
    str     x19, [x9]
    LOAD_ADDR x9, Lf_edge_count
    ldr     x20, [x9]
    LOAD_ADDR x9, Lf_edges
    ldr     x21, [x9]
    LOAD_ADDR x9, Lf_scc
    ldr     x22, [x9]
    LOAD_ADDR x9, Lp_real_edges
    ldr     x23, [x9]
    LOAD_ADDR x9, Lp_port_owner
    ldr     x24, [x9]
    LOAD_ADDR x9, Lp_adj_count
    ldr     x25, [x9]
    mov     x0, x25
    mov     x1, #0
    lsl     x2, x20, #1
    bl      _um_memset
    LOAD_ADDR x9, Lp_cubic_edge_count
    str     xzr, [x9]

    // Real cubic edges are emitted first. Cubic edge j therefore corresponds
    // exactly to provider real-edge slot j, simplifying final projection.
    mov     x26, #0                // CFG edge index
    mov     x27, #0                // real edge count
1:
    cmp     x26, x20
    b.hs    4f
    add     x9, x21, x26, lsl #5
    ldr     x10, [x9, #F23_EDGE_SRC]
    ldr     x11, [x9, #F23_EDGE_DST]
    ldrb    w12, [x22, x10]
    cmp     x12, x19
    b.ne    3f
    ldrb    w12, [x22, x11]
    cmp     x12, x19
    b.ne    3f
    cmp     x10, x11
    b.ne    16f
    // A self edge is already a one-edge circuit. It needs no cubic gadget and
    // contributes degree two in each of its two deterministic layers.
    mov     x12, #28
    udiv    x13, x19, x12
    msub    x13, x13, x12, x19
    LOAD_ADDR x14, Lf_pair_masks
    ldrb    w14, [x14, x13]
    strb    w14, [x9, #F23_EDGE_MASK]
    mov     w12, #1
    strb    w12, [x9, #F23_EDGE_COVERED]
    LOAD_ADDR x12, Lf_covered_count
    ldr     x13, [x12]
    add     x13, x13, #1
    str     x13, [x12]
    LOAD_ADDR x12, Lp_expected_covered
    ldr     x13, [x12]
    add     x13, x13, #1
    str     x13, [x12]
    b       3f
16:
    str     x26, [x23, x27, lsl #3]
    lsl     x12, x27, #1
    str     x10, [x24, x12, lsl #3]
    add     x13, x12, #1
    str     x11, [x24, x13, lsl #3]
    mov     x0, x12
    mov     x1, x13
    mov     x2, x26
    bl      _p_add_cubic_edge
    cbz     x0, Lp_component_fail
    add     x27, x27, #1
3:
    add     x26, x26, #1
    b       1b
4:
    LOAD_ADDR x9, Lp_real_count
    str     x27, [x9]
    cbz     x27, Lp_component_trivial
    cmp     x27, #2
    b.lo    Lp_component_fail
    LOAD_ADDR x9, Lp_expected_covered
    ldr     x10, [x9]
    add     x10, x10, x27
    str     x10, [x9]
    lsl     x28, x27, #1
    LOAD_ADDR x9, Lp_cubic_vertices
    str     x28, [x9]

    // Connect each original vertex's ports in deterministic incidence order.
    // Degree two naturally creates two parallel ring edges, never a loop.
    LOAD_ADDR x9, Lf_block_count
    ldr     x20, [x9]
    mov     x26, #0                // original block
5:
    cmp     x26, x20
    b.hs    11f
    ldrb    w9, [x22, x26]
    cmp     x9, x19
    b.ne    10f
    mov     x9, #-1                // first port
    mov     x10, #-1               // previous port
    mov     x11, #0                // degree
    mov     x12, #0                // port
6:
    cmp     x12, x28
    b.hs    8f
    ldr     x13, [x24, x12, lsl #3]
    cmp     x13, x26
    b.ne    7f
    cbnz    x11, 12f
    mov     x9, x12
    b       13f
12:
    mov     x0, x10
    mov     x1, x12
    mov     x2, #-1
    bl      _p_add_cubic_edge
    cbz     x0, Lp_component_fail
13:
    mov     x10, x12
    add     x11, x11, #1
7:
    add     x12, x12, #1
    b       6b
8:
    cmp     x11, #2
    b.lo    Lp_component_fail
    mov     x0, x10
    mov     x1, x9
    mov     x2, #-1
    bl      _p_add_cubic_edge
    cbz     x0, Lp_component_fail
10:
    add     x26, x26, #1
    b       5b
11:
    LOAD_ADDR x9, Lp_cubic_edge_count
    ldr     x20, [x9]
    add     x10, x27, x27, lsl #1
    cmp     x20, x10
    b.ne    Lp_component_fail

    // Every port must have one real incidence and two ring incidences.
    mov     x26, #0
14:
    cmp     x26, x28
    b.hs    15f
    ldrb    w9, [x25, x26]
    cmp     w9, #3
    b.ne    Lp_component_fail
    add     x26, x26, #1
    b       14b
15:
    LOAD_ADDR x9, Lp_stage
    mov     x10, #2
    str     x10, [x9]
    LOAD_ADDR x9, Lp_flow
    ldr     x26, [x9]
    mov     x0, x26
    mov     x1, #0
    mov     x2, x20
    bl      _um_memset
    LOAD_ADDR x9, Lp_trail_count
    str     xzr, [x9]
    LOAD_ADDR x9, Lp_flow_nodes
    str     xzr, [x9]
    bl      _p_try_tree_flows
    cbnz    x0, 17f
    // The complete CSP remains the proof-provider fallback when deterministic
    // cycle-space sampling did not find a nowhere-zero member quickly.
    mov     x0, x26
    mov     x1, #0
    mov     x2, x20
    bl      _um_memset
    bl      _p_flow_search
    cbz     x0, Lp_component_fail
17:
    LOAD_ADDR x9, Lp_stage
    mov     x10, #3
    str     x10, [x9]
    bl      _p_verify_flow
    cbz     x0, Lp_component_fail
    LOAD_ADDR x9, Lp_stage
    mov     x10, #4
    str     x10, [x9]
    bl      _p_solve_affine
    cbz     x0, Lp_component_fail
    LOAD_ADDR x9, Lp_stage
    mov     x10, #5
    str     x10, [x9]
    bl      _p_verify_affine_edges
    cbz     x0, Lp_component_fail
    bl      _p_project_pairs
    cbz     x0, Lp_component_fail
    LOAD_ADDR x9, Lp_stage
    mov     x10, #6
    str     x10, [x9]
    mov     x0, #1
    b       Lp_component_return
Lp_component_trivial:
    mov     x0, #1
    b       Lp_component_return
Lp_component_fail:
    mov     x0, #0
Lp_component_return:
    ldp     x27, x28, [sp], #16
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Append one cubic edge and both incidence-table entries. Parallel edges are
// retained; loops are rejected. x0=u, x1=v, x2=real CFG edge or -1.
_p_add_cubic_edge:
    stp     x9, x10, [sp, #-16]!
    stp     x11, x12, [sp, #-16]!
    stp     x13, x14, [sp, #-16]!
    stp     x15, x16, [sp, #-16]!
    stp     x17, x18, [sp, #-16]!
    cmp     x0, x1
    b.eq    3f
    LOAD_ADDR x9, Lp_cubic_edge_count
    ldr     x10, [x9]
    LOAD_ADDR x11, Lp_cubic_edges
    ldr     x11, [x11]
    add     x12, x11, x10, lsl #5
    str     x0, [x12, #F23_CUBIC_EDGE_U]
    str     x1, [x12, #F23_CUBIC_EDGE_V]
    str     x2, [x12, #F23_CUBIC_EDGE_REAL]
    LOAD_ADDR x11, Lp_adj_count
    ldr     x11, [x11]
    LOAD_ADDR x12, Lp_cubic_adj
    ldr     x12, [x12]
    ldrb    w13, [x11, x0]
    cmp     w13, #3
    b.hs    3f
    add     x14, x0, x0, lsl #1
    add     x14, x14, x13
    str     x10, [x12, x14, lsl #3]
    add     w13, w13, #1
    strb    w13, [x11, x0]
    ldrb    w13, [x11, x1]
    cmp     w13, #3
    b.hs    3f
    add     x14, x1, x1, lsl #1
    add     x14, x14, x13
    str     x10, [x12, x14, lsl #3]
    add     w13, w13, #1
    strb    w13, [x11, x1]
    add     x10, x10, #1
    str     x10, [x9]
    mov     x8, #1
    b       4f
3:
    mov     x8, #0
4:
    ldp     x17, x18, [sp], #16
    ldp     x15, x16, [sp], #16
    ldp     x13, x14, [sp], #16
    ldp     x11, x12, [sp], #16
    ldp     x9, x10, [sp], #16
    mov     x0, x8
    ret

// Equation (2) local value: for incidence order (a,b,c), g=(0,f(a),0).
// x0=cubic vertex, x1=cubic edge; returns x0 in F2^3.
_p_local_g:
    LOAD_ADDR x9, Lp_cubic_adj
    ldr     x9, [x9]
    add     x10, x0, x0, lsl #1
    add     x9, x9, x10, lsl #3
    ldr     x10, [x9, #8]
    cmp     x10, x1
    b.ne    1f
    ldr     x10, [x9]
    LOAD_ADDR x11, Lp_flow
    ldr     x11, [x11]
    ldrb    w0, [x11, x10]
    ret
1:
    mov     x0, #0
    ret

// Assign one previously unknown flow value and record it on the rollback
// trail. Reassigning the same value is accepted; conflicts are rejected.
_p_assign_flow:
    LOAD_ADDR x9, Lp_flow
    ldr     x9, [x9]
    ldrb    w10, [x9, x0]
    cbz     w10, 1f
    cmp     x10, x1
    cset    x0, eq
    ret
1:
    cbz     x1, 2f
    strb    w1, [x9, x0]
    LOAD_ADDR x10, Lp_trail_count
    ldr     x11, [x10]
    LOAD_ADDR x12, Lp_trail
    ldr     x12, [x12]
    str     x0, [x12, x11, lsl #3]
    add     x11, x11, #1
    str     x11, [x10]
    mov     x0, #1
    ret
2:
    mov     x0, #0
    ret

// Undo all flow assignments after trail length x0.
_p_rollback_flow:
    LOAD_ADDR x9, Lp_trail_count
    ldr     x10, [x9]
    LOAD_ADDR x11, Lp_trail
    ldr     x11, [x11]
    LOAD_ADDR x12, Lp_flow
    ldr     x12, [x12]
1:
    cmp     x10, x0
    b.ls    2f
    sub     x10, x10, #1
    ldr     x13, [x11, x10, lsl #3]
    strb    wzr, [x12, x13]
    b       1b
2:
    str     x10, [x9]
    ret

// Search the cycle space through a deterministic spanning-tree parameterization.
// Chord values are chosen in 1..7; reverse tree order then uniquely forces all
// tree edges. Every accepted candidate is a verified flow, never a heuristic
// approximation. The complete CSP below remains the exhaustive fallback.
_p_try_tree_flows:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    stp     x25, x26, [sp, #-16]!
    stp     x27, x28, [sp, #-16]!
    sub     sp, sp, #16
    LOAD_ADDR x9, Lp_cubic_vertices
    ldr     x19, [x9]
    LOAD_ADDR x9, Lp_cubic_edge_count
    ldr     x20, [x9]
    LOAD_ADDR x9, Lp_cubic_adj
    ldr     x21, [x9]
    LOAD_ADDR x9, Lp_cubic_edges
    ldr     x22, [x9]
    LOAD_ADDR x9, Lp_flow
    ldr     x23, [x9]
    LOAD_ADDR x9, Lp_tree_edge
    ldr     x24, [x9]
    LOAD_ADDR x9, Lp_tree_parent
    ldr     x25, [x9]
    LOAD_ADDR x9, Lp_tree_parent_edge
    ldr     x26, [x9]
    LOAD_ADDR x9, Lp_tree_order
    ldr     x27, [x9]
    LOAD_ADDR x9, Lp_tree_seen
    ldr     x28, [x9]
    add     x0, x19, x19, lsl #1
    add     x0, x0, x20
    add     x0, x0, #1
    bl      _p_budget_consume
    cbz     x0, Lp_tree_flow_fail
    mov     x0, x24
    mov     x1, #0
    mov     x2, x20
    bl      _um_memset
    mov     x0, x28
    mov     x1, #0
    mov     x2, x19
    bl      _um_memset
    mov     x0, x25
    mov     x1, #255
    lsl     x2, x19, #3
    bl      _um_memset
    mov     x0, x26
    mov     x1, #255
    lsl     x2, x19, #3
    bl      _um_memset
    mov     w9, #1
    strb    w9, [x28]
    str     xzr, [x27]
    str     xzr, [sp]              // queue index
    mov     x9, #1
    str     x9, [sp, #8]           // queue/order count

    // Deterministic BFS spanning tree with edge identity preserved.
1:
    ldr     x9, [sp]
    ldr     x10, [sp, #8]
    cmp     x9, x10
    b.hs    7f
    ldr     x11, [x27, x9, lsl #3]
    add     x9, x9, #1
    str     x9, [sp]
    add     x12, x11, x11, lsl #1
    add     x12, x21, x12, lsl #3
    mov     x13, #0
2:
    cmp     x13, #3
    b.hs    1b
    ldr     x14, [x12, x13, lsl #3]
    add     x15, x22, x14, lsl #5
    ldr     x16, [x15, #F23_CUBIC_EDGE_U]
    ldr     x17, [x15, #F23_CUBIC_EDGE_V]
    cmp     x16, x11
    csel    x16, x17, x16, eq
    ldrb    w17, [x28, x16]
    cbnz    w17, 6f
    mov     w17, #1
    strb    w17, [x28, x16]
    str     x11, [x25, x16, lsl #3]
    str     x14, [x26, x16, lsl #3]
    strb    w17, [x24, x14]
    ldr     x17, [sp, #8]
    str     x16, [x27, x17, lsl #3]
    add     x17, x17, #1
    str     x17, [sp, #8]
6:
    add     x13, x13, #1
    b       2b
7:
    ldr     x9, [sp, #8]
    cmp     x9, x19
    b.ne    Lp_tree_flow_fail

    mov     x25, #0                // attempt
Lp_tree_flow_attempt:
    mov     x9, #65536
    cmp     x25, x9
    b.hs    Lp_tree_flow_fail
    add     x0, x19, x19, lsl #1
    add     x0, x0, x20
    add     x0, x0, #1
    bl      _p_budget_consume
    cbz     x0, Lp_tree_flow_fail
    mov     x0, x23
    mov     x1, #0
    mov     x2, x20
    bl      _um_memset
    LOAD_X  x28, 0x9e3779b97f4a7c15
    LOAD_X  x9, 0xbf58476d1ce4e5b9
    mul     x10, x25, x9
    eor     x28, x28, x10
    mov     x9, #0
8:
    cmp     x9, x20
    b.hs    10f
    ldrb    w10, [x24, x9]
    cbnz    w10, 9f
    eor     x28, x28, x28, lsl #13
    eor     x28, x28, x28, lsr #7
    eor     x28, x28, x28, lsl #17
    mov     x10, #7
    udiv    x11, x28, x10
    msub    x11, x11, x10, x28
    add     x11, x11, #1
    strb    w11, [x23, x9]
9:
    add     x9, x9, #1
    b       8b

    // Children appear after parents in BFS order, so reverse order makes every
    // non-parent incidence available when the parent edge is forced.
10:
    sub     x9, x19, #1
11:
    cbz     x9, 15f
    ldr     x10, [x27, x9, lsl #3]
    ldr     x11, [x26, x10, lsl #3]
    add     x12, x10, x10, lsl #1
    add     x12, x21, x12, lsl #3
    mov     x13, #0
    mov     x14, #0
12:
    cmp     x13, #3
    b.hs    14f
    ldr     x15, [x12, x13, lsl #3]
    cmp     x15, x11
    b.eq    13f
    ldrb    w16, [x23, x15]
    cbz     w16, Lp_tree_flow_next_attempt
    eor     x14, x14, x16
13:
    add     x13, x13, #1
    b       12b
14:
    cbz     x14, Lp_tree_flow_next_attempt
    strb    w14, [x23, x11]
    sub     x9, x9, #1
    b       11b

15:
    // The root equation follows algebraically, but check it and all nonzero
    // incidences before publishing the candidate.
    add     x12, x21, #0
    mov     x13, #0
    mov     x14, #0
16:
    cmp     x13, #3
    b.hs    17f
    ldr     x15, [x12, x13, lsl #3]
    ldrb    w16, [x23, x15]
    cbz     w16, Lp_tree_flow_next_attempt
    eor     x14, x14, x16
    add     x13, x13, #1
    b       16b
17:
    cbnz    x14, Lp_tree_flow_next_attempt
    mov     x0, #1
    b       Lp_tree_flow_return

Lp_tree_flow_next_attempt:
    add     x25, x25, #1
    b       Lp_tree_flow_attempt
Lp_tree_flow_fail:
    mov     x0, #0
Lp_tree_flow_return:
    add     sp, sp, #16
    ldp     x27, x28, [sp], #16
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// CSP backtracking for a nowhere-zero F2^3 flow on a cubic multigraph.
// Two assigned incidences force the third. With one assigned incidence only
// six local choices remain. Untouched components fix the GL(3,2) gauge to
// (1,2,3), matching the proof reference implementation.
_p_flow_search:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    stp     x25, x26, [sp, #-16]!
    stp     x27, x28, [sp, #-16]!
    LOAD_ADDR x9, Lp_trail_count
    ldr     x19, [x9]              // rollback snapshot for this node
    LOAD_ADDR x9, Lp_cubic_vertices
    ldr     x0, [x9]
    add     x0, x0, x0, lsl #1
    LOAD_ADDR x9, Lp_cubic_edge_count
    ldr     x10, [x9]
    add     x10, x10, #4
    mul     x0, x0, x10           // all propagation scans plus branching
    add     x0, x0, #1
    bl      _p_budget_consume
    cbz     x0, Lp_flow_fail
    LOAD_ADDR x9, Lp_flow_nodes
    ldr     x10, [x9]
    add     x10, x10, #1
    str     x10, [x9]
    LOAD_ADDR x9, Lp_cubic_vertices
    ldr     x21, [x9]
    LOAD_ADDR x9, Lp_cubic_adj
    ldr     x22, [x9]
    LOAD_ADDR x9, Lp_flow
    ldr     x23, [x9]

Lp_flow_propagate:
    mov     x20, #0                // changed
    mov     x24, #0                // vertex
1:
    cmp     x24, x21
    b.hs    8f
    add     x9, x24, x24, lsl #1
    add     x9, x22, x9, lsl #3
    mov     x10, #0                // assigned count
    mov     x11, #0                // xor of assigned values
    mov     x12, #-1               // missing edge
    mov     x13, #0
2:
    cmp     x13, #3
    b.hs    4f
    ldr     x14, [x9, x13, lsl #3]
    ldrb    w15, [x23, x14]
    cbnz    w15, 3f
    mov     x12, x14
    b       5f
3:
    add     x10, x10, #1
    eor     x11, x11, x15
5:
    add     x13, x13, #1
    b       2b
4:
    cmp     x10, #3
    b.ne    6f
    cbnz    x11, Lp_flow_fail
    b       7f
6:
    cmp     x10, #2
    b.ne    7f
    cbz     x11, Lp_flow_fail
    mov     x0, x12
    mov     x1, x11
    bl      _p_assign_flow
    cbz     x0, Lp_flow_fail
    mov     x20, #1
7:
    add     x24, x24, #1
    b       1b
8:
    cbnz    x20, Lp_flow_propagate
    LOAD_ADDR x9, Lp_trail_count
    ldr     x10, [x9]
    LOAD_ADDR x9, Lp_cubic_edge_count
    ldr     x11, [x9]
    cmp     x10, x11
    b.eq    Lp_flow_success

    // Select the most constrained frontier vertex. Equal pressure favors the
    // larger deterministic vertex id, as in the reference search.
    mov     x25, #-1               // best vertex
    mov     x26, #0                // best pressure
    mov     x24, #0
9:
    cmp     x24, x21
    b.hs    18f
    add     x9, x24, x24, lsl #1
    add     x9, x22, x9, lsl #3
    mov     x10, #0
    mov     x11, #0
10:
    cmp     x11, #3
    b.hs    11f
    ldr     x12, [x9, x11, lsl #3]
    ldrb    w13, [x23, x12]
    cmp     x13, #0
    cinc    x10, x10, ne
    add     x11, x11, #1
    b       10b
11:
    cmp     x10, #1
    b.ne    17f
    mov     x27, #0                // pressure
    mov     x11, #0
12:
    cmp     x11, #3
    b.hs    15f
    ldr     x12, [x9, x11, lsl #3]
    ldrb    w13, [x23, x12]
    cbnz    w13, 14f
    LOAD_ADDR x14, Lp_cubic_edges
    ldr     x14, [x14]
    add     x14, x14, x12, lsl #5
    ldr     x15, [x14, #F23_CUBIC_EDGE_U]
    ldr     x16, [x14, #F23_CUBIC_EDGE_V]
    cmp     x15, x24
    csel    x15, x16, x15, eq      // other endpoint
    add     x16, x15, x15, lsl #1
    add     x16, x22, x16, lsl #3
    mov     x17, #0
13:
    cmp     x17, #3
    b.hs    14f
    ldr     x14, [x16, x17, lsl #3]
    ldrb    w14, [x23, x14]
    cmp     x14, #0
    cinc    x27, x27, ne
    add     x17, x17, #1
    b       13b
14:
    add     x11, x11, #1
    b       12b
15:
    cmp     x25, #-1
    b.eq    16f
    cmp     x27, x26
    b.lo    17f
16:
    mov     x25, x24
    mov     x26, x27
17:
    add     x24, x24, #1
    b       9b

18:
    cmp     x25, #-1
    b.eq    Lp_flow_seed_component
    add     x9, x25, x25, lsl #1
    add     x9, x22, x9, lsl #3
    mov     x20, #0                // known value
    mov     x21, #-1               // missing edge 0
    mov     x22, #-1               // missing edge 1
    mov     x24, #0
19:
    cmp     x24, #3
    b.hs    22f
    ldr     x10, [x9, x24, lsl #3]
    ldrb    w11, [x23, x10]
    cbz     w11, 20f
    mov     x20, x11
    b       21f
20:
    cmp     x21, #-1
    csel    x21, x10, x21, eq
    cmp     x21, x10
    csel    x22, x22, x10, eq
21:
    add     x24, x24, #1
    b       19b
22:
    // The second csel sequence above is intentionally simple to audit; repair
    // the second missing slot deterministically if it still is unset.
    cmp     x22, #-1
    b.ne    24f
    mov     x24, #0
23:
    cmp     x24, #3
    b.hs    Lp_flow_fail
    ldr     x10, [x9, x24, lsl #3]
    cmp     x10, x21
    b.eq    25f
    ldrb    w11, [x23, x10]
    cbnz    w11, 25f
    mov     x22, x10
    b       24f
25:
    add     x24, x24, #1
    b       23b
24:
    LOAD_ADDR x10, Lp_trail_count
    ldr     x25, [x10]             // branch rollback base
    mov     x26, #1                // trial b
26:
    cmp     x26, #8
    b.hs    Lp_flow_fail
    cmp     x26, x20
    b.eq    29f
    mov     x0, x21
    mov     x1, x26
    bl      _p_assign_flow
    cbz     x0, 28f
    eor     x1, x20, x26
    mov     x0, x22
    bl      _p_assign_flow
    cbz     x0, 28f
    bl      _p_flow_search
    cbnz    x0, Lp_flow_success
28:
    mov     x0, x25
    bl      _p_rollback_flow
29:
    add     x26, x26, #1
    b       26b

Lp_flow_seed_component:
    // No frontier exists, so the remaining connected component is untouched.
    mov     x24, #0
30:
    cmp     x24, x21
    b.hs    Lp_flow_fail
    add     x9, x24, x24, lsl #1
    add     x9, x22, x9, lsl #3
    ldr     x10, [x9]
    ldrb    w11, [x23, x10]
    cbz     w11, 31f
    add     x24, x24, #1
    b       30b
31:
    ldr     x25, [x9]
    ldr     x26, [x9, #8]
    ldr     x27, [x9, #16]
    mov     x0, x25
    mov     x1, #1
    bl      _p_assign_flow
    cbz     x0, Lp_flow_fail
    mov     x0, x26
    mov     x1, #2
    bl      _p_assign_flow
    cbz     x0, Lp_flow_fail
    mov     x0, x27
    mov     x1, #3
    bl      _p_assign_flow
    cbz     x0, Lp_flow_fail
    bl      _p_flow_search
    cbnz    x0, Lp_flow_success

Lp_flow_fail:
    mov     x0, x19
    bl      _p_rollback_flow
    mov     x0, #0
    b       Lp_flow_return
Lp_flow_success:
    mov     x0, #1
Lp_flow_return:
    ldp     x27, x28, [sp], #16
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Recheck all three cubic incidences and every edge value after CSP search.
_p_verify_flow:
    LOAD_ADDR x9, Lp_cubic_vertices
    ldr     x10, [x9]
    LOAD_ADDR x9, Lp_cubic_adj
    ldr     x11, [x9]
    LOAD_ADDR x9, Lp_flow
    ldr     x12, [x9]
    mov     x13, #0
1:
    cmp     x13, x10
    b.hs    4f
    add     x14, x13, x13, lsl #1
    add     x14, x11, x14, lsl #3
    ldr     x15, [x14]
    ldr     x16, [x14, #8]
    ldr     x17, [x14, #16]
    ldrb    w15, [x12, x15]
    ldrb    w16, [x12, x16]
    ldrb    w17, [x12, x17]
    cbz     x15, 3f
    cbz     x16, 3f
    cbz     x17, 3f
    eor     x15, x15, x16
    eor     x15, x15, x17
    cbnz    x15, 3f
    add     x13, x13, #1
    b       1b
3:
    mov     x0, #0
    ret
4:
    mov     x0, #1
    ret

// Toggle one coefficient in the dense GF(2) matrix.
// x0=row, x1=column.
_p_matrix_toggle:
    LOAD_ADDR x9, Lp_row_bytes
    ldr     x9, [x9]
    LOAD_ADDR x10, Lp_matrix
    ldr     x10, [x10]
    madd    x10, x0, x9, x10
    lsr     x11, x1, #6
    and     x12, x1, #63
    mov     x13, #1
    lsl     x13, x13, x12
    ldr     x14, [x10, x11, lsl #3]
    eor     x14, x14, x13
    str     x14, [x10, x11, lsl #3]
    ret

// Solve equations (2)--(4) for one cubicized SCC and materialize t(v).
_p_solve_affine:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    stp     x25, x26, [sp, #-16]!
    stp     x27, x28, [sp, #-16]!
    LOAD_ADDR x9, Lp_cubic_vertices
    ldr     x19, [x9]
    LOAD_ADDR x9, Lp_cubic_edge_count
    ldr     x20, [x9]
    add     x9, x19, x19, lsl #1
    add     x23, x9, x20           // nvars = 3V + E
    LOAD_ADDR x9, Lp_nvars
    str     x23, [x9]
    add     x24, x20, x20, lsl #1
    add     x24, x24, #3           // nrows = 3E + gauge
    LOAD_ADDR x9, Lp_nrows
    str     x24, [x9]
    add     x9, x23, #1
    add     x9, x9, #63
    lsr     x25, x9, #6
    LOAD_ADDR x9, Lp_row_words
    str     x25, [x9]
    lsl     x26, x25, #3
    LOAD_ADDR x9, Lp_row_bytes
    str     x26, [x9]
    mul     x0, x23, x24
    add     x0, x0, x20
    bl      _p_budget_consume
    cbz     x0, 12f
    LOAD_ADDR x9, Lp_matrix
    ldr     x0, [x9]
    mov     x1, #0
    mul     x2, x24, x26
    bl      _um_memset
    LOAD_ADDR x9, Lp_solution
    ldr     x0, [x9]
    mov     x1, #0
    mov     x2, x23
    bl      _um_memset
    LOAD_ADDR x9, Lp_cubic_edges
    ldr     x27, [x9]
    LOAD_ADDR x9, Lp_flow
    ldr     x28, [x9]

    mov     x21, #0                // cubic edge
1:
    cmp     x21, x20
    b.hs    5f
    add     x9, x27, x21, lsl #5
    ldr     x24, [x9, #F23_CUBIC_EDGE_U]
    ldr     x25, [x9, #F23_CUBIC_EDGE_V]
    ldrb    w26, [x28, x21]        // f(e)
    mov     x0, x24
    mov     x1, x21
    bl      _p_local_g
    mov     x27, x0                // g(u,e), temporarily shadows edge base
    mov     x0, x25
    mov     x1, x21
    bl      _p_local_g
    eor     x28, x27, x0           // d(e)=g(u,e)^g(v,e)
    mov     x22, #0
2:
    cmp     x22, #3
    b.hs    4f
    add     x0, x21, x21, lsl #1
    add     x0, x0, x22            // row=3e+bit
    add     x1, x24, x24, lsl #1
    add     x1, x1, x22            // t(u,bit)
    bl      _p_matrix_toggle
    add     x0, x21, x21, lsl #1
    add     x0, x0, x22
    add     x1, x25, x25, lsl #1
    add     x1, x1, x22            // t(v,bit)
    bl      _p_matrix_toggle
    lsr     x9, x26, x22
    tbz     x9, #0, 3f
    add     x0, x21, x21, lsl #1
    add     x0, x0, x22
    add     x1, x19, x19, lsl #1
    add     x1, x1, x21            // epsilon(e)
    bl      _p_matrix_toggle
3:
    lsr     x9, x28, x22
    tbz     x9, #0, 6f
    add     x0, x21, x21, lsl #1
    add     x0, x0, x22
    mov     x1, x23                // augmented RHS bit
    bl      _p_matrix_toggle
6:
    add     x22, x22, #1
    b       2b
4:
    LOAD_ADDR x9, Lp_cubic_edges
    ldr     x27, [x9]
    LOAD_ADDR x9, Lp_flow
    ldr     x28, [x9]
    add     x21, x21, #1
    b       1b

5:
    // Gauge-fix t(root)=0. Cubicized SCCs are connected, so one root suffices.
    mov     x22, #0
7:
    cmp     x22, #3
    b.hs    8f
    add     x0, x20, x20, lsl #1
    add     x0, x0, x22
    mov     x1, x22
    bl      _p_matrix_toggle
    add     x22, x22, #1
    b       7b
8:
    bl      _p_gaussian_solve
    cbz     x0, 12f

    // Pack the three solved translation bits of every port into one byte.
    LOAD_ADDR x9, Lp_t
    ldr     x27, [x9]
    mov     x0, x27
    mov     x1, #0
    mov     x2, x19
    bl      _um_memset
    LOAD_ADDR x9, Lp_solution
    ldr     x28, [x9]
    mov     x21, #0
9:
    cmp     x21, x19
    b.hs    11f
    mov     x22, #0
    mov     x24, #0
10:
    cmp     x22, #3
    b.hs    13f
    add     x9, x21, x21, lsl #1
    add     x9, x9, x22
    ldrb    w10, [x28, x9]
    lsl     x10, x10, x22
    orr     x24, x24, x10
    add     x22, x22, #1
    b       10b
13:
    strb    w24, [x27, x21]
    add     x21, x21, #1
    b       9b
11:
    mov     x0, #1
    b       14f
12:
    mov     x0, #0
14:
    ldp     x27, x28, [sp], #16
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Dense deterministic Gauss-Jordan elimination over GF(2). Free variables
// are set to zero; pivot variables take the augmented RHS value.
_p_gaussian_solve:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    stp     x25, x26, [sp, #-16]!
    stp     x27, x28, [sp, #-16]!
    LOAD_ADDR x9, Lp_matrix
    ldr     x19, [x9]
    LOAD_ADDR x9, Lp_row_bytes
    ldr     x20, [x9]
    LOAD_ADDR x9, Lp_row_words
    ldr     x21, [x9]
    LOAD_ADDR x9, Lp_nrows
    ldr     x22, [x9]
    LOAD_ADDR x9, Lp_nvars
    ldr     x23, [x9]
    LOAD_ADDR x9, Lp_pivot_cols
    ldr     x24, [x9]
    LOAD_ADDR x9, Lp_solution
    ldr     x25, [x9]
    mul     x0, x22, x23
    mul     x0, x0, x21
    bl      _p_budget_consume
    cbz     x0, Lp_gaussian_budget_fail
    mov     x26, #0                // rank
    mov     x27, #0                // column
1:
    cmp     x27, x23
    b.hs    10f
    cmp     x26, x22
    b.hs    10f
    mov     x28, x26               // pivot candidate row
2:
    cmp     x28, x22
    b.hs    9f
    madd    x9, x28, x20, x19
    lsr     x10, x27, #6
    and     x11, x27, #63
    ldr     x12, [x9, x10, lsl #3]
    lsr     x12, x12, x11
    tbnz    x12, #0, 3f
    add     x28, x28, #1
    b       2b
3:
    cmp     x28, x26
    b.eq    5f
    madd    x9, x28, x20, x19
    madd    x10, x26, x20, x19
    mov     x11, #0
4:
    cmp     x11, x21
    b.hs    5f
    ldr     x12, [x9, x11, lsl #3]
    ldr     x13, [x10, x11, lsl #3]
    str     x13, [x9, x11, lsl #3]
    str     x12, [x10, x11, lsl #3]
    add     x11, x11, #1
    b       4b
5:
    // Eliminate this pivot column from every other row.
    madd    x9, x26, x20, x19      // pivot row address
    mov     x28, #0
6:
    cmp     x28, x22
    b.hs    8f
    cmp     x28, x26
    b.eq    7f
    madd    x10, x28, x20, x19
    lsr     x11, x27, #6
    and     x12, x27, #63
    ldr     x13, [x10, x11, lsl #3]
    lsr     x13, x13, x12
    tbz     x13, #0, 7f
    mov     x11, #0
15:
    cmp     x11, x21
    b.hs    7f
    ldr     x12, [x10, x11, lsl #3]
    ldr     x13, [x9, x11, lsl #3]
    eor     x12, x12, x13
    str     x12, [x10, x11, lsl #3]
    add     x11, x11, #1
    b       15b
7:
    add     x28, x28, #1
    b       6b
8:
    str     x27, [x24, x26, lsl #3]
    add     x26, x26, #1
9:
    add     x27, x27, #1
    b       1b

10:
    // Rows below rank have zero coefficient vectors; a set RHS is inconsistent.
    mov     x27, x26
11:
    cmp     x27, x22
    b.hs    13f
    madd    x9, x27, x20, x19
    lsr     x10, x23, #6
    and     x11, x23, #63
    ldr     x12, [x9, x10, lsl #3]
    lsr     x12, x12, x11
    tbnz    x12, #0, 12f
    add     x27, x27, #1
    b       11b
12:
    mov     x0, #0
    b       16f
13:
    mov     x27, #0
14:
    cmp     x27, x26
    b.hs    17f
    madd    x9, x27, x20, x19
    lsr     x10, x23, #6
    and     x11, x23, #63
    ldr     x12, [x9, x10, lsl #3]
    lsr     x12, x12, x11
    tbz     x12, #0, 18f
    ldr     x13, [x24, x27, lsl #3]
    mov     w14, #1
    strb    w14, [x25, x13]
18:
    add     x27, x27, #1
    b       14b
17:
    mov     x0, #1
    b       16f
Lp_gaussian_budget_fail:
    mov     x0, #0
16:
    ldp     x27, x28, [sp], #16
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Decode the affine solution into each real edge's two F2^3 layer labels and
// verify endpoint compatibility before publishing the projected mask.
_p_project_pairs:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    stp     x25, x26, [sp, #-16]!
    stp     x27, x28, [sp, #-16]!
    LOAD_ADDR x9, Lp_real_count
    ldr     x19, [x9]
    LOAD_ADDR x9, Lp_real_edges
    ldr     x20, [x9]
    LOAD_ADDR x9, Lp_cubic_edges
    ldr     x21, [x9]
    LOAD_ADDR x9, Lp_flow
    ldr     x22, [x9]
    LOAD_ADDR x9, Lp_t
    ldr     x23, [x9]
    LOAD_ADDR x9, Lf_edges
    ldr     x24, [x9]
    mov     x25, #0
1:
    cmp     x25, x19
    b.hs    5f
    add     x9, x21, x25, lsl #5
    ldr     x26, [x9, #F23_CUBIC_EDGE_U]
    ldr     x27, [x9, #F23_CUBIC_EDGE_V]
    ldrb    w28, [x22, x25]
    cbz     x28, 4f
    mov     x0, x26
    mov     x1, x25
    bl      _p_local_g
    ldrb    w9, [x23, x26]
    eor     x9, x9, x0             // endpoint u label a
    eor     x10, x9, x28
    cmp     x9, x10
    b.eq    4f
    mov     x11, #1
    lsl     x11, x11, x9
    mov     x12, #1
    lsl     x12, x12, x10
    orr     x26, x11, x12          // left pair mask; u is no longer needed
    mov     x0, x27
    mov     x1, x25
    bl      _p_local_g
    ldrb    w9, [x23, x27]
    eor     x9, x9, x0
    eor     x10, x9, x28
    mov     x12, #1
    lsl     x12, x12, x9
    mov     x13, #1
    lsl     x13, x13, x10
    orr     x12, x12, x13
    cmp     x26, x12
    b.ne    4f
    ldr     x9, [x20, x25, lsl #3]
    add     x9, x24, x9, lsl #5
    strb    w26, [x9, #F23_EDGE_MASK]
    mov     w10, #1
    strb    w10, [x9, #F23_EDGE_COVERED]
    LOAD_ADDR x9, Lf_covered_count
    ldr     x10, [x9]
    add     x10, x10, #1
    str     x10, [x9]
    add     x25, x25, #1
    b       1b
4:
    mov     x0, #0
    b       6f
5:
    mov     x0, #1
6:
    ldp     x27, x28, [sp], #16
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Verify endpoint pair compatibility on every cubic edge, including gadget
// ring edges that are removed during projection.
_p_verify_affine_edges:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    stp     x25, x26, [sp, #-16]!
    stp     x27, x28, [sp, #-16]!
    LOAD_ADDR x9, Lp_cubic_edge_count
    ldr     x19, [x9]
    LOAD_ADDR x9, Lp_cubic_edges
    ldr     x20, [x9]
    LOAD_ADDR x9, Lp_flow
    ldr     x21, [x9]
    LOAD_ADDR x9, Lp_t
    ldr     x22, [x9]
    mov     x23, #0
1:
    cmp     x23, x19
    b.hs    4f
    add     x9, x20, x23, lsl #5
    ldr     x24, [x9, #F23_CUBIC_EDGE_U]
    ldr     x25, [x9, #F23_CUBIC_EDGE_V]
    ldrb    w26, [x21, x23]
    cbz     x26, 3f
    mov     x0, x24
    mov     x1, x23
    bl      _p_local_g
    ldrb    w9, [x22, x24]
    eor     x9, x9, x0
    eor     x10, x9, x26
    cmp     x9, x10
    b.eq    3f
    mov     x11, #1
    lsl     x11, x11, x9
    mov     x12, #1
    lsl     x12, x12, x10
    orr     x27, x11, x12
    mov     x0, x25
    mov     x1, x23
    bl      _p_local_g
    ldrb    w9, [x22, x25]
    eor     x9, x9, x0
    eor     x10, x9, x26
    mov     x11, #1
    lsl     x11, x11, x9
    mov     x12, #1
    lsl     x12, x12, x10
    orr     x11, x11, x12
    cmp     x27, x11
    b.ne    3f
    add     x23, x23, #1
    b       1b
3:
    mov     x0, #0
    b       5f
4:
    mov     x0, #1
5:
    ldp     x27, x28, [sp], #16
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Build the non-3-edge-colorable Petersen graph in the already allocated
// provider workspace and run the complete flow plus affine verification path.
_um_layout_f23_petersen_selftest:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    LOAD_ADDR x9, Lp_adj_count
    ldr     x0, [x9]
    cbz     x0, 9f
    LOAD_ADDR x9, Lp_solver_budget
    mov     x10, #F23_SOLVER_BUDGET
    str     x10, [x9]
    LOAD_ADDR x9, Lp_solver_exhausted
    str     xzr, [x9]
    mov     x1, #0
    mov     x2, #10
    bl      _um_memset
    LOAD_ADDR x9, Lp_cubic_edge_count
    str     xzr, [x9]
    LOAD_ADDR x19, Lp_petersen_edges
    mov     x20, #0
1:
    cmp     x20, #15
    b.hs    2f
    add     x9, x19, x20, lsl #1
    ldrb    w0, [x9]
    ldrb    w1, [x9, #1]
    mov     x2, #-1
    bl      _p_add_cubic_edge
    cbz     x0, 9f
    add     x20, x20, #1
    b       1b
2:
    LOAD_ADDR x9, Lp_cubic_vertices
    mov     x10, #10
    str     x10, [x9]
    LOAD_ADDR x9, Lp_cubic_edge_count
    ldr     x10, [x9]
    cmp     x10, #15
    b.ne    9f
    LOAD_ADDR x9, Lp_flow
    ldr     x0, [x9]
    mov     x1, #0
    mov     x2, #15
    bl      _um_memset
    LOAD_ADDR x9, Lp_trail_count
    str     xzr, [x9]
    LOAD_ADDR x9, Lp_flow_nodes
    str     xzr, [x9]
    bl      _p_flow_search
    cbz     x0, 9f
    bl      _p_verify_flow
    cbz     x0, 9f
    bl      _p_solve_affine
    cbz     x0, 9f
    bl      _p_verify_affine_edges
    cbz     x0, 9f
    mov     x0, #1
    b       10f
9:
    mov     x0, #0
10:
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Produce a deterministic path cover by greedily merging the heaviest valid
// CFG edge. x0=-1 selects original weights; x0=0..7 selects one centered run.
_f23_greedy_order:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    stp     x25, x26, [sp, #-16]!
    stp     x27, x28, [sp, #-16]!
    mov     x19, x0                 // selected layer
    LOAD_ADDR x9, Lf_block_count
    ldr     x20, [x9]
    LOAD_ADDR x9, Lf_edge_count
    ldr     x21, [x9]
    LOAD_ADDR x9, Lf_edges
    ldr     x22, [x9]
    LOAD_ADDR x9, Lf_succ
    ldr     x23, [x9]
    LOAD_ADDR x9, Lf_pred
    ldr     x24, [x9]
    LOAD_ADDR x9, Lf_edge_used
    ldr     x25, [x9]
    mov     x0, x23
    mov     x1, #255
    lsl     x2, x20, #3
    bl      _um_memset
    mov     x0, x24
    mov     x1, #255
    lsl     x2, x20, #3
    bl      _um_memset
    mov     x0, x25
    mov     x1, #0
    mov     x2, x21
    bl      _um_memset

    mov     x26, #0
Lf23_select_edge:
    cmp     x26, x21
    b.hs    Lf23_emit_order
    mov     x27, #-1               // best edge
    mov     x28, #0                // best perturbed weight
    mov     x9, #0
1:
    cmp     x9, x21
    b.hs    5f
    ldrb    w10, [x25, x9]
    cbnz    w10, 4f
    add     x11, x22, x9, lsl #5
    ldr     x12, [x11, #F23_EDGE_WEIGHT]
    mov     x13, #F23_FACTOR_BASELINE
    cmp     x19, #F23_LAYER_COUNT
    b.hs    2f
    ldrb    w14, [x11, #F23_EDGE_COVERED]
    cbz     w14, 2f
    ldrb    w14, [x11, #F23_EDGE_MASK]
    mov     x15, #1
    lsl     x15, x15, x19
    tst     x14, x15
    mov     x13, #F23_FACTOR_OUTSIDE
    mov     x16, #F23_FACTOR_INSIDE
    csel    x13, x16, x13, ne
2:
    mul     x12, x12, x13
    cmp     x27, #-1
    b.eq    3f
    cmp     x12, x28
    b.ls    4f
3:
    mov     x27, x9
    mov     x28, x12
4:
    add     x9, x9, #1
    b       1b
5:
    cmp     x27, #-1
    b.eq    Lf23_emit_order
    mov     w9, #1
    strb    w9, [x25, x27]
    add     x10, x22, x27, lsl #5
    ldr     x11, [x10, #F23_EDGE_SRC]
    ldr     x12, [x10, #F23_EDGE_DST]
    cmp     x11, x12
    b.eq    9f
    cbz     x12, 9f                // Entry must remain the first block.
    ldr     x13, [x23, x11, lsl #3]
    cmn     x13, #1
    b.ne    9f
    ldr     x13, [x24, x12, lsl #3]
    cmn     x13, #1
    b.ne    9f
    mov     x13, x12
6:
    cmn     x13, #1
    b.eq    8f
    cmp     x13, x11
    b.eq    9f
    ldr     x13, [x23, x13, lsl #3]
    b       6b
8:
    str     x12, [x23, x11, lsl #3]
    str     x11, [x24, x12, lsl #3]
9:
    add     x26, x26, #1
    b       Lf23_select_edge

Lf23_emit_order:
    LOAD_ADDR x9, Lf_candidate
    ldr     x26, [x9]
    LOAD_ADDR x9, Lf_seen
    ldr     x25, [x9]
    mov     x0, x25
    mov     x1, #0
    mov     x2, x20
    bl      _um_memset
    mov     x27, #0                // output count
    mov     x28, #0                // entry chain begins at block zero
10:
    cmn     x28, #1
    b.eq    12f
    ldrb    w9, [x25, x28]
    cbnz    w9, 12f
    str     x28, [x26, x27, lsl #3]
    mov     w9, #1
    strb    w9, [x25, x28]
    add     x27, x27, #1
    ldr     x28, [x23, x28, lsl #3]
    b       10b
12:
    mov     x9, #0
13:
    cmp     x9, x20
    b.hs    17f
    ldrb    w10, [x25, x9]
    cbnz    w10, 16f
    ldr     x10, [x24, x9, lsl #3]
    cmn     x10, #1
    b.ne    16f
    mov     x28, x9
14:
    cmn     x28, #1
    b.eq    16f
    ldrb    w10, [x25, x28]
    cbnz    w10, 16f
    str     x28, [x26, x27, lsl #3]
    mov     w10, #1
    strb    w10, [x25, x28]
    add     x27, x27, #1
    ldr     x28, [x23, x28, lsl #3]
    b       14b
16:
    add     x9, x9, #1
    b       13b
17:
    // Defensive completion keeps the result a permutation even if a future
    // chain heuristic changes an invariant.
    mov     x9, #0
18:
    cmp     x9, x20
    b.hs    Lf23_greedy_return
    ldrb    w10, [x25, x9]
    cbnz    w10, 19f
    str     x9, [x26, x27, lsl #3]
    add     x27, x27, #1
19:
    add     x9, x9, #1
    b       18b
Lf23_greedy_return:
    ldp     x27, x28, [sp], #16
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Check entry placement and exact permutation membership.
_f23_verify_order:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    mov     x19, x0
    LOAD_ADDR x9, Lf_block_count
    ldr     x20, [x9]
    ldr     x9, [x19]
    cbnz    x9, 3f
    LOAD_ADDR x9, Lf_seen
    ldr     x21, [x9]
    mov     x0, x21
    mov     x1, #0
    mov     x2, x20
    bl      _um_memset
    mov     x22, #0
1:
    cmp     x22, x20
    b.hs    2f
    ldr     x9, [x19, x22, lsl #3]
    cmp     x9, x20
    b.hs    3f
    ldrb    w10, [x21, x9]
    cbnz    w10, 3f
    mov     w10, #1
    strb    w10, [x21, x9]
    add     x22, x22, #1
    b       1b
2:
    mov     x0, #1
    b       4f
3:
    mov     x0, #0
4:
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Integer Um-ExtTSP score under the original, unperturbed structural profile.
// This is an architecture-specific, repair-aware surrogate rather than an
// exact native-code measurement: it includes a JUMP_IR estimate when rebuild
// must repair a displaced implicit fallthrough, or when neither semantic arm
// of a conditional is physically adjacent.  EXIT and explicit JUMP_IR sizes
// stay unchanged (the latter is retained to preserve its PGO edge marker).
// Fallthrough benefit is 1024. Forward benefit decays to zero at 1024 bytes;
// backward benefit is one tenth strength and decays at 640 bytes.
_f23_score_order:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    stp     x25, x26, [sp, #-16]!
    stp     x27, x28, [sp, #-16]!
    mov     x19, x0
    LOAD_ADDR x9, Lf_block_count
    ldr     x20, [x9]
    LOAD_ADDR x9, Lf_block_size
    ldr     x21, [x9]
    LOAD_ADDR x9, Lf_position
    ldr     x22, [x9]
    // Greedy search reinitializes Lf_succ before every use, so it is safe to
    // reuse that qword table as per-block effective-size scratch while scoring.
    LOAD_ADDR x9, Lf_succ
    ldr     x23, [x9]
    LOAD_ADDR x9, Lf_ir
    ldr     x24, [x9]
    LOAD_ADDR x9, Lf_block_end
    ldr     x25, [x9]
    LOAD_ADDR x9, Lf_instr_block
    ldr     x26, [x9]
    mov     x0, #UMIR_JUMP_IR
    bl      _f23_opcode_size
    mov     x27, x0                 // ARM64 JUMP_IR surrogate size
    mov     x28, #0                 // physical order index
    mov     x15, #0                 // byte cursor
1:
    cmp     x28, x20
    b.hs    2f
    ldr     x9, [x19, x28, lsl #3] // block id
    str     x15, [x22, x9, lsl #3]
    ldr     x10, [x21, x9, lsl #3] // pre-repair block size
    mov     x11, #-1                // physical successor
    add     x12, x28, #1
    cmp     x12, x20
    b.hs    10f
    ldr     x11, [x19, x12, lsl #3]
10:
    ldr     x12, [x25, x9, lsl #3]
    sub     x12, x12, #1
    add     x12, x24, x12, lsl #5 // original terminator
    ldr     w13, [x12, #UMIR_OPCODE_OFFSET]
    cmp     w13, #UMIR_EXIT
    b.eq    15f
    cmp     w13, #UMIR_JUMP_IR
    b.eq    15f                    // Rebuild retains explicit jumps.
    cmp     w13, #UMIR_SKIP_NONZERO
    b.eq    11f
    cmp     w13, #UMIR_SKIP_ZERO
    b.eq    12f

    // An ordinary block has the next original block as its semantic implicit
    // successor.  Rebuild adds a jump only when layout displaces that block.
    add     x14, x9, #1
    cmp     x14, x20
    b.hs    15f
    cmp     x11, x14
    b.eq    15f
    add     x10, x10, x27
    b       15f

11: // SKIP_NONZERO: nonzero=explicit, zero=implicit.
    ldr     x14, [x12, #UMIR_OPERAND0_OFFSET]
    ldr     x14, [x26, x14, lsl #3]
    add     x16, x9, #1
    b       13f
12: // SKIP_ZERO: nonzero=implicit, zero=explicit.
    add     x14, x9, #1
    ldr     x16, [x12, #UMIR_OPERAND0_OFFSET]
    ldr     x16, [x26, x16, lsl #3]
13:
    // One adjacent semantic successor is represented by fallthrough.  If
    // neither is adjacent, rebuild retains a conditional and appends a jump.
    cmp     x11, x14
    b.eq    15f
    cmp     x11, x16
    b.eq    15f
    add     x10, x10, x27
15:
    str     x10, [x23, x9, lsl #3]
    add     x15, x15, x10
    add     x28, x28, #1
    b       1b
2:
    mov     x21, x23               // effective sizes for edge source ends
    LOAD_ADDR x9, Lf_edge_count
    ldr     x23, [x9]
    LOAD_ADDR x9, Lf_edges
    ldr     x24, [x9]
    mov     x25, #0
    mov     x26, #0
3:
    cmp     x25, x23
    b.hs    9f
    add     x9, x24, x25, lsl #5
    ldr     x10, [x9, #F23_EDGE_SRC]
    ldr     x11, [x9, #F23_EDGE_DST]
    ldr     x12, [x9, #F23_EDGE_WEIGHT]
    ldr     x13, [x22, x10, lsl #3]
    ldr     x14, [x21, x10, lsl #3]
    add     x13, x13, x14          // source block end
    ldr     x14, [x22, x11, lsl #3]
    cmp     x14, x13
    b.eq    4f
    b.hi    5f
    sub     x15, x13, x14
    mov     x16, #640
    cmp     x15, x16
    b.hs    8f
    sub     x15, x16, x15
    mov     x16, #102
    mul     x15, x15, x16
    mov     x16, #640
    udiv    x15, x15, x16
    b       7f
4:
    mov     x15, #1024
    b       7f
5:
    sub     x15, x14, x13
    cmp     x15, #1024
    b.hs    8f
    mov     x16, #1024
    sub     x15, x16, x15
7:
    madd    x26, x12, x15, x26
8:
    add     x25, x25, #1
    b       3b
9:
    mov     x0, x26
    ldp     x27, x28, [sp], #16
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Rescore one generated order under original weights. Exact ties retain the
// current best order, so centered perturbations cannot win by tie-breaking.
_f23_consider_candidate:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    mov     x19, x0
    bl      _f23_verify_order
    cbz     x0, 2f
    mov     x0, x19
    bl      _f23_score_order
    mov     x20, x0
    LOAD_ADDR x9, Lf_best_score
    ldr     x10, [x9]
    cmp     x20, x10
    b.ls    2f
    str     x20, [x9]
    LOAD_ADDR x9, Lf_best
    ldr     x0, [x9]
    mov     x1, x19
    LOAD_ADDR x9, Lf_block_count
    ldr     x2, [x9]
    lsl     x2, x2, #3
    bl      _um_memcpy
    LOAD_ADDR x9, Lf_changed
    mov     x10, #1
    str     x10, [x9]
2:
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Rebuild the IR in the selected physical order. Conditional fallthrough is
// repaired by inversion when possible, otherwise by an explicit second jump.
_f23_rebuild_ir:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    stp     x25, x26, [sp, #-16]!
    stp     x27, x28, [sp, #-16]!
    LOAD_ADDR x9, Lf_ir
    ldr     x19, [x9]
    LOAD_ADDR x9, Lf_count
    ldr     x20, [x9]
    LOAD_ADDR x9, Lf_block_count
    ldr     x21, [x9]
    LOAD_ADDR x9, Lf_best
    ldr     x22, [x9]
    LOAD_ADDR x9, Lf_block_start
    ldr     x23, [x9]
    LOAD_ADDR x9, Lf_block_end
    ldr     x24, [x9]
    LOAD_ADDR x9, Lf_instr_block
    ldr     x25, [x9]
    LOAD_ADDR x9, Lf_new_start
    ldr     x26, [x9]

    // First pass determines stable new block starts before patching operands.
    mov     x27, #0                // physical order index
    mov     x28, #0                // new instruction count
1:
    cmp     x27, x21
    b.hs    10f
    ldr     x9, [x22, x27, lsl #3]
    str     x28, [x26, x9, lsl #3]
    ldr     x10, [x23, x9, lsl #3]
    ldr     x11, [x24, x9, lsl #3]
    sub     x12, x11, x10
    sub     x13, x11, #1
    add     x14, x19, x13, lsl #5
    ldr     w15, [x14]
    add     x16, x27, #1
    cmp     x16, x21
    b.hs    2f
    ldr     x16, [x22, x16, lsl #3]
    b       3f
2:
    mov     x16, #-1
3:
    cmp     w15, #UMIR_JUMP_IR
    b.eq    4f
    cmp     w15, #UMIR_SKIP_NONZERO
    b.eq    5f
    cmp     w15, #UMIR_SKIP_ZERO
    b.eq    5f
    add     x28, x28, x12
    cmp     w15, #UMIR_EXIT
    b.eq    9f
    add     x17, x9, #1
    cmp     x17, x21
    b.hs    9f
    cmp     x16, x17
    b.eq    9f
    add     x28, x28, #1
    b       9f
4:
    sub     x12, x12, #1
    add     x28, x28, x12
    add     x28, x28, #1
    b       9f
5:
    sub     x12, x12, #1
    add     x28, x28, x12
    add     x28, x28, #1           // One conditional always remains.
    ldr     x17, [x14, #UMIR_OPERAND0_OFFSET]
    ldr     x17, [x25, x17, lsl #3]
    add     x12, x9, #1            // Original zero/fallthrough successor.
    cmp     x16, x17
    b.eq    9f
    cmp     x16, x12
    b.eq    9f
    add     x28, x28, #1
9:
    add     x27, x27, #1
    b       1b

10:
    LOAD_ADDR x9, Lf_new_count
    str     x28, [x9]
    lsl     x0, x28, #5
    bl      _um_alloc
    cbz     x0, Lf23_rebuild_original
    mov     x27, x0                // output IR
    LOAD_ADDR x9, Lf_old_new
    ldr     x28, [x9]
    mov     x9, #0                 // physical order index
    mov     x10, #0                // output index

Lf23_rebuild_block:
    cmp     x9, x21
    b.hs    Lf23_rebuild_done
    ldr     x11, [x22, x9, lsl #3] // block id
    ldr     x12, [x23, x11, lsl #3]
    ldr     x13, [x24, x11, lsl #3]
    sub     x14, x13, #1           // terminator index
    add     x15, x19, x14, lsl #5
    ldr     w16, [x15]
    add     x17, x9, #1
    cmp     x17, x21
    b.hs    11f
    ldr     x17, [x22, x17, lsl #3]
    b       12f
11:
    mov     x17, #-1               // physical successor
12:
    cmp     w16, #UMIR_JUMP_IR
    b.eq    14f
    cmp     w16, #UMIR_SKIP_NONZERO
    b.eq    14f
    cmp     w16, #UMIR_SKIP_ZERO
    b.eq    14f
    add     x14, x14, #1           // Copy the entire ordinary/exit block.
14:
    cmp     x12, x14
    b.hs    16f
    str     x10, [x28, x12, lsl #3]
    add     x0, x19, x12, lsl #5
    add     x1, x27, x10, lsl #5
    ldp     x2, x3, [x0]
    ldp     x4, x5, [x0, #16]
    stp     x2, x3, [x1]
    stp     x4, x5, [x1, #16]
    add     x12, x12, #1
    add     x10, x10, #1
    b       14b
16:
    cmp     w16, #UMIR_EXIT
    b.eq    Lf23_rebuild_next
    cmp     w16, #UMIR_JUMP_IR
    b.eq    Lf23_rebuild_jump
    cmp     w16, #UMIR_SKIP_NONZERO
    b.eq    Lf23_rebuild_skip
    cmp     w16, #UMIR_SKIP_ZERO
    b.eq    Lf23_rebuild_skip
    add     x0, x11, #1
    cmp     x0, x21
    b.hs    Lf23_rebuild_next
    cmp     x17, x0
    b.eq    Lf23_rebuild_next
    // Insert an explicit branch for a displaced implicit fallthrough.
    add     x1, x27, x10, lsl #5
    mov     w2, #UMIR_JUMP_IR
    str     w2, [x1, #UMIR_OPCODE_OFFSET]
    ldr     w2, [x15, #UMIR_SOURCE_LINE_OFFSET]
    str     w2, [x1, #UMIR_SOURCE_LINE_OFFSET]
    ldr     x2, [x26, x0, lsl #3]
    str     x2, [x1, #UMIR_OPERAND0_OFFSET]
    add     x10, x10, #1
    b       Lf23_rebuild_next

Lf23_rebuild_jump:
    str     x10, [x28, x14, lsl #3]
    ldr     x0, [x15, #UMIR_OPERAND0_OFFSET]
    ldr     x0, [x25, x0, lsl #3]
    add     x1, x27, x10, lsl #5
    ldp     x2, x3, [x15]
    ldp     x4, x5, [x15, #16]
    stp     x2, x3, [x1]
    stp     x4, x5, [x1, #16]
    ldr     x2, [x26, x0, lsl #3]
    str     x2, [x1, #UMIR_OPERAND0_OFFSET]
    add     x10, x10, #1
    b       Lf23_rebuild_next

Lf23_rebuild_skip:
    str     x10, [x28, x14, lsl #3]
    ldr     x0, [x15, #UMIR_OPERAND0_OFFSET]
    ldr     x0, [x25, x0, lsl #3]  // original taken successor block
    add     x1, x11, #1            // original fallthrough successor block
    add     x2, x27, x10, lsl #5
    ldr     w3, [x15, #UMIR_SOURCE_LINE_OFFSET]
    ldr     x5, [x15, #UMIR_PGO_EDGE0_OFFSET]
    ldr     x6, [x15, #UMIR_PGO_EDGE1_OFFSET]
    ldr     w7, [x15, #UMIR_OPCODE_OFFSET]
    cmp     w7, #UMIR_SKIP_NONZERO
    b.eq    Lf23_rebuild_markers_ready
    // SKIP_ZERO branches to its zero successor and falls through to its
    // nonzero successor.  Normalize both destinations and markers to the
    // semantic convention used below: x0/x5 are nonzero, x1/x6 are zero.
    mov     x7, x0
    mov     x0, x1
    mov     x1, x7
    mov     x7, x5
    mov     x5, x6
    mov     x6, x7
Lf23_rebuild_markers_ready:
    // x5 is the nonzero edge marker; x6 is the zero edge marker.
    cmp     x17, x1
    b.eq    17f
    cmp     x17, x0
    b.eq    18f
    // Neither edge is a physical fallthrough: branch nonzero, then jump zero.
17:
    mov     w4, #UMIR_SKIP_NONZERO
    str     w4, [x2, #UMIR_OPCODE_OFFSET]
    str     w3, [x2, #UMIR_SOURCE_LINE_OFFSET]
    ldr     x4, [x26, x0, lsl #3]
    str     x4, [x2, #UMIR_OPERAND0_OFFSET]
    str     x5, [x2, #UMIR_PGO_EDGE0_OFFSET]
    str     xzr, [x2, #UMIR_PGO_EDGE1_OFFSET]
    cmp     x17, x1
    b.ne    Lf23_rebuild_nonzero_marker_done
    str     x6, [x2, #UMIR_PGO_EDGE1_OFFSET]
Lf23_rebuild_nonzero_marker_done:
    add     x10, x10, #1
    cmp     x17, x1
    b.eq    Lf23_rebuild_next
    add     x2, x27, x10, lsl #5
    mov     w4, #UMIR_JUMP_IR
    str     w4, [x2, #UMIR_OPCODE_OFFSET]
    str     w3, [x2, #UMIR_SOURCE_LINE_OFFSET]
    ldr     x4, [x26, x1, lsl #3]
    str     x4, [x2, #UMIR_OPERAND0_OFFSET]
    str     x6, [x2, #UMIR_PGO_EDGE0_OFFSET]
    str     xzr, [x2, #UMIR_PGO_EDGE1_OFFSET]
    add     x10, x10, #1
    b       Lf23_rebuild_next
18:
    // Nonzero is the fallthrough, so invert and branch on zero.
    mov     w4, #UMIR_SKIP_ZERO
    str     w4, [x2, #UMIR_OPCODE_OFFSET]
    str     w3, [x2, #UMIR_SOURCE_LINE_OFFSET]
    ldr     x4, [x26, x1, lsl #3]
    str     x4, [x2, #UMIR_OPERAND0_OFFSET]
    str     x6, [x2, #UMIR_PGO_EDGE0_OFFSET]
    str     x5, [x2, #UMIR_PGO_EDGE1_OFFSET]
    add     x10, x10, #1

Lf23_rebuild_next:
    add     x9, x9, #1
    b       Lf23_rebuild_block

Lf23_rebuild_done:
    str     x10, [x28, x20, lsl #3]
    LOAD_ADDR x9, Lf_lines
    ldr     x11, [x9]
    LOAD_ADDR x9, Lf_line_count
    ldr     x12, [x9]
    mov     x13, #0
19:
    cmp     x13, x12
    b.hs    20f
    ldr     x14, [x11, x13, lsl #3]
    cmp     x14, x20
    csel    x14, x14, x20, ls
    ldr     x14, [x28, x14, lsl #3]
    str     x14, [x11, x13, lsl #3]
    add     x13, x13, #1
    b       19b
20:
    mov     x0, x27
    mov     x1, x10
    b       Lf23_rebuild_return
Lf23_rebuild_original:
    mov     x0, x19
    mov     x1, x20
Lf23_rebuild_return:
    ldp     x27, x28, [sp], #16
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

.section __TEXT,__const
// The 28 unordered nonzero two-layer masks over eight F2^3 labels.
Lf_pair_masks:
    .byte 0x03, 0x05, 0x09, 0x11, 0x21, 0x41, 0x81
    .byte 0x06, 0x0a, 0x12, 0x22, 0x42, 0x82
    .byte 0x0c, 0x14, 0x24, 0x44, 0x84
    .byte 0x18, 0x28, 0x48, 0x88
    .byte 0x30, 0x50, 0x90
    .byte 0x60, 0xa0
    .byte 0xc0

// Outer pentagon, spokes, and inner star of the Petersen graph.
Lp_petersen_edges:
    .byte 0,1, 1,2, 2,3, 3,4, 4,0
    .byte 0,5, 1,6, 2,7, 3,8, 4,9
    .byte 5,7, 7,9, 9,6, 6,8, 8,5

.section __DATA,__data
.p2align 3
Lf_ir:                    .quad 0
Lf_count:                 .quad 0
Lf_lines:                 .quad 0
Lf_line_count:            .quad 0
Lf_block_count:           .quad 0
Lf_edge_count:            .quad 0
Lf_scc_count:             .quad 0
Lf_covered_count:         .quad 0
Lf_certificate_valid:     .quad 0
Lf_original_score:        .quad 0
Lf_best_score:            .quad 0
Lf_changed:               .quad 0
Lf_f23_runs:              .quad 0
Lf_pgo_path:              .quad 0
Lf_pgo_template_path:     .quad 0
Lf_pgo_status:            .quad 0
Lf_pgo_loaded:            .quad 0
Lf_pgo_template_written:  .quad 0
Lf_cfg_fingerprint:       .quad 0
Lf_new_count:             .quad 0
Lf_leaders:               .quad 0
Lf_instr_block:           .quad 0
Lf_block_start:           .quad 0
Lf_block_end:             .quad 0
Lf_block_size:            .quad 0
Lf_edges:                 .quad 0
Lf_reach:                 .quad 0
Lf_scc:                   .quad 0
Lf_layer_degree:          .quad 0
Lf_identity:              .quad 0
Lf_candidate:             .quad 0
Lf_best:                  .quad 0
Lf_position:              .quad 0
Lf_succ:                  .quad 0
Lf_pred:                  .quad 0
Lf_edge_used:             .quad 0
Lf_seen:                  .quad 0
Lf_new_start:             .quad 0
Lf_old_new:               .quad 0
Lp_real_edges:            .quad 0
Lp_port_owner:            .quad 0
Lp_cubic_edges:           .quad 0
Lp_cubic_adj:             .quad 0
Lp_adj_count:             .quad 0
Lp_flow:                  .quad 0
Lp_tree_edge:             .quad 0
Lp_trail:                 .quad 0
Lp_tree_parent:           .quad 0
Lp_tree_parent_edge:      .quad 0
Lp_tree_order:            .quad 0
Lp_tree_seen:             .quad 0
Lp_t:                     .quad 0
Lp_solution:              .quad 0
Lp_pivot_cols:            .quad 0
Lp_matrix:                .quad 0
Lp_component_id:          .quad 0
Lp_real_count:            .quad 0
Lp_cubic_vertices:        .quad 0
Lp_cubic_edge_count:      .quad 0
Lp_trail_count:           .quad 0
Lp_flow_nodes:            .quad 0
Lp_solver_budget:         .quad 0
Lp_solver_exhausted:      .quad 0
Lp_nvars:                 .quad 0
Lp_nrows:                 .quad 0
Lp_row_words:             .quad 0
Lp_row_bytes:             .quad 0
Lp_expected_covered:      .quad 0
Lp_stage:                 .quad 0
