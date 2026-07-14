.include "target.inc"
.include "um_ir.inc"

.equ UM_REGALLOC_LIMIT, 5

.text
.p2align 4
.globl um_allocate_global_registers
.globl um_lookup_promoted_variable
.extern um_alloc
.extern um_memset

# Return one validated UMPGO record count. RDI=data, RSI=size, RDX=marker.
.Lregalloc_profile_count:
    xorl    %eax, %eax
    testq   %rdi, %rdi
    jz      1f
    cmpq    $32, %rsi
    jb      1f
    testq   %rdx, %rdx
    jz      1f
    movl    24(%rdi), %ecx
    cmpq    %rcx, %rdx
    ja      1f
    decq    %rdx
    shlq    $4, %rdx
    addq    $40, %rdx
    leaq    8(%rdx), %rcx
    cmpq    %rsi, %rcx
    ja      1f
    movq    (%rdi,%rdx), %rax
1:
    ret

# Select the hottest globals for r12-r14/rbx/rbp permanent promotion.
# RDI=IR, RSI=count, RDX=max variable, RCX=UMPGO data, R8=UMPGO size.
um_allocate_global_registers:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $56, %rsp
    movq    %rdi, %r12
    movq    %rsi, %r13
    movq    %rdx, %r14
    movq    %rcx, %rbx
    movq    %r8, -48(%rbp)
    movq    $0, -64(%rbp)

    movq    $0, um_regalloc_count(%rip)
    movq    $0, um_regalloc_ids(%rip)
    movq    $0, um_regalloc_ids+8(%rip)
    movq    $0, um_regalloc_ids+16(%rip)
    movq    $0, um_regalloc_ids+24(%rip)
    movq    $0, um_regalloc_ids+32(%rip)

    movq    %r14, %rax
    addq    $1, %rax
    jc      .Lregalloc_fail
    movq    %rax, %rdx
    shrq    $61, %rdx
    jnz     .Lregalloc_fail
    shlq    $3, %rax
    movq    %rax, -56(%rbp)
    movq    %rax, %rdi
    call    um_alloc
    testq   %rax, %rax
    jz      .Lregalloc_fail
    movq    %rax, %r15
    movq    %rax, %rdi
    xorl    %esi, %esi
    movq    -56(%rbp), %rdx
    call    um_memset

    # An all-zero template means static mode. Collected profiles add execution
    # volume on top of a one-count static prior to limit profile overfitting.
    testq   %rbx, %rbx
    jz      .Lregalloc_blocks_begin
    cmpq    $32, -48(%rbp)
    jb      .Lregalloc_blocks_begin
    movl    24(%rbx), %r10d
    xorq    %r8, %r8
.Lregalloc_profile_scan:
    cmpq    %r10, %r8
    jae     .Lregalloc_blocks_begin
    movq    %r8, %rax
    shlq    $4, %rax
    addq    $40, %rax
    leaq    8(%rax), %rdx
    cmpq    -48(%rbp), %rdx
    ja      .Lregalloc_blocks_begin
    cmpq    $0, (%rbx,%rax)
    jne     .Lregalloc_profile_active
    incq    %r8
    jmp     .Lregalloc_profile_scan
.Lregalloc_profile_active:
    movq    $1, -64(%rbp)

    # Weight every access in a basic block by the sum of its outgoing edge
    # counts. Layout markers live on the block's final IR instruction.
.Lregalloc_blocks_begin:
    xorq    %r8, %r8
.Lregalloc_block_loop:
    cmpq    %r13, %r8
    jae     .Lregalloc_select
    movq    %r8, %r9
.Lregalloc_find_block_end:
    cmpq    %r13, %r9
    jae     .Lregalloc_unmarked_tail
    movq    %r9, %r10
    shlq    $5, %r10
    addq    %r12, %r10
    movq    UMIR_PGO_EDGE0_OFFSET(%r10), %rax
    movq    UMIR_PGO_EDGE1_OFFSET(%r10), %rdx
    movq    %rdx, %rcx
    orq     %rax, %rcx
    jnz     .Lregalloc_marked_end
    incq    %r9
    jmp     .Lregalloc_find_block_end

.Lregalloc_unmarked_tail:
    movq    %r9, -80(%rbp)
    movq    $1, -88(%rbp)
    jmp     .Lregalloc_scan_block

.Lregalloc_marked_end:
    incq    %r9
    movq    %r9, -80(%rbp)
    movq    $1, -88(%rbp)
    cmpq    $0, -64(%rbp)
    je      .Lregalloc_scan_block
    movq    %rdx, -72(%rbp)
    movq    %rbx, %rdi
    movq    -48(%rbp), %rsi
    movq    %rax, %rdx
    call    .Lregalloc_profile_count
    addq    %rax, -88(%rbp)
    jnc     1f
    movq    $-1, -88(%rbp)
1:
    movq    %rbx, %rdi
    movq    -48(%rbp), %rsi
    movq    -72(%rbp), %rdx
    call    .Lregalloc_profile_count
    addq    %rax, -88(%rbp)
    jnc     .Lregalloc_scan_block
    movq    $-1, -88(%rbp)

.Lregalloc_scan_block:
    movq    %r8, %r9
.Lregalloc_scan_access:
    cmpq    -80(%rbp), %r9
    jae     .Lregalloc_next_block
    movq    %r9, %r10
    shlq    $5, %r10
    addq    %r12, %r10
    movl    UMIR_OPCODE_OFFSET(%r10), %eax
    cmpl    $UMIR_LOAD, %eax
    je      .Lregalloc_count_access
    cmpl    $UMIR_STORE, %eax
    jne     .Lregalloc_next_access
.Lregalloc_count_access:
    movq    UMIR_OPERAND0_OFFSET(%r10), %r11
    testq   %r11, %r11
    jz      .Lregalloc_next_access
    cmpq    %r14, %r11
    ja      .Lregalloc_next_access
    movq    -88(%rbp), %rax
    testq   %rax, %rax
    jz      .Lregalloc_next_access
    addq    %rax, (%r15,%r11,8)
    jnc     .Lregalloc_next_access
    movq    $-1, (%r15,%r11,8)
.Lregalloc_next_access:
    incq    %r9
    jmp     .Lregalloc_scan_access
.Lregalloc_next_block:
    movq    -80(%rbp), %r8
    jmp     .Lregalloc_block_loop

    # Stable repeated maximum extraction; lower variable IDs win ties.
.Lregalloc_select:
    xorq    %r8, %r8
.Lregalloc_select_slot:
    cmpq    $UM_REGALLOC_LIMIT, %r8
    jae     .Lregalloc_success
    xorq    %r10, %r10             # best variable ID
    xorq    %r11, %r11             # best score
    movq    $1, %r9
.Lregalloc_select_scan:
    cmpq    %r14, %r9
    ja      .Lregalloc_select_found
    movq    (%r15,%r9,8), %rax
    cmpq    %r11, %rax
    jbe     1f
    movq    %rax, %r11
    movq    %r9, %r10
1:
    incq    %r9
    jmp     .Lregalloc_select_scan
.Lregalloc_select_found:
    testq   %r10, %r10
    jz      .Lregalloc_success
    leaq    um_regalloc_ids(%rip), %rax
    movq    %r10, (%rax,%r8,8)
    movq    $0, (%r15,%r10,8)
    incq    %r8
    movq    %r8, um_regalloc_count(%rip)
    jmp     .Lregalloc_select_slot

.Lregalloc_success:
    xorl    %eax, %eax
    jmp     .Lregalloc_return
.Lregalloc_fail:
    movl    $1, %eax
.Lregalloc_return:
    addq    $56, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

# Return the generated register number, or zero when the variable is memory.
um_lookup_promoted_variable:
    movq    um_regalloc_count(%rip), %rcx
    leaq    um_regalloc_ids(%rip), %rdx
    xorq    %rax, %rax
1:
    cmpq    %rcx, %rax
    jae     3f
    cmpq    %rdi, (%rdx,%rax,8)
    je      2f
    incq    %rax
    jmp     1b
2:
    leaq    um_regalloc_registers(%rip), %rdx
    movzbl  (%rdx,%rax), %eax
    ret
3:
    xorl    %eax, %eax
    ret

.ifdef UM_COFF_TARGET
.section .rdata,"dr"
.else
.section .rodata
.endif
.globl um_regalloc_registers
um_regalloc_registers:
    .byte 12, 13, 14, 3, 5

.data
.p2align 3
.globl um_regalloc_count
.globl um_regalloc_ids
um_regalloc_count: .quad 0
um_regalloc_ids:   .zero 40

.ifndef UM_COFF_TARGET
.section .note.GNU-stack,"",@progbits
.endif
