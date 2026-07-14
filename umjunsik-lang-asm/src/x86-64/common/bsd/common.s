.include "target.inc"

.macro BSD_SYSCALL number
.Lbsd_syscall\@:
    syscall
.ifdef UM_OPENBSD_TARGET
    .pushsection .openbsd.syscalls,"",@progbits
    .p2align 2
    .long   .Lbsd_syscall\@
    .long   \number
    .popsection
.endif
.endm

.text
.p2align 4
.globl um_exit
.globl um_alloc
.globl um_read_file
.globl um_write_file
.globl um_file_exists
.globl um_getcwd
.globl um_strlen
.globl um_streq
.globl um_memcpy
.globl um_memset
.globl um_print_error
.globl um_print_output

# Terminate with the status in RDI.
um_exit:
    movq    $SYS_EXIT, %rax
    BSD_SYSCALL SYS_EXIT
    ud2

# Allocate anonymous zero-filled memory. RDI=size; RAX=address or zero.
um_alloc:
    movq    %rdi, %rsi
    xorl    %edi, %edi
    movq    $PROT_READ_WRITE, %rdx
    movq    $MAP_PRIVATE_ANON, %r10
    movq    $-1, %r8
    xorl    %r9d, %r9d
    movq    $SYS_MMAP, %rax
    BSD_SYSCALL SYS_MMAP
    jc      1f
    ret
1:
    xorl    %eax, %eax
    ret

# Read a complete file into a new mapping.
# RDI=path, RSI=capacity; RAX=buffer and RDX=length, or both zero.
um_read_file:
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $8, %rsp
    movq    %rdi, %r12
    movq    %rsi, %r13
    movq    %r13, %rdi
    call    um_alloc
    testq   %rax, %rax
    jz      Lread_fail
    movq    %rax, %r14
    movq    %r12, %rdi
    movq    $O_RDONLY, %rsi
    xorl    %edx, %edx
    movq    $SYS_OPEN, %rax
    BSD_SYSCALL SYS_OPEN
    jc      Lread_fail
    movq    %rax, %r15
    xorl    %r12d, %r12d
Lread_loop:
    cmpq    %r13, %r12
    jae     Lread_close_fail
    movq    %r15, %rdi
    leaq    (%r14,%r12), %rsi
    movq    %r13, %rdx
    subq    %r12, %rdx
    movq    $SYS_READ, %rax
    BSD_SYSCALL SYS_READ
    jc      Lread_close_fail
    testq   %rax, %rax
    jz      Lread_done
    addq    %rax, %r12
    jmp     Lread_loop
Lread_done:
    movq    %r15, %rdi
    movq    $SYS_CLOSE, %rax
    BSD_SYSCALL SYS_CLOSE
    movq    %r14, %rax
    movq    %r12, %rdx
    jmp     Lread_return
Lread_close_fail:
    movq    %r15, %rdi
    movq    $SYS_CLOSE, %rax
    BSD_SYSCALL SYS_CLOSE
Lread_fail:
    xorl    %eax, %eax
    xorl    %edx, %edx
Lread_return:
    addq    $8, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    ret

# Create or replace a file and write every byte.
# RDI=path, RSI=data, RDX=length, RCX=mode; EAX=0 on success.
um_write_file:
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    movq    %rdi, %r12
    movq    %rsi, %r13
    movq    %rdx, %r14
    movq    %rcx, %r15
    movq    %r12, %rdi
    movq    $OUTPUT_OPEN_FLAGS, %rsi
    movq    %r15, %rdx
    movq    $SYS_OPEN, %rax
    BSD_SYSCALL SYS_OPEN
    jc      Lwrite_fail
    pushq   %rax
Lwrite_loop:
    testq   %r14, %r14
    jz      Lwrite_close
    movq    (%rsp), %rdi
    movq    %r13, %rsi
    movq    %r14, %rdx
    movq    $SYS_WRITE, %rax
    BSD_SYSCALL SYS_WRITE
    jc      Lwrite_close_fail
    testq   %rax, %rax
    jz      Lwrite_close_fail
    addq    %rax, %r13
    subq    %rax, %r14
    jmp     Lwrite_loop
Lwrite_close:
    popq    %rdi
    movq    $SYS_CLOSE, %rax
    BSD_SYSCALL SYS_CLOSE
    movq    %r12, %rdi
    movq    %r15, %rsi
    movq    $SYS_CHMOD, %rax
    BSD_SYSCALL SYS_CHMOD
    jc      Lwrite_fail
    xorl    %eax, %eax
    jmp     Lwrite_return
Lwrite_close_fail:
    popq    %rdi
    movq    $SYS_CLOSE, %rax
    BSD_SYSCALL SYS_CLOSE
Lwrite_fail:
    movl    $1, %eax
Lwrite_return:
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    ret

# Return one when the path can be opened for reading, otherwise zero.
um_file_exists:
    movq    $O_RDONLY, %rsi
    xorl    %edx, %edx
    movq    $SYS_OPEN, %rax
    BSD_SYSCALL SYS_OPEN
    jc      1f
    movq    %rax, %rdi
    movq    $SYS_CLOSE, %rax
    BSD_SYSCALL SYS_CLOSE
    movl    $1, %eax
    ret
1:
    xorl    %eax, %eax
    ret

# RDI=buffer, RSI=capacity. Return zero on success.
um_getcwd:
    movq    $SYS_GETCWD, %rax
    BSD_SYSCALL SYS_GETCWD
    jc      1f
    xorl    %eax, %eax
    ret
1:
    movl    $1, %eax
    ret

# Return the byte length of the string in RDI.
um_strlen:
    movq    %rdi, %rax
1:
    cmpb    $0, (%rax)
    je      2f
    incq    %rax
    jmp     1b
2:
    subq    %rdi, %rax
    ret

# Return one when the strings in RDI and RSI are equal.
um_streq:
1:
    movzbl  (%rdi), %eax
    movzbl  (%rsi), %edx
    cmpb    %dl, %al
    jne     2f
    testb   %al, %al
    je      3f
    incq    %rdi
    incq    %rsi
    jmp     1b
2:
    xorl    %eax, %eax
    ret
3:
    movl    $1, %eax
    ret

# Copy RDX bytes from RSI to RDI and return the original destination.
um_memcpy:
    movq    %rdi, %rax
    movq    %rdx, %rcx
    rep movsb
    ret

# Fill RDX bytes at RDI with the low byte of RSI.
um_memset:
    movq    %rdi, %r8
    movq    %rsi, %rax
    movq    %rdx, %rcx
    rep stosb
    movq    %r8, %rax
    ret

# Write the zero-terminated diagnostic in RDI to standard error.
um_print_error:
    pushq   %rdi
    call    um_strlen
    movq    %rax, %rdx
    popq    %rsi
    movq    $2, %rdi
    movq    $SYS_WRITE, %rax
    BSD_SYSCALL SYS_WRITE
    ret

# Write the zero-terminated text in RDI to standard output.
um_print_output:
    pushq   %rdi
    call    um_strlen
    movq    %rax, %rdx
    popq    %rsi
    movq    $1, %rdi
    movq    $SYS_WRITE, %rax
    BSD_SYSCALL SYS_WRITE
    ret

.ifndef UM_COFF_TARGET
.section .note.GNU-stack,"",@progbits
.endif
