.include "constants.inc"

.section __TEXT,__text,regular,pure_instructions
.p2align 2
.globl _start
.extern _um_compile_file
.extern _um_streq
.extern _um_exit
.extern _um_print_error
.extern _um_print_output

_start:
    cmp     x0, #2
    b.lo    Lcompiler_usage
    mov     x28, x0
    mov     x19, x1
    mov     x20, #0                 // source path
    mov     x21, #0                 // object path
    mov     x24, #1
Lcompiler_option_loop:
    cmp     x24, x28
    b.hs    Lcompiler_options_done
    ldr     x25, [x19, x24, lsl #3]
    ldrb    w9, [x25]
    cmp     w9, #'-'
    b.ne    Lcompiler_set_input
    mov     x0, x25
    LOAD_ADDR x1, Loption_help_short
    bl      _um_streq
    cbnz    x0, Lcompiler_help
    mov     x0, x25
    LOAD_ADDR x1, Loption_help_long
    bl      _um_streq
    cbnz    x0, Lcompiler_help
    mov     x0, x25
    LOAD_ADDR x1, Loption_version_short
    bl      _um_streq
    cbnz    x0, Lcompiler_version
    mov     x0, x25
    LOAD_ADDR x1, Loption_version_long
    bl      _um_streq
    cbnz    x0, Lcompiler_version
    mov     x0, x25
    LOAD_ADDR x1, Loption_o
    bl      _um_streq
    cbz     x0, Lcompiler_usage
Lcompiler_set_output:
    cbnz    x21, Lcompiler_usage
    add     x24, x24, #1
    cmp     x24, x28
    b.hs    Lcompiler_usage
    ldr     x21, [x19, x24, lsl #3]
    add     x24, x24, #1
    b       Lcompiler_option_loop
Lcompiler_set_input:
    cbnz    x20, Lcompiler_usage
    mov     x20, x25
    add     x24, x24, #1
    b       Lcompiler_option_loop
Lcompiler_options_done:
    cbz     x20, Lcompiler_usage
    cbnz    x21, 1f
    LOAD_ADDR x21, Ldefault_output
1:
    mov     x0, x20
    mov     x1, x21
    mov     x2, #0
    mov     x3, #0
    bl      _um_compile_file
    bl      _um_exit

Lcompiler_help:
    LOAD_ADDR x0, Lcompiler_help_text
    bl      _um_print_output
    mov     x0, #0
    bl      _um_exit

Lcompiler_version:
    LOAD_ADDR x0, Lcompiler_version_text
    bl      _um_print_output
    mov     x0, #0
    bl      _um_exit

Lcompiler_usage:
    LOAD_ADDR x0, Lcompiler_usage_text
    bl      _um_print_error
    mov     x0, #2
    bl      _um_exit

.section __TEXT,__cstring,cstring_literals
Loption_o:
    .asciz "-o"
Loption_help_short:
    .asciz "-h"
Loption_help_long:
    .asciz "--help"
Loption_version_short:
    .asciz "-v"
Loption_version_long:
    .asciz "--version"
Ldefault_output:
    .asciz "a.out.o"
Lcompiler_usage_text:
    .asciz "사용법: umjunsik-cc [옵션] 파일.umm\n"
Lcompiler_help_text:
    .asciz "사용법: umjunsik-cc [옵션] 파일.umm\n옵션:\n  -h, --help       도움말 출력\n  -v, --version    버전 출력\n  -o 파일          출력 오브젝트 지정(기본값: a.out.o)\nPGO는 출력 파일과 같은 이름의 .umpgo 사이드카로 자동 적용됩니다.\n"
Lcompiler_version_text:
    .asciz "umjunsik-asm compiler 2.0\n"
