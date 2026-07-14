.include "target.inc"

.text
.p2align 4
.globl um_link_file
.extern um_alloc
.extern um_read_file
.extern um_write_file
.extern um_memcpy
.extern um_print_error
.extern um_runtime_start
.extern umrt_fix_CreateFileA
.extern umrt_fix_CloseHandle
.extern umrt_fix_ExitProcess
.extern umrt_fix_GetStdHandle
.extern umrt_fix_ReadFile
.extern umrt_fix_SetEndOfFile
.extern umrt_fix_SetFilePointerEx
.extern umrt_fix_WriteFile

.macro PATCH_RUNTIME_IAT fix, index
    leaq    \fix(%rip), %rax
    leaq    um_runtime_start(%rip), %rcx
    subq    %rcx, %rax
    addq    -96(%rbp), %rax
    movq    -136(%rbp), %rdx
    addq    $(112 + (\index * 8)), %rdx
    movq    %rax, %rcx
    addq    $(0x1000 + 4), %rcx
    subq    %rcx, %rdx
    leaq    0x200(%rbx,%rax), %rcx
    movl    %edx, (%rcx)
.endm

# Validate the compiler's AMD64 COFF object and emit a PE32+ console image.
um_link_file:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $136, %rsp
    movq    %rdi, %r12
    movq    %rsi, %r13
    movq    %r12, %rdi
    movq    $OBJECT_CAPACITY, %rsi
    call    um_read_file
    testq   %rax, %rax
    jz      .Lpe_fail
    movq    %rax, %r14
    movq    %rdx, %r15
    cmpq    $100, %r15
    jb      .Lpe_fail
    cmpw    $COFF_MACHINE_AMD64, 0(%r14)
    jne     .Lpe_fail
    cmpw    $2, 2(%r14)
    jne     .Lpe_fail
    cmpl    $0, 4(%r14)
    jne     .Lpe_fail
    cmpl    $3, 12(%r14)
    jne     .Lpe_fail
    cmpw    $0, 16(%r14)
    jne     .Lpe_fail

    # Validate .text.
    leaq    20(%r14), %rax
    movabsq $0x000000747865742e, %rcx
    cmpq    %rcx, 0(%rax)
    jne     .Lpe_fail
    cmpl    $0x60500020, 36(%rax)
    jne     .Lpe_fail
    cmpw    $1, 32(%rax)
    jne     .Lpe_fail
    movl    20(%rax), %ecx
    movl    16(%rax), %edx
    movq    %rcx, -48(%rbp)
    movq    %rdx, -56(%rbp)
    movq    %rcx, %rdi
    movq    %rdx, %rsi
    call    .Lcoff_range
    testl   %eax, %eax
    jz      .Lpe_fail
    cmpq    $7, -56(%rbp)
    jb      .Lpe_fail
    # Validate .data.
    leaq    60(%r14), %rax
    movabsq $0x000000617461642e, %rcx
    cmpq    %rcx, 0(%rax)
    jne     .Lpe_fail
    cmpl    $0xc0400040, 36(%rax)
    jne     .Lpe_fail
    cmpw    $0, 32(%rax)
    jne     .Lpe_fail
    movl    20(%rax), %ecx
    movl    16(%rax), %edx
    movq    %rcx, -64(%rbp)
    movq    %rdx, -72(%rbp)
    movq    %rcx, %rdi
    movq    %rdx, %rsi
    call    .Lcoff_range
    testl   %eax, %eax
    jz      .Lpe_fail
    cmpq    $8, -72(%rbp)
    jb      .Lpe_fail

    # One REL32 relocation at text displacement bytes 3..6.
    movl    44(%r14), %eax
    movq    %rax, -80(%rbp)
    movq    %rax, %rdi
    movq    $10, %rsi
    call    .Lcoff_range
    testl   %eax, %eax
    jz      .Lpe_fail
    movq    -80(%rbp), %rax
    addq    %r14, %rax
    cmpl    $3, 0(%rax)
    jne     .Lpe_fail
    cmpl    $1, 4(%rax)
    jne     .Lpe_fail
    cmpw    $COFF_REL_AMD64_REL32, 8(%rax)
    jne     .Lpe_fail

    # Exact symbol table and string table produced by this compiler.
    movl    8(%r14), %eax
    movq    %rax, -88(%rbp)
    movq    %rax, %rdi
    movq    $81, %rsi             # three symbols plus 27-byte strings
    call    .Lcoff_range
    testl   %eax, %eax
    jz      .Lpe_fail
    movq    -88(%rbp), %rax
    addq    %r14, %rax
    movabsq $0x000074726174735f, %rcx
    cmpq    %rcx, 0(%rax)
    jne     .Lpe_fail
    cmpw    $1, 12(%rax)
    jne     .Lpe_fail
    cmpb    $2, 16(%rax)
    jne     .Lpe_fail
    addq    $18, %rax
    cmpl    $0, 0(%rax)
    jne     .Lpe_fail
    cmpl    $4, 4(%rax)
    jne     .Lpe_fail
    cmpw    $2, 12(%rax)
    jne     .Lpe_fail
    addq    $18, %rax
    cmpl    $0, 0(%rax)
    jne     .Lpe_fail
    cmpl    $15, 4(%rax)
    jne     .Lpe_fail
    movl    8(%rax), %ecx
    movq    %rcx, -96(%rbp)
    cmpw    $1, 12(%rax)
    jne     .Lpe_fail
    cmpq    -56(%rbp), %rcx
    jae     .Lpe_fail
    addq    $18, %rax
    cmpl    $27, 0(%rax)
    jne     .Lpe_fail
    leaq    4(%rax), %rdi
    leaq    pe_coff_names(%rip), %rsi
    movq    $23, %rcx
.Lname_compare:
    testq   %rcx, %rcx
    jz      .Lnames_ok
    movzbl  (%rdi), %eax
    cmpb    (%rsi), %al
    jne     .Lpe_fail
    incq    %rdi
    incq    %rsi
    decq    %rcx
    jmp     .Lname_compare
.Lnames_ok:

    # Compute PE section RVAs and raw offsets.
    movq    -56(%rbp), %rax
    addq    $511, %rax
    andq    $-512, %rax
    movq    %rax, -104(%rbp)      # text raw size
    movq    -56(%rbp), %rax
    addq    $0x1fff, %rax
    andq    $-4096, %rax
    movq    %rax, -112(%rbp)      # data RVA
    movq    -104(%rbp), %rax
    addq    $0x200, %rax
    movq    %rax, -120(%rbp)      # data raw offset
    movq    -72(%rbp), %rax
    addq    $511, %rax
    andq    $-512, %rax
    movq    %rax, -128(%rbp)      # data raw size
    movq    -112(%rbp), %rax
    addq    -72(%rbp), %rax
    addq    $0xfff, %rax
    andq    $-4096, %rax
    movq    %rax, -136(%rbp)      # idata RVA
    movq    -120(%rbp), %rax
    addq    -128(%rbp), %rax
    movq    %rax, -144(%rbp)      # idata raw offset
    addq    $512, %rax
    movq    %rax, -152(%rbp)      # output length
    movq    %rax, %rdi
    call    um_alloc
    testq   %rax, %rax
    jz      .Lpe_fail
    movq    %rax, %rbx

    # DOS header, PE signature and AMD64 COFF image header.
    movw    $0x5a4d, 0(%rbx)
    movl    $0x80, 60(%rbx)
    movl    $0x00004550, 0x80(%rbx)
    movw    $COFF_MACHINE_AMD64, 0x84(%rbx)
    movw    $3, 0x86(%rbx)
    movw    $240, 0x94(%rbx)
    movw    $0x22, 0x96(%rbx)

    # PE32+ optional header.
    leaq    0x98(%rbx), %rax
    movw    $0x20b, 0(%rax)
    movb    $1, 2(%rax)
    movq    -104(%rbp), %rcx
    movl    %ecx, 4(%rax)
    addq    -128(%rbp), %rcx
    addq    $512, %rcx
    movl    %ecx, 8(%rax)
    movl    $0x1000, 16(%rax)
    movl    $0x1000, 20(%rax)
    movabsq $PE_IMAGE_BASE, %rcx
    movq    %rcx, 24(%rax)
    movl    $PE_SECTION_ALIGN, 32(%rax)
    movl    $PE_FILE_ALIGN, 36(%rax)
    movw    $6, 40(%rax)
    movw    $6, 48(%rax)
    movq    -136(%rbp), %rcx
    addq    $0x1fff, %rcx
    andq    $-4096, %rcx
    movl    %ecx, 56(%rax)
    movl    $0x200, 60(%rax)
    movw    $3, 68(%rax)
    movw    $0x100, 70(%rax)      # NX_COMPAT
    movq    $0x100000, 72(%rax)
    movq    $0x1000, 80(%rax)
    movq    $0x100000, 88(%rax)
    movq    $0x1000, 96(%rax)
    movl    $16, 108(%rax)
    movq    -136(%rbp), %rcx
    movl    %ecx, 120(%rax)       # import directory
    movl    $316, 124(%rax)
    addl    $112, %ecx
    movl    %ecx, 208(%rax)       # IAT directory
    movl    $72, 212(%rax)

    # Three section headers.
    leaq    0x188(%rbx), %rax
    movq    $0x000000747865742e, %rcx
    movq    %rcx, 0(%rax)
    movq    -56(%rbp), %rcx
    movl    %ecx, 8(%rax)
    movl    $0x1000, 12(%rax)
    movq    -104(%rbp), %rcx
    movl    %ecx, 16(%rax)
    movl    $0x200, 20(%rax)
    movl    $COFF_SCN_CODE_RX, 36(%rax)
    addq    $40, %rax
    movq    $0x000000617461642e, %rcx
    movq    %rcx, 0(%rax)
    movq    -72(%rbp), %rcx
    movl    %ecx, 8(%rax)
    movq    -112(%rbp), %rcx
    movl    %ecx, 12(%rax)
    movq    -128(%rbp), %rcx
    movl    %ecx, 16(%rax)
    movq    -120(%rbp), %rcx
    movl    %ecx, 20(%rax)
    movl    $COFF_SCN_DATA_RW, 36(%rax)
    addq    $40, %rax
    movq    $0x000061746164692e, %rcx
    movq    %rcx, 0(%rax)
    movl    $316, 8(%rax)
    movq    -136(%rbp), %rcx
    movl    %ecx, 12(%rax)
    movl    $512, 16(%rax)
    movq    -144(%rbp), %rcx
    movl    %ecx, 20(%rax)
    movl    $COFF_SCN_DATA_RW, 36(%rax)

    # Copy object payloads and apply the data-base relocation.
    movq    -48(%rbp), %rsi
    addq    %r14, %rsi
    leaq    0x200(%rbx), %rdi
    movq    -56(%rbp), %rdx
    call    um_memcpy
    movq    -64(%rbp), %rsi
    addq    %r14, %rsi
    movq    -120(%rbp), %rdi
    addq    %rbx, %rdi
    movq    -72(%rbp), %rdx
    call    um_memcpy
    movq    -112(%rbp), %rax
    subq    $0x1007, %rax
    movl    %eax, 0x203(%rbx)

    # Build one KERNEL32 import descriptor, ILT, IAT and hint/name table.
    movq    -144(%rbp), %rdi
    addq    %rbx, %rdi
    movq    -136(%rbp), %rax
    leal    40(%rax), %ecx
    movl    %ecx, 0(%rdi)
    leal    184(%rax), %ecx
    movl    %ecx, 12(%rdi)
    leal    112(%rax), %ecx
    movl    %ecx, 16(%rdi)
    leaq    40(%rdi), %r8
    leaq    112(%rdi), %r9
    leal    198(%rax), %ecx
    movq    %rcx, 0(%r8)
    movq    %rcx, 0(%r9)
    leal    212(%rax), %ecx
    movq    %rcx, 8(%r8)
    movq    %rcx, 8(%r9)
    leal    226(%rax), %ecx
    movq    %rcx, 16(%r8)
    movq    %rcx, 16(%r9)
    leal    240(%rax), %ecx
    movq    %rcx, 24(%r8)
    movq    %rcx, 24(%r9)
    leal    256(%rax), %ecx
    movq    %rcx, 32(%r8)
    movq    %rcx, 32(%r9)
    leal    268(%rax), %ecx
    movq    %rcx, 40(%r8)
    movq    %rcx, 40(%r9)
    leal    284(%rax), %ecx
    movq    %rcx, 48(%r8)
    movq    %rcx, 48(%r9)
    leal    304(%rax), %ecx
    movq    %rcx, 56(%r8)
    movq    %rcx, 56(%r9)
    leaq    184(%rdi), %rdi
    leaq    pe_import_blob(%rip), %rsi
    movq    $132, %rdx
    call    um_memcpy

    PATCH_RUNTIME_IAT umrt_fix_CreateFileA, 0
    PATCH_RUNTIME_IAT umrt_fix_CloseHandle, 1
    PATCH_RUNTIME_IAT umrt_fix_ExitProcess, 2
    PATCH_RUNTIME_IAT umrt_fix_GetStdHandle, 3
    PATCH_RUNTIME_IAT umrt_fix_ReadFile, 4
    PATCH_RUNTIME_IAT umrt_fix_SetEndOfFile, 5
    PATCH_RUNTIME_IAT umrt_fix_SetFilePointerEx, 6
    PATCH_RUNTIME_IAT umrt_fix_WriteFile, 7

    movq    %r13, %rdi
    movq    %rbx, %rsi
    movq    -152(%rbp), %rdx
    xorl    %ecx, %ecx
    call    um_write_file
    jmp     .Lpe_return
.Lpe_fail:
    leaq    pe_error_text(%rip), %rdi
    call    um_print_error
    movl    $1, %eax
.Lpe_return:
    addq    $136, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

# RDI=offset, RSI=size; return one when the object range is valid.
.Lcoff_range:
    movq    %rdi, %rax
    addq    %rsi, %rax
    jc      1f
    cmpq    %r15, %rax
    ja      1f
    movl    $1, %eax
    ret
1:
    xorl    %eax, %eax
    ret

.section .rdata,"dr"
pe_coff_names:
    .asciz "_variables"
    .asciz "_um_runtime"
pe_import_blob:
    .asciz "KERNEL32.dll"
    .byte 0
    .word 0
    .asciz "CreateFileA"
    .word 0
    .asciz "CloseHandle"
    .word 0
    .asciz "ExitProcess"
    .word 0
    .asciz "GetStdHandle"
    .byte 0
    .word 0
    .asciz "ReadFile"
    .byte 0
    .word 0
    .asciz "SetEndOfFile"
    .byte 0
    .word 0
    .asciz "SetFilePointerEx"
    .byte 0
    .word 0
    .asciz "WriteFile"
pe_error_text:
    .asciz "오류: AMD64 COFF 오브젝트가 올바르지 않거나 PE 실행 파일 출력에 실패했습니다.\n"
