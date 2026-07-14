.include "target.inc"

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
.globl um_windows_get_argv
.extern __imp_CloseHandle
.extern __imp_CreateFileA
.extern __imp_ExitProcess
.extern __imp_GetCommandLineA
.extern __imp_GetCurrentDirectoryA
.extern __imp_GetStdHandle
.extern __imp_ReadFile
.extern __imp_VirtualAlloc
.extern __imp_WriteFile

# Terminate through the stable Win32 process API.
um_exit:
    movl    %edi, %ecx
    subq    $40, %rsp
    call    *__imp_ExitProcess(%rip)
    ud2

# Allocate anonymous, zero-filled read/write memory.
um_alloc:
    movq    %rdi, %rdx
    xorl    %ecx, %ecx
    movl    $0x3000, %r8d         # MEM_COMMIT | MEM_RESERVE
    movl    $0x04, %r9d           # PAGE_READWRITE
    subq    $40, %rsp
    call    *__imp_VirtualAlloc(%rip)
    addq    $40, %rsp
    ret

# Read a complete regular file. RDI=path, RSI=capacity.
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
    jz      .Lread_fail
    movq    %rax, %r14

    subq    $64, %rsp
    movq    %r12, %rcx
    movl    $0x80000000, %edx     # GENERIC_READ
    movl    $7, %r8d              # FILE_SHARE_READ|WRITE|DELETE
    xorl    %r9d, %r9d
    movq    $3, 32(%rsp)          # OPEN_EXISTING
    movq    $0x80, 40(%rsp)       # FILE_ATTRIBUTE_NORMAL
    movq    $0, 48(%rsp)
    call    *__imp_CreateFileA(%rip)
    addq    $64, %rsp
    cmpq    $-1, %rax
    je      .Lread_fail
    movq    %rax, %r15
    xorq    %r12, %r12
.Lread_loop:
    cmpq    %r13, %r12
    jae     .Lread_close_fail
    subq    $48, %rsp
    movq    %r15, %rcx
    leaq    (%r14,%r12), %rdx
    movl    %r13d, %r8d
    subl    %r12d, %r8d
    leaq    48(%rsp), %r9
    movl    $0, 48(%rsp)
    movq    $0, 32(%rsp)
    call    *__imp_ReadFile(%rip)
    movl    48(%rsp), %r11d
    addq    $48, %rsp
    testl   %eax, %eax
    jz      .Lread_close_fail
    testl   %r11d, %r11d
    jz      .Lread_done
    addq    %r11, %r12
    jmp     .Lread_loop
.Lread_done:
    subq    $32, %rsp
    movq    %r15, %rcx
    call    *__imp_CloseHandle(%rip)
    addq    $32, %rsp
    movq    %r14, %rax
    movq    %r12, %rdx
    jmp     .Lread_return
.Lread_close_fail:
    subq    $32, %rsp
    movq    %r15, %rcx
    call    *__imp_CloseHandle(%rip)
    addq    $32, %rsp
.Lread_fail:
    xorl    %eax, %eax
    xorl    %edx, %edx
.Lread_return:
    addq    $8, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    ret

# Create or replace a file. The Unix mode argument is intentionally ignored.
um_write_file:
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $8, %rsp
    movq    %rdi, %r12
    movq    %rsi, %r13
    movq    %rdx, %r14
    subq    $64, %rsp
    movq    %r12, %rcx
    movl    $0x40000000, %edx     # GENERIC_WRITE
    movl    $7, %r8d
    xorl    %r9d, %r9d
    movq    $2, 32(%rsp)          # CREATE_ALWAYS
    movq    $0x80, 40(%rsp)
    movq    $0, 48(%rsp)
    call    *__imp_CreateFileA(%rip)
    addq    $64, %rsp
    cmpq    $-1, %rax
    je      .Lwrite_fail
    movq    %rax, %r15
.Lwrite_loop:
    testq   %r14, %r14
    jz      .Lwrite_close
    subq    $48, %rsp
    movq    %r15, %rcx
    movq    %r13, %rdx
    movl    %r14d, %r8d
    leaq    48(%rsp), %r9
    movl    $0, 48(%rsp)
    movq    $0, 32(%rsp)
    call    *__imp_WriteFile(%rip)
    movl    48(%rsp), %r11d
    addq    $48, %rsp
    testl   %eax, %eax
    jz      .Lwrite_close_fail
    testl   %r11d, %r11d
    jz      .Lwrite_close_fail
    addq    %r11, %r13
    subq    %r11, %r14
    jmp     .Lwrite_loop
.Lwrite_close:
    subq    $32, %rsp
    movq    %r15, %rcx
    call    *__imp_CloseHandle(%rip)
    addq    $32, %rsp
    xorl    %eax, %eax
    jmp     .Lwrite_return
.Lwrite_close_fail:
    subq    $32, %rsp
    movq    %r15, %rcx
    call    *__imp_CloseHandle(%rip)
    addq    $32, %rsp
.Lwrite_fail:
    movl    $1, %eax
.Lwrite_return:
    addq    $8, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    ret

# Return one when a path can be opened for reading.
um_file_exists:
    movq    %rdi, %r10
    subq    $72, %rsp
    movq    %r10, %rcx
    movl    $0x80000000, %edx
    movl    $7, %r8d
    xorl    %r9d, %r9d
    movq    $3, 32(%rsp)
    movq    $0x80, 40(%rsp)
    movq    $0, 48(%rsp)
    call    *__imp_CreateFileA(%rip)
    addq    $72, %rsp
    cmpq    $-1, %rax
    je      1f
    movq    %rax, %rcx
    subq    $40, %rsp
    call    *__imp_CloseHandle(%rip)
    addq    $40, %rsp
    movl    $1, %eax
    ret
1:
    xorl    %eax, %eax
    ret

# RDI=buffer, RSI=capacity. Return zero on success.
um_getcwd:
    movq    %rdi, %rdx
    movq    %rsi, %rdi
    movl    %esi, %ecx
    subq    $40, %rsp
    call    *__imp_GetCurrentDirectoryA(%rip)
    addq    $40, %rsp
    testl   %eax, %eax
    jz      1f
    cmpq    %rdi, %rax
    jae     1f
    xorl    %eax, %eax
    ret
1:
    movl    $1, %eax
    ret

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

um_memcpy:
    movq    %rdi, %rax
    movq    %rdx, %rcx
    rep movsb
    ret

um_memset:
    movq    %rdi, %r8
    movq    %rsi, %rax
    movq    %rdx, %rcx
    rep stosb
    movq    %r8, %rax
    ret

# RDI=string, ESI=STD_*_HANDLE selector.
.Lprint_handle:
    pushq   %r12
    pushq   %r13
    subq    $8, %rsp
    movq    %rdi, %r12
    call    um_strlen
    movq    %rax, %r13
    subq    $32, %rsp
    movl    %esi, %ecx
    call    *__imp_GetStdHandle(%rip)
    addq    $32, %rsp
    subq    $48, %rsp
    movq    %rax, %rcx
    movq    %r12, %rdx
    movl    %r13d, %r8d
    leaq    48(%rsp), %r9
    movl    $0, 48(%rsp)
    movq    $0, 32(%rsp)
    call    *__imp_WriteFile(%rip)
    addq    $48, %rsp
    addq    $8, %rsp
    popq    %r13
    popq    %r12
    ret

um_print_error:
    movl    $-12, %esi            # STD_ERROR_HANDLE
    jmp     .Lprint_handle

um_print_output:
    movl    $-11, %esi            # STD_OUTPUT_HANDLE
    jmp     .Lprint_handle

# Parse the process ANSI command line into a stable argc/argv pair.
um_windows_get_argv:
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $32, %rsp
    call    *__imp_GetCommandLineA(%rip)
    addq    $32, %rsp
    movq    %rax, %rsi
    leaq    windows_command_buffer(%rip), %rdi
    leaq    windows_command_buffer+32767(%rip), %rbx
    leaq    windows_argv(%rip), %r12
    xorq    %r13, %r13
.Largv_skip:
    movzbl  (%rsi), %eax
    testb   %al, %al
    jz      .Largv_done
    cmpb    $32, %al
    ja      .Largv_start
    incq    %rsi
    jmp     .Largv_skip
.Largv_start:
    cmpq    $255, %r13
    jae     .Largv_fail
    cmpq    %rbx, %rdi
    jae     .Largv_fail
    movq    %rdi, (%r12,%r13,8)
    incq    %r13
    xorq    %r14, %r14
.Largv_copy:
    movzbl  (%rsi), %eax
    testb   %al, %al
    jz      .Largv_last
    cmpb    $'"', %al
    jne     .Largv_backslash
    xorq    $1, %r14
    incq    %rsi
    jmp     .Largv_copy
.Largv_backslash:
    cmpb    $'\\', %al
    jne     .Largv_space
    cmpb    $'"', 1(%rsi)
    jne     .Largv_store
    movb    $'"', %al
    addq    $2, %rsi
    jmp     .Largv_store_value
.Largv_space:
    cmpb    $32, %al
    ja      .Largv_store
    testq   %r14, %r14
    jnz     .Largv_store
    movb    $0, (%rdi)
    incq    %rdi
    incq    %rsi
    jmp     .Largv_skip
.Largv_store:
    incq    %rsi
.Largv_store_value:
    cmpq    %rbx, %rdi
    jae     .Largv_fail
    movb    %al, (%rdi)
    incq    %rdi
    jmp     .Largv_copy
.Largv_last:
    movb    $0, (%rdi)
.Largv_done:
    movq    $0, (%r12,%r13,8)
    movq    %r13, %rax
    movq    %r12, %rdx
    jmp     .Largv_return
.Largv_fail:
    xorq    %rax, %rax
    movq    %r12, %rdx
.Largv_return:
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    ret

.bss
.p2align 4
windows_argv:
    .space 2048
windows_command_buffer:
    .space 32768
