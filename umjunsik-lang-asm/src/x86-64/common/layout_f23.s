.include "target.inc"
.include "um_ir.inc"

.equ F23_MAX_IR,               4096
.equ F23_MAX_BLOCKS,            128
.equ F23_EDGE_SIZE,              32
.equ F23_EDGE_SRC,                0
.equ F23_EDGE_DST,                8
.equ F23_EDGE_WEIGHT,            16
.equ F23_EDGE_MASK,              24
.equ F23_EDGE_COVERED,           25
.equ F23_WEIGHT_FULL,          1024
.equ F23_WEIGHT_HALF,           512
.equ F23_FACTOR_BASELINE,        16
.equ F23_FACTOR_INSIDE,          19
.equ F23_FACTOR_OUTSIDE,         15
.equ F23_LAYER_COUNT,             8
.equ F23_SOLVER_BUDGET,      262144
.equ F23_STAGE_BUDGET_EXHAUSTED,  7
.equ F23_PGO_HEADER_SIZE,        32
.equ F23_PGO_RECORD_SIZE,        16
.equ F23_PGO_READ_CAPACITY,    8192
.equ F23_PGO_VERSION,             2
.equ F23_FINGERPRINT_SCHEMA,      2
.equ F23_EDGE_SCHEMA,             1
.ifndef F23_TARGET_ABI
.equ F23_TARGET_ABI,              2  # Linux/x86-64
.endif
.equ F23_FINGERPRINT_FALLBACK,    0
.equ F23_FINGERPRINT_CFG,         1

.text
.p2align 4
.globl um_layout_f23
.globl um_layout_f23_last_stats
.globl um_layout_f23_last_diagnostics
.globl um_layout_f23_debug_edge
.globl um_layout_f23_debug_validate_certificate
.extern um_alloc
.extern um_memcpy
.extern um_memset
.extern um_read_file
.extern um_write_file

.macro F23_ALLOC size_reg, state_slot
    movq    \size_reg, %rdi
    call    um_alloc
    testq   %rax, %rax
    jz      .Llayout_uninstrumented
    movq    %rax, \state_slot(%rip)
.endm

# Apply baseline plus eight certificate-centered ExtTSP layouts.
# RDI=IR, RSI=count, RDX=line map, RCX=line count, R8=PGO, R9=template.
# Returns RAX=IR, RDX=count, RCX=status (0, invalid profile=1, template=2).
um_layout_f23:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $40, %rsp
    movq    %rdi, %r12
    movq    %rsi, %r13
    movq    %rdx, %r14
    movq    %rcx, %r15
    movq    %r12, f_ir(%rip)
    movq    %r13, f_count(%rip)
    movq    %r14, f_lines(%rip)
    movq    %r15, f_line_count(%rip)
    movq    %r8, f_pgo_path(%rip)
    movq    %r9, f_template_path(%rip)
    movq    $0, f_block_count(%rip)
    movq    $0, f_edge_count(%rip)
    movq    $0, f_covered_count(%rip)
    movq    $0, f_original_score(%rip)
    movq    $0, f_best_score(%rip)
    movq    $0, f_changed(%rip)
    movq    $0, f_f23_runs(%rip)
    movq    $0, f_pgo_loaded(%rip)
    movq    $0, f_template_written(%rip)
    movq    $0, f_certificate_stage(%rip)
    movq    $0, f_mask_diversity(%rip)
    movq    $0, f_layer_diversity(%rip)
    movq    $0, f_candidate_diversity(%rip)
    movq    $F23_SOLVER_BUDGET, f_solver_budget_remaining(%rip)
    movq    $0, f_solver_exhausted(%rip)
    movq    $0, f_uninstrumented_fallback(%rip)
    cmpq    $1, %r13
    jb      .Llayout_uninstrumented
    cmpq    $F23_MAX_IR, %r13
    ja      .Llayout_uninstrumented

    leaq    1(%r13), %rbx
    F23_ALLOC %rbx, f_leaders
    movq    %rbx, %rax
    shlq    $3, %rax
    movq    %rax, -48(%rbp)
    F23_ALLOC %rax, f_instr_block
    movq    -48(%rbp), %rax
    F23_ALLOC %rax, f_block_start
    movq    -48(%rbp), %rax
    F23_ALLOC %rax, f_block_end
    movq    -48(%rbp), %rax
    F23_ALLOC %rax, f_block_size
    movq    -48(%rbp), %rax
    F23_ALLOC %rax, f_identity
    movq    -48(%rbp), %rax
    F23_ALLOC %rax, f_candidate
    movq    -48(%rbp), %rax
    F23_ALLOC %rax, f_best
    movq    -48(%rbp), %rax
    F23_ALLOC %rax, f_position
    movq    -48(%rbp), %rax
    F23_ALLOC %rax, f_succ
    movq    -48(%rbp), %rax
    F23_ALLOC %rax, f_pred
    movq    %rbx, %rax
    F23_ALLOC %rax, f_seen
    movq    -48(%rbp), %rax
    F23_ALLOC %rax, f_new_start
    movq    -48(%rbp), %rax
    F23_ALLOC %rax, f_old_new
    movq    %rbx, %rax
    shlq    $6, %rax               # at most two edges per block
    F23_ALLOC %rax, f_edges
    movq    %rbx, %rax
    shlq    $1, %rax
    F23_ALLOC %rax, f_edge_used

    call    f_build_cfg
    testl   %eax, %eax
    jnz     .Llayout_uninstrumented
    call    f_cfg_fingerprint
    movq    %rax, f_fingerprint(%rip)
    cmpq    $0, f_template_path(%rip)
    je      .Llayout_profile
    call    f_write_pgo_template
    testl   %eax, %eax
    jnz     .Llayout_template_error
    movq    $1, f_template_written(%rip)
.Llayout_profile:
    cmpq    $0, f_pgo_path(%rip)
    je      .Llayout_prepare
    call    f_load_pgo
    testl   %eax, %eax
    jnz     .Llayout_profile_error
    movq    $1, f_pgo_loaded(%rip)
.Llayout_prepare:
    movq    f_block_count(%rip), %rbx
    cmpq    $3, %rbx
    jb      .Llayout_original
    cmpq    $F23_MAX_BLOCKS, %rbx
    ja      .Llayout_original
    movq    %rbx, %rax
    imulq   %rbx, %rax
    F23_ALLOC %rax, f_reach
    movq    %rbx, %rax
    F23_ALLOC %rax, f_parity
    movq    %rbx, %rax
    shlq    $3, %rax
    F23_ALLOC %rax, f_degree
    movq    f_edge_count(%rip), %rax
    shlq    $3, %rax
    F23_ALLOC %rax, f_trail

    call    f_make_certificate

    movq    f_identity(%rip), %r14
    movq    f_best(%rip), %r15
    xorq    %rbx, %rbx
.Llayout_identity:
    cmpq    f_block_count(%rip), %rbx
    jae     .Llayout_identity_done
    movq    %rbx, (%r14,%rbx,8)
    movq    %rbx, (%r15,%rbx,8)
    incq    %rbx
    jmp     .Llayout_identity
.Llayout_identity_done:
    movq    %r14, %rdi
    call    f_score_order
    movq    %rax, f_original_score(%rip)
    movq    %rax, f_best_score(%rip)
    movq    $-1, %rdi
    call    f_greedy_order
    movq    f_candidate(%rip), %rdi
    call    f_consider_candidate
    cmpq    $0, f_covered_count(%rip)
    je      .Llayout_candidates_done
    xorq    %rbx, %rbx
.Llayout_centered:
    cmpq    $F23_LAYER_COUNT, %rbx
    jae     .Llayout_candidates_done
    movq    %rbx, %rdi
    call    f_greedy_order
    call    f_record_candidate_order
    incq    f_f23_runs(%rip)
    movq    f_candidate(%rip), %rdi
    call    f_consider_candidate
    incq    %rbx
    jmp     .Llayout_centered
.Llayout_candidates_done:
    cmpq    $0, f_changed(%rip)
    je      .Llayout_original
    call    f_rebuild_ir
    xorq    %rcx, %rcx
    jmp     .Llayout_return

# Layout limits and unsupported CFGs intentionally disable edge
# instrumentation.  They still participate in automatic PGO by using a
# semantic-IR fingerprint and a valid zero-record sidecar, so fresh and
# subsequent compilations follow the same safe baseline path.
.Llayout_uninstrumented:
    movq    $1, f_uninstrumented_fallback(%rip)
    movq    $0, f_block_count(%rip)
    movq    $0, f_edge_count(%rip)
    movq    $0, f_covered_count(%rip)
    call    f_clear_pgo_markers
    call    f_fallback_fingerprint
    movq    %rax, f_fingerprint(%rip)
    cmpq    $0, f_template_path(%rip)
    je      .Llayout_uninstrumented_profile
    call    f_write_pgo_template
    testl   %eax, %eax
    jnz     .Llayout_template_error
    movq    $1, f_template_written(%rip)
.Llayout_uninstrumented_profile:
    cmpq    $0, f_pgo_path(%rip)
    je      .Llayout_original
    call    f_load_pgo
    testl   %eax, %eax
    jnz     .Llayout_profile_error
    movq    $1, f_pgo_loaded(%rip)
    jmp     .Llayout_original

.Llayout_original:
    movq    f_ir(%rip), %rax
    movq    f_count(%rip), %rdx
    xorq    %rcx, %rcx
    jmp     .Llayout_return
.Llayout_profile_error:
    movq    f_ir(%rip), %rax
    movq    f_count(%rip), %rdx
    movq    $1, %rcx
    jmp     .Llayout_return
.Llayout_template_error:
    movq    f_ir(%rip), %rax
    movq    f_count(%rip), %rdx
    movq    $2, %rcx
.Llayout_return:
    addq    $40, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

# Conservative x86-64 byte sizes used consistently by every candidate.
f_opcode_size:
    cmpl    $UMIR_CONST, %edi
    je      .Lsize_12
    cmpl    $UMIR_LOAD, %edi
    je      .Lsize_8
    cmpl    $UMIR_STORE, %edi
    je      .Lsize_8
    cmpl    $UMIR_ADD, %edi
    je      .Lsize_8
    cmpl    $UMIR_MUL, %edi
    je      .Lsize_8
    cmpl    $UMIR_NEG, %edi
    je      .Lsize_4
    cmpl    $UMIR_DROP, %edi
    je      .Lsize_4
    cmpl    $UMIR_JUMP_IR, %edi
    je      .Lsize_5
    cmpl    $UMIR_JUMP, %edi
    je      .Lsize_5
    cmpl    $UMIR_SHL, %edi
    je      .Lsize_5
    cmpl    $UMIR_ZERO, %edi
    je      .Lsize_8
    cmpl    $UMIR_ADD_CONST, %edi
    je      .Lsize_16
    cmpl    $UMIR_MUL_CONST, %edi
    je      .Lsize_24
    movq    $16, %rax
    ret
.Lsize_4:  movq $4, %rax; ret
.Lsize_5:  movq $5, %rax; ret
.Lsize_8:  movq $8, %rax; ret
.Lsize_12: movq $12, %rax; ret
.Lsize_16: movq $16, %rax; ret
.Lsize_24: movq $24, %rax; ret

# Discover leaders, enumerate blocks, and retain directed edge occurrences.
f_build_cfg:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $40, %rsp
    movq    f_ir(%rip), %r12
    movq    f_count(%rip), %r13
    movq    f_leaders(%rip), %r14
    movb    $1, (%r14)
    xorq    %rbx, %rbx
.Lcfg_leaders:
    cmpq    %r13, %rbx
    jae     .Lcfg_enumerate
    movq    %rbx, %rax
    shlq    $5, %rax
    addq    %r12, %rax
    movq    $0, UMIR_PGO_EDGE0_OFFSET(%rax)
    movq    $0, UMIR_PGO_EDGE1_OFFSET(%rax)
    movl    (%rax), %ecx
    cmpl    $UMIR_JUMP, %ecx
    je      .Lcfg_unsupported
    cmpl    $UMIR_JUMP_IR, %ecx
    je      .Lcfg_mark_branch
    cmpl    $UMIR_SKIP_NONZERO, %ecx
    je      .Lcfg_mark_branch
    cmpl    $UMIR_SKIP_ZERO, %ecx
    je      .Lcfg_mark_branch
    cmpl    $UMIR_EXIT, %ecx
    jne     .Lcfg_leader_next
    jmp     .Lcfg_mark_after
.Lcfg_mark_branch:
    movq    8(%rax), %rdx
    cmpq    %r13, %rdx
    jae     .Lcfg_unsupported
    movb    $1, (%r14,%rdx)
.Lcfg_mark_after:
    leaq    1(%rbx), %rdx
    cmpq    %r13, %rdx
    jae     .Lcfg_leader_next
    movb    $1, (%r14,%rdx)
.Lcfg_leader_next:
    incq    %rbx
    jmp     .Lcfg_leaders
.Lcfg_enumerate:
    movq    f_block_start(%rip), %r15
    xorq    %rbx, %rbx
    xorq    %r10, %r10
.Lcfg_enum_loop:
    cmpq    %r13, %rbx
    jae     .Lcfg_enum_done
    cmpb    $0, (%r14,%rbx)
    je      .Lcfg_enum_next
    movq    %rbx, (%r15,%r10,8)
    incq    %r10
    cmpq    $F23_MAX_BLOCKS, %r10
    ja      .Lcfg_unsupported
.Lcfg_enum_next:
    incq    %rbx
    jmp     .Lcfg_enum_loop
.Lcfg_enum_done:
    movq    %r10, f_block_count(%rip)
    testq   %r10, %r10
    jz      .Lcfg_unsupported
    movq    %r10, -48(%rbp)
    movq    f_block_end(%rip), %r14
    movq    f_instr_block(%rip), %r8
    movq    f_block_size(%rip), %r9
    xorq    %rbx, %rbx
.Lcfg_metadata:
    cmpq    -48(%rbp), %rbx
    jae     .Lcfg_edges
    movq    (%r15,%rbx,8), %r10
    leaq    1(%rbx), %rax
    cmpq    -48(%rbp), %rax
    jae     .Lcfg_last_end
    movq    (%r15,%rax,8), %r11
    jmp     .Lcfg_have_end
.Lcfg_last_end:
    movq    %r13, %r11
.Lcfg_have_end:
    movq    %r11, (%r14,%rbx,8)
    xorq    %rdx, %rdx
.Lcfg_instruction:
    cmpq    %r11, %r10
    jae     .Lcfg_block_size
    movq    %rbx, (%r8,%r10,8)
    movq    %r10, %rax
    shlq    $5, %rax
    addq    %r12, %rax
    movl    (%rax), %edi
    call    f_opcode_size
    addq    %rax, %rdx
    incq    %r10
    jmp     .Lcfg_instruction
.Lcfg_block_size:
    testq   %rdx, %rdx
    jnz     .Lcfg_store_size
    movq    $1, %rdx
.Lcfg_store_size:
    movq    %rdx, (%r9,%rbx,8)
    incq    %rbx
    jmp     .Lcfg_metadata
.Lcfg_edges:
    movq    $0, f_edge_count(%rip)
    xorq    %rbx, %rbx
.Lcfg_edge_loop:
    cmpq    -48(%rbp), %rbx
    jae     .Lcfg_success
    movq    (%r14,%rbx,8), %rax
    testq   %rax, %rax
    jz      .Lcfg_unsupported
    decq    %rax
    shlq    $5, %rax
    addq    %r12, %rax
    movl    (%rax), %ecx
    cmpl    $UMIR_EXIT, %ecx
    je      .Lcfg_edge_next
    cmpl    $UMIR_JUMP_IR, %ecx
    je      .Lcfg_jump_edge
    cmpl    $UMIR_SKIP_NONZERO, %ecx
    je      .Lcfg_skip_edges
    cmpl    $UMIR_SKIP_ZERO, %ecx
    je      .Lcfg_skip_edges
    leaq    1(%rbx), %rsi
    cmpq    -48(%rbp), %rsi
    jae     .Lcfg_edge_next
    movq    %rbx, %rdi
    movq    $F23_WEIGHT_FULL, %rdx
    call    f_add_edge
    jmp     .Lcfg_edge_next
.Lcfg_jump_edge:
    movq    8(%rax), %rdx
    movq    f_instr_block(%rip), %rcx
    movq    (%rcx,%rdx,8), %rsi
    movq    %rbx, %rdi
    movq    $F23_WEIGHT_FULL, %rdx
    call    f_add_edge
    jmp     .Lcfg_edge_next
.Lcfg_skip_edges:
    movq    8(%rax), %rdx
    movq    f_instr_block(%rip), %rcx
    movq    (%rcx,%rdx,8), %rsi
    movq    %rbx, %rdi
    movq    $F23_WEIGHT_HALF, %rdx
    call    f_add_edge
    leaq    1(%rbx), %rsi
    cmpq    -48(%rbp), %rsi
    jae     .Lcfg_unsupported
    movq    %rbx, %rdi
    movq    $F23_WEIGHT_HALF, %rdx
    call    f_add_edge
.Lcfg_edge_next:
    incq    %rbx
    jmp     .Lcfg_edge_loop
.Lcfg_success:
    xorl    %eax, %eax
    jmp     .Lcfg_return
.Lcfg_unsupported:
    movl    $1, %eax
.Lcfg_return:
    addq    $40, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

# Append one edge without coalescing parallel or antiparallel occurrences.
f_add_edge:
    movq    f_edge_count(%rip), %rax
    movq    f_edges(%rip), %r8
    movq    %rax, %r9
    shlq    $5, %r9
    addq    %r8, %r9
    movq    %rdi, F23_EDGE_SRC(%r9)
    movq    %rsi, F23_EDGE_DST(%r9)
    movq    %rdx, F23_EDGE_WEIGHT(%r9)
    movq    f_block_end(%rip), %r10
    movq    (%r10,%rdi,8), %r10
    decq    %r10
    shlq    $5, %r10
    addq    f_ir(%rip), %r10
    leaq    1(%rax), %r11
    cmpq    $0, UMIR_PGO_EDGE0_OFFSET(%r10)
    jne     .Ladd_edge_second_marker
    movq    %r11, UMIR_PGO_EDGE0_OFFSET(%r10)
    jmp     .Ladd_edge_marker_done
.Ladd_edge_second_marker:
    movq    %r11, UMIR_PGO_EDGE1_OFFSET(%r10)
.Ladd_edge_marker_done:
    incq    %rax
    movq    %rax, f_edge_count(%rip)
    ret

# Fold one little-endian qword into an FNV-1a accumulator.
f_hash_u64:
    movq    %rdi, %rax
    movq    %rsi, %rdx
    movabsq $1099511628211, %r8
    movl    $8, %ecx
.Lhash_byte:
    movzbl  %dl, %r9d
    xorq    %r9, %rax
    imulq   %r8, %rax
    shrq    $8, %rdx
    decl    %ecx
    jnz     .Lhash_byte
    ret

# Remove every instrumentation marker before an uninstrumented fallback.
f_clear_pgo_markers:
    movq    f_ir(%rip), %r8
    movq    f_count(%rip), %r9
    xorq    %rcx, %rcx
.Lclear_marker_loop:
    cmpq    %r9, %rcx
    jae     .Lclear_marker_return
    movq    %rcx, %rax
    shlq    $5, %rax
    addq    %r8, %rax
    movq    $0, UMIR_PGO_EDGE0_OFFSET(%rax)
    movq    $0, UMIR_PGO_EDGE1_OFFSET(%rax)
    incq    %rcx
    jmp     .Lclear_marker_loop
.Lclear_marker_return:
    ret

# Hash the canonical optimized, pre-layout IR identity shared by regular CFG
# and uninstrumented fallback profiles. Source lines are diagnostic metadata.
# Operand 1/2 are layout-owned PGO markers and are folded as canonical zeroes.
f_ir_fingerprint:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $8, %rsp
    movabsq $14695981039346656037, %r12
    movq    %r12, %rdi
    movabsq $0x554d495250474f32, %rsi
    call    f_hash_u64
    movq    %rax, %r12
    movq    %r12, %rdi
    movq    $F23_FINGERPRINT_SCHEMA, %rsi
    call    f_hash_u64
    movq    %rax, %r12
    movq    %r12, %rdi
    movq    $F23_PGO_VERSION, %rsi
    call    f_hash_u64
    movq    %rax, %r12
    movq    %r12, %rdi
    movq    $UMIR_SCHEMA_VERSION, %rsi
    call    f_hash_u64
    movq    %rax, %r12
    movq    %r12, %rdi
    movq    $F23_EDGE_SCHEMA, %rsi
    call    f_hash_u64
    movq    %rax, %r12
    movq    %r12, %rdi
    movq    $F23_TARGET_ABI, %rsi
    call    f_hash_u64
    movq    %rax, %r12
    movq    %r12, %rdi
    movq    $UMIR_INSTRUCTION_SIZE, %rsi
    call    f_hash_u64
    movq    %rax, %r12
    movq    %r12, %rdi
    movq    f_count(%rip), %rsi
    call    f_hash_u64
    movq    %rax, %r12
    movq    f_ir(%rip), %r13
    movq    f_count(%rip), %r14
    xorq    %rbx, %rbx
.Lir_fingerprint_record:
    cmpq    %r14, %rbx
    jae     .Lir_fingerprint_done
    movq    %rbx, %r15
    shlq    $5, %r15
    addq    %r13, %r15
    movq    %r12, %rdi
    movq    %rbx, %rsi
    call    f_hash_u64
    movq    %rax, %r12
    movq    %r12, %rdi
    movl    UMIR_OPCODE_OFFSET(%r15), %esi
    call    f_hash_u64
    movq    %rax, %r12
    xorl    %esi, %esi
    movl    UMIR_OPCODE_OFFSET(%r15), %eax
    cmpl    $UMIR_CONST, %eax
    je      .Lir_fingerprint_operand
    cmpl    $UMIR_LOAD, %eax
    je      .Lir_fingerprint_operand
    cmpl    $UMIR_STORE, %eax
    je      .Lir_fingerprint_operand
    cmpl    $UMIR_JUMP, %eax
    je      .Lir_fingerprint_operand
    cmpl    $UMIR_JUMP_IR, %eax
    je      .Lir_fingerprint_operand
    cmpl    $UMIR_SKIP_NONZERO, %eax
    je      .Lir_fingerprint_operand
    cmpl    $UMIR_SKIP_ZERO, %eax
    je      .Lir_fingerprint_operand
    cmpl    $UMIR_SHL, %eax
    je      .Lir_fingerprint_operand
    cmpl    $UMIR_ADD_CONST, %eax
    je      .Lir_fingerprint_operand
    cmpl    $UMIR_MUL_CONST, %eax
    jne     .Lir_fingerprint_hash_operand
.Lir_fingerprint_operand:
    movq    UMIR_OPERAND0_OFFSET(%r15), %rsi
.Lir_fingerprint_hash_operand:
    movq    %r12, %rdi
    call    f_hash_u64
    movq    %rax, %r12
    # Fold both reserved operands explicitly so the v2 record has a fixed
    # five-word shape without depending on installed edge-marker values.
    movq    %r12, %rdi
    xorq    %rsi, %rsi
    call    f_hash_u64
    movq    %rax, %r12
    movq    %r12, %rdi
    xorq    %rsi, %rsi
    call    f_hash_u64
    movq    %rax, %r12
    incq    %rbx
    jmp     .Lir_fingerprint_record
.Lir_fingerprint_done:
    movq    %r12, %rax
    addq    $8, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

# Complete the zero-edge fallback identity with its mode and empty CFG shape.
f_fallback_fingerprint:
    pushq   %rbp
    movq    %rsp, %rbp
    call    f_ir_fingerprint
    movq    %rax, %rdi
    movq    $F23_FINGERPRINT_FALLBACK, %rsi
    call    f_hash_u64
    movq    %rax, %rdi
    xorq    %rsi, %rsi             # block count
    call    f_hash_u64
    movq    %rax, %rdi
    xorq    %rsi, %rsi             # edge count
    call    f_hash_u64
    leave
    ret

# Hash the optimized, pre-layout CFG identity for PGO compatibility.
f_cfg_fingerprint:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $8, %rsp
    call    f_ir_fingerprint
    movq    %rax, %r12
    movq    %r12, %rdi
    movq    $F23_FINGERPRINT_CFG, %rsi
    call    f_hash_u64
    movq    %rax, %r12
    movq    %r12, %rdi
    movq    f_block_count(%rip), %rsi
    call    f_hash_u64
    movq    %rax, %r12
    movq    %r12, %rdi
    movq    f_edge_count(%rip), %rsi
    call    f_hash_u64
    movq    %rax, %r12
    movq    f_block_start(%rip), %r13
    movq    f_block_end(%rip), %r14
    movq    f_block_size(%rip), %r15
    xorq    %rbx, %rbx
.Lfingerprint_blocks:
    cmpq    f_block_count(%rip), %rbx
    jae     .Lfingerprint_edges
    movq    %r12, %rdi
    movq    %rbx, %rsi
    call    f_hash_u64
    movq    %rax, %r12
    movq    %r12, %rdi
    movq    (%r13,%rbx,8), %rsi
    call    f_hash_u64
    movq    %rax, %r12
    movq    %r12, %rdi
    movq    (%r14,%rbx,8), %rsi
    call    f_hash_u64
    movq    %rax, %r12
    movq    %r12, %rdi
    movq    (%r15,%rbx,8), %rsi
    call    f_hash_u64
    movq    %rax, %r12
    movq    (%r14,%rbx,8), %rax
    decq    %rax
    shlq    $5, %rax
    addq    f_ir(%rip), %rax
    movl    (%rax), %esi
    movq    %r12, %rdi
    call    f_hash_u64
    movq    %rax, %r12
    incq    %rbx
    jmp     .Lfingerprint_blocks
.Lfingerprint_edges:
    movq    f_edges(%rip), %r13
    xorq    %rbx, %rbx
.Lfingerprint_edge_loop:
    cmpq    f_edge_count(%rip), %rbx
    jae     .Lfingerprint_done
    movq    %rbx, %r14
    shlq    $5, %r14
    addq    %r13, %r14
    movq    %r12, %rdi
    movq    %rbx, %rsi
    call    f_hash_u64
    movq    %rax, %r12
    movq    %r12, %rdi
    movq    F23_EDGE_SRC(%r14), %rsi
    call    f_hash_u64
    movq    %rax, %r12
    movq    %r12, %rdi
    movq    F23_EDGE_DST(%r14), %rsi
    call    f_hash_u64
    movq    %rax, %r12
    incq    %rbx
    jmp     .Lfingerprint_edge_loop
.Lfingerprint_done:
    movq    %r12, %rax
    addq    $8, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

# Write a complete UMPGO v2 template with zero runtime counts.
f_write_pgo_template:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $8, %rsp
    movq    f_edge_count(%rip), %r12
    movq    %r12, %r13
    shlq    $4, %r13
    addq    $F23_PGO_HEADER_SIZE, %r13
    movq    %r13, %rdi
    call    um_alloc
    testq   %rax, %rax
    jz      .Ltemplate_fail
    movq    %rax, %r14
    movabsq $0x0034364f47504d55, %rax
    movq    %rax, 0(%r14)
    movl    $F23_PGO_VERSION, 8(%r14)
    movl    $F23_PGO_HEADER_SIZE, 12(%r14)
    movq    f_fingerprint(%rip), %rax
    movq    %rax, 16(%r14)
    movl    %r12d, 24(%r14)
    movl    $F23_PGO_RECORD_SIZE, 28(%r14)
    movq    f_edges(%rip), %r15
    xorq    %rbx, %rbx
.Ltemplate_records:
    cmpq    %r12, %rbx
    jae     .Ltemplate_write
    leaq    F23_PGO_HEADER_SIZE(%r14), %rax
    movq    %rbx, %rdx
    shlq    $4, %rdx
    addq    %rdx, %rax
    movl    %ebx, 0(%rax)
    movl    $0, 4(%rax)
    movq    $0, 8(%rax)
    incq    %rbx
    jmp     .Ltemplate_records
.Ltemplate_write:
    movq    f_template_path(%rip), %rdi
    movq    %r14, %rsi
    movq    %r13, %rdx
    movq    $420, %rcx
    call    um_write_file
    jmp     .Ltemplate_return
.Ltemplate_fail:
    movl    $1, %eax
.Ltemplate_return:
    addq    $8, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

# Validate every UMPGO v2 field before installing profile counts.
f_load_pgo:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $8, %rsp
    movq    f_pgo_path(%rip), %rdi
    movq    $F23_PGO_READ_CAPACITY, %rsi
    call    um_read_file
    testq   %rax, %rax
    jz      .Lprofile_fail
    movq    %rax, %r12
    movq    %rdx, %r13
    cmpq    $F23_PGO_HEADER_SIZE, %r13
    jb      .Lprofile_fail
    movabsq $0x0034364f47504d55, %rax
    cmpq    %rax, 0(%r12)
    jne     .Lprofile_fail
    cmpl    $F23_PGO_VERSION, 8(%r12)
    jne     .Lprofile_fail
    cmpl    $F23_PGO_HEADER_SIZE, 12(%r12)
    jne     .Lprofile_fail
    cmpl    $F23_PGO_RECORD_SIZE, 28(%r12)
    jne     .Lprofile_fail
    movq    f_fingerprint(%rip), %rax
    cmpq    %rax, 16(%r12)
    jne     .Lprofile_fail
    movq    f_edge_count(%rip), %r14
    movl    24(%r12), %eax
    cmpq    %rax, %r14
    jne     .Lprofile_fail
    movq    %r14, %rax
    shlq    $4, %rax
    addq    $F23_PGO_HEADER_SIZE, %rax
    cmpq    %rax, %r13
    jne     .Lprofile_fail
    movq    f_edges(%rip), %r15
    xorq    %rbx, %rbx
    movabsq $0x000000ffffffffff, %r11
    movq    $0, (%rsp)
.Lprofile_records:
    cmpq    %r14, %rbx
    jae     .Lprofile_success
    leaq    F23_PGO_HEADER_SIZE(%r12), %rax
    movq    %rbx, %rdx
    shlq    $4, %rdx
    addq    %rdx, %rax
    movl    0(%rax), %ecx
    cmpq    %rbx, %rcx
    jne     .Lprofile_fail
    cmpl    $0, 4(%rax)
    jne     .Lprofile_fail
    movq    8(%rax), %rdx
    cmpq    %r11, %rdx
    ja      .Lprofile_fail
    orq     %rdx, (%rsp)
    incq    %rbx
    jmp     .Lprofile_records
.Lprofile_success:
    cmpq    $0, (%rsp)
    je      .Lprofile_keep_structural
    xorq    %rbx, %rbx
.Lprofile_install:
    cmpq    %r14, %rbx
    jae     .Lprofile_keep_structural
    leaq    F23_PGO_HEADER_SIZE(%r12), %rax
    movq    %rbx, %rdx
    shlq    $4, %rdx
    addq    %rdx, %rax
    movq    8(%rax), %rdx
    movq    %rbx, %rcx
    shlq    $5, %rcx
    addq    %r15, %rcx
    movq    %rdx, F23_EDGE_WEIGHT(%rcx)
    incq    %rbx
    jmp     .Lprofile_install
.Lprofile_keep_structural:
    xorl    %eax, %eax
    jmp     .Lprofile_return
.Lprofile_fail:
    movl    $1, %eax
.Lprofile_return:
    addq    $8, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

# Build SCC reachability, solve exact 2-of-8 parity constraints, and verify.
f_make_certificate:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $24, %rsp
    movq    f_block_count(%rip), %r12
    movq    f_reach(%rip), %r13
    movq    %r12, %rdx
    imulq   %r12, %rdx
    movq    %r13, %rdi
    xorl    %esi, %esi
    call    um_memset
    xorq    %rbx, %rbx
.Lcert_diagonal:
    cmpq    %r12, %rbx
    jae     .Lcert_direct_edges
    movq    %rbx, %rax
    imulq   %r12, %rax
    addq    %rbx, %rax
    movb    $1, (%r13,%rax)
    incq    %rbx
    jmp     .Lcert_diagonal
.Lcert_direct_edges:
    movq    f_edges(%rip), %r14
    xorq    %rbx, %rbx
.Lcert_direct_loop:
    cmpq    f_edge_count(%rip), %rbx
    jae     .Lcert_warshall
    movq    %rbx, %rax
    shlq    $5, %rax
    addq    %r14, %rax
    movq    F23_EDGE_SRC(%rax), %rcx
    imulq   %r12, %rcx
    addq    F23_EDGE_DST(%rax), %rcx
    movb    $1, (%r13,%rcx)
    incq    %rbx
    jmp     .Lcert_direct_loop
.Lcert_warshall:
    xorq    %r15, %r15             # k
.Lcert_warshall_k:
    cmpq    %r12, %r15
    jae     .Lcert_prepare
    xorq    %rbx, %rbx             # i
.Lcert_warshall_i:
    cmpq    %r12, %rbx
    jae     .Lcert_next_k
    movq    %rbx, %rax
    imulq   %r12, %rax
    addq    %r15, %rax
    cmpb    $0, (%r13,%rax)
    je      .Lcert_next_i
    xorq    %rcx, %rcx             # j
.Lcert_warshall_j:
    cmpq    %r12, %rcx
    jae     .Lcert_next_i
    movq    %r15, %rax
    imulq   %r12, %rax
    addq    %rcx, %rax
    cmpb    $0, (%r13,%rax)
    je      .Lcert_next_j
    movq    %rbx, %rax
    imulq   %r12, %rax
    addq    %rcx, %rax
    movb    $1, (%r13,%rax)
.Lcert_next_j:
    incq    %rcx
    jmp     .Lcert_warshall_j
.Lcert_next_i:
    incq    %rbx
    jmp     .Lcert_warshall_i
.Lcert_next_k:
    incq    %r15
    jmp     .Lcert_warshall_k
.Lcert_prepare:
    movq    $1, f_certificate_stage(%rip)
    movq    $F23_SOLVER_BUDGET, f_solver_budget_remaining(%rip)
    movq    $0, f_solver_exhausted(%rip)
    movq    f_parity(%rip), %rdi
    xorl    %esi, %esi
    movq    %r12, %rdx
    call    um_memset
    movq    f_degree(%rip), %rdi
    xorl    %esi, %esi
    movq    %r12, %rdx
    shlq    $3, %rdx
    call    um_memset
    movq    $0, f_covered_count(%rip)
    movq    $0, f_trail_count(%rip)
    xorq    %rbx, %rbx
.Lcert_cover_edges:
    cmpq    f_edge_count(%rip), %rbx
    jae     .Lcert_search
    movq    %rbx, %rax
    shlq    $5, %rax
    addq    %r14, %rax
    movb    $0, F23_EDGE_MASK(%rax)
    movb    $0, F23_EDGE_COVERED(%rax)
    movq    F23_EDGE_SRC(%rax), %rcx
    movq    F23_EDGE_DST(%rax), %rdx
    movq    %rdx, %rsi
    imulq   %r12, %rsi
    addq    %rcx, %rsi             # reach[dst][src]
    cmpb    $0, (%r13,%rsi)
    je      .Lcert_cover_next
    movb    $1, F23_EDGE_COVERED(%rax)
    incq    f_covered_count(%rip)
    cmpq    %rdx, %rcx
    jne     .Lcert_nonself
    # A self edge is unconstrained by vertex parity.  Rotate its canonical
    # exact-2 choice by edge ordinal so independent loops do not all collapse
    # onto layers 0 and 1.
    pushq   %rax
    movq    %rbx, %rax
    xorl    %edx, %edx
    movq    $28, %rsi
    divq    %rsi
    leaq    f_pair_masks(%rip), %rsi
    movzbl  (%rsi,%rdx), %ecx
    popq    %rax
    movb    %cl, F23_EDGE_MASK(%rax)
    jmp     .Lcert_cover_next
.Lcert_nonself:
    movq    f_degree(%rip), %rsi
    incq    (%rsi,%rcx,8)
    incq    (%rsi,%rdx,8)
.Lcert_cover_next:
    incq    %rbx
    jmp     .Lcert_cover_edges
.Lcert_search:
    cmpq    $0, f_covered_count(%rip)
    je      .Lcert_verify_prepare
    call    f_cert_search
    testl   %eax, %eax
    jz      .Lcert_invalid
.Lcert_verify_prepare:
    movq    $2, f_certificate_stage(%rip)
    xorq    %rdi, %rdi
    movq    f_edge_count(%rip), %rsi
    call    f_validate_certificate
    testl   %eax, %eax
    jz      .Lcert_invalid
.Lcert_measured:
    call    f_measure_certificate
.Lcert_verified:
    movq    $3, f_certificate_stage(%rip)
    jmp     .Lcert_return
.Lcert_invalid:
    # Certificate failure is a safe baseline-only fallback.
    # Preserve ordinary construction/verification stages, but distinguish a
    # deterministic solver-budget fallback from a malformed certificate.
    cmpq    $0, f_solver_exhausted(%rip)
    je      .Lcert_invalid_stage_ready
    movq    $F23_STAGE_BUDGET_EXHAUSTED, f_certificate_stage(%rip)
.Lcert_invalid_stage_ready:
    xorq    %rbx, %rbx
.Lcert_clear_loop:
    cmpq    f_edge_count(%rip), %rbx
    jae     .Lcert_clear_done
    movq    %rbx, %rax
    shlq    $5, %rax
    addq    %r14, %rax
    movw    $0, F23_EDGE_MASK(%rax)
    incq    %rbx
    jmp     .Lcert_clear_loop
.Lcert_clear_done:
    movq    $0, f_covered_count(%rip)
.Lcert_return:
    addq    $24, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

# Derive exact diversity telemetry from the verified certificate.  Each layer
# pattern is a 256-bit edge-membership vector (the CFG has at most 256 edge
# occurrences), so the comparison is collision-free.
f_measure_certificate:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $8, %rsp
    movq    $0, f_mask_diversity(%rip)
    movq    $0, f_layer_diversity(%rip)
    leaq    f_seen_masks(%rip), %rdi
    xorl    %esi, %esi
    movq    $256, %rdx
    call    um_memset
    leaq    f_layer_patterns(%rip), %rdi
    xorl    %esi, %esi
    movq    $256, %rdx
    call    um_memset
    movq    f_edges(%rip), %r12
    movq    f_edge_count(%rip), %r13
    xorq    %rbx, %rbx
.Lmeasure_edge:
    cmpq    %r13, %rbx
    jae     .Lmeasure_layers
    movq    %rbx, %rax
    shlq    $5, %rax
    addq    %r12, %rax
    cmpb    $0, F23_EDGE_COVERED(%rax)
    je      .Lmeasure_edge_next
    movzbl  F23_EDGE_MASK(%rax), %r14d
    leaq    f_seen_masks(%rip), %rax
    cmpb    $0, (%rax,%r14)
    jne     .Lmeasure_mask_seen
    movb    $1, (%rax,%r14)
    incq    f_mask_diversity(%rip)
.Lmeasure_mask_seen:
    xorq    %r15, %r15
.Lmeasure_edge_layer:
    cmpq    $F23_LAYER_COUNT, %r15
    jae     .Lmeasure_edge_next
    btq     %r15, %r14
    jnc     .Lmeasure_edge_layer_next
    leaq    f_layer_patterns(%rip), %rax
    movq    %r15, %rcx
    shlq    $5, %rcx
    addq    %rcx, %rax
    btsq    %rbx, (%rax)
.Lmeasure_edge_layer_next:
    incq    %r15
    jmp     .Lmeasure_edge_layer
.Lmeasure_edge_next:
    incq    %rbx
    jmp     .Lmeasure_edge
.Lmeasure_layers:
    xorq    %r12, %r12             # current layer
.Lmeasure_layer_outer:
    cmpq    $F23_LAYER_COUNT, %r12
    jae     .Lmeasure_return
    xorq    %r13, %r13             # earlier layer
.Lmeasure_layer_prior:
    cmpq    %r12, %r13
    jae     .Lmeasure_layer_unique
    leaq    f_layer_patterns(%rip), %r14
    movq    %r12, %rax
    shlq    $5, %rax
    addq    %rax, %r14
    leaq    f_layer_patterns(%rip), %r15
    movq    %r13, %rax
    shlq    $5, %rax
    addq    %rax, %r15
    movq    0(%r14), %rax
    cmpq    0(%r15), %rax
    jne     .Lmeasure_layer_next_prior
    movq    8(%r14), %rax
    cmpq    8(%r15), %rax
    jne     .Lmeasure_layer_next_prior
    movq    16(%r14), %rax
    cmpq    16(%r15), %rax
    jne     .Lmeasure_layer_next_prior
    movq    24(%r14), %rax
    cmpq    24(%r15), %rax
    je      .Lmeasure_layer_next
.Lmeasure_layer_next_prior:
    incq    %r13
    jmp     .Lmeasure_layer_prior
.Lmeasure_layer_unique:
    incq    f_layer_diversity(%rip)
.Lmeasure_layer_next:
    incq    %r12
    jmp     .Lmeasure_layer_outer
.Lmeasure_return:
    addq    $8, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

f_popcount8:
    xorl    %eax, %eax
    movl    $8, %ecx
.Lpopcount_loop:
    movl    %edi, %edx
    andl    $1, %edx
    addl    %edx, %eax
    shrl    $1, %edi
    decl    %ecx
    jnz     .Lpopcount_loop
    ret

# Validate either the selected in-record certificate (RDI=0) or an external
# byte-per-occurrence mask vector.  RSI must equal the current edge count.
# Eligibility is independently re-derived from reach[dst][src].
#
# Returns RAX=1, RDX=0, RCX=-1 on success.  On rejection RAX=0 and:
#   RDX=1 unavailable/count, 2 coverage, 3 exact-two, 4 uncovered mask,
#       5 vertex parity, 6 covered count
#   RCX=edge occurrence for edge failures, vertex for parity, -1 otherwise.
f_validate_certificate:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $8, %rsp
    movq    %rdi, %r12              # optional external masks
    movq    %rsi, %r13
    cmpq    f_edge_count(%rip), %r13
    jne     .Lvalidate_bad_count
    cmpq    $2, f_certificate_stage(%rip)
    jb      .Lvalidate_bad_count
    movq    f_edges(%rip), %r14
    testq   %r14, %r14
    jz      .Lvalidate_bad_count
    cmpq    $0, f_reach(%rip)
    je      .Lvalidate_bad_count
    movq    f_parity(%rip), %rdi
    testq   %rdi, %rdi
    jz      .Lvalidate_bad_count
    xorl    %esi, %esi
    movq    f_block_count(%rip), %rdx
    call    um_memset
    xorq    %rbx, %rbx
    xorq    %r15, %r15              # independently covered occurrences
.Lvalidate_edge_loop:
    cmpq    %r13, %rbx
    jae     .Lvalidate_covered_count
    movq    %rbx, %rax
    shlq    $5, %rax
    addq    %r14, %rax
    movq    F23_EDGE_SRC(%rax), %rcx
    movq    F23_EDGE_DST(%rax), %rdx
    movq    %rdx, %rsi
    imulq   f_block_count(%rip), %rsi
    addq    %rcx, %rsi
    movq    f_reach(%rip), %r8
    movzbl  (%r8,%rsi), %r9d        # reach[dst][src]
    movzbl  F23_EDGE_COVERED(%rax), %r10d
    cmpb    %r9b, %r10b
    jne     .Lvalidate_bad_coverage
    testq   %r12, %r12
    jz      .Lvalidate_internal_mask
    movzbl  (%r12,%rbx), %edi
    jmp     .Lvalidate_have_mask
.Lvalidate_internal_mask:
    movzbl  F23_EDGE_MASK(%rax), %edi
.Lvalidate_have_mask:
    testb   %r9b, %r9b
    jz      .Lvalidate_uncovered
    incq    %r15
    call    f_popcount8
    cmpl    $2, %eax
    jne     .Lvalidate_bad_exact_two
    movq    %rbx, %rax
    shlq    $5, %rax
    addq    %r14, %rax
    testq   %r12, %r12
    jz      .Lvalidate_internal_parity_mask
    movzbl  (%r12,%rbx), %ecx
    jmp     .Lvalidate_have_parity_mask
.Lvalidate_internal_parity_mask:
    movzbl  F23_EDGE_MASK(%rax), %ecx
.Lvalidate_have_parity_mask:
    movq    F23_EDGE_SRC(%rax), %rdx
    movq    F23_EDGE_DST(%rax), %rsi
    movq    f_parity(%rip), %r8
    xorb    %cl, (%r8,%rdx)
    xorb    %cl, (%r8,%rsi)
    jmp     .Lvalidate_edge_next
.Lvalidate_uncovered:
    testb   %dil, %dil
    jnz     .Lvalidate_bad_uncovered_mask
.Lvalidate_edge_next:
    incq    %rbx
    jmp     .Lvalidate_edge_loop
.Lvalidate_covered_count:
    cmpq    f_covered_count(%rip), %r15
    jne     .Lvalidate_bad_covered_count
    xorq    %rbx, %rbx
    movq    f_parity(%rip), %rax
.Lvalidate_vertex_loop:
    cmpq    f_block_count(%rip), %rbx
    jae     .Lvalidate_success
    cmpb    $0, (%rax,%rbx)
    jne     .Lvalidate_bad_parity
    incq    %rbx
    jmp     .Lvalidate_vertex_loop
.Lvalidate_success:
    movl    $1, %eax
    xorq    %rdx, %rdx
    movq    $-1, %rcx
    jmp     .Lvalidate_return
.Lvalidate_bad_count:
    xorl    %eax, %eax
    movq    $1, %rdx
    movq    $-1, %rcx
    jmp     .Lvalidate_return
.Lvalidate_bad_coverage:
    xorl    %eax, %eax
    movq    $2, %rdx
    movq    %rbx, %rcx
    jmp     .Lvalidate_return
.Lvalidate_bad_exact_two:
    xorl    %eax, %eax
    movq    $3, %rdx
    movq    %rbx, %rcx
    jmp     .Lvalidate_return
.Lvalidate_bad_uncovered_mask:
    xorl    %eax, %eax
    movq    $4, %rdx
    movq    %rbx, %rcx
    jmp     .Lvalidate_return
.Lvalidate_bad_parity:
    xorl    %eax, %eax
    movq    $5, %rdx
    movq    %rbx, %rcx
    jmp     .Lvalidate_return
.Lvalidate_bad_covered_count:
    xorl    %eax, %eax
    movq    $6, %rdx
    movq    $-1, %rcx
.Lvalidate_return:
    addq    $8, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

# Charge one unit against the single budget shared by every recursive search
# and propagation loop.  Exhaustion is sticky until the next layout call.
f_solver_tick:
    movq    f_solver_budget_remaining(%rip), %rax
    testq   %rax, %rax
    jz      .Lsolver_tick_exhausted
    decq    %rax
    movq    %rax, f_solver_budget_remaining(%rip)
    movl    $1, %eax
    ret
.Lsolver_tick_exhausted:
    movq    $1, f_solver_exhausted(%rip)
    xorl    %eax, %eax
    ret

# Assign one previously unassigned non-self edge and trail the mutation.
f_assign_edge:
    movq    f_edges(%rip), %r8
    movq    %rdi, %rax
    shlq    $5, %rax
    addq    %r8, %rax
    cmpb    $0, F23_EDGE_MASK(%rax)
    jne     .Lassign_fail
    movb    %sil, F23_EDGE_MASK(%rax)
    movq    f_trail(%rip), %r8
    movq    f_trail_count(%rip), %r9
    movq    %rdi, (%r8,%r9,8)
    incq    %r9
    movq    %r9, f_trail_count(%rip)
    movq    F23_EDGE_SRC(%rax), %rcx
    movq    F23_EDGE_DST(%rax), %rdx
    movq    f_parity(%rip), %r8
    xorb    %sil, (%r8,%rcx)
    xorb    %sil, (%r8,%rdx)
    movq    f_degree(%rip), %r8
    decq    (%r8,%rcx,8)
    decq    (%r8,%rdx,8)
    movl    $1, %eax
    ret
.Lassign_fail:
    xorl    %eax, %eax
    ret

# Undo all trailed edge assignments newer than RDI.
f_rollback:
    movq    f_trail_count(%rip), %r8
    movq    f_trail(%rip), %r9
    movq    f_edges(%rip), %r10
.Lrollback_loop:
    cmpq    %rdi, %r8
    jbe     .Lrollback_done
    decq    %r8
    movq    (%r9,%r8,8), %rax
    shlq    $5, %rax
    addq    %r10, %rax
    movzbl  F23_EDGE_MASK(%rax), %esi
    movb    $0, F23_EDGE_MASK(%rax)
    movq    F23_EDGE_SRC(%rax), %rcx
    movq    F23_EDGE_DST(%rax), %rdx
    movq    f_parity(%rip), %r11
    xorb    %sil, (%r11,%rcx)
    xorb    %sil, (%r11,%rdx)
    movq    f_degree(%rip), %r11
    incq    (%r11,%rcx,8)
    incq    (%r11,%rdx,8)
    jmp     .Lrollback_loop
.Lrollback_done:
    movq    %r8, f_trail_count(%rip)
    ret

# Propagate every vertex equation that has at most one unassigned edge.
f_cert_propagate:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $8, %rsp
.Lpropagate_restart:
    xorq    %rbx, %rbx
    movq    f_block_count(%rip), %r12
    movq    f_degree(%rip), %r13
    movq    f_parity(%rip), %r14
.Lpropagate_vertex:
    call    f_solver_tick
    testl   %eax, %eax
    jz      .Lpropagate_fail
    cmpq    %r12, %rbx
    jae     .Lpropagate_success
    movq    (%r13,%rbx,8), %rax
    testq   %rax, %rax
    jnz     .Lpropagate_one
    cmpb    $0, (%r14,%rbx)
    jne     .Lpropagate_fail
    jmp     .Lpropagate_next
.Lpropagate_one:
    cmpq    $1, %rax
    jne     .Lpropagate_next
    movzbl  (%r14,%rbx), %r15d
    movl    %r15d, %edi
    call    f_popcount8
    cmpl    $2, %eax
    jne     .Lpropagate_fail
    xorq    %rcx, %rcx
    movq    f_edges(%rip), %rdx
.Lpropagate_find_edge:
    call    f_solver_tick
    testl   %eax, %eax
    jz      .Lpropagate_fail
    cmpq    f_edge_count(%rip), %rcx
    jae     .Lpropagate_fail
    movq    %rcx, %rax
    shlq    $5, %rax
    addq    %rdx, %rax
    cmpb    $0, F23_EDGE_COVERED(%rax)
    je      .Lpropagate_find_next
    cmpb    $0, F23_EDGE_MASK(%rax)
    jne     .Lpropagate_find_next
    cmpq    %rbx, F23_EDGE_SRC(%rax)
    je      .Lpropagate_assign
    cmpq    %rbx, F23_EDGE_DST(%rax)
    jne     .Lpropagate_find_next
.Lpropagate_assign:
    movq    %rcx, %rdi
    movq    %r15, %rsi
    call    f_assign_edge
    testl   %eax, %eax
    jz      .Lpropagate_fail
    jmp     .Lpropagate_restart
.Lpropagate_find_next:
    incq    %rcx
    jmp     .Lpropagate_find_edge
.Lpropagate_next:
    incq    %rbx
    jmp     .Lpropagate_vertex
.Lpropagate_success:
    movl    $1, %eax
    jmp     .Lpropagate_return
.Lpropagate_fail:
    xorl    %eax, %eax
.Lpropagate_return:
    addq    $8, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

# Complete backtracking solver for the exact 2-of-8 edge-label CSP.
f_cert_search:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $8, %rsp
    movq    f_trail_count(%rip), %r12
    call    f_solver_tick
    testl   %eax, %eax
    jz      .Lsearch_fail_outer
    call    f_cert_propagate
    testl   %eax, %eax
    jz      .Lsearch_fail_outer
    movq    f_trail_count(%rip), %r13
    xorq    %r14, %r14
    movq    f_edges(%rip), %rbx
.Lsearch_find:
    call    f_solver_tick
    testl   %eax, %eax
    jz      .Lsearch_fail_outer
    cmpq    f_edge_count(%rip), %r14
    jae     .Lsearch_success
    movq    %r14, %rax
    shlq    $5, %rax
    addq    %rbx, %rax
    cmpb    $0, F23_EDGE_COVERED(%rax)
    je      .Lsearch_find_next
    cmpb    $0, F23_EDGE_MASK(%rax)
    je      .Lsearch_branch
.Lsearch_find_next:
    incq    %r14
    jmp     .Lsearch_find
.Lsearch_branch:
    xorq    %r15, %r15
.Lsearch_mask_loop:
    call    f_solver_tick
    testl   %eax, %eax
    jz      .Lsearch_fail_outer
    cmpq    $28, %r15
    jae     .Lsearch_fail_outer
    # Start each independent branch at a mask selected by canonical edge
    # ordinal, then cycle through all 28 choices.  This preserves completeness
    # while spreading the first valid solution across layer pairs.
    movq    %r14, %rax
    addq    %r15, %rax
    xorl    %edx, %edx
    movq    $28, %rcx
    divq    %rcx
    leaq    f_pair_masks(%rip), %rax
    movzbl  (%rax,%rdx), %esi
    movq    %r14, %rdi
    call    f_assign_edge
    testl   %eax, %eax
    jz      .Lsearch_next_mask
    call    f_cert_search
    testl   %eax, %eax
    jnz     .Lsearch_success
    cmpq    $0, f_solver_exhausted(%rip)
    jne     .Lsearch_fail_outer
    movq    %r13, %rdi
    call    f_rollback
.Lsearch_next_mask:
    incq    %r15
    jmp     .Lsearch_mask_loop
.Lsearch_fail_outer:
    movq    %r12, %rdi
    call    f_rollback
    xorl    %eax, %eax
    jmp     .Lsearch_return
.Lsearch_success:
    movl    $1, %eax
.Lsearch_return:
    addq    $8, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

# Build a deterministic path cover by greedily merging weighted CFG edges.
# RDI=-1 uses original weights; 0..7 selects one centered layer.
f_greedy_order:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $40, %rsp
    movq    %rdi, -48(%rbp)
    movq    f_block_count(%rip), %r12
    movq    f_edge_count(%rip), %r13
    movq    f_edges(%rip), %r14
    movq    f_succ(%rip), %r15
    movq    %r15, %rdi
    movl    $255, %esi
    movq    %r12, %rdx
    shlq    $3, %rdx
    call    um_memset
    movq    f_pred(%rip), %rdi
    movl    $255, %esi
    movq    %r12, %rdx
    shlq    $3, %rdx
    call    um_memset
    movq    f_edge_used(%rip), %rdi
    xorl    %esi, %esi
    movq    %r13, %rdx
    call    um_memset
    xorq    %rbx, %rbx
.Lgreedy_select:
    cmpq    %r13, %rbx
    jae     .Lgreedy_emit
    movq    $-1, -56(%rbp)         # best edge
    movq    $0, -64(%rbp)          # best perturbed weight
    xorq    %rcx, %rcx
.Lgreedy_scan:
    cmpq    %r13, %rcx
    jae     .Lgreedy_have_edge
    movq    f_edge_used(%rip), %rax
    cmpb    $0, (%rax,%rcx)
    jne     .Lgreedy_scan_next
    movq    %rcx, %rax
    shlq    $5, %rax
    addq    %r14, %rax
    movq    F23_EDGE_WEIGHT(%rax), %rdx
    movq    $F23_FACTOR_BASELINE, %rsi
    movq    -48(%rbp), %rdi
    cmpq    $F23_LAYER_COUNT, %rdi
    jae     .Lgreedy_weight
    cmpb    $0, F23_EDGE_COVERED(%rax)
    je      .Lgreedy_weight
    movzbl  F23_EDGE_MASK(%rax), %r8d
    btq     %rdi, %r8
    movq    $F23_FACTOR_OUTSIDE, %rsi
    movq    $F23_FACTOR_INSIDE, %r8
    cmovcq  %r8, %rsi
.Lgreedy_weight:
    imulq   %rsi, %rdx
    cmpq    $-1, -56(%rbp)
    je      .Lgreedy_take
    cmpq    -64(%rbp), %rdx
    jbe     .Lgreedy_scan_next
.Lgreedy_take:
    movq    %rcx, -56(%rbp)
    movq    %rdx, -64(%rbp)
.Lgreedy_scan_next:
    incq    %rcx
    jmp     .Lgreedy_scan
.Lgreedy_have_edge:
    movq    -56(%rbp), %rcx
    cmpq    $-1, %rcx
    je      .Lgreedy_emit
    movq    f_edge_used(%rip), %rax
    movb    $1, (%rax,%rcx)
    movq    %rcx, %rax
    shlq    $5, %rax
    addq    %r14, %rax
    movq    F23_EDGE_SRC(%rax), %rdx
    movq    F23_EDGE_DST(%rax), %rsi
    cmpq    %rsi, %rdx
    je      .Lgreedy_select_next
    testq   %rsi, %rsi
    jz      .Lgreedy_select_next
    cmpq    $-1, (%r15,%rdx,8)
    jne     .Lgreedy_select_next
    movq    f_pred(%rip), %rax
    cmpq    $-1, (%rax,%rsi,8)
    jne     .Lgreedy_select_next
    movq    %rsi, %r8
.Lgreedy_cycle:
    cmpq    $-1, %r8
    je      .Lgreedy_merge
    cmpq    %rdx, %r8
    je      .Lgreedy_select_next
    movq    (%r15,%r8,8), %r8
    jmp     .Lgreedy_cycle
.Lgreedy_merge:
    movq    %rsi, (%r15,%rdx,8)
    movq    f_pred(%rip), %rax
    movq    %rdx, (%rax,%rsi,8)
.Lgreedy_select_next:
    incq    %rbx
    jmp     .Lgreedy_select

.Lgreedy_emit:
    movq    f_candidate(%rip), %r14
    movq    f_seen(%rip), %r13
    movq    %r13, %rdi
    xorl    %esi, %esi
    movq    %r12, %rdx
    call    um_memset
    xorq    %rbx, %rbx             # output count
    xorq    %r8, %r8               # entry chain begins at zero
.Lgreedy_entry_chain:
    cmpq    $-1, %r8
    je      .Lgreedy_heads
    cmpb    $0, (%r13,%r8)
    jne     .Lgreedy_heads
    movq    %r8, (%r14,%rbx,8)
    movb    $1, (%r13,%r8)
    incq    %rbx
    movq    (%r15,%r8,8), %r8
    jmp     .Lgreedy_entry_chain
.Lgreedy_heads:
    xorq    %rcx, %rcx
.Lgreedy_head_loop:
    cmpq    %r12, %rcx
    jae     .Lgreedy_complete
    cmpb    $0, (%r13,%rcx)
    jne     .Lgreedy_head_next
    movq    f_pred(%rip), %rax
    cmpq    $-1, (%rax,%rcx,8)
    jne     .Lgreedy_head_next
    movq    %rcx, %r8
.Lgreedy_chain:
    cmpq    $-1, %r8
    je      .Lgreedy_head_next
    cmpb    $0, (%r13,%r8)
    jne     .Lgreedy_head_next
    movq    %r8, (%r14,%rbx,8)
    movb    $1, (%r13,%r8)
    incq    %rbx
    movq    (%r15,%r8,8), %r8
    jmp     .Lgreedy_chain
.Lgreedy_head_next:
    incq    %rcx
    jmp     .Lgreedy_head_loop
.Lgreedy_complete:
    xorq    %rcx, %rcx
.Lgreedy_complete_loop:
    cmpq    %r12, %rcx
    jae     .Lgreedy_return
    cmpb    $0, (%r13,%rcx)
    jne     .Lgreedy_complete_next
    movq    %rcx, (%r14,%rbx,8)
    incq    %rbx
.Lgreedy_complete_next:
    incq    %rcx
    jmp     .Lgreedy_complete_loop
.Lgreedy_return:
    addq    $40, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

# Record an exact centered-candidate permutation if it has not appeared in an
# earlier start.  Eight fixed 128-qword slots avoid relying on a hash when the
# regression test asserts candidate diversity.
f_record_candidate_order:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $8, %rsp
    movq    f_candidate(%rip), %r12
    movq    f_block_count(%rip), %r13
    movq    f_candidate_diversity(%rip), %r14
    xorq    %rbx, %rbx
.Lrecord_candidate_prior:
    cmpq    %r14, %rbx
    jae     .Lrecord_candidate_new
    leaq    f_candidate_orders(%rip), %r15
    movq    %rbx, %rax
    shlq    $10, %rax
    addq    %rax, %r15
    xorq    %rcx, %rcx
.Lrecord_candidate_compare:
    cmpq    %r13, %rcx
    jae     .Lrecord_candidate_return
    movq    (%r12,%rcx,8), %rax
    cmpq    (%r15,%rcx,8), %rax
    jne     .Lrecord_candidate_next
    incq    %rcx
    jmp     .Lrecord_candidate_compare
.Lrecord_candidate_next:
    incq    %rbx
    jmp     .Lrecord_candidate_prior
.Lrecord_candidate_new:
    cmpq    $F23_LAYER_COUNT, %r14
    jae     .Lrecord_candidate_return
    leaq    f_candidate_orders(%rip), %r15
    movq    %r14, %rax
    shlq    $10, %rax
    addq    %rax, %r15
    xorq    %rcx, %rcx
.Lrecord_candidate_copy:
    cmpq    %r13, %rcx
    jae     .Lrecord_candidate_store
    movq    (%r12,%rcx,8), %rax
    movq    %rax, (%r15,%rcx,8)
    incq    %rcx
    jmp     .Lrecord_candidate_copy
.Lrecord_candidate_store:
    incq    %r14
    movq    %r14, f_candidate_diversity(%rip)
.Lrecord_candidate_return:
    addq    $8, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

# Require block zero first and an exact permutation of all block ids.
f_verify_order:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $8, %rsp
    movq    %rdi, %r12
    movq    f_block_count(%rip), %r13
    cmpq    $0, (%r12)
    jne     .Lverify_fail
    movq    f_seen(%rip), %r14
    movq    %r14, %rdi
    xorl    %esi, %esi
    movq    %r13, %rdx
    call    um_memset
    xorq    %rbx, %rbx
.Lverify_loop:
    cmpq    %r13, %rbx
    jae     .Lverify_success
    movq    (%r12,%rbx,8), %rax
    cmpq    %r13, %rax
    jae     .Lverify_fail
    cmpb    $0, (%r14,%rax)
    jne     .Lverify_fail
    movb    $1, (%r14,%rax)
    incq    %rbx
    jmp     .Lverify_loop
.Lverify_success:
    movl    $1, %eax
    jmp     .Lverify_return
.Lverify_fail:
    xorl    %eax, %eax
.Lverify_return:
    addq    $8, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

# Score one order under the original, unperturbed Um-ExtTSP model.  This is an
# architecture-specific, repair-aware surrogate, not an exact native-code
# measurement: charge one JUMP_IR estimate for a displaced implicit
# fallthrough or when neither semantic arm of a conditional is adjacent.
# EXIT and explicit JUMP_IR stay unchanged; rebuild retains explicit jumps to
# preserve their PGO edge markers.
f_score_order:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $56, %rsp
    movq    %rdi, %r12
    movq    f_block_count(%rip), %r13
    movq    f_block_size(%rip), %r14
    movq    f_position(%rip), %r15
    # Greedy search reinitializes f_succ before every use, so its qword table
    # is available as per-block effective-size scratch while scoring.
    movq    f_succ(%rip), %rax
    movq    %rax, -64(%rbp)
    movq    f_ir(%rip), %rax
    movq    %rax, -72(%rbp)
    movq    f_block_end(%rip), %rax
    movq    %rax, -80(%rbp)
    movq    f_instr_block(%rip), %rax
    movq    %rax, -88(%rbp)
    movl    $UMIR_JUMP_IR, %edi
    call    f_opcode_size
    movq    %rax, -96(%rbp)        # x86-64 JUMP_IR surrogate size
    xorq    %rbx, %rbx
    movq    $0, -48(%rbp)          # byte cursor
.Lscore_positions:
    cmpq    %r13, %rbx
    jae     .Lscore_edges
    movq    (%r12,%rbx,8), %rsi    # block id
    movq    -48(%rbp), %rdx
    movq    %rdx, (%r15,%rsi,8)
    movq    (%r14,%rsi,8), %rdx    # pre-repair block size
    movq    $-1, %r8               # physical successor
    leaq    1(%rbx), %rax
    cmpq    %r13, %rax
    jae     .Lscore_have_successor
    movq    (%r12,%rax,8), %r8
.Lscore_have_successor:
    movq    -80(%rbp), %rax
    movq    (%rax,%rsi,8), %r9
    decq    %r9
    shlq    $5, %r9
    addq    -72(%rbp), %r9         # original terminator
    movl    UMIR_OPCODE_OFFSET(%r9), %ecx
    cmpl    $UMIR_EXIT, %ecx
    je      .Lscore_store_size
    cmpl    $UMIR_JUMP_IR, %ecx
    je      .Lscore_store_size     # Rebuild retains explicit jumps.
    cmpl    $UMIR_SKIP_NONZERO, %ecx
    je      .Lscore_skip_nonzero
    cmpl    $UMIR_SKIP_ZERO, %ecx
    je      .Lscore_skip_zero

    # Ordinary blocks semantically fall through to the next original block.
    # Rebuild inserts a jump only when layout displaces that successor.
    leaq    1(%rsi), %r10
    cmpq    %r13, %r10
    jae     .Lscore_store_size
    cmpq    %r10, %r8
    je      .Lscore_store_size
    addq    -96(%rbp), %rdx
    jmp     .Lscore_store_size

.Lscore_skip_nonzero:
    # nonzero=explicit target, zero=implicit successor
    movq    UMIR_OPERAND0_OFFSET(%r9), %rax
    movq    -88(%rbp), %r10
    movq    (%r10,%rax,8), %r10
    leaq    1(%rsi), %r11
    jmp     .Lscore_conditional
.Lscore_skip_zero:
    # nonzero=implicit successor, zero=explicit target
    leaq    1(%rsi), %r10
    movq    UMIR_OPERAND0_OFFSET(%r9), %rax
    movq    -88(%rbp), %r11
    movq    (%r11,%rax,8), %r11
.Lscore_conditional:
    # Rebuild needs a second jump only when neither semantic successor is the
    # next physical block.  The explicit SKIP_ZERO normalization above keeps
    # this rule aligned with rebuild's nonzero/zero convention.
    cmpq    %r10, %r8
    je      .Lscore_store_size
    cmpq    %r11, %r8
    je      .Lscore_store_size
    addq    -96(%rbp), %rdx
.Lscore_store_size:
    movq    -64(%rbp), %rax
    movq    %rdx, (%rax,%rsi,8)
    addq    %rdx, -48(%rbp)
    incq    %rbx
    jmp     .Lscore_positions
.Lscore_edges:
    movq    -64(%rbp), %r14        # effective sizes for source ends
    movq    f_edges(%rip), %r12
    movq    $0, -56(%rbp)          # accumulated score
    xorq    %rbx, %rbx
.Lscore_edge_loop:
    cmpq    f_edge_count(%rip), %rbx
    jae     .Lscore_done
    movq    %rbx, %rax
    shlq    $5, %rax
    addq    %r12, %rax
    movq    F23_EDGE_SRC(%rax), %rcx
    movq    F23_EDGE_DST(%rax), %rdx
    movq    (%r15,%rcx,8), %rsi
    addq    (%r14,%rcx,8), %rsi   # source end
    movq    (%r15,%rdx,8), %rdi   # destination start
    cmpq    %rsi, %rdi
    je      .Lscore_fallthrough
    ja      .Lscore_forward
    movq    %rsi, %r8
    subq    %rdi, %r8
    cmpq    $640, %r8
    jae     .Lscore_next
    movq    $640, %r9
    subq    %r8, %r9
    imulq   $102, %r9
    movq    %r9, %rax
    xorq    %rdx, %rdx
    movq    $640, %rcx
    divq    %rcx
    movq    %rax, %r8
    jmp     .Lscore_add
.Lscore_fallthrough:
    movq    $1024, %r8
    jmp     .Lscore_add
.Lscore_forward:
    movq    %rdi, %r8
    subq    %rsi, %r8
    cmpq    $1024, %r8
    jae     .Lscore_next
    movq    $1024, %r9
    subq    %r8, %r9
    movq    %r9, %r8
.Lscore_add:
    movq    %rbx, %rax
    shlq    $5, %rax
    addq    %r12, %rax
    imulq   F23_EDGE_WEIGHT(%rax), %r8
    addq    %r8, -56(%rbp)
.Lscore_next:
    incq    %rbx
    jmp     .Lscore_edge_loop
.Lscore_done:
    movq    -56(%rbp), %rax
    addq    $56, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

# Accept a candidate only when its original-profile score strictly improves.
f_consider_candidate:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $8, %rsp
    movq    %rdi, %r12
    call    f_verify_order
    testl   %eax, %eax
    jz      .Lconsider_return
    movq    %r12, %rdi
    call    f_score_order
    cmpq    f_best_score(%rip), %rax
    jbe     .Lconsider_return
    movq    %rax, f_best_score(%rip)
    movq    f_best(%rip), %rdi
    movq    %r12, %rsi
    movq    f_block_count(%rip), %rdx
    shlq    $3, %rdx
    call    um_memcpy
    movq    $1, f_changed(%rip)
.Lconsider_return:
    addq    $8, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

# Rebuild IR in the selected order and repair every directed fallthrough.
f_rebuild_ir:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $104, %rsp
    movq    f_ir(%rip), %r12
    movq    f_count(%rip), %r13
    movq    f_block_count(%rip), %r14
    movq    f_best(%rip), %r15
    movq    $0, -48(%rbp)          # new instruction count
    xorq    %rbx, %rbx             # physical order index
.Lrebuild_size_loop:
    cmpq    %r14, %rbx
    jae     .Lrebuild_allocate
    movq    (%r15,%rbx,8), %r8
    movq    %r8, -56(%rbp)         # block id
    movq    f_new_start(%rip), %rax
    movq    -48(%rbp), %rdx
    movq    %rdx, (%rax,%r8,8)
    movq    f_block_start(%rip), %rax
    movq    (%rax,%r8,8), %r9
    movq    %r9, -72(%rbp)
    movq    f_block_end(%rip), %rax
    movq    (%rax,%r8,8), %r10
    movq    %r10, -80(%rbp)
    leaq    -1(%r10), %r11
    movq    %r11, %rax
    shlq    $5, %rax
    addq    %r12, %rax
    movl    (%rax), %ecx
    movl    %ecx, -88(%rbp)
    leaq    1(%rbx), %rdx
    cmpq    %r14, %rdx
    jae     .Lrebuild_size_no_next
    movq    (%r15,%rdx,8), %rdx
    jmp     .Lrebuild_size_have_next
.Lrebuild_size_no_next:
    movq    $-1, %rdx
.Lrebuild_size_have_next:
    movq    %rdx, -64(%rbp)
    movq    %r10, %rsi
    subq    %r9, %rsi              # block instruction length
    cmpl    $UMIR_JUMP_IR, %ecx
    je      .Lrebuild_size_jump
    cmpl    $UMIR_SKIP_NONZERO, %ecx
    je      .Lrebuild_size_cond
    cmpl    $UMIR_SKIP_ZERO, %ecx
    je      .Lrebuild_size_cond
    addq    %rsi, -48(%rbp)
    cmpl    $UMIR_EXIT, %ecx
    je      .Lrebuild_size_next
    leaq    1(%r8), %rax
    cmpq    %r14, %rax
    jae     .Lrebuild_size_next
    cmpq    %rax, %rdx
    je      .Lrebuild_size_next
    incq    -48(%rbp)
    jmp     .Lrebuild_size_next
.Lrebuild_size_jump:
    decq    %rsi
    addq    %rsi, -48(%rbp)
    incq    -48(%rbp)
    jmp     .Lrebuild_size_next
.Lrebuild_size_cond:
    decq    %rsi
    addq    %rsi, -48(%rbp)
    incq    -48(%rbp)              # one conditional always remains
    movq    8(%rax), %rcx
    movq    f_instr_block(%rip), %rdi
    movq    (%rdi,%rcx,8), %rcx   # explicit target block
    leaq    1(%r8), %rdi           # implicit fallthrough block
    cmpl    $UMIR_SKIP_NONZERO, -88(%rbp)
    je      .Lrebuild_size_successors
    xchgq   %rcx, %rdi             # RCX=nonzero, RDI=zero
.Lrebuild_size_successors:
    cmpq    %rcx, %rdx
    je      .Lrebuild_size_next
    cmpq    %rdi, %rdx
    je      .Lrebuild_size_next
    incq    -48(%rbp)
.Lrebuild_size_next:
    incq    %rbx
    jmp     .Lrebuild_size_loop

.Lrebuild_allocate:
    movq    -48(%rbp), %rdi
    shlq    $5, %rdi
    call    um_alloc
    testq   %rax, %rax
    jz      .Lrebuild_original
    movq    %rax, -96(%rbp)        # output IR
    movq    f_old_new(%rip), %rax
    movq    %rax, -104(%rbp)
    xorq    %rbx, %rbx             # physical order
    movq    $0, -112(%rbp)         # output index
.Lrebuild_block_loop:
    cmpq    %r14, %rbx
    jae     .Lrebuild_finish
    movq    (%r15,%rbx,8), %r8
    movq    %r8, -56(%rbp)
    movq    f_block_start(%rip), %rax
    movq    (%rax,%r8,8), %r9
    movq    f_block_end(%rip), %rax
    movq    (%rax,%r8,8), %r10
    leaq    -1(%r10), %r11
    movq    %r11, -80(%rbp)        # terminator old index
    movq    %r11, %rax
    shlq    $5, %rax
    addq    %r12, %rax
    movq    %rax, -120(%rbp)       # terminator pointer
    movl    (%rax), %ecx
    movl    %ecx, -88(%rbp)
    leaq    1(%rbx), %rdx
    cmpq    %r14, %rdx
    jae     .Lrebuild_no_next
    movq    (%r15,%rdx,8), %rdx
    jmp     .Lrebuild_have_next
.Lrebuild_no_next:
    movq    $-1, %rdx
.Lrebuild_have_next:
    movq    %rdx, -64(%rbp)
    cmpl    $UMIR_JUMP_IR, %ecx
    je      .Lrebuild_body_excludes_term
    cmpl    $UMIR_SKIP_NONZERO, %ecx
    je      .Lrebuild_body_excludes_term
    cmpl    $UMIR_SKIP_ZERO, %ecx
    jne     .Lrebuild_copy_body
.Lrebuild_body_excludes_term:
    decq    %r10
.Lrebuild_copy_body:
    cmpq    %r10, %r9
    jae     .Lrebuild_handle_term
    movq    -104(%rbp), %rax
    movq    -112(%rbp), %rdx
    movq    %rdx, (%rax,%r9,8)
    movq    %r9, %rax
    shlq    $5, %rax
    addq    %r12, %rax
    movq    -112(%rbp), %rdx
    shlq    $5, %rdx
    addq    -96(%rbp), %rdx
    movq    0(%rax), %rdi
    movq    8(%rax), %rsi
    movq    16(%rax), %r10
    movq    24(%rax), %r11
    movq    %rdi, 0(%rdx)
    movq    %rsi, 8(%rdx)
    movq    %r10, 16(%rdx)
    movq    %r11, 24(%rdx)
    incq    %r9
    incq    -112(%rbp)
    movq    f_block_end(%rip), %rax
    movq    -56(%rbp), %r8
    movq    (%rax,%r8,8), %r10
    movl    -88(%rbp), %ecx
    cmpl    $UMIR_JUMP_IR, %ecx
    je      .Lrebuild_restore_body_end
    cmpl    $UMIR_SKIP_NONZERO, %ecx
    je      .Lrebuild_restore_body_end
    cmpl    $UMIR_SKIP_ZERO, %ecx
    jne     .Lrebuild_copy_body
.Lrebuild_restore_body_end:
    decq    %r10
    jmp     .Lrebuild_copy_body

.Lrebuild_handle_term:
    movl    -88(%rbp), %ecx
    cmpl    $UMIR_EXIT, %ecx
    je      .Lrebuild_block_next
    cmpl    $UMIR_JUMP_IR, %ecx
    je      .Lrebuild_jump
    cmpl    $UMIR_SKIP_NONZERO, %ecx
    je      .Lrebuild_cond
    cmpl    $UMIR_SKIP_ZERO, %ecx
    je      .Lrebuild_cond
    movq    -56(%rbp), %r8
    leaq    1(%r8), %rdi
    cmpq    %r14, %rdi
    jae     .Lrebuild_block_next
    cmpq    -64(%rbp), %rdi
    je      .Lrebuild_block_next
    # Insert a branch for a displaced implicit fallthrough.
    movq    -112(%rbp), %rax
    shlq    $5, %rax
    addq    -96(%rbp), %rax
    movl    $UMIR_JUMP_IR, 0(%rax)
    movq    -120(%rbp), %rdx
    movl    4(%rdx), %ecx
    movl    %ecx, 4(%rax)
    movq    f_new_start(%rip), %rdx
    movq    (%rdx,%rdi,8), %rdx
    movq    %rdx, 8(%rax)
    incq    -112(%rbp)
    jmp     .Lrebuild_block_next

.Lrebuild_jump:
    movq    -104(%rbp), %rax
    movq    -80(%rbp), %rdx
    movq    -112(%rbp), %rsi
    movq    %rsi, (%rax,%rdx,8)
    movq    -120(%rbp), %rax
    movq    8(%rax), %rdx
    movq    f_instr_block(%rip), %rsi
    movq    (%rsi,%rdx,8), %rdx
    movq    -112(%rbp), %rdi
    shlq    $5, %rdi
    addq    -96(%rbp), %rdi
    movq    0(%rax), %r8
    movq    8(%rax), %r9
    movq    16(%rax), %r10
    movq    24(%rax), %r11
    movq    %r8, 0(%rdi)
    movq    %r9, 8(%rdi)
    movq    %r10, 16(%rdi)
    movq    %r11, 24(%rdi)
    movq    f_new_start(%rip), %rax
    movq    (%rax,%rdx,8), %rax
    movq    %rax, 8(%rdi)
    incq    -112(%rbp)
    jmp     .Lrebuild_block_next

.Lrebuild_cond:
    movq    -104(%rbp), %rax
    movq    -80(%rbp), %rdx
    movq    -112(%rbp), %rsi
    movq    %rsi, (%rax,%rdx,8)
    movq    -120(%rbp), %rax
    movq    16(%rax), %r10
    movq    24(%rax), %r11
    cmpl    $UMIR_SKIP_NONZERO, -88(%rbp)
    je      .Lrebuild_markers_ready
    xchgq   %r10, %r11
.Lrebuild_markers_ready:
    movq    %r10, -128(%rbp)      # nonzero edge marker
    movq    %r11, -136(%rbp)      # zero edge marker
    movq    8(%rax), %rdx
    movq    f_instr_block(%rip), %rsi
    movq    (%rsi,%rdx,8), %rcx   # explicit target
    movq    -56(%rbp), %r8
    leaq    1(%r8), %rdi           # implicit target
    cmpl    $UMIR_SKIP_NONZERO, -88(%rbp)
    je      .Lrebuild_cond_successors
    xchgq   %rcx, %rdi
.Lrebuild_cond_successors:
    # RCX=nonzero successor, RDI=zero successor.
    movq    -112(%rbp), %rax
    shlq    $5, %rax
    addq    -96(%rbp), %rax
    movq    -120(%rbp), %rdx
    movl    4(%rdx), %r8d
    cmpq    -64(%rbp), %rdi
    je      .Lrebuild_emit_nonzero
    cmpq    -64(%rbp), %rcx
    je      .Lrebuild_emit_zero
    # Neither successor is adjacent: branch nonzero, then jump zero.
.Lrebuild_emit_nonzero:
    movl    $UMIR_SKIP_NONZERO, 0(%rax)
    movl    %r8d, 4(%rax)
    movq    f_new_start(%rip), %rdx
    movq    (%rdx,%rcx,8), %rdx
    movq    %rdx, 8(%rax)
    movq    -128(%rbp), %r10
    movq    %r10, 16(%rax)
    movq    $0, 24(%rax)
    cmpq    -64(%rbp), %rdi
    jne     .Lrebuild_nonzero_marker_done
    movq    -136(%rbp), %r10
    movq    %r10, 24(%rax)
.Lrebuild_nonzero_marker_done:
    incq    -112(%rbp)
    cmpq    -64(%rbp), %rdi
    je      .Lrebuild_block_next
    movq    -112(%rbp), %rax
    shlq    $5, %rax
    addq    -96(%rbp), %rax
    movl    $UMIR_JUMP_IR, 0(%rax)
    movl    %r8d, 4(%rax)
    movq    f_new_start(%rip), %rdx
    movq    (%rdx,%rdi,8), %rdx
    movq    %rdx, 8(%rax)
    movq    -136(%rbp), %r10
    movq    %r10, 16(%rax)
    movq    $0, 24(%rax)
    incq    -112(%rbp)
    jmp     .Lrebuild_block_next
.Lrebuild_emit_zero:
    movl    $UMIR_SKIP_ZERO, 0(%rax)
    movl    %r8d, 4(%rax)
    movq    f_new_start(%rip), %rdx
    movq    (%rdx,%rdi,8), %rdx
    movq    %rdx, 8(%rax)
    movq    -136(%rbp), %r10
    movq    %r10, 16(%rax)
    movq    -128(%rbp), %r10
    movq    %r10, 24(%rax)
    incq    -112(%rbp)

.Lrebuild_block_next:
    incq    %rbx
    jmp     .Lrebuild_block_loop

.Lrebuild_finish:
    movq    -104(%rbp), %rax
    movq    -112(%rbp), %rdx
    movq    %rdx, (%rax,%r13,8)
    movq    f_lines(%rip), %r8
    movq    f_line_count(%rip), %r9
    xorq    %rbx, %rbx
.Lrebuild_lines:
    cmpq    %r9, %rbx
    jae     .Lrebuild_success
    movq    (%r8,%rbx,8), %rax
    cmpq    %r13, %rax
    cmovaq  %r13, %rax
    movq    -104(%rbp), %rcx
    movq    (%rcx,%rax,8), %rax
    movq    %rax, (%r8,%rbx,8)
    incq    %rbx
    jmp     .Lrebuild_lines
.Lrebuild_success:
    movq    -96(%rbp), %rax
    movq    -112(%rbp), %rdx
    jmp     .Lrebuild_return
.Lrebuild_original:
    movq    %r12, %rax
    movq    %r13, %rdx
.Lrebuild_return:
    addq    $104, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

# Expose structural counters to assembly-only regression tests.
um_layout_f23_last_stats:
    movq    f_block_count(%rip), %rax
    movq    f_edge_count(%rip), %rdx
    movq    f_covered_count(%rip), %rcx
    movq    f_original_score(%rip), %r8
    movq    f_best_score(%rip), %r9
    movq    f_changed(%rip), %r10
    movq    f_f23_runs(%rip), %r11
    movq    f_certificate_stage(%rip), %rsi
    ret

# RAX=distinct masks, RDX=distinct layer edge-patterns,
# RCX=distinct centered candidate orders, R8=solver operations consumed,
# R9=solver budget, R10=budget exhausted, R11=uninstrumented fallback.
um_layout_f23_last_diagnostics:
    movq    f_mask_diversity(%rip), %rax
    movq    f_layer_diversity(%rip), %rdx
    movq    f_candidate_diversity(%rip), %rcx
    movq    $F23_SOLVER_BUDGET, %r8
    subq    f_solver_budget_remaining(%rip), %r8
    movq    $F23_SOLVER_BUDGET, %r9
    movq    f_solver_exhausted(%rip), %r10
    movq    f_uninstrumented_fallback(%rip), %r11
    ret

# Read one retained directed edge occurrence from the most recent completed
# certificate.  RDI is the zero-based occurrence id.  On success RAX=1,
# RDX=src, RCX=dst, R8=base weight, R9=uint8 mask, R10=covered, and
# R11=the one-based marker stored in UMIR_PGO_EDGE{0,1}.  RAX=0 means that the
# id is unavailable; all other result registers are then zero.
um_layout_f23_debug_edge:
    cmpq    f_edge_count(%rip), %rdi
    jae     .Ldebug_edge_unavailable
    movq    f_edges(%rip), %rax
    testq   %rax, %rax
    jz      .Ldebug_edge_unavailable
    movq    %rdi, %r11
    incq    %r11
    shlq    $5, %rdi
    addq    %rdi, %rax
    movq    F23_EDGE_SRC(%rax), %rdx
    movq    F23_EDGE_DST(%rax), %rcx
    movq    F23_EDGE_WEIGHT(%rax), %r8
    movzbl  F23_EDGE_MASK(%rax), %r9d
    movzbl  F23_EDGE_COVERED(%rax), %r10d
    movl    $1, %eax
    ret
.Ldebug_edge_unavailable:
    xorl    %eax, %eax
    xorq    %rdx, %rdx
    xorq    %rcx, %rcx
    xorq    %r8, %r8
    xorq    %r9, %r9
    xorq    %r10, %r10
    xorq    %r11, %r11
    ret

# RDI=optional byte-per-occurrence mask vector, RSI=exact vector length.
# This is the same reach-based validator called by f_make_certificate.
um_layout_f23_debug_validate_certificate:
    jmp     f_validate_certificate

.section .rodata
f_pair_masks:
    .byte 0x03,0x05,0x09,0x11,0x21,0x41,0x81
    .byte 0x06,0x0a,0x12,0x22,0x42,0x82
    .byte 0x0c,0x14,0x24,0x44,0x84
    .byte 0x18,0x28,0x48,0x88
    .byte 0x30,0x50,0x90
    .byte 0x60,0xa0
    .byte 0xc0

.data
.p2align 3
f_ir:                    .quad 0
f_count:                 .quad 0
f_lines:                 .quad 0
f_line_count:            .quad 0
f_block_count:           .quad 0
f_edge_count:            .quad 0
f_covered_count:         .quad 0
f_original_score:        .quad 0
f_best_score:            .quad 0
f_changed:               .quad 0
f_f23_runs:              .quad 0
f_pgo_path:              .quad 0
f_template_path:         .quad 0
f_pgo_loaded:            .quad 0
f_template_written:      .quad 0
f_fingerprint:           .quad 0
f_certificate_stage:     .quad 0
f_mask_diversity:        .quad 0
f_layer_diversity:       .quad 0
f_candidate_diversity:   .quad 0
f_solver_budget_remaining: .quad 0
f_solver_exhausted:      .quad 0
f_uninstrumented_fallback: .quad 0
f_leaders:               .quad 0
f_instr_block:           .quad 0
f_block_start:           .quad 0
f_block_end:             .quad 0
f_block_size:            .quad 0
f_edges:                 .quad 0
f_reach:                 .quad 0
f_parity:                .quad 0
f_degree:                .quad 0
f_trail:                 .quad 0
f_trail_count:           .quad 0
f_identity:              .quad 0
f_candidate:             .quad 0
f_best:                  .quad 0
f_position:              .quad 0
f_succ:                  .quad 0
f_pred:                  .quad 0
f_edge_used:             .quad 0
f_seen:                  .quad 0
f_new_start:             .quad 0
f_old_new:               .quad 0

.bss
.p2align 5
f_seen_masks:             .zero 256
f_layer_patterns:         .zero 256
.p2align 10
f_candidate_orders:       .zero 8192

.ifndef UM_COFF_TARGET
.section .note.GNU-stack,"",@progbits
.endif
