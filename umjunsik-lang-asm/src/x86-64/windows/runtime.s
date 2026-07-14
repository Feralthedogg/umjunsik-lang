.include "target.inc"

.text
.p2align 4
.globl um_runtime_start
.globl umrt_read_int
.globl umrt_print_int
.globl umrt_print_char
.globl umrt_exit
.globl um_runtime_end

um_runtime_start:

# Win32 API boundary helpers. Each displacement is patched by the PE linker.
.Lwin_get_handle:
    movl    %edi, %ecx
    subq    $40, %rsp
    .byte   0xff, 0x15
.globl umrt_fix_GetStdHandle
umrt_fix_GetStdHandle:
    .long   0
    addq    $40, %rsp
    ret

.Lwin_read:
    subq    $56, %rsp
    movq    %rdi, %rcx
    movq    %rdx, %r10
    movq    %rsi, %rdx
    movl    %r10d, %r8d
    leaq    40(%rsp), %r9
    movl    $0, 40(%rsp)
    movq    $0, 32(%rsp)
    .byte   0xff, 0x15
.globl umrt_fix_ReadFile
umrt_fix_ReadFile:
    .long   0
    testl   %eax, %eax
    jz      1f
    movl    40(%rsp), %eax
    addq    $56, %rsp
    ret
1:
    movq    $-1, %rax
    addq    $56, %rsp
    ret

.Lwin_write:
    subq    $56, %rsp
    movq    %rdi, %rcx
    movq    %rdx, %r10
    movq    %rsi, %rdx
    movl    %r10d, %r8d
    leaq    40(%rsp), %r9
    movl    $0, 40(%rsp)
    movq    $0, 32(%rsp)
    .byte   0xff, 0x15
.globl umrt_fix_WriteFile
umrt_fix_WriteFile:
    .long   0
    testl   %eax, %eax
    jz      1f
    movl    40(%rsp), %eax
    addq    $56, %rsp
    ret
1:
    movq    $-1, %rax
    addq    $56, %rsp
    ret

.Lwin_create_pgo:
    subq    $72, %rsp
    movq    %rdi, %rcx
    movl    $0xc0000000, %edx     # GENERIC_READ | GENERIC_WRITE
    xorl    %r8d, %r8d            # exclusive sharing
    xorl    %r9d, %r9d
    movq    $4, 32(%rsp)          # OPEN_ALWAYS
    movq    $0x80, 40(%rsp)
    movq    $0, 48(%rsp)
    .byte   0xff, 0x15
.globl umrt_fix_CreateFileA
umrt_fix_CreateFileA:
    .long   0
    addq    $72, %rsp
    ret

.Lwin_close:
    movq    %rdi, %rcx
    subq    $40, %rsp
    .byte   0xff, 0x15
.globl umrt_fix_CloseHandle
umrt_fix_CloseHandle:
    .long   0
    addq    $40, %rsp
    ret

.Lwin_seek_zero:
    movq    %rdi, %rcx
    xorl    %edx, %edx
    xorl    %r8d, %r8d
    xorl    %r9d, %r9d
    subq    $40, %rsp
    .byte   0xff, 0x15
.globl umrt_fix_SetFilePointerEx
umrt_fix_SetFilePointerEx:
    .long   0
    addq    $40, %rsp
    ret

.Lwin_truncate:
    movq    %rdi, %rcx
    subq    $40, %rsp
    .byte   0xff, 0x15
.globl umrt_fix_SetEndOfFile
umrt_fix_SetEndOfFile:
    .long   0
    addq    $40, %rsp
    ret

.Lwin_exit:
    movl    %edi, %ecx
    subq    $40, %rsp
    .byte   0xff, 0x15
.globl umrt_fix_ExitProcess
umrt_fix_ExitProcess:
    .long   0
    ud2

# Read one signed decimal integer.
umrt_read_int:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $16, %rsp
    movl    $-10, %edi            # STD_INPUT_HANDLE
    call    .Lwin_get_handle
    movq    %rax, %r12
    movq    $1, %r13
    xorq    %r14, %r14
    xorq    %r15, %r15
.Lread_next:
    movq    %r12, %rdi
    movq    %rsp, %rsi
    movq    $1, %rdx
    call    .Lwin_read
    cmpq    $1, %rax
    jne     .Lread_finish
    movzbl  (%rsp), %ecx
    testq   %r15, %r15
    jnz     .Lread_digit
    cmpb    $32, %cl
    jbe     .Lread_next
    cmpb    $45, %cl
    jne     .Lread_plus
    movq    $-1, %r13
    movq    $1, %r15
    jmp     .Lread_next
.Lread_plus:
    cmpb    $43, %cl
    jne     .Lread_digit
    movq    $1, %r15
    jmp     .Lread_next
.Lread_digit:
    subl    $48, %ecx
    cmpl    $9, %ecx
    ja      .Lread_finish
    movq    $1, %r15
    imulq   $10, %r14, %r14
    addq    %rcx, %r14
    jmp     .Lread_next
.Lread_finish:
    movq    %r14, %rax
    imulq   %r13, %rax
    addq    $16, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    leave
    ret

umrt_print_int:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %r12
    subq    $72, %rsp
    movq    %rdi, 64(%rsp)
    movl    $-11, %edi
    call    .Lwin_get_handle
    movq    %rax, %r12
    leaq    64(%rsp), %rsi
    xorq    %r8, %r8
    movq    64(%rsp), %rax
    xorq    %r9, %r9
    testq   %rax, %rax
    jns     .Lprint_magnitude
    negq    %rax
    movq    $1, %r9
.Lprint_magnitude:
    testq   %rax, %rax
    jnz     .Lprint_digits
    decq    %rsi
    movb    $48, (%rsi)
    movq    $1, %r8
    jmp     .Lprint_sign
.Lprint_digits:
    movq    $10, %r10
.Lprint_digit_loop:
    xorq    %rdx, %rdx
    divq    %r10
    addb    $48, %dl
    decq    %rsi
    movb    %dl, (%rsi)
    incq    %r8
    testq   %rax, %rax
    jnz     .Lprint_digit_loop
.Lprint_sign:
    testq   %r9, %r9
    jz      .Lprint_write
    decq    %rsi
    movb    $45, (%rsi)
    incq    %r8
.Lprint_write:
    movq    %r12, %rdi
    movq    %r8, %rdx
    call    .Lwin_write
    addq    $72, %rsp
    popq    %r12
    leave
    ret

umrt_print_char:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %r12
    subq    $24, %rsp
    movq    %rdi, %rax
    testq   %rax, %rax
    js      .Lchar_replacement
    cmpq    $0x10ffff, %rax
    ja      .Lchar_replacement
    cmpq    $0xd800, %rax
    jb      .Lchar_encode
    cmpq    $0xdfff, %rax
    jbe     .Lchar_replacement
    jmp     .Lchar_encode
.Lchar_replacement:
    movq    $0xfffd, %rax
.Lchar_encode:
    movq    %rsp, %rsi
    cmpq    $0x7f, %rax
    ja      .Lchar_two_test
    movb    %al, 0(%rsi)
    movq    $1, %rdx
    jmp     .Lchar_ready
.Lchar_two_test:
    cmpq    $0x7ff, %rax
    ja      .Lchar_three_test
    movq    %rax, %rcx
    shrq    $6, %rcx
    orb     $0xc0, %cl
    movb    %cl, 0(%rsi)
    movq    %rax, %rcx
    andb    $0x3f, %cl
    orb     $0x80, %cl
    movb    %cl, 1(%rsi)
    movq    $2, %rdx
    jmp     .Lchar_ready
.Lchar_three_test:
    cmpq    $0xffff, %rax
    ja      .Lchar_four
    movq    %rax, %rcx
    shrq    $12, %rcx
    orb     $0xe0, %cl
    movb    %cl, 0(%rsi)
    movq    %rax, %rcx
    shrq    $6, %rcx
    andb    $0x3f, %cl
    orb     $0x80, %cl
    movb    %cl, 1(%rsi)
    movq    %rax, %rcx
    andb    $0x3f, %cl
    orb     $0x80, %cl
    movb    %cl, 2(%rsi)
    movq    $3, %rdx
    jmp     .Lchar_ready
.Lchar_four:
    movq    %rax, %rcx
    shrq    $18, %rcx
    orb     $0xf0, %cl
    movb    %cl, 0(%rsi)
    movq    %rax, %rcx
    shrq    $12, %rcx
    andb    $0x3f, %cl
    orb     $0x80, %cl
    movb    %cl, 1(%rsi)
    movq    %rax, %rcx
    shrq    $6, %rcx
    andb    $0x3f, %cl
    orb     $0x80, %cl
    movb    %cl, 2(%rsi)
    movq    %rax, %rcx
    andb    $0x3f, %cl
    orb     $0x80, %cl
    movb    %cl, 3(%rsi)
    movq    $4, %rdx
.Lchar_ready:
    movq    %rdx, %r12
    movl    $-11, %edi
    call    .Lwin_get_handle
    movq    %rax, %rdi
    movq    %rsp, %rsi
    movq    %r12, %rdx
    call    .Lwin_write
    addq    $24, %rsp
    popq    %r12
    leave
    ret

# Merge this run's counters into the automatic sidecar and exit.
umrt_exit:
    movq    %rdi, %r12
    leaq    (%rsi,%rdx), %r13
    movq    %rcx, %r14
    leaq    (%rsi,%r8), %r15
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $8208, %rsp
    movq    %r15, %rdi
    call    .Lwin_create_pgo
    cmpq    $-1, %rax
    je      .Lpgo_exit_now
    movq    %rax, %rbx
    movq    %rbx, %rdi
    movq    %rsp, %rsi
    movq    %r14, %rdx
    call    .Lwin_read
    cmpq    $-1, %rax
    je      .Lpgo_close
    movq    %rax, %r9
    cmpq    %r14, %r9
    jne     .Lpgo_read_done
    movq    %rbx, %rdi
    leaq    8192(%rsp), %rsi
    movq    $1, %rdx
    call    .Lwin_read
    testq   %rax, %rax
    jnz     .Lpgo_close
.Lpgo_read_done:
    testq   %r9, %r9
    jz      .Lpgo_write
    cmpq    %r14, %r9
    jne     .Lpgo_close
    xorq    %r9, %r9
.Lpgo_header_check:
    cmpq    $32, %r9
    jae     .Lpgo_merge_records
    movq    (%rsp,%r9), %rax
    cmpq    %rax, 0(%r13,%r9)
    jne     .Lpgo_close
    addq    $8, %r9
    jmp     .Lpgo_header_check
.Lpgo_merge_records:
    movl    24(%r13), %ebp
    xorq    %r9, %r9
    movabsq $0x000000ffffffffff, %r8
.Lpgo_merge_loop:
    cmpq    %rbp, %r9
    jae     .Lpgo_write
    movq    %r9, %r10
    shlq    $4, %r10
    leaq    32(%rsp,%r10), %rsi
    leaq    32(%r13,%r10), %rdi
    movq    0(%rsi), %rax
    cmpq    %rax, 0(%rdi)
    jne     .Lpgo_close
    movq    8(%rsi), %rax
    cmpq    %r8, %rax
    ja      .Lpgo_close
    movq    8(%rdi), %rdx
    cmpq    %r8, %rdx
    cmovaq  %r8, %rdx
    addq    %rdx, %rax
    jc      .Lpgo_saturate
    cmpq    %r8, %rax
    cmovaq  %r8, %rax
    jmp     .Lpgo_merge_store
.Lpgo_saturate:
    movq    %r8, %rax
.Lpgo_merge_store:
    movq    %rax, 8(%rdi)
    incq    %r9
    jmp     .Lpgo_merge_loop
.Lpgo_write:
    movq    %rbx, %rdi
    call    .Lwin_seek_zero
    testl   %eax, %eax
    jz      .Lpgo_close
    xorq    %r9, %r9
.Lpgo_write_loop:
    cmpq    %r14, %r9
    jae     .Lpgo_truncate
    movq    %rbx, %rdi
    leaq    0(%r13,%r9), %rsi
    movq    %r14, %rdx
    subq    %r9, %rdx
    call    .Lwin_write
    cmpq    $-1, %rax
    je      .Lpgo_close
    testq   %rax, %rax
    jz      .Lpgo_close
    addq    %rax, %r9
    jmp     .Lpgo_write_loop
.Lpgo_truncate:
    movq    %rbx, %rdi
    call    .Lwin_truncate
.Lpgo_close:
    movq    %rbx, %rdi
    call    .Lwin_close
.Lpgo_exit_now:
    movq    %r12, %rdi
    call    .Lwin_exit
    ud2

um_runtime_end:
