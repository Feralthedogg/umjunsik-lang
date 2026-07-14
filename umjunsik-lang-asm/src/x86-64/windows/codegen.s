.equ UM_CUSTOM_OBJECT_WRITER, 1
.include "src/x86-64/common/codegen.s"

.text
.p2align 4

# Emit a two-section AMD64 COFF object with one REL32 data relocation.
um_write_object:
    pushq   %rbp
    movq    %rsp, %rbp
    subq    $80, %rsp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $8, %rsp
    movq    lc_code_length(%rip), %r12
    movq    lc_data_size(%rip), %r13

    movq    $100, %rax            # COFF header plus two section headers
    addq    $15, %rax
    andq    $-16, %rax
    movq    %rax, -8(%rbp)        # .text raw offset
    addq    %r12, %rax
    addq    $7, %rax
    andq    $-8, %rax
    movq    %rax, -16(%rbp)       # .data raw offset
    addq    %r13, %rax
    addq    $1, %rax
    andq    $-2, %rax
    movq    %rax, -24(%rbp)       # relocation offset
    addq    $10, %rax
    movq    %rax, -32(%rbp)       # symbol table offset
    addq    $54, %rax
    movq    %rax, -40(%rbp)       # string table offset
    addq    $27, %rax
    movq    %rax, -48(%rbp)       # output length
    movq    %rax, %rdi
    call    um_alloc
    testq   %rax, %rax
    jz      .Lcoff_fail
    movq    %rax, %r15

    movw    $COFF_MACHINE_AMD64, 0(%r15)
    movw    $2, 2(%r15)
    movq    -32(%rbp), %rax
    movl    %eax, 8(%r15)
    movl    $3, 12(%r15)

    leaq    20(%r15), %rbx
    movq    $0x000000747865742e, %rax
    movq    %rax, 0(%rbx)         # .text
    movl    %r12d, 16(%rbx)
    movq    -8(%rbp), %rax
    movl    %eax, 20(%rbx)
    movq    -24(%rbp), %rax
    movl    %eax, 24(%rbx)
    movw    $1, 32(%rbx)
    movl    $0x60500020, 36(%rbx)

    addq    $40, %rbx
    movq    $0x000000617461642e, %rax
    movq    %rax, 0(%rbx)         # .data
    movl    %r13d, 16(%rbx)
    movq    -16(%rbp), %rax
    movl    %eax, 20(%rbx)
    movl    $0xc0400040, 36(%rbx)

    movq    lc_code(%rip), %rsi
    movq    -8(%rbp), %rdi
    addq    %r15, %rdi
    movq    %r12, %rdx
    call    um_memcpy

    # Seed data with zero counters and the absolute automatic sidecar path.
    movq    -16(%rbp), %rdi
    addq    %r15, %rdi
    addq    lc_pgo_offset(%rip), %rdi
    movq    lc_pgo_data(%rip), %rsi
    movq    lc_pgo_size(%rip), %rdx
    call    um_memcpy
    movq    -16(%rbp), %r8
    addq    %r15, %r8
    addq    lc_pgo_offset(%rip), %r8
    movl    24(%r8), %r9d
    xorq    %rcx, %rcx
.Lcoff_zero_counts:
    cmpq    %r9, %rcx
    jae     .Lcoff_copy_path
    movq    %rcx, %rax
    shlq    $4, %rax
    movq    $0, 40(%r8,%rax)
    incq    %rcx
    jmp     .Lcoff_zero_counts
.Lcoff_copy_path:
    movq    lc_pgo_runtime_path(%rip), %rdi
    call    um_strlen
    leaq    1(%rax), %rdx
    movq    -16(%rbp), %rdi
    addq    %r15, %rdi
    addq    lc_pgo_path_offset(%rip), %rdi
    movq    lc_pgo_runtime_path(%rip), %rsi
    call    um_memcpy

    movq    -24(%rbp), %rax
    addq    %r15, %rax
    movl    $3, 0(%rax)
    movl    $1, 4(%rax)           # _variables symbol index
    movw    $COFF_REL_AMD64_REL32, 8(%rax)

    movq    -32(%rbp), %rax
    addq    %r15, %rax
    movq    $0x000074726174735f, %rcx
    movq    %rcx, 0(%rax)         # _start
    movw    $1, 12(%rax)
    movw    $0x20, 14(%rax)
    movb    $2, 16(%rax)

    addq    $18, %rax
    movl    $0, 0(%rax)
    movl    $4, 4(%rax)           # string offset of _variables
    movw    $2, 12(%rax)
    movb    $2, 16(%rax)

    addq    $18, %rax
    movl    $0, 0(%rax)
    movl    $15, 4(%rax)          # string offset of _um_runtime
    movq    lc_runtime_offset(%rip), %rcx
    movl    %ecx, 8(%rax)
    movw    $1, 12(%rax)
    movw    $0x20, 14(%rax)
    movb    $2, 16(%rax)

    movq    -40(%rbp), %rdi
    addq    %r15, %rdi
    movl    $27, 0(%rdi)
    leaq    coff_symbol_names(%rip), %rsi
    addq    $4, %rdi
    movq    $23, %rdx
    call    um_memcpy

    movq    lc_output_path(%rip), %rdi
    movq    %r15, %rsi
    movq    -48(%rbp), %rdx
    xorl    %ecx, %ecx
    call    um_write_file
    jmp     .Lcoff_return
.Lcoff_fail:
    movl    $1, %eax
.Lcoff_return:
    addq    $8, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

.section .rdata,"dr"
coff_symbol_names:
    .asciz "_variables"
    .asciz "_um_runtime"
