.include "target.inc"

.text
.p2align 4
.ifndef UM_CUSTOM_ENTRY
.globl _start
.else
.globl um_driver_main
.endif
.extern um_compile_file
.extern um_link_file
.extern um_streq
.extern um_strlen
.extern um_exit
.extern um_print_error
.extern um_print_output

# Integrated source-to-object-to-executable driver.
_start:
.ifndef UM_CUSTOM_ENTRY
.ifdef UM_FREEBSD_TARGET
    movq    (%rdi), %r12
    leaq    8(%rdi), %r13
.else
    movq    (%rsp), %r12
    leaq    8(%rsp), %r13
.endif
.else
um_driver_main:
    movq    %rdi, %r12
    movq    %rsi, %r13
.endif
    cmpq    $2, %r12
    jb      .Ldriver_usage
    xorq    %r14, %r14             # input
    xorq    %r15, %r15             # executable output
    movq    $1, %rbx
.Ldriver_option_loop:
    cmpq    %r12, %rbx
    jae     .Ldriver_options_done
    movq    (%r13,%rbx,8), %rbp
    cmpb    $'-', 0(%rbp)
    jne     .Ldriver_set_input
    movq    %rbp, %rdi
    leaq    driver_option_help_short(%rip), %rsi
    call    um_streq
    testl   %eax, %eax
    jnz     .Ldriver_help
    movq    %rbp, %rdi
    leaq    driver_option_help_long(%rip), %rsi
    call    um_streq
    testl   %eax, %eax
    jnz     .Ldriver_help
    movq    %rbp, %rdi
    leaq    driver_option_version_short(%rip), %rsi
    call    um_streq
    testl   %eax, %eax
    jnz     .Ldriver_version
    movq    %rbp, %rdi
    leaq    driver_option_version_long(%rip), %rsi
    call    um_streq
    testl   %eax, %eax
    jnz     .Ldriver_version
    movq    %rbp, %rdi
    leaq    driver_option_o(%rip), %rsi
    call    um_streq
    testl   %eax, %eax
    jz      .Ldriver_usage
.Ldriver_set_output:
    testq   %r15, %r15
    jnz     .Ldriver_usage
    incq    %rbx
    cmpq    %r12, %rbx
    jae     .Ldriver_usage
    movq    (%r13,%rbx,8), %r15
    incq    %rbx
    jmp     .Ldriver_option_loop
.Ldriver_set_input:
    testq   %r14, %r14
    jnz     .Ldriver_usage
    movq    %rbp, %r14
    incq    %rbx
    jmp     .Ldriver_option_loop
.Ldriver_options_done:
    testq   %r14, %r14
    jz      .Ldriver_usage
    testq   %r15, %r15
    jnz     1f
    leaq    driver_default_output(%rip), %r15
1:
    subq    $4096, %rsp
    movq    %r15, %rdi
    call    um_strlen
    cmpq    $4092, %rax
    jae     .Ldriver_path_error
    movq    %rax, %rcx
    movq    %r15, %rsi
    movq    %rsp, %rdi
    rep movsb
    movb    $'.', (%rdi)
    movb    $'o', 1(%rdi)
    movb    $0, 2(%rdi)
    movq    %r14, %rdi
    movq    %rsp, %rsi
    xorl    %edx, %edx
    xorl    %ecx, %ecx
    call    um_compile_file
    testl   %eax, %eax
    jnz     .Ldriver_exit
    movq    %rsp, %rdi
    movq    %r15, %rsi
    call    um_link_file
.Ldriver_exit:
    movq    %rax, %rdi
    call    um_exit
.Ldriver_path_error:
    leaq    driver_path_error(%rip), %rdi
    call    um_print_error
    movq    $1, %rdi
    call    um_exit
.Ldriver_help:
    leaq    driver_help(%rip), %rdi
    call    um_print_output
    xorq    %rdi, %rdi
    call    um_exit
.Ldriver_version:
    leaq    driver_version(%rip), %rdi
    call    um_print_output
    xorq    %rdi, %rdi
    call    um_exit
.Ldriver_usage:
    leaq    driver_usage(%rip), %rdi
    call    um_print_error
    movq    $2, %rdi
    call    um_exit

.section .rodata
driver_option_o:             .asciz "-o"
driver_option_help_short:    .asciz "-h"
driver_option_help_long:     .asciz "--help"
driver_option_version_short: .asciz "-v"
driver_option_version_long:  .asciz "--version"
.ifdef UM_WINDOWS_TARGET
driver_default_output:       .asciz "a.exe"
.else
driver_default_output:       .asciz "a.out"
.endif
driver_usage: .asciz "사용법: umjunsik [옵션] 파일.umm\n"
driver_help:
.ifdef UM_WINDOWS_TARGET
    .asciz "사용법: umjunsik [옵션] 파일.umm\n옵션:\n  -h, --help       도움말 출력\n  -v, --version    버전 출력\n  -o 파일          출력 실행 파일 지정(기본값: a.exe)\nPGO는 출력 파일과 같은 이름의 .umpgo 사이드카로 자동 적용됩니다.\n"
.else
    .asciz "사용법: umjunsik [옵션] 파일.umm\n옵션:\n  -h, --help       도움말 출력\n  -v, --version    버전 출력\n  -o 파일          출력 실행 파일 지정(기본값: a.out)\nPGO는 출력 파일과 같은 이름의 .umpgo 사이드카로 자동 적용됩니다.\n"
.endif
driver_version: .asciz "umjunsik-asm 2.0\n"
driver_path_error: .asciz "오류: 출력 경로가 너무 깁니다.\n"

.ifndef UM_COFF_TARGET
.section .note.GNU-stack,"",@progbits
.endif
