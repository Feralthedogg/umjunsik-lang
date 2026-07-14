.text
.p2align 4
.globl _start
.extern um_windows_get_argv
.extern um_compiler_main
_start:
    andq    $-16, %rsp
    call    um_windows_get_argv
    movq    %rax, %rdi
    movq    %rdx, %rsi
    jmp     um_compiler_main
