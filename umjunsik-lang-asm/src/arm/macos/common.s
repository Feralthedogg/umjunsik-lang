.include "constants.inc"

.section __TEXT,__text,regular,pure_instructions
.p2align 2

.globl _um_exit
.globl _um_alloc
.globl _um_read_file
.globl _um_write_file
.globl _um_file_exists
.globl _um_strlen
.globl _um_streq
.globl _um_memcpy
.globl _um_memset
.globl _um_print_error
.globl _um_print_output

// Terminate with the status in x0.
_um_exit:
    mov     x16, #SYS_EXIT
    svc     #0x80
    brk     #0

// Allocate zero-filled read/write memory. x0=size; x0=address or zero.
_um_alloc:
    mov     x1, x0
    mov     x0, #0
    mov     x2, #PROT_READ_WRITE
    mov     x3, #MAP_PRIVATE_ANON
    mov     x4, #-1
    mov     x5, #0
    mov     x16, #SYS_MMAP
    svc     #0x80
    b.cc    1f
    mov     x0, #0
1:
    ret

// Read a complete file into a new mapping.
// x0=path, x1=capacity; returns x0=buffer, x1=length, or both zero.
_um_read_file:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    mov     x19, x0
    mov     x20, x1
    mov     x0, x20
    bl      _um_alloc
    cbz     x0, Lread_file_fail
    mov     x21, x0

    mov     x0, x19
    mov     x1, #O_RDONLY
    mov     x2, #0
    mov     x16, #SYS_OPEN
    svc     #0x80
    b.cs    Lread_file_fail
    mov     x22, x0
    mov     x23, #0

Lread_file_loop:
    cmp     x23, x20
    b.hs    Lread_file_close_fail
    mov     x0, x22
    add     x1, x21, x23
    sub     x2, x20, x23
    mov     x16, #SYS_READ
    svc     #0x80
    b.cs    Lread_file_close_fail
    cbz     x0, Lread_file_done
    add     x23, x23, x0
    b       Lread_file_loop

Lread_file_done:
    mov     x0, x22
    mov     x16, #SYS_CLOSE
    svc     #0x80
    mov     x0, x21
    mov     x1, x23
    b       Lread_file_return

Lread_file_close_fail:
    mov     x0, x22
    mov     x16, #SYS_CLOSE
    svc     #0x80
Lread_file_fail:
    mov     x0, #0
    mov     x1, #0
Lread_file_return:
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Create or replace a file and write every byte.
// x0=path, x1=data, x2=length, x3=mode; returns x0=0 on success.
_um_write_file:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    mov     x19, x0
    mov     x20, x1
    mov     x21, x2
    mov     x22, x3
    mov     x0, x19
    mov     x1, #OUTPUT_OPEN_FLAGS
    mov     x2, x22
    mov     x16, #SYS_OPEN
    svc     #0x80
    b.cs    Lwrite_file_fail
    mov     x23, x0

Lwrite_file_loop:
    cbz     x21, Lwrite_file_close
    mov     x0, x23
    mov     x1, x20
    mov     x2, x21
    mov     x16, #SYS_WRITE
    svc     #0x80
    b.cs    Lwrite_file_close_fail
    cbz     x0, Lwrite_file_close_fail
    add     x20, x20, x0
    sub     x21, x21, x0
    b       Lwrite_file_loop

Lwrite_file_close:
    mov     x0, x23
    mov     x16, #SYS_CLOSE
    svc     #0x80
    mov     x0, x19
    mov     x1, x22
    mov     x16, #SYS_CHMOD
    svc     #0x80
    b.cs    Lwrite_file_fail
    mov     x0, #0
    b       Lwrite_file_return

Lwrite_file_close_fail:
    mov     x0, x23
    mov     x16, #SYS_CLOSE
    svc     #0x80
Lwrite_file_fail:
    mov     x0, #1
Lwrite_file_return:
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Return one when the path can be opened for reading, otherwise zero.
_um_file_exists:
    mov     x1, #O_RDONLY
    mov     x2, #0
    mov     x16, #SYS_OPEN
    svc     #0x80
    b.cs    1f
    mov     x9, x0
    mov     x16, #SYS_CLOSE
    svc     #0x80
    mov     x0, #1
    ret
1:
    mov     x0, #0
    ret

// Return the byte length of a zero-terminated string.
_um_strlen:
    mov     x1, x0
1:
    ldrb    w2, [x1], #1
    cbnz    w2, 1b
    sub     x0, x1, x0
    sub     x0, x0, #1
    ret

// Compare two zero-terminated strings. Returns one for equality.
_um_streq:
1:
    ldrb    w2, [x0], #1
    ldrb    w3, [x1], #1
    cmp     w2, w3
    b.ne    2f
    cbnz    w2, 1b
    mov     x0, #1
    ret
2:
    mov     x0, #0
    ret

// Copy x2 bytes from x1 to x0 and return the original destination.
_um_memcpy:
    mov     x3, x0
    cbz     x2, 2f
1:
    ldrb    w4, [x1], #1
    strb    w4, [x0], #1
    subs    x2, x2, #1
    b.ne    1b
2:
    mov     x0, x3
    ret

// Fill x2 bytes at x0 with the low byte of x1.
_um_memset:
    mov     x3, x0
    cbz     x2, 2f
1:
    strb    w1, [x0], #1
    subs    x2, x2, #1
    b.ne    1b
2:
    mov     x0, x3
    ret

// Write a zero-terminated diagnostic to standard error.
_um_print_error:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    mov     x3, x0
    bl      _um_strlen
    mov     x2, x0
    mov     x1, x3
    mov     x0, #2
    mov     x16, #SYS_WRITE
    svc     #0x80
    ldp     x29, x30, [sp], #16
    ret

// Write a zero-terminated text to standard output.
_um_print_output:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    mov     x3, x0
    bl      _um_strlen
    mov     x2, x0
    mov     x1, x3
    mov     x0, #1
    mov     x16, #SYS_WRITE
    svc     #0x80
    ldp     x29, x30, [sp], #16
    ret
