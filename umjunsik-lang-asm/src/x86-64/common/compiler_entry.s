.include "target.inc"

.text
.p2align 4
.ifndef UM_CUSTOM_ENTRY
.globl _start
.else
.globl um_compiler_main
.endif
.extern um_compile_file
.extern um_streq
.extern um_exit
.extern um_print_error
.extern um_print_output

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
um_compiler_main:
    movq    %rdi, %r12
    movq    %rsi, %r13
.endif
    cmpq    $2, %r12
    jb      .Lcc_usage
    xorq    %r14, %r14             # input
    xorq    %r15, %r15             # object output
    movq    $1, %rbx
.Lcc_option_loop:
    cmpq    %r12, %rbx
    jae     .Lcc_options_done
    movq    (%r13,%rbx,8), %rbp
    cmpb    $'-', 0(%rbp)
    jne     .Lcc_set_input
    movq    %rbp, %rdi
    leaq    cc_option_help_short(%rip), %rsi
    call    um_streq
    testl   %eax, %eax
    jnz     .Lcc_help
    movq    %rbp, %rdi
    leaq    cc_option_help_long(%rip), %rsi
    call    um_streq
    testl   %eax, %eax
    jnz     .Lcc_help
    movq    %rbp, %rdi
    leaq    cc_option_version_short(%rip), %rsi
    call    um_streq
    testl   %eax, %eax
    jnz     .Lcc_version
    movq    %rbp, %rdi
    leaq    cc_option_version_long(%rip), %rsi
    call    um_streq
    testl   %eax, %eax
    jnz     .Lcc_version
    movq    %rbp, %rdi
    leaq    cc_option_o(%rip), %rsi
    call    um_streq
    testl   %eax, %eax
    jz      .Lcc_usage
.Lcc_set_output:
    testq   %r15, %r15
    jnz     .Lcc_usage
    incq    %rbx
    cmpq    %r12, %rbx
    jae     .Lcc_usage
    movq    (%r13,%rbx,8), %r15
    incq    %rbx
    jmp     .Lcc_option_loop
.Lcc_set_input:
    testq   %r14, %r14
    jnz     .Lcc_usage
    movq    %rbp, %r14
    incq    %rbx
    jmp     .Lcc_option_loop
.Lcc_options_done:
    testq   %r14, %r14
    jz      .Lcc_usage
    testq   %r15, %r15
    jnz     1f
    leaq    cc_default_output(%rip), %r15
1:
    movq    %r14, %rdi
    movq    %r15, %rsi
    xorl    %edx, %edx
    xorl    %ecx, %ecx
    call    um_compile_file
    movq    %rax, %rdi
    call    um_exit
.Lcc_help:
    leaq    cc_help(%rip), %rdi
    call    um_print_output
    xorq    %rdi, %rdi
    call    um_exit
.Lcc_version:
    leaq    cc_version(%rip), %rdi
    call    um_print_output
    xorq    %rdi, %rdi
    call    um_exit
.Lcc_usage:
    leaq    cc_usage(%rip), %rdi
    call    um_print_error
    movq    $2, %rdi
    call    um_exit

.section .rodata
cc_option_o:             .asciz "-o"
cc_option_help_short:    .asciz "-h"
cc_option_help_long:     .asciz "--help"
cc_option_version_short: .asciz "-v"
cc_option_version_long:  .asciz "--version"
cc_default_output:       .asciz "a.out.o"
cc_usage: .asciz "사용법: umjunsik-cc [옵션] 파일.umm\n"
cc_help:
    .asciz "사용법: umjunsik-cc [옵션] 파일.umm\n옵션:\n  -h, --help       도움말 출력\n  -v, --version    버전 출력\n  -o 파일          출력 오브젝트 지정(기본값: a.out.o)\nPGO는 출력 파일과 같은 이름의 .umpgo 사이드카로 자동 적용됩니다.\n"
cc_version: .asciz "umjunsik-asm compiler 2.0\n"

.ifndef UM_COFF_TARGET
.section .note.GNU-stack,"",@progbits
.endif
