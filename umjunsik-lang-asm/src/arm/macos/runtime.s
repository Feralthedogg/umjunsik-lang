.include "constants.inc"

.section __TEXT,__text,regular,pure_instructions
.p2align 2

// This block is copied byte-for-byte into every generated object. It is fully
// position independent: all control flow is PC relative and all I/O uses the
// Darwin ARM64 syscall convention directly.
.globl _um_runtime_start
.globl _umrt_read_int
.globl _umrt_print_int
.globl _umrt_print_char
.globl _umrt_exit
.globl _um_runtime_end

_um_runtime_start:

// Read one signed decimal integer from standard input.
// Returns the parsed value in x0. Invalid or empty input produces zero.
_umrt_read_int:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    sub     sp, sp, #16

    mov     x3, #1                  // sign
    mov     x4, #0                  // accumulator
    mov     x6, #0                  // zero until the first digit

Lread_next_byte:
    mov     x0, #0                  // stdin
    mov     x1, sp                  // one-byte input buffer
    mov     x2, #1
    mov     x16, #3                 // SYS_read
    svc     #0x80
    b.cs    Lread_finish
    cbz     x0, Lread_finish
    ldrb    w5, [sp]

    cbnz    x6, Lread_digit
    cmp     w5, #32
    b.ls    Lread_next_byte
    cmp     w5, #45                 // '-'
    b.ne    Lread_plus
    mov     x3, #-1
    mov     x6, #1                  // a sign may appear only once
    b       Lread_next_byte

Lread_plus:
    cmp     w5, #43                 // '+'
    b.ne    Lread_digit
    mov     x6, #1
    b       Lread_next_byte

Lread_digit:
    sub     w5, w5, #48
    cmp     w5, #9
    b.hi    Lread_finish
    mov     x6, #1
    mov     x7, #10
    madd    x4, x4, x7, x5
    b       Lread_next_byte

Lread_finish:
    mul     x0, x4, x3
    add     sp, sp, #16
    ldp     x29, x30, [sp], #16
    ret

// Write the signed integer in x0 to standard output without a newline.
_umrt_print_int:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    sub     sp, sp, #64

    add     x1, sp, #64             // one byte past the output buffer
    mov     x2, #0                  // output length
    mov     x3, x0
    mov     x4, #0                  // sign flag
    cmp     x3, #0
    b.ge    Lprint_magnitude
    neg     x3, x3                  // unsigned magnitude also handles INT64_MIN
    mov     x4, #1

Lprint_magnitude:
    cbnz    x3, Lprint_digits
    mov     w5, #48
    sub     x1, x1, #1
    strb    w5, [x1]
    mov     x2, #1
    b       Lprint_sign

Lprint_digits:
    mov     x5, #10
Lprint_digit_loop:
    udiv    x6, x3, x5
    msub    x7, x6, x5, x3
    add     w7, w7, #48
    sub     x1, x1, #1
    strb    w7, [x1]
    add     x2, x2, #1
    mov     x3, x6
    cbnz    x3, Lprint_digit_loop

Lprint_sign:
    cbz     x4, Lprint_write
    mov     w5, #45
    sub     x1, x1, #1
    strb    w5, [x1]
    add     x2, x2, #1

Lprint_write:
    mov     x0, #1                  // stdout
    mov     x16, #4                 // SYS_write
    svc     #0x80
    add     sp, sp, #64
    ldp     x29, x30, [sp], #16
    ret

// Encode the Unicode scalar in x0 as UTF-8 and write it to standard output.
// Invalid scalar values are replaced with U+FFFD.
_umrt_print_char:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    sub     sp, sp, #16

    cmp     x0, #0
    b.lt    Lchar_replacement
    mov     x3, #0xffff
    movk    x3, #0x10, lsl #16
    cmp     x0, x3
    b.hi    Lchar_replacement
    mov     x3, #0xd800
    cmp     x0, x3
    b.lo    Lchar_encode
    mov     x3, #0xdfff
    cmp     x0, x3
    b.ls    Lchar_replacement
    b       Lchar_encode

Lchar_replacement:
    mov     x0, #0xfffd

Lchar_encode:
    mov     x1, sp
    cmp     x0, #0x7f
    b.hi    Lchar_two_test
    strb    w0, [x1]
    mov     x2, #1
    b       Lchar_write

Lchar_two_test:
    cmp     x0, #0x7ff
    b.hi    Lchar_three_test
    lsr     x3, x0, #6
    orr     w3, w3, #0xc0
    strb    w3, [x1]
    and     w3, w0, #0x3f
    orr     w3, w3, #0x80
    strb    w3, [x1, #1]
    mov     x2, #2
    b       Lchar_write

Lchar_three_test:
    mov     x3, #0xffff
    cmp     x0, x3
    b.hi    Lchar_four
    lsr     x3, x0, #12
    orr     w3, w3, #0xe0
    strb    w3, [x1]
    lsr     x3, x0, #6
    and     w3, w3, #0x3f
    orr     w3, w3, #0x80
    strb    w3, [x1, #1]
    and     w3, w0, #0x3f
    orr     w3, w3, #0x80
    strb    w3, [x1, #2]
    mov     x2, #3
    b       Lchar_write

Lchar_four:
    lsr     x3, x0, #18
    orr     w3, w3, #0xf0
    strb    w3, [x1]
    lsr     x3, x0, #12
    and     w3, w3, #0x3f
    orr     w3, w3, #0x80
    strb    w3, [x1, #1]
    lsr     x3, x0, #6
    and     w3, w3, #0x3f
    orr     w3, w3, #0x80
    strb    w3, [x1, #2]
    and     w3, w0, #0x3f
    orr     w3, w3, #0x80
    strb    w3, [x1, #3]
    mov     x2, #4

Lchar_write:
    mov     x0, #1                  // stdout
    mov     x16, #4                 // SYS_write
    svc     #0x80
    add     sp, sp, #16
    ldp     x29, x30, [sp], #16
    ret

// Merge the embedded run counters into their UMPGO sidecar, then exit.
// x0=status, x1=data base, x2=profile offset, x3=size, x4=path offset.
_umrt_exit:
    mov     x19, x0
    add     x20, x1, x2
    mov     x21, x3
    add     x22, x1, x4
    sub     sp, sp, #8192
    sub     sp, sp, #16

    mov     x0, x22
    mov     x1, #PGO_OPEN_FLAGS
    mov     x2, #420
    mov     x16, #SYS_OPEN
    svc     #0x80
    b.cs    Lpgo_exit_now
    mov     x23, x0
    mov     x0, x23
    mov     x1, #PGO_LOCK_EX
    mov     x16, #SYS_FLOCK
    svc     #0x80
    b.cs    Lpgo_close

    mov     x24, #0
Lpgo_read:
    cmp     x24, x21
    b.hs    Lpgo_read_extra
    mov     x0, x23
    add     x1, sp, x24
    sub     x2, x21, x24
    mov     x16, #SYS_READ
    svc     #0x80
    b.cs    Lpgo_unlock
    cbz     x0, Lpgo_read_done
    add     x24, x24, x0
    b       Lpgo_read
Lpgo_read_extra:
    mov     x0, x23
    add     x1, sp, #8192
    mov     x2, #1
    mov     x16, #SYS_READ
    svc     #0x80
    b.cs    Lpgo_unlock
    cbnz    x0, Lpgo_unlock
Lpgo_read_done:
    cbz     x24, Lpgo_write
    cmp     x24, x21
    b.ne    Lpgo_unlock
    mov     x25, #0
Lpgo_header_check:
    cmp     x25, #32
    b.hs    Lpgo_merge_records
    ldr     x9, [sp, x25]
    ldr     x10, [x20, x25]
    cmp     x9, x10
    b.ne    Lpgo_unlock
    add     x25, x25, #8
    b       Lpgo_header_check

Lpgo_merge_records:
    ldr     w26, [x20, #24]
    mov     x25, #0
    mov     x28, #0xffff
    movk    x28, #0xffff, lsl #16
    movk    x28, #0x00ff, lsl #32
Lpgo_merge_loop:
    cmp     x25, x26
    b.hs    Lpgo_write
    add     x27, x20, #32
    add     x27, x27, x25, lsl #4
    add     x9, sp, #32
    add     x9, x9, x25, lsl #4
    ldr     x10, [x9]
    ldr     x11, [x27]
    cmp     x10, x11
    b.ne    Lpgo_unlock
    ldr     x10, [x9, #8]
    cmp     x10, x28
    b.hi    Lpgo_unlock
    ldr     x11, [x27, #8]
    cmp     x11, x28
    csel    x11, x11, x28, ls
    adds    x10, x10, x11
    b.cs    Lpgo_merge_saturate
    cmp     x10, x28
    csel    x10, x10, x28, ls
    b       Lpgo_merge_store
Lpgo_merge_saturate:
    mov     x10, x28
Lpgo_merge_store:
    str     x10, [x27, #8]
    add     x25, x25, #1
    b       Lpgo_merge_loop

Lpgo_write:
    mov     x0, x23
    mov     x1, #0
    mov     x2, #SEEK_SET
    mov     x16, #SYS_LSEEK
    svc     #0x80
    b.cs    Lpgo_unlock
    mov     x24, #0
Lpgo_write_loop:
    cmp     x24, x21
    b.hs    Lpgo_truncate
    mov     x0, x23
    add     x1, x20, x24
    sub     x2, x21, x24
    mov     x16, #SYS_WRITE
    svc     #0x80
    b.cs    Lpgo_unlock
    cbz     x0, Lpgo_unlock
    add     x24, x24, x0
    b       Lpgo_write_loop
Lpgo_truncate:
    mov     x0, x23
    mov     x1, x21
    mov     x16, #SYS_FTRUNCATE
    svc     #0x80
Lpgo_unlock:
    mov     x0, x23
    mov     x1, #PGO_LOCK_UN
    mov     x16, #SYS_FLOCK
    svc     #0x80
Lpgo_close:
    mov     x0, x23
    mov     x16, #SYS_CLOSE
    svc     #0x80
Lpgo_exit_now:
    mov     x0, x19
    mov     x16, #1                 // SYS_exit
    svc     #0x80
    brk     #0

_um_runtime_end:
