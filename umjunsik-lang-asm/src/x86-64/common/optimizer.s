.include "target.inc"
.include "um_ir.inc"

.equ OPTIMIZER_MAX_ROUNDS, 32

.text
.p2align 4
.globl um_optimize_ir
.extern um_alloc
.extern um_memset

# Run the Um IR optimizer to a fixed point.
# RDI=IR, RSI=count, RDX=line map, RCX=line count. RAX=new count or -1.
um_optimize_ir:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $8, %rsp
    movq    %rdi, %r12
    movq    %rsi, %r13
    movq    %rdx, %r14
    movq    %rcx, %r15
    movq    %r12, o_ir(%rip)
    movq    %r13, o_count(%rip)
    movq    %r14, o_lines(%rip)
    movq    %r15, o_line_count(%rip)

    # Determine the highest variable number used by LOAD or STORE.
    xorq    %rbx, %rbx
    xorq    %r10, %r10
.Lopt_scan_variables:
    cmpq    %r13, %rbx
    jae     .Lopt_have_variables
    movq    %rbx, %rax
    shlq    $5, %rax
    addq    %r12, %rax
    movl    (%rax), %ecx
    cmpl    $UMIR_LOAD, %ecx
    je      .Lopt_variable
    cmpl    $UMIR_STORE, %ecx
    jne     .Lopt_scan_next
.Lopt_variable:
    movq    8(%rax), %rcx
    cmpq    %r10, %rcx
    cmovaq  %rcx, %r10
.Lopt_scan_next:
    incq    %rbx
    jmp     .Lopt_scan_variables
.Lopt_have_variables:
    incq    %r10
    movq    %r10, o_var_count(%rip)
    leaq    1(%r13), %r14

    movq    %r14, %rdi
    call    um_alloc
    testq   %rax, %rax
    jz      .Lopt_alloc_fail
    movq    %rax, o_reachable(%rip)
    movq    %r14, %rdi
    call    um_alloc
    testq   %rax, %rax
    jz      .Lopt_alloc_fail
    movq    %rax, o_targets(%rip)
    movq    %r14, %rdi
    call    um_alloc
    testq   %rax, %rax
    jz      .Lopt_alloc_fail
    movq    %rax, o_stack_known(%rip)
    movq    %r14, %rdi
    call    um_alloc
    testq   %rax, %rax
    jz      .Lopt_alloc_fail
    movq    %rax, o_stack_pure(%rip)

    movq    %r14, %r15
    shlq    $3, %r15
    movq    %r15, %rdi
    call    um_alloc
    testq   %rax, %rax
    jz      .Lopt_alloc_fail
    movq    %rax, o_remap(%rip)
    leaq    (%r15,%r15), %rdi
    call    um_alloc
    testq   %rax, %rax
    jz      .Lopt_alloc_fail
    movq    %rax, o_work(%rip)
    movq    %r15, %rdi
    call    um_alloc
    testq   %rax, %rax
    jz      .Lopt_alloc_fail
    movq    %rax, o_stack_values(%rip)
    movq    %r15, %rdi
    call    um_alloc
    testq   %rax, %rax
    jz      .Lopt_alloc_fail
    movq    %rax, o_stack_anchors(%rip)

    movq    o_var_count(%rip), %r14
    movq    %r14, %rdi
    call    um_alloc
    testq   %rax, %rax
    jz      .Lopt_alloc_fail
    movq    %rax, o_variable_used(%rip)
    shlq    $3, %r14
    movq    %r14, %rdi
    call    um_alloc
    testq   %rax, %rax
    jz      .Lopt_alloc_fail
    movq    %rax, o_variable_version(%rip)
    movq    %r14, %rdi
    call    um_alloc
    testq   %rax, %rax
    jz      .Lopt_alloc_fail
    movq    %rax, o_variable_value(%rip)
    movq    %r14, %rdi
    call    um_alloc
    testq   %rax, %rax
    jz      .Lopt_alloc_fail
    movq    %rax, o_last_store(%rip)
    movq    %r14, %rdi
    call    um_alloc
    testq   %rax, %rax
    jz      .Lopt_alloc_fail
    movq    %rax, o_last_store_version(%rip)

    xorq    %rbx, %rbx
.Lopt_round:
    movq    $0, o_changed_flag(%rip)
    call    o_mark_targets
    call    o_constant_propagation
    call    o_fold_algebra
    call    o_fold_branches
    call    o_canonicalize_jumps
    call    o_dead_stores
    call    o_eliminate_pure_drops
    call    o_reachability
    call    o_compact
    incq    %rbx
    cmpq    $OPTIMIZER_MAX_ROUNDS, %rbx
    jae     .Lopt_success
    cmpq    $0, o_changed_flag(%rip)
    jne     .Lopt_round
.Lopt_success:
    movq    o_count(%rip), %rax
    jmp     .Lopt_return
.Lopt_alloc_fail:
    movq    $-1, %rax
.Lopt_return:
    addq    $8, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

o_note_changed:
    movq    $1, o_changed_flag(%rip)
    ret

# Mark each instruction that is the destination of a control-flow edge.
o_mark_targets:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $8, %rsp
    movq    o_targets(%rip), %r12
    movq    o_count(%rip), %r13
    movq    %r12, %rdi
    xorl    %esi, %esi
    leaq    1(%r13), %rdx
    call    um_memset
    movq    o_ir(%rip), %r14
    xorq    %r15, %r15
.Ltargets_loop:
    cmpq    %r13, %r15
    jae     .Ltargets_done
    movq    %r15, %rax
    shlq    $5, %rax
    addq    %r14, %rax
    movl    (%rax), %ecx
    cmpl    $UMIR_JUMP, %ecx
    jne     .Ltargets_direct
    movq    8(%rax), %rdx
    movq    o_lines(%rip), %rsi
    movq    (%rsi,%rdx,8), %rdx
    jmp     .Ltargets_store
.Ltargets_direct:
    cmpl    $UMIR_JUMP_IR, %ecx
    je      .Ltargets_operand
    cmpl    $UMIR_SKIP_NONZERO, %ecx
    je      .Ltargets_operand
    cmpl    $UMIR_SKIP_ZERO, %ecx
    jne     .Ltargets_next
.Ltargets_operand:
    movq    8(%rax), %rdx
.Ltargets_store:
    cmpq    %r13, %rdx
    ja      .Ltargets_next
    movb    $1, (%r12,%rdx)
.Ltargets_next:
    incq    %r15
    jmp     .Ltargets_loop
.Ltargets_done:
    addq    $8, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

# Propagate constants through conservative straight-line regions.
o_constant_propagation:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $8, %rsp
    movq    o_ir(%rip), %r12
    movq    o_count(%rip), %r13
    movq    o_variable_version(%rip), %rdi
    xorl    %esi, %esi
    movq    o_var_count(%rip), %rdx
    shlq    $3, %rdx
    call    um_memset
    movq    $1, %r14               # current block version
    xorq    %r15, %r15             # abstract stack depth
    movq    o_targets(%rip), %rax
    cmpb    $0, (%rax)
    jne     .Lprop_initialized
    xorq    %rcx, %rcx
    movq    o_var_count(%rip), %rdx
    movq    o_variable_version(%rip), %r8
    movq    o_variable_value(%rip), %r9
.Lprop_zero_variables:
    cmpq    %rdx, %rcx
    jae     .Lprop_initialized
    movq    %r14, (%r8,%rcx,8)
    movq    $0, (%r9,%rcx,8)
    incq    %rcx
    jmp     .Lprop_zero_variables
.Lprop_initialized:
    xorq    %rbx, %rbx
.Lprop_loop:
    cmpq    %r13, %rbx
    jae     .Lprop_done
    movq    o_targets(%rip), %rax
    cmpb    $0, (%rax,%rbx)
    je      .Lprop_decode
    incq    %r14
    xorq    %r15, %r15
.Lprop_decode:
    movq    %rbx, %rax
    shlq    $5, %rax
    addq    %r12, %rax
    movl    (%rax), %ecx
    testl   %ecx, %ecx
    jz      .Lprop_next
    cmpl    $UMIR_CONST, %ecx
    jne     .Lprop_load
    movq    o_stack_known(%rip), %rdx
    movb    $1, (%rdx,%r15)
    movq    o_stack_values(%rip), %rdx
    movq    8(%rax), %rsi
    movq    %rsi, (%rdx,%r15,8)
    incq    %r15
    jmp     .Lprop_next
.Lprop_load:
    cmpl    $UMIR_LOAD, %ecx
    jne     .Lprop_read
    movq    8(%rax), %rdx
    movq    o_variable_version(%rip), %r8
    cmpq    %r14, (%r8,%rdx,8)
    jne     .Lprop_unknown_push
    movl    $UMIR_CONST, (%rax)
    movq    o_variable_value(%rip), %r8
    movq    (%r8,%rdx,8), %rsi
    movq    %rsi, 8(%rax)
    movq    o_stack_known(%rip), %r8
    movb    $1, (%r8,%r15)
    movq    o_stack_values(%rip), %r8
    movq    %rsi, (%r8,%r15,8)
    call    o_note_changed
    incq    %r15
    jmp     .Lprop_next
.Lprop_read:
    cmpl    $UMIR_READ, %ecx
    jne     .Lprop_binary
.Lprop_unknown_push:
    movq    o_stack_known(%rip), %rdx
    movb    $0, (%rdx,%r15)
    incq    %r15
    jmp     .Lprop_next
.Lprop_binary:
    cmpl    $UMIR_ADD, %ecx
    je      .Lprop_do_binary
    cmpl    $UMIR_MUL, %ecx
    jne     .Lprop_unary
.Lprop_do_binary:
    cmpq    $2, %r15
    jb      .Lprop_reset
    decq    %r15
    leaq    -1(%r15), %rdx
    movq    o_stack_known(%rip), %r8
    movzbl  (%r8,%rdx), %esi
    andb    (%r8,%r15), %sil
    movb    %sil, (%r8,%rdx)
    testb   %sil, %sil
    jz      .Lprop_next
    movq    o_stack_values(%rip), %r8
    movq    (%r8,%rdx,8), %rsi
    movq    (%r8,%r15,8), %r9
    cmpl    $UMIR_ADD, %ecx
    jne     .Lprop_multiply
    addq    %r9, %rsi
    jmp     .Lprop_binary_value
.Lprop_multiply:
    imulq   %r9, %rsi
.Lprop_binary_value:
    movq    %rsi, (%r8,%rdx,8)
    jmp     .Lprop_next
.Lprop_unary:
    cmpl    $UMIR_NEG, %ecx
    je      .Lprop_do_unary
    cmpl    $UMIR_SHL, %ecx
    je      .Lprop_do_unary
    cmpl    $UMIR_ZERO, %ecx
    je      .Lprop_do_unary
    cmpl    $UMIR_ADD_CONST, %ecx
    je      .Lprop_do_unary
    cmpl    $UMIR_MUL_CONST, %ecx
    jne     .Lprop_store
.Lprop_do_unary:
    testq   %r15, %r15
    jz      .Lprop_reset
    leaq    -1(%r15), %rdx
    movq    o_stack_known(%rip), %r8
    cmpb    $0, (%r8,%rdx)
    je      .Lprop_next
    movq    o_stack_values(%rip), %r8
    movq    (%r8,%rdx,8), %rsi
    cmpl    $UMIR_NEG, %ecx
    jne     .Lprop_shift
    negq    %rsi
    jmp     .Lprop_unary_value
.Lprop_shift:
    cmpl    $UMIR_SHL, %ecx
    jne     .Lprop_zero
    movq    8(%rax), %rcx
    shlq    %cl, %rsi
    jmp     .Lprop_unary_value
.Lprop_zero:
    cmpl    $UMIR_ZERO, %ecx
    jne     .Lprop_add_constant
    xorq    %rsi, %rsi
    jmp     .Lprop_unary_value
.Lprop_add_constant:
    movq    8(%rax), %r9
    cmpl    $UMIR_ADD_CONST, %ecx
    jne     .Lprop_mul_constant
    addq    %r9, %rsi
    jmp     .Lprop_unary_value
.Lprop_mul_constant:
    imulq   %r9, %rsi
.Lprop_unary_value:
    movq    %rsi, (%r8,%rdx,8)
    jmp     .Lprop_next
.Lprop_store:
    cmpl    $UMIR_STORE, %ecx
    jne     .Lprop_sink
    testq   %r15, %r15
    jz      .Lprop_reset
    decq    %r15
    movq    8(%rax), %rdx
    movq    o_stack_known(%rip), %r8
    cmpb    $0, (%r8,%r15)
    je      .Lprop_forget_variable
    movq    o_variable_version(%rip), %r8
    movq    %r14, (%r8,%rdx,8)
    movq    o_stack_values(%rip), %r8
    movq    (%r8,%r15,8), %rsi
    movq    o_variable_value(%rip), %r8
    movq    %rsi, (%r8,%rdx,8)
    jmp     .Lprop_next
.Lprop_forget_variable:
    movq    o_variable_version(%rip), %r8
    movq    $0, (%r8,%rdx,8)
    jmp     .Lprop_next
.Lprop_sink:
    cmpl    $UMIR_PRINT_INT, %ecx
    je      .Lprop_pop
    cmpl    $UMIR_PRINT_CHAR, %ecx
    je      .Lprop_pop
    cmpl    $UMIR_DROP, %ecx
    je      .Lprop_pop
    cmpl    $UMIR_SKIP_NONZERO, %ecx
    je      .Lprop_barrier_pop
    cmpl    $UMIR_SKIP_ZERO, %ecx
    je      .Lprop_barrier_pop
    cmpl    $UMIR_EXIT, %ecx
    jne     .Lprop_control
.Lprop_barrier_pop:
    incq    %r14
.Lprop_pop:
    testq   %r15, %r15
    jz      .Lprop_reset
    decq    %r15
    jmp     .Lprop_next
.Lprop_control:
    cmpl    $UMIR_JUMP, %ecx
    je      .Lprop_reset
    cmpl    $UMIR_JUMP_IR, %ecx
    jne     .Lprop_next
.Lprop_reset:
    incq    %r14
    xorq    %r15, %r15
.Lprop_next:
    incq    %rbx
    jmp     .Lprop_loop
.Lprop_done:
    addq    $8, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

# Replace active instructions in the inclusive index range with NOPs.
o_nop_range:
    cmpq    %rsi, %rdi
    ja      .Lnop_done
    movq    o_ir(%rip), %r8
    xorl    %r9d, %r9d
.Lnop_loop:
    movq    %rdi, %rax
    shlq    $5, %rax
    addq    %r8, %rax
    cmpl    $0, (%rax)
    je      .Lnop_next
    movl    $0, (%rax)
    movl    $1, %r9d
.Lnop_next:
    incq    %rdi
    cmpq    %rsi, %rdi
    jbe     .Lnop_loop
    testl   %r9d, %r9d
    jz      .Lnop_done
    jmp     o_note_changed
.Lnop_done:
    ret

# Fold constant trees and canonicalize arithmetic with one right constant.
o_fold_algebra:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $56, %rsp
    movq    o_ir(%rip), %r12
    movq    o_count(%rip), %r13
    movq    o_targets(%rip), %r14
    xorq    %r15, %r15             # abstract stack depth
    xorq    %rbx, %rbx             # instruction index
.Lfold_loop:
    cmpq    %r13, %rbx
    jae     .Lfold_done
    cmpb    $0, (%r14,%rbx)
    je      .Lfold_decode
    xorq    %r15, %r15
.Lfold_decode:
    movq    %rbx, %rax
    shlq    $5, %rax
    addq    %r12, %rax
    movl    (%rax), %ecx
    testl   %ecx, %ecx
    jz      .Lfold_next
    cmpl    $UMIR_CONST, %ecx
    jne     .Lfold_load
    movq    o_stack_known(%rip), %rdx
    movb    $1, (%rdx,%r15)
    movq    o_stack_pure(%rip), %rdx
    movb    $1, (%rdx,%r15)
    movq    o_stack_values(%rip), %rdx
    movq    8(%rax), %rsi
    movq    %rsi, (%rdx,%r15,8)
    movq    o_stack_anchors(%rip), %rdx
    movq    %rbx, (%rdx,%r15,8)
    incq    %r15
    jmp     .Lfold_next
.Lfold_load:
    cmpl    $UMIR_LOAD, %ecx
    jne     .Lfold_read
    movq    o_stack_known(%rip), %rdx
    movb    $0, (%rdx,%r15)
    movq    o_stack_pure(%rip), %rdx
    movb    $1, (%rdx,%r15)
    movq    o_stack_anchors(%rip), %rdx
    movq    %rbx, (%rdx,%r15,8)
    incq    %r15
    jmp     .Lfold_next
.Lfold_read:
    cmpl    $UMIR_READ, %ecx
    jne     .Lfold_binary
    movq    o_stack_known(%rip), %rdx
    movb    $0, (%rdx,%r15)
    movq    o_stack_pure(%rip), %rdx
    movb    $0, (%rdx,%r15)
    movq    o_stack_anchors(%rip), %rdx
    movq    %rbx, (%rdx,%r15,8)
    incq    %r15
    jmp     .Lfold_next
.Lfold_binary:
    cmpl    $UMIR_ADD, %ecx
    je      .Lfold_do_binary
    cmpl    $UMIR_MUL, %ecx
    jne     .Lfold_unary
.Lfold_do_binary:
    cmpq    $2, %r15
    jb      .Lfold_reset
    leaq    -2(%r15), %r8          # left slot
    leaq    -1(%r15), %r9          # right slot
    movq    o_stack_known(%rip), %rdx
    movzbl  (%rdx,%r8), %r10d
    movzbl  (%rdx,%r9), %r11d
    movq    o_stack_pure(%rip), %rdx
    andb    (%rdx,%r8), %r10b
    andb    (%rdx,%r9), %r11b
    testb   %r10b, %r10b
    jz      .Lfold_try_right_constant
    testb   %r11b, %r11b
    jz      .Lfold_binary_unfused
    # Both operands are compile-time constants with pure producers.
    movq    o_stack_values(%rip), %rdx
    movq    (%rdx,%r8,8), %rsi
    movq    (%rdx,%r9,8), %rdi
    cmpl    $UMIR_ADD, %ecx
    jne     .Lfold_both_mul
    addq    %rdi, %rsi
    jmp     .Lfold_both_value
.Lfold_both_mul:
    imulq   %rdi, %rsi
.Lfold_both_value:
    movq    %rsi, -48(%rbp)
    movq    o_stack_anchors(%rip), %rdx
    movq    (%rdx,%r8,8), %r10
    movq    %r10, -56(%rbp)
    movq    %r10, %rax
    shlq    $5, %rax
    addq    %r12, %rax
    movl    $UMIR_CONST, (%rax)
    movq    %rsi, 8(%rax)
    leaq    1(%r10), %rdi
    movq    %rbx, %rsi
    call    o_nop_range
    leaq    -2(%r15), %r8
    movq    o_stack_known(%rip), %rdx
    movb    $1, (%rdx,%r8)
    movq    o_stack_pure(%rip), %rdx
    movb    $1, (%rdx,%r8)
    movq    o_stack_values(%rip), %rdx
    movq    -48(%rbp), %rax
    movq    %rax, (%rdx,%r8,8)
    movq    o_stack_anchors(%rip), %rdx
    movq    -56(%rbp), %rax
    movq    %rax, (%rdx,%r8,8)
    decq    %r15
    jmp     .Lfold_next
.Lfold_try_right_constant:
    # Only a pure constant on the right can be fused without reordering.
    testb   %r11b, %r11b
    jz      .Lfold_binary_unfused
    movq    o_stack_values(%rip), %rdx
    movq    (%rdx,%r9,8), %r10
    movq    %r10, -48(%rbp)        # constant value
    movq    o_stack_anchors(%rip), %rdx
    movq    (%rdx,%r9,8), %rdi
    movq    %rdi, -56(%rbp)        # constant producer anchor
    movq    (%rdx,%r8,8), %rax
    movq    %rax, -64(%rbp)        # other producer anchor
    movq    %rbx, %rsi
    decq    %rsi
    call    o_nop_range
    movq    %rbx, %rax
    shlq    $5, %rax
    addq    %r12, %rax
    movl    (%rax), %ecx
    movq    -48(%rbp), %r10
    cmpl    $UMIR_ADD, %ecx
    jne     .Lfold_right_mul
    testq   %r10, %r10
    jnz     .Lfold_make_add_const
    movl    $0, (%rax)
    call    o_note_changed
    jmp     .Lfold_finish_right
.Lfold_make_add_const:
    movl    $UMIR_ADD_CONST, (%rax)
    movq    %r10, 8(%rax)
    call    o_note_changed
    jmp     .Lfold_update_right
.Lfold_right_mul:
    testq   %r10, %r10
    jnz     .Lfold_mul_nonzero
    # A pure left producer may be replaced completely; an impure one remains.
    leaq    -2(%r15), %r8
    movq    o_stack_pure(%rip), %rdx
    cmpb    $0, (%rdx,%r8)
    je      .Lfold_make_zero
    movq    -64(%rbp), %r10
    movq    %r10, %rax
    shlq    $5, %rax
    addq    %r12, %rax
    movl    $UMIR_CONST, (%rax)
    movq    $0, 8(%rax)
    leaq    1(%r10), %rdi
    movq    %rbx, %rsi
    call    o_nop_range
    leaq    -2(%r15), %r8
    movq    o_stack_known(%rip), %rdx
    movb    $1, (%rdx,%r8)
    movq    o_stack_pure(%rip), %rdx
    movb    $1, (%rdx,%r8)
    movq    o_stack_values(%rip), %rdx
    movq    $0, (%rdx,%r8,8)
    movq    o_stack_anchors(%rip), %rdx
    movq    %r10, (%rdx,%r8,8)
    decq    %r15
    jmp     .Lfold_next
.Lfold_make_zero:
    movq    %rbx, %rax
    shlq    $5, %rax
    addq    %r12, %rax
    movl    $UMIR_ZERO, (%rax)
    call    o_note_changed
    jmp     .Lfold_update_right
.Lfold_mul_nonzero:
    cmpq    $1, %r10
    jne     .Lfold_mul_negative_one
    movl    $0, (%rax)
    call    o_note_changed
    jmp     .Lfold_finish_right
.Lfold_mul_negative_one:
    cmpq    $-1, %r10
    jne     .Lfold_mul_power_two
    movl    $UMIR_NEG, (%rax)
    call    o_note_changed
    jmp     .Lfold_update_right
.Lfold_mul_power_two:
    testq   %r10, %r10
    jle     .Lfold_make_mul_const
    leaq    -1(%r10), %rdx
    testq   %r10, %rdx
    jnz     .Lfold_make_mul_const
    bsfq    %r10, %rdx
    movl    $UMIR_SHL, (%rax)
    movq    %rdx, 8(%rax)
    call    o_note_changed
    jmp     .Lfold_update_right
.Lfold_make_mul_const:
    movl    $UMIR_MUL_CONST, (%rax)
    movq    %r10, 8(%rax)
    call    o_note_changed
.Lfold_update_right:
    # Update a known left value through the new unary instruction.
    leaq    -2(%r15), %r8
    movq    o_stack_known(%rip), %rdx
    cmpb    $0, (%rdx,%r8)
    je      .Lfold_finish_right
    movq    o_stack_values(%rip), %rdx
    movq    (%rdx,%r8,8), %rsi
    movq    %rbx, %rax
    shlq    $5, %rax
    addq    %r12, %rax
    movl    (%rax), %ecx
    movq    -48(%rbp), %r10
    cmpl    $UMIR_ZERO, %ecx
    jne     .Lfold_known_neg
    xorq    %rsi, %rsi
    jmp     .Lfold_known_store
.Lfold_known_neg:
    cmpl    $UMIR_NEG, %ecx
    jne     .Lfold_known_shift
    negq    %rsi
    jmp     .Lfold_known_store
.Lfold_known_shift:
    cmpl    $UMIR_SHL, %ecx
    jne     .Lfold_known_add
    movq    8(%rax), %rcx
    shlq    %cl, %rsi
    jmp     .Lfold_known_store
.Lfold_known_add:
    cmpl    $UMIR_ADD_CONST, %ecx
    jne     .Lfold_known_mul
    addq    %r10, %rsi
    jmp     .Lfold_known_store
.Lfold_known_mul:
    imulq   %r10, %rsi
.Lfold_known_store:
    movq    %rsi, (%rdx,%r8,8)
.Lfold_finish_right:
    decq    %r15
    jmp     .Lfold_next
.Lfold_binary_unfused:
    leaq    -2(%r15), %r8
    leaq    -1(%r15), %r9
    movq    o_stack_known(%rip), %rdx
    movzbl  (%rdx,%r8), %r10d
    andb    (%rdx,%r9), %r10b
    movb    %r10b, (%rdx,%r8)
    movq    o_stack_pure(%rip), %rdx
    movzbl  (%rdx,%r8), %r11d
    andb    (%rdx,%r9), %r11b
    movb    %r11b, (%rdx,%r8)
    testb   %r10b, %r10b
    jz      .Lfold_unfused_depth
    movq    o_stack_values(%rip), %rdx
    movq    (%rdx,%r8,8), %rsi
    movq    (%rdx,%r9,8), %rdi
    movq    %rbx, %rax
    shlq    $5, %rax
    addq    %r12, %rax
    cmpl    $UMIR_ADD, (%rax)
    jne     .Lfold_unfused_mul
    addq    %rdi, %rsi
    jmp     .Lfold_unfused_store
.Lfold_unfused_mul:
    imulq   %rdi, %rsi
.Lfold_unfused_store:
    movq    %rsi, (%rdx,%r8,8)
.Lfold_unfused_depth:
    decq    %r15
    jmp     .Lfold_next
.Lfold_unary:
    cmpl    $UMIR_NEG, %ecx
    je      .Lfold_do_unary
    cmpl    $UMIR_SHL, %ecx
    je      .Lfold_do_unary
    cmpl    $UMIR_ZERO, %ecx
    je      .Lfold_do_unary
    cmpl    $UMIR_ADD_CONST, %ecx
    je      .Lfold_do_unary
    cmpl    $UMIR_MUL_CONST, %ecx
    jne     .Lfold_sink
.Lfold_do_unary:
    testq   %r15, %r15
    jz      .Lfold_reset
    leaq    -1(%r15), %r8
    movq    o_stack_known(%rip), %rdx
    cmpb    $0, (%rdx,%r8)
    je      .Lfold_next
    movq    o_stack_values(%rip), %rdx
    movq    (%rdx,%r8,8), %rsi
    cmpl    $UMIR_NEG, %ecx
    jne     .Lfold_unary_shift
    negq    %rsi
    jmp     .Lfold_unary_store
.Lfold_unary_shift:
    cmpl    $UMIR_SHL, %ecx
    jne     .Lfold_unary_zero
    movq    8(%rax), %rcx
    shlq    %cl, %rsi
    jmp     .Lfold_unary_store
.Lfold_unary_zero:
    cmpl    $UMIR_ZERO, %ecx
    jne     .Lfold_unary_add
    xorq    %rsi, %rsi
    jmp     .Lfold_unary_store
.Lfold_unary_add:
    movq    8(%rax), %rdi
    cmpl    $UMIR_ADD_CONST, %ecx
    jne     .Lfold_unary_mul
    addq    %rdi, %rsi
    jmp     .Lfold_unary_store
.Lfold_unary_mul:
    imulq   %rdi, %rsi
.Lfold_unary_store:
    movq    %rsi, (%rdx,%r8,8)
    jmp     .Lfold_next
.Lfold_sink:
    cmpl    $UMIR_STORE, %ecx
    je      .Lfold_pop
    cmpl    $UMIR_PRINT_INT, %ecx
    je      .Lfold_pop
    cmpl    $UMIR_PRINT_CHAR, %ecx
    je      .Lfold_pop
    cmpl    $UMIR_DROP, %ecx
    je      .Lfold_pop
    cmpl    $UMIR_SKIP_NONZERO, %ecx
    je      .Lfold_reset
    cmpl    $UMIR_SKIP_ZERO, %ecx
    je      .Lfold_reset
    cmpl    $UMIR_EXIT, %ecx
    jne     .Lfold_control
    xorq    %r15, %r15
    jmp     .Lfold_next
.Lfold_pop:
    testq   %r15, %r15
    jz      .Lfold_reset
    decq    %r15
    jmp     .Lfold_next
.Lfold_control:
    cmpl    $UMIR_JUMP, %ecx
    je      .Lfold_reset
    cmpl    $UMIR_JUMP_IR, %ecx
    jne     .Lfold_next
.Lfold_reset:
    xorq    %r15, %r15
.Lfold_next:
    incq    %rbx
    jmp     .Lfold_loop
.Lfold_done:
    addq    $56, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

# Fold a conditional branch whose immediately produced value is constant.
o_fold_branches:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $8, %rsp
    movq    o_ir(%rip), %r12
    movq    o_count(%rip), %r13
    xorq    %rbx, %rbx
.Lbranch_fold_loop:
    cmpq    %r13, %rbx
    jae     .Lbranch_fold_done
    movq    %rbx, %rax
    shlq    $5, %rax
    addq    %r12, %rax
    movl    (%rax), %ecx
    cmpl    $UMIR_SKIP_NONZERO, %ecx
    je      .Lbranch_fold_find
    cmpl    $UMIR_SKIP_ZERO, %ecx
    jne     .Lbranch_fold_next
.Lbranch_fold_find:
    movq    %rbx, %r14
.Lbranch_fold_previous:
    testq   %r14, %r14
    jz      .Lbranch_fold_next
    decq    %r14
    movq    %r14, %rax
    shlq    $5, %rax
    addq    %r12, %rax
    cmpl    $0, (%rax)
    je      .Lbranch_fold_previous
    cmpl    $UMIR_CONST, (%rax)
    jne     .Lbranch_fold_next
    movq    8(%rax), %r15
    movq    %rbx, %rax
    shlq    $5, %rax
    addq    %r12, %rax
    movl    (%rax), %ecx
    cmpl    $UMIR_SKIP_ZERO, %ecx
    jne     .Lbranch_nonzero_value
    testq   %r15, %r15
    jz      .Lbranch_always_taken
    jmp     .Lbranch_never_taken
.Lbranch_nonzero_value:
    testq   %r15, %r15
    jnz     .Lbranch_always_taken
.Lbranch_never_taken:
    movq    %r14, %rdi
    movq    %rbx, %rsi
    call    o_nop_range
    jmp     .Lbranch_fold_next
.Lbranch_always_taken:
    movq    %r14, %rdi
    movq    %rbx, %rsi
    decq    %rsi
    call    o_nop_range
    movq    %rbx, %rax
    shlq    $5, %rax
    addq    %r12, %rax
    movl    $UMIR_JUMP_IR, (%rax)
    call    o_note_changed
.Lbranch_fold_next:
    incq    %rbx
    jmp     .Lbranch_fold_loop
.Lbranch_fold_done:
    addq    $8, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

# Follow NOPs and direct jump chains, with a finite cycle guard.
o_resolve_target:
    movq    o_ir(%rip), %r8
    movq    o_count(%rip), %r9
    xorq    %r10, %r10
.Lresolve_loop:
    cmpq    %r9, %rdi
    jae     .Lresolve_done
    cmpq    $64, %r10
    jae     .Lresolve_done
    movq    %rdi, %rax
    shlq    $5, %rax
    addq    %r8, %rax
    movl    (%rax), %ecx
    testl   %ecx, %ecx
    jnz     .Lresolve_branch
    incq    %rdi
    incq    %r10
    jmp     .Lresolve_loop
.Lresolve_branch:
    cmpl    $UMIR_JUMP_IR, %ecx
    je      .Lresolve_direct
    cmpl    $UMIR_JUMP, %ecx
    jne     .Lresolve_done
    movq    8(%rax), %rdx
    movq    o_lines(%rip), %rsi
    movq    (%rsi,%rdx,8), %rdx
    jmp     .Lresolve_compare
.Lresolve_direct:
    movq    8(%rax), %rdx
.Lresolve_compare:
    cmpq    %rdi, %rdx
    je      .Lresolve_done
    movq    %rdx, %rdi
    incq    %r10
    jmp     .Lresolve_loop
.Lresolve_done:
    movq    %rdi, %rax
    ret

# Convert source-line branches to IR branches and thread tail jumps.
o_canonicalize_jumps:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $8, %rsp
    movq    o_ir(%rip), %r12
    movq    o_count(%rip), %r13
    xorq    %rbx, %rbx
.Lcanon_loop:
    cmpq    %r13, %rbx
    jae     .Lcanon_done
    movq    %rbx, %r14
    shlq    $5, %r14
    addq    %r12, %r14
    movl    (%r14), %ecx
    cmpl    $UMIR_JUMP, %ecx
    jne     .Lcanon_direct_kind
    movq    8(%r14), %rax
    movq    o_lines(%rip), %rdx
    movq    (%rdx,%rax,8), %rax
    movl    $UMIR_JUMP_IR, (%r14)
    movq    %rax, 8(%r14)
    call    o_note_changed
    movl    $UMIR_JUMP_IR, %ecx
.Lcanon_direct_kind:
    cmpl    $UMIR_JUMP_IR, %ecx
    je      .Lcanon_resolve
    cmpl    $UMIR_SKIP_NONZERO, %ecx
    je      .Lcanon_resolve
    cmpl    $UMIR_SKIP_ZERO, %ecx
    jne     .Lcanon_next
.Lcanon_resolve:
    movq    8(%r14), %r15
    movq    %r15, %rdi
    call    o_resolve_target
    cmpq    %r15, %rax
    je      .Lcanon_fallthrough
    movq    %rax, 8(%r14)
    movq    %rax, %r15
    call    o_note_changed
.Lcanon_fallthrough:
    leaq    1(%rbx), %rax
    cmpq    %rax, %r15
    jne     .Lcanon_next
    cmpl    $UMIR_JUMP_IR, (%r14)
    jne     .Lcanon_make_drop
    movl    $0, (%r14)
    call    o_note_changed
    jmp     .Lcanon_next
.Lcanon_make_drop:
    movl    $UMIR_DROP, (%r14)
    call    o_note_changed
.Lcanon_next:
    incq    %rbx
    jmp     .Lcanon_loop
.Lcanon_done:
    addq    $8, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

# Remove globally unread stores and stores overwritten within one block.
o_dead_stores:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $24, %rsp
    movq    o_ir(%rip), %r12
    movq    o_count(%rip), %r13
    movq    o_variable_used(%rip), %r14
    movq    %r14, %rdi
    xorl    %esi, %esi
    movq    o_var_count(%rip), %rdx
    call    um_memset
    xorq    %rbx, %rbx
.Lstores_mark_reads:
    cmpq    %r13, %rbx
    jae     .Lstores_remove_unread
    movq    %rbx, %rax
    shlq    $5, %rax
    addq    %r12, %rax
    cmpl    $UMIR_LOAD, (%rax)
    jne     .Lstores_mark_next
    movq    8(%rax), %rdx
    movb    $1, (%r14,%rdx)
.Lstores_mark_next:
    incq    %rbx
    jmp     .Lstores_mark_reads
.Lstores_remove_unread:
    xorq    %rbx, %rbx
.Lstores_unread_loop:
    cmpq    %r13, %rbx
    jae     .Lstores_prepare_local
    movq    %rbx, %rax
    shlq    $5, %rax
    addq    %r12, %rax
    cmpl    $UMIR_STORE, (%rax)
    jne     .Lstores_unread_next
    movq    8(%rax), %rdx
    cmpb    $0, (%r14,%rdx)
    jne     .Lstores_unread_next
    movl    $UMIR_DROP, (%rax)
    call    o_note_changed
.Lstores_unread_next:
    incq    %rbx
    jmp     .Lstores_unread_loop
.Lstores_prepare_local:
    movq    o_last_store_version(%rip), %rdi
    xorl    %esi, %esi
    movq    o_var_count(%rip), %rdx
    shlq    $3, %rdx
    call    um_memset
    movq    $1, -48(%rbp)          # block version
    xorq    %rbx, %rbx
.Lstores_local_loop:
    cmpq    %r13, %rbx
    jae     .Lstores_done
    movq    o_targets(%rip), %rax
    cmpb    $0, (%rax,%rbx)
    je      .Lstores_local_decode
    incq    -48(%rbp)
.Lstores_local_decode:
    movq    %rbx, %rax
    shlq    $5, %rax
    addq    %r12, %rax
    movl    (%rax), %ecx
    cmpl    $UMIR_LOAD, %ecx
    jne     .Lstores_local_store
    movq    8(%rax), %rdx
    movq    o_last_store_version(%rip), %r8
    movq    $0, (%r8,%rdx,8)
    jmp     .Lstores_local_next
.Lstores_local_store:
    cmpl    $UMIR_STORE, %ecx
    jne     .Lstores_local_control
    movq    8(%rax), %rdx
    movq    o_last_store_version(%rip), %r8
    movq    -48(%rbp), %r9
    cmpq    %r9, (%r8,%rdx,8)
    jne     .Lstores_remember
    movq    o_last_store(%rip), %r10
    movq    (%r10,%rdx,8), %r10
    movq    %r10, %rax
    shlq    $5, %rax
    addq    %r12, %rax
    movl    $UMIR_DROP, (%rax)
    call    o_note_changed
.Lstores_remember:
    movq    o_last_store(%rip), %r10
    movq    %rbx, (%r10,%rdx,8)
    movq    o_last_store_version(%rip), %r8
    movq    -48(%rbp), %r9
    movq    %r9, (%r8,%rdx,8)
    jmp     .Lstores_local_next
.Lstores_local_control:
    cmpl    $UMIR_JUMP, %ecx
    je      .Lstores_new_block
    cmpl    $UMIR_JUMP_IR, %ecx
    je      .Lstores_new_block
    cmpl    $UMIR_SKIP_NONZERO, %ecx
    je      .Lstores_new_block
    cmpl    $UMIR_SKIP_ZERO, %ecx
    je      .Lstores_new_block
    cmpl    $UMIR_EXIT, %ecx
    jne     .Lstores_local_next
.Lstores_new_block:
    incq    -48(%rbp)
.Lstores_local_next:
    incq    %rbx
    jmp     .Lstores_local_loop
.Lstores_done:
    addq    $24, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

# Delete a complete pure producer tree when its only consumer is DROP.
o_eliminate_pure_drops:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $24, %rsp
    movq    o_ir(%rip), %r12
    movq    o_count(%rip), %r13
    xorq    %rbx, %rbx
.Ldrop_scan:
    cmpq    %r13, %rbx
    jae     .Ldrop_done
    movq    %rbx, %rax
    shlq    $5, %rax
    addq    %r12, %rax
    cmpl    $UMIR_DROP, (%rax)
    jne     .Ldrop_next
    movq    $1, %r14               # values still required
    movq    $1, %r15               # producer is pure
    movq    %rbx, -48(%rbp)
.Ldrop_previous:
    cmpq    $0, -48(%rbp)
    je      .Ldrop_next
    decq    -48(%rbp)
    movq    -48(%rbp), %rax
    shlq    $5, %rax
    addq    %r12, %rax
    movl    (%rax), %ecx
    testl   %ecx, %ecx
    jz      .Ldrop_previous
    cmpl    $UMIR_CONST, %ecx
    je      .Ldrop_source
    cmpl    $UMIR_LOAD, %ecx
    je      .Ldrop_source
    cmpl    $UMIR_READ, %ecx
    jne     .Ldrop_binary
    xorq    %r15, %r15
.Ldrop_source:
    decq    %r14
    jz      .Ldrop_complete
    jmp     .Ldrop_check_target
.Ldrop_binary:
    cmpl    $UMIR_ADD, %ecx
    je      .Ldrop_needs_extra
    cmpl    $UMIR_MUL, %ecx
    jne     .Ldrop_unary
.Ldrop_needs_extra:
    incq    %r14
    jmp     .Ldrop_check_target
.Ldrop_unary:
    cmpl    $UMIR_NEG, %ecx
    je      .Ldrop_check_target
    cmpl    $UMIR_SHL, %ecx
    je      .Ldrop_check_target
    cmpl    $UMIR_ZERO, %ecx
    je      .Ldrop_check_target
    cmpl    $UMIR_ADD_CONST, %ecx
    je      .Ldrop_check_target
    cmpl    $UMIR_MUL_CONST, %ecx
    jne     .Ldrop_next
.Ldrop_check_target:
    movq    o_targets(%rip), %rax
    movq    -48(%rbp), %rdx
    cmpb    $0, (%rax,%rdx)
    jne     .Ldrop_next
    jmp     .Ldrop_previous
.Ldrop_complete:
    testq   %r15, %r15
    jz      .Ldrop_next
    movq    -48(%rbp), %rdi
    movq    %rbx, %rsi
    call    o_nop_range
.Ldrop_next:
    incq    %rbx
    jmp     .Ldrop_scan
.Ldrop_done:
    addq    $24, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

# Mark all reachable instructions with an explicit worklist.
o_reachability:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $8, %rsp
    movq    o_ir(%rip), %r12
    movq    o_count(%rip), %r13
    movq    o_reachable(%rip), %r14
    movq    o_work(%rip), %r15
    movq    %r14, %rdi
    xorl    %esi, %esi
    leaq    1(%r13), %rdx
    call    um_memset
    xorq    %rbx, %rbx             # worklist size
    testq   %r13, %r13
    jz      .Lreach_done
    movq    $0, (%r15)
    incq    %rbx
.Lreach_pop:
    testq   %rbx, %rbx
    jz      .Lreach_done
    decq    %rbx
    movq    (%r15,%rbx,8), %rdx
    cmpq    %r13, %rdx
    ja      .Lreach_pop
    cmpb    $0, (%r14,%rdx)
    jne     .Lreach_pop
    movb    $1, (%r14,%rdx)
    cmpq    %r13, %rdx
    je      .Lreach_pop
    movq    %rdx, %rax
    shlq    $5, %rax
    addq    %r12, %rax
    movl    (%rax), %ecx
    cmpl    $UMIR_EXIT, %ecx
    je      .Lreach_pop
    cmpl    $UMIR_JUMP_IR, %ecx
    jne     .Lreach_source_jump
    movq    8(%rax), %rsi
    movq    %rsi, (%r15,%rbx,8)
    incq    %rbx
    jmp     .Lreach_pop
.Lreach_source_jump:
    cmpl    $UMIR_JUMP, %ecx
    jne     .Lreach_conditional
    movq    8(%rax), %rsi
    movq    o_lines(%rip), %rdi
    movq    (%rdi,%rsi,8), %rsi
    movq    %rsi, (%r15,%rbx,8)
    incq    %rbx
    jmp     .Lreach_pop
.Lreach_conditional:
    cmpl    $UMIR_SKIP_NONZERO, %ecx
    je      .Lreach_add_taken
    cmpl    $UMIR_SKIP_ZERO, %ecx
    jne     .Lreach_add_fallthrough
.Lreach_add_taken:
    movq    8(%rax), %rsi
    movq    %rsi, (%r15,%rbx,8)
    incq    %rbx
.Lreach_add_fallthrough:
    incq    %rdx
    movq    %rdx, (%r15,%rbx,8)
    incq    %rbx
    jmp     .Lreach_pop
.Lreach_done:
    addq    $8, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

# Compact live IR and remap all branch and source-line destinations.
o_compact:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $24, %rsp
    movq    o_ir(%rip), %r12
    movq    o_count(%rip), %r13
    movq    o_reachable(%rip), %r14
    movq    o_remap(%rip), %r15
    xorq    %rbx, %rbx             # old index
    movq    $0, -48(%rbp)          # new count
.Lcompact_copy:
    cmpq    %r13, %rbx
    jae     .Lcompact_end_map
    movq    -48(%rbp), %rax
    movq    %rax, (%r15,%rbx,8)
    cmpb    $0, (%r14,%rbx)
    je      .Lcompact_copy_next
    movq    %rbx, %rax
    shlq    $5, %rax
    addq    %r12, %rax
    cmpl    $0, (%rax)
    je      .Lcompact_copy_next
    movq    -48(%rbp), %rdx
    shlq    $5, %rdx
    addq    %r12, %rdx
    movq    0(%rax), %r8
    movq    8(%rax), %r9
    movq    16(%rax), %r10
    movq    24(%rax), %r11
    movq    %r8, 0(%rdx)
    movq    %r9, 8(%rdx)
    movq    %r10, 16(%rdx)
    movq    %r11, 24(%rdx)
    incq    -48(%rbp)
.Lcompact_copy_next:
    incq    %rbx
    jmp     .Lcompact_copy
.Lcompact_end_map:
    movq    -48(%rbp), %rax
    movq    %rax, (%r15,%r13,8)
    cmpq    %r13, %rax
    je      .Lcompact_remap_branches
    call    o_note_changed
.Lcompact_remap_branches:
    xorq    %rbx, %rbx
.Lcompact_branch_loop:
    cmpq    -48(%rbp), %rbx
    jae     .Lcompact_lines
    movq    %rbx, %rax
    shlq    $5, %rax
    addq    %r12, %rax
    movl    (%rax), %ecx
    cmpl    $UMIR_JUMP_IR, %ecx
    je      .Lcompact_remap_operand
    cmpl    $UMIR_SKIP_NONZERO, %ecx
    je      .Lcompact_remap_operand
    cmpl    $UMIR_SKIP_ZERO, %ecx
    jne     .Lcompact_branch_next
.Lcompact_remap_operand:
    movq    8(%rax), %rdx
    cmpq    %r13, %rdx
    cmovaq  %r13, %rdx
    movq    (%r15,%rdx,8), %rdx
    movq    %rdx, 8(%rax)
.Lcompact_branch_next:
    incq    %rbx
    jmp     .Lcompact_branch_loop
.Lcompact_lines:
    movq    o_lines(%rip), %r14
    movq    o_line_count(%rip), %rdx
    xorq    %rbx, %rbx
.Lcompact_line_loop:
    cmpq    %rdx, %rbx
    jae     .Lcompact_done
    movq    (%r14,%rbx,8), %rax
    cmpq    %r13, %rax
    cmovaq  %r13, %rax
    movq    (%r15,%rax,8), %rax
    movq    %rax, (%r14,%rbx,8)
    incq    %rbx
    jmp     .Lcompact_line_loop
.Lcompact_done:
    movq    -48(%rbp), %rax
    movq    %rax, o_count(%rip)
    addq    $24, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

.data
.p2align 3
o_ir:                       .quad 0
o_count:                    .quad 0
o_lines:                    .quad 0
o_line_count:               .quad 0
o_var_count:                .quad 0
o_changed_flag:             .quad 0
o_reachable:                .quad 0
o_targets:                  .quad 0
o_remap:                    .quad 0
o_work:                     .quad 0
o_stack_known:              .quad 0
o_stack_pure:               .quad 0
o_stack_values:             .quad 0
o_stack_anchors:            .quad 0
o_variable_used:            .quad 0
o_variable_version:         .quad 0
o_variable_value:           .quad 0
o_last_store:               .quad 0
o_last_store_version:       .quad 0

.ifndef UM_COFF_TARGET
.section .note.GNU-stack,"",@progbits
.endif
