.include "constants.inc"

.section __TEXT,__text,regular,pure_instructions
.p2align 2
.globl _start
.extern _um_link_file
.extern _um_streq
.extern _um_exit
.extern _um_print_error

_start:
    cmp     x0, #4
    b.ne    Llinker_usage
    ldr     x19, [x1, #8]
    ldr     x20, [x1, #16]
    ldr     x21, [x1, #24]
    mov     x0, x20
    LOAD_ADDR x1, Loption_o
    bl      _um_streq
    cbz     x0, Llinker_usage
    mov     x0, x19
    mov     x1, x21
    bl      _um_link_file
    bl      _um_exit

Llinker_usage:
    LOAD_ADDR x0, Llinker_usage_text
    bl      _um_print_error
    mov     x0, #2
    bl      _um_exit

.section __TEXT,__cstring,cstring_literals
Loption_o:
    .asciz "-o"
Llinker_usage_text:
    .asciz "사용법: umjunsik-ld 입력.o -o 출력파일\n"
