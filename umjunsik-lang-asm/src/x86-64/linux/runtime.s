.include "target.inc"

.text
.p2align 4
.globl um_runtime_start
.globl umrt_read_int
.globl umrt_print_int
.globl umrt_print_char
.globl umrt_exit
.globl um_runtime_end

# This position-independent block is copied byte-for-byte into every emitted
# ELF object. Generated code uses the System V register convention at calls,
# while all operating-system interaction uses raw Linux x86-64 syscalls.
um_runtime_start:

# Read one signed decimal integer and return it in RAX.
umrt_read_int:
    pushq   %rbp
    movq    %rsp, %rbp
    subq    $16, %rsp
    movq    $1, %r8                 # sign
    xorq    %r9, %r9                # accumulator
    xorl    %r10d, %r10d            # token started
Lrt_read_next:
    xorl    %edi, %edi
    movq    %rsp, %rsi
    movq    $1, %rdx
    movq    $SYS_READ, %rax
    syscall
    testq   %rax, %rax
    jle     Lrt_read_finish
    movzbl  (%rsp), %ecx
    testq   %r10, %r10
    jnz     Lrt_read_digit
    cmpb    $32, %cl
    jbe     Lrt_read_next
    cmpb    $45, %cl
    jne     Lrt_read_plus
    movq    $-1, %r8
    movq    $1, %r10
    jmp     Lrt_read_next
Lrt_read_plus:
    cmpb    $43, %cl
    jne     Lrt_read_digit
    movq    $1, %r10
    jmp     Lrt_read_next
Lrt_read_digit:
    subl    $48, %ecx
    cmpl    $9, %ecx
    ja      Lrt_read_finish
    movq    $1, %r10
    imulq   $10, %r9, %r9
    addq    %rcx, %r9
    jmp     Lrt_read_next
Lrt_read_finish:
    movq    %r9, %rax
    imulq   %r8, %rax
    leave
    ret

# Print the signed integer in RDI without a trailing newline.
umrt_print_int:
    pushq   %rbp
    movq    %rsp, %rbp
    subq    $64, %rsp
    leaq    64(%rsp), %rsi
    xorl    %r8d, %r8d              # length
    movq    %rdi, %rax
    xorl    %r9d, %r9d              # sign flag
    testq   %rax, %rax
    jns     Lrt_print_magnitude
    negq    %rax
    movq    $1, %r9
Lrt_print_magnitude:
    testq   %rax, %rax
    jnz     Lrt_print_digits
    decq    %rsi
    movb    $48, (%rsi)
    movq    $1, %r8
    jmp     Lrt_print_sign
Lrt_print_digits:
    movq    $10, %r10
Lrt_print_digit_loop:
    xorq    %rdx, %rdx
    divq    %r10
    addb    $48, %dl
    decq    %rsi
    movb    %dl, (%rsi)
    incq    %r8
    testq   %rax, %rax
    jnz     Lrt_print_digit_loop
Lrt_print_sign:
    testq   %r9, %r9
    jz      Lrt_print_write
    decq    %rsi
    movb    $45, (%rsi)
    incq    %r8
Lrt_print_write:
    movq    $1, %rdi
    movq    %r8, %rdx
    movq    $SYS_WRITE, %rax
    syscall
    leave
    ret

# Encode the Unicode scalar in RDI as UTF-8 and write it to stdout.
umrt_print_char:
    pushq   %rbp
    movq    %rsp, %rbp
    subq    $16, %rsp
    movq    %rdi, %rax
    testq   %rax, %rax
    js      Lrt_char_replacement
    cmpq    $0x10ffff, %rax
    ja      Lrt_char_replacement
    cmpq    $0xd800, %rax
    jb      Lrt_char_encode
    cmpq    $0xdfff, %rax
    jbe     Lrt_char_replacement
    jmp     Lrt_char_encode
Lrt_char_replacement:
    movq    $0xfffd, %rax
Lrt_char_encode:
    movq    %rsp, %rsi
    cmpq    $0x7f, %rax
    ja      Lrt_char_two_test
    movb    %al, 0(%rsi)
    movq    $1, %rdx
    jmp     Lrt_char_write
Lrt_char_two_test:
    cmpq    $0x7ff, %rax
    ja      Lrt_char_three_test
    movq    %rax, %rcx
    shrq    $6, %rcx
    orb     $0xc0, %cl
    movb    %cl, 0(%rsi)
    movq    %rax, %rcx
    andb    $0x3f, %cl
    orb     $0x80, %cl
    movb    %cl, 1(%rsi)
    movq    $2, %rdx
    jmp     Lrt_char_write
Lrt_char_three_test:
    cmpq    $0xffff, %rax
    ja      Lrt_char_four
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
    jmp     Lrt_char_write
Lrt_char_four:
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
Lrt_char_write:
    movq    $1, %rdi
    movq    $SYS_WRITE, %rax
    syscall
    leave
    ret

# Merge this run's edge counters into the UMPGO sidecar, then exit.
# RDI=status, RSI=data base, RDX=profile offset, RCX=size, R8=path offset.
umrt_exit:
    movq    %rdi, %r12
    leaq    (%rsi,%rdx), %r13
    movq    %rcx, %r14
    leaq    (%rsi,%r8), %r15
    subq    $8208, %rsp
    movq    %r15, %rdi
    movq    $PGO_OPEN_FLAGS, %rsi
    movq    $420, %rdx
    movq    $SYS_OPEN, %rax
    syscall
    testq   %rax, %rax
    js      .Lpgo_exit_now
    movq    %rax, %rbx
    movq    %rbx, %rdi
    movq    $PGO_LOCK_EX, %rsi
    movq    $SYS_FLOCK, %rax
    syscall
    testq   %rax, %rax
    js      .Lpgo_close

    xorq    %r9, %r9
.Lpgo_read:
    cmpq    %r14, %r9
    jae     .Lpgo_read_extra
    movq    %rbx, %rdi
    leaq    (%rsp,%r9), %rsi
    movq    %r14, %rdx
    subq    %r9, %rdx
    movq    $SYS_READ, %rax
    syscall
    testq   %rax, %rax
    js      .Lpgo_unlock
    jz      .Lpgo_read_done
    addq    %rax, %r9
    jmp     .Lpgo_read
.Lpgo_read_extra:
    movq    %rbx, %rdi
    leaq    8192(%rsp), %rsi
    movq    $1, %rdx
    movq    $SYS_READ, %rax
    syscall
    testq   %rax, %rax
    js      .Lpgo_unlock
    jnz     .Lpgo_unlock
.Lpgo_read_done:
    testq   %r9, %r9
    jz      .Lpgo_write
    cmpq    %r14, %r9
    jne     .Lpgo_unlock
    xorq    %r9, %r9
.Lpgo_header_check:
    cmpq    $32, %r9
    jae     .Lpgo_merge_records
    movq    (%rsp,%r9), %rax
    cmpq    %rax, 0(%r13,%r9)
    jne     .Lpgo_unlock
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
    jne     .Lpgo_unlock
    movq    8(%rsi), %rax
    cmpq    %r8, %rax
    ja      .Lpgo_unlock
    movq    8(%rdi), %rdx
    cmpq    %r8, %rdx
    cmovaq  %r8, %rdx
    addq    %rdx, %rax
    jc      .Lpgo_merge_saturate
    cmpq    %r8, %rax
    cmovaq  %r8, %rax
    jmp     .Lpgo_merge_store
.Lpgo_merge_saturate:
    movq    %r8, %rax
.Lpgo_merge_store:
    movq    %rax, 8(%rdi)
    incq    %r9
    jmp     .Lpgo_merge_loop

.Lpgo_write:
    movq    %rbx, %rdi
    xorq    %rsi, %rsi
    movq    $SEEK_SET, %rdx
    movq    $SYS_LSEEK, %rax
    syscall
    testq   %rax, %rax
    js      .Lpgo_unlock
    xorq    %r9, %r9
.Lpgo_write_loop:
    cmpq    %r14, %r9
    jae     .Lpgo_truncate
    movq    %rbx, %rdi
    leaq    0(%r13,%r9), %rsi
    movq    %r14, %rdx
    subq    %r9, %rdx
    movq    $SYS_WRITE, %rax
    syscall
    testq   %rax, %rax
    jle     .Lpgo_unlock
    addq    %rax, %r9
    jmp     .Lpgo_write_loop
.Lpgo_truncate:
    movq    %rbx, %rdi
    movq    %r14, %rsi
    movq    $SYS_FTRUNCATE, %rax
    syscall
.Lpgo_unlock:
    movq    %rbx, %rdi
    movq    $PGO_LOCK_UN, %rsi
    movq    $SYS_FLOCK, %rax
    syscall
.Lpgo_close:
    movq    %rbx, %rdi
    movq    $SYS_CLOSE, %rax
    syscall
.Lpgo_exit_now:
    movq    %r12, %rdi
    movq    $SYS_EXIT, %rax
    syscall
    ud2

um_runtime_end:

.ifndef UM_COFF_TARGET
.section .note.GNU-stack,"",@progbits
.endif
