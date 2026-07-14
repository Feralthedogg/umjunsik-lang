.include "target.inc"

.text
.p2align 4
.ifndef UM_CUSTOM_ENTRY
.globl _start
.else
.globl um_linker_main
.endif
.extern um_link_file
.extern um_streq
.extern um_exit
.extern um_print_error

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
um_linker_main:
    movq    %rdi, %r12
    movq    %rsi, %r13
.endif
    cmpq    $4, %r12
    jne     .Lld_usage
    movq    8(%r13), %r14
    movq    16(%r13), %rdi
    leaq    ld_option_o(%rip), %rsi
    call    um_streq
    testl   %eax, %eax
    jz      .Lld_usage
    movq    %r14, %rdi
    movq    24(%r13), %rsi
    call    um_link_file
    movq    %rax, %rdi
    call    um_exit
.Lld_usage:
    leaq    ld_usage(%rip), %rdi
    call    um_print_error
    movq    $2, %rdi
    call    um_exit

.section .rodata
ld_option_o: .asciz "-o"
ld_usage:    .asciz "사용법: umjunsik-ld 입력.o -o 출력파일\n"

.ifndef UM_COFF_TARGET
.section .note.GNU-stack,"",@progbits
.endif
