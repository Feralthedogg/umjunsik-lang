.include "constants.inc"

.section __TEXT,__text,regular,pure_instructions
.p2align 2
.globl _start
.extern _um_compile_file
.extern _um_link_file
.extern _um_streq
.extern _um_strlen
.extern _um_exit
.extern _um_print_error
.extern _um_print_output

// Integrated source -> object -> executable driver.
_start:
    cmp     x0, #2
    b.lo    Ldriver_usage
    mov     x28, x0                 // argc
    mov     x19, x1                 // argv
    mov     x20, #0                 // source path
    mov     x21, #0                 // executable path
    mov     x24, #1
Ldriver_option_loop:
    cmp     x24, x28
    b.hs    Ldriver_options_done
    ldr     x25, [x19, x24, lsl #3]
    ldrb    w9, [x25]
    cmp     w9, #'-'
    b.ne    Ldriver_set_input
    mov     x0, x25
    LOAD_ADDR x1, Loption_help_short
    bl      _um_streq
    cbnz    x0, Ldriver_help
    mov     x0, x25
    LOAD_ADDR x1, Loption_help_long
    bl      _um_streq
    cbnz    x0, Ldriver_help
    mov     x0, x25
    LOAD_ADDR x1, Loption_version_short
    bl      _um_streq
    cbnz    x0, Ldriver_version
    mov     x0, x25
    LOAD_ADDR x1, Loption_version_long
    bl      _um_streq
    cbnz    x0, Ldriver_version
    mov     x0, x25
    LOAD_ADDR x1, Loption_o
    bl      _um_streq
    cbz     x0, Ldriver_usage
Ldriver_set_output:
    cbnz    x21, Ldriver_usage
    add     x24, x24, #1
    cmp     x24, x28
    b.hs    Ldriver_usage
    ldr     x21, [x19, x24, lsl #3]
    add     x24, x24, #1
    b       Ldriver_option_loop
Ldriver_set_input:
    cbnz    x20, Ldriver_usage
    mov     x20, x25
    add     x24, x24, #1
    b       Ldriver_option_loop
Ldriver_options_done:
    cbz     x20, Ldriver_usage
    cbnz    x21, 1f
    LOAD_ADDR x21, Ldefault_output
1:

    sub     sp, sp, #2048
    sub     sp, sp, #2048
    mov     x27, sp                  // retained object path
    mov     x0, x21
    bl      _um_strlen
    cmp     x0, #4092
    b.hs    Ldriver_path_error
    mov     x24, x0
    mov     x1, x21
    mov     x0, x27
    mov     x2, x24
1:
    cbz     x2, 2f
    ldrb    w3, [x1], #1
    strb    w3, [x0], #1
    subs    x2, x2, #1
    b.ne    1b
2:
    mov     w3, #'.'
    strb    w3, [x0], #1
    mov     w3, #'o'
    strb    w3, [x0], #1
    strb    wzr, [x0]

    mov     x0, x20
    mov     x1, x27
    mov     x2, #0
    mov     x3, #0
    bl      _um_compile_file
    cbnz    x0, Ldriver_return
    mov     x0, x27
    mov     x1, x21
    bl      _um_link_file
Ldriver_return:
    add     sp, sp, #2048
    add     sp, sp, #2048
    bl      _um_exit

Ldriver_path_error:
    add     sp, sp, #2048
    add     sp, sp, #2048
    LOAD_ADDR x0, Lpath_error_text
    bl      _um_print_error
    mov     x0, #1
    bl      _um_exit

Ldriver_help:
    LOAD_ADDR x0, Ldriver_help_text
    bl      _um_print_output
    mov     x0, #0
    bl      _um_exit

Ldriver_version:
    LOAD_ADDR x0, Ldriver_version_text
    bl      _um_print_output
    mov     x0, #0
    bl      _um_exit

Ldriver_usage:
    LOAD_ADDR x0, Ldriver_usage_text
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
    .asciz "a.out"
Ldriver_usage_text:
    .asciz "사용법: umjunsik [옵션] 파일.umm\n"
Ldriver_help_text:
    .asciz "사용법: umjunsik [옵션] 파일.umm\n옵션:\n  -h, --help       도움말 출력\n  -v, --version    버전 출력\n  -o 파일          출력 실행 파일 지정(기본값: a.out)\nPGO는 출력 파일과 같은 이름의 .umpgo 사이드카로 자동 적용됩니다.\n"
Ldriver_version_text:
    .asciz "umjunsik-asm 2.0\n"
Lpath_error_text:
    .asciz "오류: 출력 경로가 너무 깁니다.\n"
