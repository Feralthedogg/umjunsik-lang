.include "target.inc"
.include "um_ir.inc"

.text
.p2align 4
.globl _start
.extern um_layout_f23
.extern um_layout_f23_last_stats
.extern um_layout_f23_last_diagnostics
.extern um_layout_f23_debug_edge
.extern um_layout_f23_debug_validate_certificate
.extern um_exit

# Exercise a three-block strongly connected CFG with four edge occurrences.
_start:
.ifdef UM_WINDOWS_TARGET
    andq    $-16, %rsp
.endif
    leaq    selftest_ir(%rip), %rdi
    movq    $4, %rsi
    leaq    selftest_lines(%rip), %rdx
    movq    $1, %rcx
    xorq    %r8, %r8
    xorq    %r9, %r9
    call    um_layout_f23
    testq   %rcx, %rcx
    jnz     .Lselftest_fail
    call    um_layout_f23_last_stats
    cmpq    $3, %rax
    jne     .Lselftest_fail
    cmpq    $4, %rdx
    jne     .Lselftest_fail
    cmpq    $4, %rcx
    jne     .Lselftest_fail
    cmpq    $8, %r11
    jne     .Lselftest_fail
    cmpq    $3, %rsi
    jne     .Lselftest_fail
    call    um_layout_f23_last_diagnostics
    cmpq    $1, %rax               # distinct exact-2 masks
    jbe     .Lselftest_fail
    cmpq    $2, %rdx               # old all-0x03 certificate had two patterns
    jbe     .Lselftest_fail
    cmpq    $1, %rcx               # centered permutations, compared exactly
    jbe     .Lselftest_fail
    testq   %r8, %r8               # the solver charged shared operations
    jz      .Lselftest_fail
    cmpq    %r9, %r8
    ja      .Lselftest_fail
    testq   %r10, %r10
    jnz     .Lselftest_fail
    testq   %r11, %r11
    jnz     .Lselftest_fail

    # A singleton SCC self-loop is covered; its two outgoing occurrences are
    # still distinct and the one-way tail is not certificate-eligible.
    leaq    self_ir(%rip), %rdi
    movq    $3, %rsi
    leaq    self_lines(%rip), %rdx
    movq    $3, %rcx
    movq    $3, %r8
    movq    $1, %r9
    leaq    self_expected(%rip), %r10
    call    f_test_fixture
    testl   %eax, %eax
    jz      .Lselftest_fail
    movb    $0x01, mask_buffer(%rip)
    leaq    mask_buffer(%rip), %rdi
    movq    $3, %rsi
    call    um_layout_f23_debug_validate_certificate
    testl   %eax, %eax
    jnz     .Lselftest_fail
    cmpq    $3, %rdx
    jne     .Lselftest_fail
    testq   %rcx, %rcx
    jnz     .Lselftest_fail
    movb    $0x07, mask_buffer(%rip)
    leaq    mask_buffer(%rip), %rdi
    movq    $3, %rsi
    call    um_layout_f23_debug_validate_certificate
    testl   %eax, %eax
    jnz     .Lselftest_fail
    cmpq    $3, %rdx
    jne     .Lselftest_fail
    testq   %rcx, %rcx
    jnz     .Lselftest_fail

    # Two same-direction occurrences must survive independently.  Together
    # with the reverse occurrence their three exact-2 masks must be distinct.
    leaq    parallel_ir(%rip), %rdi
    movq    $3, %rsi
    leaq    parallel_lines(%rip), %rdx
    movq    $3, %rcx
    movq    $3, %r8
    movq    $3, %r9
    leaq    parallel_expected(%rip), %r10
    call    f_test_fixture
    testl   %eax, %eax
    jz      .Lselftest_fail
    movzbl  mask_buffer(%rip), %eax
    cmpb    mask_buffer+1(%rip), %al
    je      .Lselftest_fail
    cmpb    mask_buffer+2(%rip), %al
    je      .Lselftest_fail
    movzbl  mask_buffer+1(%rip), %eax
    cmpb    mask_buffer+2(%rip), %al
    je      .Lselftest_fail

    # Antiparallel occurrences require equal masks.  Replacing only one with
    # a different exact-2 mask must pass cardinality and fail vertex parity.
    leaq    antiparallel_ir(%rip), %rdi
    movq    $3, %rsi
    leaq    antiparallel_lines(%rip), %rdx
    movq    $3, %rcx
    movq    $2, %r8
    movq    $2, %r9
    leaq    antiparallel_expected(%rip), %r10
    call    f_test_fixture
    testl   %eax, %eax
    jz      .Lselftest_fail
    movzbl  mask_buffer+1(%rip), %eax
    cmpb    mask_buffer(%rip), %al
    jne     .Lselftest_fail
    movb    $0x03, %dl
    cmpb    $0x03, %al
    jne     .Lantiparallel_corrupt
    movb    $0x05, %dl
.Lantiparallel_corrupt:
    movb    %dl, mask_buffer(%rip)
    leaq    mask_buffer(%rip), %rdi
    movq    $2, %rsi
    call    um_layout_f23_debug_validate_certificate
    testl   %eax, %eax
    jnz     .Lselftest_fail
    cmpq    $5, %rdx
    jne     .Lselftest_fail
    testq   %rcx, %rcx
    jnz     .Lselftest_fail

    # Two SCCs joined by a one-way bridge classify only the bridge as
    # uncovered.  A certificate bit on that bridge and a short vector reject.
    leaq    multi_scc_ir(%rip), %rdi
    movq    $5, %rsi
    leaq    multi_scc_lines(%rip), %rdx
    movq    $5, %rcx
    movq    $6, %r8
    movq    $5, %r9
    leaq    multi_scc_expected(%rip), %r10
    call    f_test_fixture
    testl   %eax, %eax
    jz      .Lselftest_fail
    movb    $0x03, mask_buffer(%rip)
    leaq    mask_buffer(%rip), %rdi
    movq    $6, %rsi
    call    um_layout_f23_debug_validate_certificate
    testl   %eax, %eax
    jnz     .Lselftest_fail
    cmpq    $4, %rdx
    jne     .Lselftest_fail
    testq   %rcx, %rcx
    jnz     .Lselftest_fail
    leaq    mask_buffer(%rip), %rdi
    movq    $5, %rsi
    call    um_layout_f23_debug_validate_certificate
    testl   %eax, %eax
    jnz     .Lselftest_fail
    cmpq    $1, %rdx
    jne     .Lselftest_fail
    cmpq    $-1, %rcx
    jne     .Lselftest_fail

    # This deterministic graph previously spent more than five seconds in
    # unbounded backtracking.  It must consume the whole shared budget and
    # fail closed to baseline-only layout.
    leaq    budget_ir(%rip), %rdi
    movq    $26, %rsi
    leaq    budget_lines(%rip), %rdx
    movq    $26, %rcx
    xorq    %r8, %r8
    xorq    %r9, %r9
    call    um_layout_f23
    testq   %rcx, %rcx
    jnz     .Lselftest_fail
    call    um_layout_f23_last_stats
    cmpq    $26, %rax
    jne     .Lselftest_fail
    cmpq    $51, %rdx
    jne     .Lselftest_fail
    cmpq    $0, %rcx
    jne     .Lselftest_fail
    cmpq    $0, %r11
    jne     .Lselftest_fail
    cmpq    $7, %rsi
    jne     .Lselftest_fail
    call    um_layout_f23_last_diagnostics
    testq   %rax, %rax
    jnz     .Lselftest_fail
    testq   %rdx, %rdx
    jnz     .Lselftest_fail
    testq   %rcx, %rcx
    jnz     .Lselftest_fail
    cmpq    %r9, %r8
    jne     .Lselftest_fail
    cmpq    $1, %r10
    jne     .Lselftest_fail
    testq   %r11, %r11
    jnz     .Lselftest_fail

    # 129 discovered blocks are outside the bounded layout domain and must
    # return the untouched IR through the explicit uninstrumented path.
    leaq    block_limit_ir(%rip), %rbx
    movq    %rbx, %rdi
    movq    $129, %rsi
    xorq    %rdx, %rdx
    xorq    %rcx, %rcx
    xorq    %r8, %r8
    xorq    %r9, %r9
    call    um_layout_f23
    cmpq    %rbx, %rax
    jne     .Lselftest_fail
    cmpq    $129, %rdx
    jne     .Lselftest_fail
    testq   %rcx, %rcx
    jnz     .Lselftest_fail
    call    um_layout_f23_last_stats
    testq   %rax, %rax
    jnz     .Lselftest_fail
    testq   %rdx, %rdx
    jnz     .Lselftest_fail
    testq   %rcx, %rcx
    jnz     .Lselftest_fail
    testq   %r11, %r11
    jnz     .Lselftest_fail
    call    um_layout_f23_last_diagnostics
    testq   %r8, %r8
    jnz     .Lselftest_fail
    testq   %r10, %r10
    jnz     .Lselftest_fail
    cmpq    $1, %r11
    jne     .Lselftest_fail
    xorq    %rdi, %rdi
    call    um_exit
.Lselftest_fail:
    movq    $1, %rdi
    call    um_exit

# RDI=IR, RSI=count, RDX=line map, RCX=expected blocks,
# R8=expected edges, R9=expected covered, R10=expected edge table.
# Returns EAX=1 only when layout, the occurrence ABI, and both the internal and
# external clean-certificate paths agree.
f_test_fixture:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    movq    %r10, %r12
    movq    %r8, %r13
    movq    %rcx, %r14
    movq    %r9, %r15
    movq    %rsi, %rcx
    xorq    %r8, %r8
    xorq    %r9, %r9
    call    um_layout_f23
    testq   %rcx, %rcx
    jnz     .Lfixture_fail
    call    um_layout_f23_last_stats
    cmpq    %r14, %rax
    jne     .Lfixture_fail
    cmpq    %r13, %rdx
    jne     .Lfixture_fail
    cmpq    %r15, %rcx
    jne     .Lfixture_fail
    cmpq    $8, %r11
    jne     .Lfixture_fail
    cmpq    $3, %rsi
    jne     .Lfixture_fail
    movq    %r12, %rdi
    movq    %r13, %rsi
    call    f_check_edges
    testl   %eax, %eax
    jz      .Lfixture_fail
    xorq    %rdi, %rdi
    movq    %r13, %rsi
    call    um_layout_f23_debug_validate_certificate
    cmpl    $1, %eax
    jne     .Lfixture_fail
    testq   %rdx, %rdx
    jnz     .Lfixture_fail
    cmpq    $-1, %rcx
    jne     .Lfixture_fail
    leaq    mask_buffer(%rip), %rdi
    movq    %r13, %rsi
    call    um_layout_f23_debug_validate_certificate
    cmpl    $1, %eax
    jne     .Lfixture_fail
    testq   %rdx, %rdx
    jnz     .Lfixture_fail
    cmpq    $-1, %rcx
    jne     .Lfixture_fail
    movl    $1, %eax
    jmp     .Lfixture_return
.Lfixture_fail:
    xorl    %eax, %eax
.Lfixture_return:
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    leave
    ret

# RDI=expected records, RSI=count.  Each 32-byte record is src, dst, weight,
# covered.  The helper also snapshots masks by occurrence id for fault tests.
f_check_edges:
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
    xorq    %rbx, %rbx
.Lcheck_edge_loop:
    cmpq    %r13, %rbx
    jae     .Lcheck_edge_bound
    movq    %rbx, %r15
    shlq    $5, %r15
    addq    %r12, %r15
    movq    %rbx, %rdi
    call    um_layout_f23_debug_edge
    cmpl    $1, %eax
    jne     .Lcheck_edge_fail
    cmpq    0(%r15), %rdx
    jne     .Lcheck_edge_fail
    cmpq    8(%r15), %rcx
    jne     .Lcheck_edge_fail
    cmpq    16(%r15), %r8
    jne     .Lcheck_edge_fail
    cmpq    24(%r15), %r10
    jne     .Lcheck_edge_fail
    leaq    1(%rbx), %rax
    cmpq    %rax, %r11
    jne     .Lcheck_edge_fail
    leaq    mask_buffer(%rip), %rax
    movb    %r9b, (%rax,%rbx)
    testq   %r10, %r10
    jz      .Lcheck_edge_uncovered
    movl    %r9d, %edi
    call    f_test_popcount8
    cmpl    $2, %eax
    jne     .Lcheck_edge_fail
    jmp     .Lcheck_edge_next
.Lcheck_edge_uncovered:
    testb   %r9b, %r9b
    jnz     .Lcheck_edge_fail
.Lcheck_edge_next:
    incq    %rbx
    jmp     .Lcheck_edge_loop
.Lcheck_edge_bound:
    movq    %r13, %rdi
    call    um_layout_f23_debug_edge
    testl   %eax, %eax
    jnz     .Lcheck_edge_fail
    movl    $1, %eax
    jmp     .Lcheck_edge_return
.Lcheck_edge_fail:
    xorl    %eax, %eax
.Lcheck_edge_return:
    addq    $8, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

f_test_popcount8:
    xorl    %eax, %eax
    movl    $8, %ecx
.Ltest_popcount_loop:
    movl    %edi, %edx
    andl    $1, %edx
    addl    %edx, %eax
    shrl    $1, %edi
    decl    %ecx
    jnz     .Ltest_popcount_loop
    ret

.data
.p2align 5
selftest_ir:
    .long UMIR_CONST, 1
    .quad 1, 0, 0
    .long UMIR_SKIP_NONZERO, 1
    .quad 3, 0, 0
    .long UMIR_JUMP_IR, 1
    .quad 0, 0, 0
    .long UMIR_JUMP_IR, 1
    .quad 0, 0, 0
selftest_lines:
    .quad 0

.p2align 5
self_ir:
    .long UMIR_SKIP_NONZERO, 1
    .quad 0, 0, 0
    .long UMIR_JUMP_IR, 2
    .quad 2, 0, 0
    .long UMIR_EXIT, 3
    .quad 0, 0, 0
self_lines:
    .quad 0, 1, 2
self_expected:
    .quad 0, 0, 512, 1
    .quad 0, 1, 512, 0
    .quad 1, 2, 1024, 0

.p2align 5
parallel_ir:
    .long UMIR_SKIP_NONZERO, 1
    .quad 1, 0, 0
    .long UMIR_JUMP_IR, 2
    .quad 0, 0, 0
    .long UMIR_EXIT, 3
    .quad 0, 0, 0
parallel_lines:
    .quad 0, 1, 2
parallel_expected:
    .quad 0, 1, 512, 1
    .quad 0, 1, 512, 1
    .quad 1, 0, 1024, 1

.p2align 5
antiparallel_ir:
    .long UMIR_JUMP_IR, 1
    .quad 1, 0, 0
    .long UMIR_JUMP_IR, 2
    .quad 0, 0, 0
    .long UMIR_EXIT, 3
    .quad 0, 0, 0
antiparallel_lines:
    .quad 0, 1, 2
antiparallel_expected:
    .quad 0, 1, 1024, 1
    .quad 1, 0, 1024, 1

.p2align 5
multi_scc_ir:
    .long UMIR_SKIP_NONZERO, 1
    .quad 2, 0, 0
    .long UMIR_JUMP_IR, 2
    .quad 0, 0, 0
    .long UMIR_SKIP_NONZERO, 3
    .quad 3, 0, 0
    .long UMIR_JUMP_IR, 4
    .quad 2, 0, 0
    .long UMIR_EXIT, 5
    .quad 0, 0, 0
multi_scc_lines:
    .quad 0, 1, 2, 3, 4
multi_scc_expected:
    .quad 0, 2, 512, 0
    .quad 0, 1, 512, 1
    .quad 1, 0, 1024, 1
    .quad 2, 3, 512, 1
    .quad 2, 3, 512, 1
    .quad 3, 2, 1024, 1

.p2align 5
budget_ir:
    .long UMIR_SKIP_NONZERO, 1
    .quad 15, 0, 0
    .long UMIR_SKIP_NONZERO, 2
    .quad 23, 0, 0
    .long UMIR_SKIP_NONZERO, 3
    .quad 11, 0, 0
    .long UMIR_SKIP_NONZERO, 4
    .quad 14, 0, 0
    .long UMIR_SKIP_NONZERO, 5
    .quad 11, 0, 0
    .long UMIR_SKIP_NONZERO, 6
    .quad 21, 0, 0
    .long UMIR_SKIP_NONZERO, 7
    .quad 11, 0, 0
    .long UMIR_SKIP_NONZERO, 8
    .quad 3, 0, 0
    .long UMIR_SKIP_NONZERO, 9
    .quad 6, 0, 0
    .long UMIR_SKIP_NONZERO, 10
    .quad 11, 0, 0
    .long UMIR_SKIP_NONZERO, 11
    .quad 13, 0, 0
    .long UMIR_SKIP_NONZERO, 12
    .quad 3, 0, 0
    .long UMIR_SKIP_NONZERO, 13
    .quad 24, 0, 0
    .long UMIR_SKIP_NONZERO, 14
    .quad 12, 0, 0
    .long UMIR_SKIP_NONZERO, 15
    .quad 6, 0, 0
    .long UMIR_SKIP_NONZERO, 16
    .quad 20, 0, 0
    .long UMIR_SKIP_NONZERO, 17
    .quad 13, 0, 0
    .long UMIR_SKIP_NONZERO, 18
    .quad 5, 0, 0
    .long UMIR_SKIP_NONZERO, 19
    .quad 9, 0, 0
    .long UMIR_SKIP_NONZERO, 20
    .quad 8, 0, 0
    .long UMIR_SKIP_NONZERO, 21
    .quad 12, 0, 0
    .long UMIR_SKIP_NONZERO, 22
    .quad 25, 0, 0
    .long UMIR_SKIP_NONZERO, 23
    .quad 1, 0, 0
    .long UMIR_SKIP_NONZERO, 24
    .quad 21, 0, 0
    .long UMIR_SKIP_NONZERO, 25
    .quad 15, 0, 0
    .long UMIR_JUMP_IR, 26
    .quad 0, 0, 0
budget_lines:
    .quad 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12
    .quad 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25

.p2align 5
block_limit_ir:
.set block_limit_line, 1
.rept 128
    .long UMIR_SKIP_NONZERO, block_limit_line
    .quad 0, 0, 0
    .set block_limit_line, block_limit_line + 1
.endr
    .long UMIR_JUMP_IR, 129
    .quad 0, 0, 0

.bss
.p2align 5
mask_buffer:
    .zero 256

.ifndef UM_COFF_TARGET
.section .note.GNU-stack,"",@progbits
.endif
