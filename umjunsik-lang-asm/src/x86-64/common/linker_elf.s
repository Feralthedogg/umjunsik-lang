.include "target.inc"

.equ ELF64_EHDR_SIZE,       64
.equ ELF64_PHDR_SIZE,       56
.equ ELF64_SHDR_SIZE,       64
.equ ELF64_SYM_SIZE,        24
.equ ELF64_RELA_SIZE,       24

.text
.p2align 4
.globl um_link_file
.extern um_alloc
.extern um_read_file
.extern um_write_file
.extern um_memcpy
.extern um_print_error

# Validate the compiler's ET_REL object and emit a static ET_EXEC.
# RDI=object path, RSI=executable path; EAX=zero on success.
um_link_file:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $88, %rsp
    movq    %rdi, %r12
    movq    %rsi, %r13
    movq    %r12, %rdi
    movq    $OBJECT_CAPACITY, %rsi
    call    um_read_file
    testq   %rax, %rax
    jz      .Llink_fail
    movq    %rax, %r14             # object bytes
    movq    %rdx, %r15             # object length
    cmpq    $ELF64_EHDR_SIZE, %r15
    jb      .Llink_fail

    cmpl    $0x464c457f, 0(%r14)
    jne     .Llink_fail
    cmpb    $ELFCLASS64, 4(%r14)
    jne     .Llink_fail
    cmpb    $ELFDATA2LSB, 5(%r14)
    jne     .Llink_fail
    cmpb    $EV_CURRENT, 6(%r14)
    jne     .Llink_fail
    cmpb    $ELF_OSABI, 7(%r14)
    jne     .Llink_fail
    cmpw    $ET_REL, 16(%r14)
    jne     .Llink_fail
    cmpw    $EM_X86_64, 18(%r14)
    jne     .Llink_fail
    cmpl    $EV_CURRENT, 20(%r14)
    jne     .Llink_fail
    cmpw    $ELF64_EHDR_SIZE, 52(%r14)
    jne     .Llink_fail
    cmpw    $ELF64_SHDR_SIZE, 58(%r14)
    jne     .Llink_fail
.ifdef UM_OPENBSD_TARGET
    cmpw    $9, 60(%r14)
    jne     .Llink_fail
    cmpw    $8, 62(%r14)
    jne     .Llink_fail
.else
    cmpw    $7, 60(%r14)
    jne     .Llink_fail
    cmpw    $6, 62(%r14)
    jne     .Llink_fail
.endif
    movq    40(%r14), %rbx
    movq    %r15, %rax
.ifdef UM_OPENBSD_TARGET
    subq    $576, %rax
.else
    subq    $448, %rax
.endif
    jc      .Llink_fail
    cmpq    %rax, %rbx
    ja      .Llink_fail
    leaq    (%r14,%rbx), %rbx      # section table

    # Section one: allocated executable text.
    leaq    64(%rbx), %rax
    cmpl    $1, 0(%rax)
    jne     .Llink_fail
    cmpl    $SHT_PROGBITS, 4(%rax)
    jne     .Llink_fail
    cmpq    $(SHF_ALLOC|SHF_EXECINSTR), 8(%rax)
    jne     .Llink_fail
    movq    24(%rax), %rcx
    movq    32(%rax), %rdx
    movq    %rcx, -48(%rbp)        # text object offset
    movq    %rdx, -56(%rbp)        # text size
    call    link_check_range
    testl   %r9d, %r9d
    jz      .Llink_fail
    cmpq    $7, -56(%rbp)
    jb      .Llink_fail

    # Section two: allocated writable variable storage.
    leaq    128(%rbx), %rax
    cmpl    $7, 0(%rax)
    jne     .Llink_fail
    cmpl    $SHT_PROGBITS, 4(%rax)
    jne     .Llink_fail
    cmpq    $(SHF_ALLOC|SHF_WRITE), 8(%rax)
    jne     .Llink_fail
    movq    24(%rax), %rcx
    movq    32(%rax), %rdx
    movq    %rcx, -64(%rbp)        # data object offset
    movq    %rdx, -72(%rbp)        # data size
    call    link_check_range
    testl   %r9d, %r9d
    jz      .Llink_fail
    cmpq    $8, -72(%rbp)
    jb      .Llink_fail

    # Section three: one PC32 relocation at the LEA displacement.
    leaq    192(%rbx), %rax
    cmpl    $13, 0(%rax)
    jne     .Llink_fail
    cmpl    $SHT_RELA, 4(%rax)
    jne     .Llink_fail
    cmpq    $ELF64_RELA_SIZE, 32(%rax)
    jne     .Llink_fail
.ifdef UM_OPENBSD_TARGET
    cmpl    $6, 40(%rax)
.else
    cmpl    $4, 40(%rax)
.endif
    jne     .Llink_fail
    cmpl    $1, 44(%rax)
    jne     .Llink_fail
    cmpq    $ELF64_RELA_SIZE, 56(%rax)
    jne     .Llink_fail
    movq    24(%rax), %rcx
    movq    $ELF64_RELA_SIZE, %rdx
    call    link_check_range
    testl   %r9d, %r9d
    jz      .Llink_fail
    movq    24(%rax), %rcx
    addq    %r14, %rcx
    cmpq    $3, 0(%rcx)
    jne     .Llink_fail
    movabsq $0x0000000200000002, %rdx
    cmpq    %rdx, 8(%rcx)
    jne     .Llink_fail
    cmpq    $-4, 16(%rcx)
    jne     .Llink_fail

.ifdef UM_OPENBSD_TARGET
    # Sections four and five describe every raw syscall copied into .text.
    leaq    256(%rbx), %rax
    cmpl    $24, 0(%rax)
    jne     .Llink_fail
    cmpl    $SHT_PROGBITS, 4(%rax)
    jne     .Llink_fail
    cmpq    $0, 8(%rax)
    jne     .Llink_fail
    movq    24(%rax), %rcx
    movq    32(%rax), %rdx
    testq   %rdx, %rdx
    jz      .Llink_fail
    testq   $7, %rdx
    jnz     .Llink_fail
    movq    %rcx, -104(%rbp)       # syscall table object offset
    movq    %rdx, -112(%rbp)       # syscall table size
    call    link_check_range
    testl   %r9d, %r9d
    jz      .Llink_fail

    leaq    320(%rbx), %rax
    cmpl    $42, 0(%rax)
    jne     .Llink_fail
    cmpl    $SHT_RELA, 4(%rax)
    jne     .Llink_fail
    cmpl    $6, 40(%rax)
    jne     .Llink_fail
    cmpl    $4, 44(%rax)
    jne     .Llink_fail
    cmpq    $ELF64_RELA_SIZE, 56(%rax)
    jne     .Llink_fail
    movq    24(%rax), %rcx
    movq    %rcx, -120(%rbp)       # syscall relocation object offset
    movq    32(%rax), %rdx
    movq    -112(%rbp), %rsi
    shrq    $3, %rsi
    imulq   $ELF64_RELA_SIZE, %rsi, %rsi
    cmpq    %rsi, %rdx
    jne     .Llink_fail
    call    link_check_range
    testl   %r9d, %r9d
    jz      .Llink_fail
.endif

    # Section four: null, _start, and _variables symbols.
.ifdef UM_OPENBSD_TARGET
    leaq    384(%rbx), %rax
    cmpl    $65, 0(%rax)
.else
    leaq    256(%rbx), %rax
    cmpl    $24, 0(%rax)
.endif
    jne     .Llink_fail
    cmpl    $SHT_SYMTAB, 4(%rax)
    jne     .Llink_fail
    cmpq    $72, 32(%rax)
    jne     .Llink_fail
.ifdef UM_OPENBSD_TARGET
    cmpl    $7, 40(%rax)
.else
    cmpl    $5, 40(%rax)
.endif
    jne     .Llink_fail
    cmpl    $1, 44(%rax)
    jne     .Llink_fail
    cmpq    $ELF64_SYM_SIZE, 56(%rax)
    jne     .Llink_fail
    movq    24(%rax), %rcx
    movq    $72, %rdx
    call    link_check_range
    testl   %r9d, %r9d
    jz      .Llink_fail
    movq    24(%rax), %rcx
    addq    %r14, %rcx
    leaq    24(%rcx), %rdx
    cmpl    $1, 0(%rdx)
    jne     .Llink_fail
    cmpb    $0x12, 4(%rdx)
    jne     .Llink_fail
    cmpw    $1, 6(%rdx)
    jne     .Llink_fail
    cmpq    $0, 8(%rdx)
    jne     .Llink_fail
    movq    -56(%rbp), %rsi
    cmpq    %rsi, 16(%rdx)
    jne     .Llink_fail
    leaq    48(%rcx), %rdx
    cmpl    $8, 0(%rdx)
    jne     .Llink_fail
    cmpb    $0x11, 4(%rdx)
    jne     .Llink_fail
    cmpw    $2, 6(%rdx)
    jne     .Llink_fail
    cmpq    $0, 8(%rdx)
    jne     .Llink_fail
    movq    -72(%rbp), %rsi
    cmpq    %rsi, 16(%rdx)
    jne     .Llink_fail

    # Section five must contain the exact symbol names at offsets 1 and 8.
.ifdef UM_OPENBSD_TARGET
    leaq    448(%rbx), %rax
    cmpl    $73, 0(%rax)
.else
    leaq    320(%rbx), %rax
    cmpl    $32, 0(%rax)
.endif
    jne     .Llink_fail
    cmpl    $SHT_STRTAB, 4(%rax)
    jne     .Llink_fail
    cmpq    $19, 32(%rax)
    jne     .Llink_fail
    movq    24(%rax), %rcx
    movq    $19, %rdx
    call    link_check_range
    testl   %r9d, %r9d
    jz      .Llink_fail
    movq    24(%rax), %rcx
    addq    %r14, %rcx
    movabsq $0x0074726174735f00, %rdx
    cmpq    %rdx, 0(%rcx)
    jne     .Llink_fail
    movabsq $0x6c6261697261765f, %rdx
    cmpq    %rdx, 8(%rcx)
    jne     .Llink_fail
    cmpw    $0x7365, 16(%rcx)
    jne     .Llink_fail
    cmpb    $0, 18(%rcx)
    jne     .Llink_fail

    # Section six is the section-name table emitted by this compiler.
.ifdef UM_OPENBSD_TARGET
    leaq    512(%rbx), %rax
    cmpl    $81, 0(%rax)
.else
    leaq    384(%rbx), %rax
    cmpl    $40, 0(%rax)
.endif
    jne     .Llink_fail
    cmpl    $SHT_STRTAB, 4(%rax)
    jne     .Llink_fail
.ifdef UM_OPENBSD_TARGET
    cmpq    $91, 32(%rax)
.else
    cmpq    $50, 32(%rax)
.endif
    jne     .Llink_fail
    movq    24(%rax), %rcx
.ifdef UM_OPENBSD_TARGET
    movq    $91, %rdx
.else
    movq    $50, %rdx
.endif
    call    link_check_range
    testl   %r9d, %r9d
    jz      .Llink_fail

    movq    $0x1000, -80(%rbp)     # text file offset
    movq    -56(%rbp), %rax
    addq    $0x1000, %rax
    addq    $0xfff, %rax
    andq    $-4096, %rax
    movq    %rax, -88(%rbp)        # data file offset
    addq    -72(%rbp), %rax
.ifdef UM_OPENBSD_TARGET
    addq    $3, %rax
    andq    $-4, %rax
    movq    %rax, -128(%rbp)       # syscall table file offset
    addq    -112(%rbp), %rax
.endif
    movq    %rax, -96(%rbp)        # output length
    movq    %rax, %rdi
    call    um_alloc
    testq   %rax, %rax
    jz      .Llink_fail
    movq    %rax, %rbx             # output bytes

    # ELF64 executable header.
    movl    $0x464c457f, 0(%rbx)
    movb    $ELFCLASS64, 4(%rbx)
    movb    $ELFDATA2LSB, 5(%rbx)
    movb    $EV_CURRENT, 6(%rbx)
    movb    $ELF_OSABI, 7(%rbx)
    movw    $ET_EXEC, 16(%rbx)
    movw    $EM_X86_64, 18(%rbx)
    movl    $EV_CURRENT, 20(%rbx)
    movq    $(EXECUTABLE_BASE+0x1000), 24(%rbx)
    movq    $ELF64_EHDR_SIZE, 32(%rbx)
    movw    $ELF64_EHDR_SIZE, 52(%rbx)
    movw    $ELF64_PHDR_SIZE, 54(%rbx)
.ifdef UM_OPENBSD_TARGET
    movw    $4, 56(%rbx)
.else
    movw    $2, 56(%rbx)
.endif

    # Header and text share an RX load segment.
    leaq    64(%rbx), %rax
    movl    $PT_LOAD, 0(%rax)
    movl    $(PF_R|PF_X), 4(%rax)
    movq    $0, 8(%rax)
    movq    $EXECUTABLE_BASE, 16(%rax)
    movq    $EXECUTABLE_BASE, 24(%rax)
    movq    -56(%rbp), %rdx
    addq    $0x1000, %rdx
    movq    %rdx, 32(%rax)
    movq    %rdx, 40(%rax)
    movq    $VM_PAGE_SIZE, 48(%rax)

.ifdef UM_OPENBSD_TARGET
    # The kernel reads this file-only table before pinning syscall sites.
    leaq    176(%rbx), %rax
    movl    $PT_OPENBSD_SYSCALLS, 0(%rax)
    movl    $0, 4(%rax)
    movq    -128(%rbp), %rdx
    movq    %rdx, 8(%rax)
    movq    $0, 16(%rax)
    movq    $0, 24(%rax)
    movq    -112(%rbp), %rdx
    movq    %rdx, 32(%rax)
    movq    %rdx, 40(%rax)
    movq    $4, 48(%rax)

    # OpenBSD requires an identifying PT_NOTE even when EI_OSABI is set.
    leaq    232(%rbx), %rax
    movl    $4, 0(%rax)            # PT_NOTE
    movl    $PF_R, 4(%rax)
    movq    $0x120, 8(%rax)
    movq    $(EXECUTABLE_BASE+0x120), 16(%rax)
    movq    $(EXECUTABLE_BASE+0x120), 24(%rax)
    movq    $20, 32(%rax)
    movq    $20, 40(%rax)
    movq    $4, 48(%rax)

    movl    $8, 0x120(%rbx)
    movl    $0, 0x124(%rbx)
    movl    $0, 0x128(%rbx)
    movabsq $0x004453426e65704f, %rdx
    movq    %rdx, 0x12c(%rbx)
.endif

    # Zero-initialized variables live in a separate RW load segment.
    leaq    120(%rbx), %rax
    movl    $PT_LOAD, 0(%rax)
    movl    $(PF_R|PF_W), 4(%rax)
    movq    -88(%rbp), %rdx
    movq    %rdx, 8(%rax)
    leaq    EXECUTABLE_BASE(%rdx), %rcx
    movq    %rcx, 16(%rax)
    movq    %rcx, 24(%rax)
    movq    -72(%rbp), %rcx
    movq    %rcx, 32(%rax)
    movq    %rcx, 40(%rax)
    movq    $VM_PAGE_SIZE, 48(%rax)

    movq    -48(%rbp), %rsi
    addq    %r14, %rsi
    leaq    0x1000(%rbx), %rdi
    movq    -56(%rbp), %rdx
    call    um_memcpy
    movq    -64(%rbp), %rsi
    addq    %r14, %rsi
    movq    -88(%rbp), %rdi
    addq    %rbx, %rdi
    movq    -72(%rbp), %rdx
    call    um_memcpy

.ifdef UM_OPENBSD_TARGET
    # Resolve _start + addend for every R_X86_64_32 syscall record.
    movq    -128(%rbp), %rdi
    addq    %rbx, %rdi
    movq    -104(%rbp), %rsi
    addq    %r14, %rsi
    movq    -120(%rbp), %rcx
    addq    %r14, %rcx
    xorq    %r8, %r8
.Llink_pin_loop:
    movq    -112(%rbp), %rax
    shrq    $3, %rax
    cmpq    %rax, %r8
    jae     .Llink_pin_done
    movq    %r8, %r9
    shlq    $3, %r9
    movq    %r8, %r10
    imulq   $ELF64_RELA_SIZE, %r10, %r10
    cmpq    %r9, 0(%rcx,%r10)
    jne     .Llink_fail
    movabsq $0x000000010000000a, %r11
    cmpq    %r11, 8(%rcx,%r10)
    jne     .Llink_fail
    movq    16(%rcx,%r10), %rax
    cmpq    -56(%rbp), %rax
    jae     .Llink_fail
    movq    -48(%rbp), %rdx
    addq    %r14, %rdx
    cmpw    $0x050f, 0(%rdx,%rax)
    jne     .Llink_fail
    addq    $(EXECUTABLE_BASE+0x1000), %rax
    movl    %eax, 0(%rdi,%r9)
    movl    4(%rsi,%r9), %eax
    testl   %eax, %eax
    jz      .Llink_fail
    movl    %eax, 4(%rdi,%r9)
    incq    %r8
    jmp     .Llink_pin_loop
.Llink_pin_done:
.endif

    # Apply R_X86_64_PC32: S + A - P at text bytes 3..6.
    movq    -88(%rbp), %rax
    addq    $EXECUTABLE_BASE, %rax
    movq    $(EXECUTABLE_BASE+0x1007), %rdx
    subq    %rdx, %rax
    movl    %eax, 0x1003(%rbx)

    movq    %r13, %rdi
    movq    %rbx, %rsi
    movq    -96(%rbp), %rdx
    movq    $493, %rcx             # 0755
    call    um_write_file
    jmp     .Llink_return
.Llink_fail:
    leaq    link_error_text(%rip), %rdi
    call    um_print_error
    movl    $1, %eax
.Llink_return:
    addq    $88, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

# RCX=object offset, RDX=size. R9D reports validity; RAX is preserved.
link_check_range:
    movq    %rcx, %r8
    addq    %rdx, %r8
    jc      .Lrange_bad
    cmpq    %r15, %r8
    ja      .Lrange_bad
    movl    $1, %r9d
    ret
.Lrange_bad:
    xorl    %r9d, %r9d
    ret

.section .rodata
link_error_text:
    .asciz "오류: x86-64 ELF 오브젝트가 올바르지 않거나 실행 파일 출력에 실패했습니다.\n"

.ifndef UM_COFF_TARGET
.section .note.GNU-stack,"",@progbits
.endif
