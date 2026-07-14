.include "constants.inc"

.equ EXEC_HEADER_SIZE,       800
.equ EMPTY_FIXUPS_SIZE,       56
.equ EXEC_STRING_SIZE,        40
.equ OBJECT_HEADER_SIZE,     312

.section __TEXT,__text,regular,pure_instructions
.p2align 2
.globl _um_link_file
.extern _um_alloc
.extern _um_read_file
.extern _um_write_file
.extern _um_strlen
.extern _um_memcpy
.extern _um_memset
.extern _um_print_error

// Link the compiler's standard two-section ARM64 object without invoking ld.
// x0=object path, x1=executable path; returns zero on success.
_um_link_file:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    stp     x25, x26, [sp, #-16]!
    stp     x27, x28, [sp, #-16]!
    mov     x19, x0
    mov     x20, x1
    LOAD_ADDR x9, Ll_output_path
    str     x20, [x9]

    LOAD_X  x1, OBJECT_CAPACITY
    bl      _um_read_file
    cbz     x0, Llink_fail
    mov     x21, x0
    mov     x22, x1
    cmp     x22, #OBJECT_HEADER_SIZE
    b.lo    Llink_fail
    LOAD_ADDR x9, Ll_object
    str     x21, [x9]
    LOAD_ADDR x9, Ll_object_size
    str     x22, [x9]

    // Validate the exact public object contract emitted by the Um IR backend.
    ldr     w9, [x21]
    LOAD_W  w10, MH_MAGIC_64
    cmp     w9, w10
    b.ne    Llink_fail
    ldr     w9, [x21, #4]
    LOAD_W  w10, CPU_TYPE_ARM64
    cmp     w9, w10
    b.ne    Llink_fail
    ldr     w9, [x21, #12]
    cmp     w9, #MH_OBJECT
    b.ne    Llink_fail
    ldr     w9, [x21, #16]
    cmp     w9, #3
    b.ne    Llink_fail
    ldr     w9, [x21, #20]
    cmp     w9, #280
    b.ne    Llink_fail

    ldr     x23, [x21, #144]        // __text size
    ldr     w24, [x21, #152]        // __text file offset
    ldr     w25, [x21, #160]        // relocation offset
    ldr     w9, [x21, #164]
    cmp     w9, #2
    b.ne    Llink_fail
    add     x9, x24, x23
    cmp     x9, x22
    b.hi    Llink_fail
    add     x9, x25, #16
    cmp     x9, x22
    b.hi    Llink_fail

    ldr     x26, [x21, #216]        // object __data address
    ldr     x27, [x21, #224]        // __data size
    ldr     w28, [x21, #232]        // __data file offset
    add     x9, x28, x27
    cmp     x9, x22
    b.hi    Llink_fail

    ldr     w9, [x21, #300]
    cmp     w9, #2
    b.ne    Llink_fail
    ldr     w9, [x21, #296]
    add     x10, x9, #32
    cmp     x10, x22
    b.hi    Llink_fail
    add     x10, x21, x9
    ldr     x11, [x10, #8]
    ldr     x12, [x10, #24]
    cmp     x11, x23
    b.hs    Llink_fail
    cmp     x12, x26
    b.lo    Llink_fail
    sub     x13, x12, x26
    cmp     x13, x27
    b.hs    Llink_fail
    LOAD_ADDR x9, Ll_entry_value
    str     x11, [x9]
    LOAD_ADDR x9, Ll_variables_value
    str     x12, [x9]

    // Require the paired PAGEOFF12/PAGE21 relocations for _variables.
    add     x9, x21, x25
    ldr     w10, [x9]
    cmp     w10, #4
    b.ne    Llink_fail
    ldr     w10, [x9, #4]
    LOAD_W  w11, RELOC_PAGEOFF_WORD
    cmp     w10, w11
    b.ne    Llink_fail
    ldr     w10, [x9, #8]
    cbnz    w10, Llink_fail
    ldr     w10, [x9, #12]
    LOAD_W  w11, RELOC_PAGE21_WORD
    cmp     w10, w11
    b.ne    Llink_fail

    LOAD_ADDR x9, Ll_text_size
    str     x23, [x9]
    LOAD_ADDR x9, Ll_text_offset
    str     x24, [x9]
    LOAD_ADDR x9, Ll_data_address
    str     x26, [x9]
    LOAD_ADDR x9, Ll_data_size
    str     x27, [x9]
    LOAD_ADDR x9, Ll_data_offset
    str     x28, [x9]

    bl      _l_build_image
    cbnz    x0, Llink_fail
    LOAD_ADDR x9, Ll_image
    ldr     x1, [x9]
    LOAD_ADDR x9, Ll_file_size
    ldr     x2, [x9]
    mov     x0, x20
    mov     x3, #493                // 0755
    bl      _um_write_file
    cbnz    x0, Llink_fail
    mov     x0, #0
    b       Llink_return

Llink_fail:
    LOAD_ADDR x0, Llink_error_text
    bl      _um_print_error
    mov     x0, #1
Llink_return:
    ldp     x27, x28, [sp], #16
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Build the complete mapped image, including LINKEDIT and its ad-hoc signature.
_l_build_image:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    stp     x25, x26, [sp, #-16]!
    stp     x27, x28, [sp, #-16]!
    LOAD_ADDR x9, Ll_text_size
    ldr     x19, [x9]
    LOAD_ADDR x9, Ll_data_size
    ldr     x20, [x9]

    add     x21, x19, #EXEC_HEADER_SIZE
    LOAD_X  x9, (VM_PAGE_SIZE - 1)
    add     x21, x21, x9
    and     x21, x21, #-VM_PAGE_SIZE // __TEXT file size
    mov     x22, x21                // __DATA file offset
    cmp     x20, #1
    csel    x23, x20, xzr, hs
    cbnz    x23, 1f
    mov     x23, #1
1:
    LOAD_X  x9, (VM_PAGE_SIZE - 1)
    add     x23, x23, x9
    and     x23, x23, #-VM_PAGE_SIZE // __DATA file size
    add     x24, x22, x23           // LINKEDIT / fixups offset
    add     x25, x24, #EMPTY_FIXUPS_SIZE
    add     x25, x25, #7
    and     x25, x25, #-8           // symbol offset
    add     x26, x25, #48           // string offset
    add     x27, x26, #EXEC_STRING_SIZE
    add     x27, x27, #15
    and     x27, x27, #-16          // signature offset

    LOAD_ADDR x9, Ll_output_path
    ldr     x0, [x9]
    bl      _l_path_leaf
    mov     x28, x0                 // identifier pointer
    bl      _um_strlen
    cmp     x0, #255
    mov     x9, #255
    csel    x10, x0, x9, lo
    LOAD_ADDR x9, Ll_identifier
    str     x28, [x9]
    LOAD_ADDR x9, Ll_identifier_size
    str     x10, [x9]

    add     x11, x27, #(SIGN_PAGE_SIZE - 1)
    lsr     x11, x11, #12           // code slots
    lsl     x12, x11, #5
    add     x12, x12, #109          // 20 + 88 + identifier NUL
    add     x12, x12, x10
    add     x12, x12, #15
    and     x12, x12, #-16          // allocated signature size
    add     x13, x27, x12           // final file size
    sub     x14, x13, x24           // LINKEDIT file size

    LOAD_ADDR x9, Ll_text_file_size
    str     x21, [x9]
    LOAD_ADDR x9, Ll_data_file_offset
    str     x22, [x9]
    LOAD_ADDR x9, Ll_data_file_size
    str     x23, [x9]
    LOAD_ADDR x9, Ll_linkedit_offset
    str     x24, [x9]
    LOAD_ADDR x9, Ll_symbol_offset
    str     x25, [x9]
    LOAD_ADDR x9, Ll_string_offset
    str     x26, [x9]
    LOAD_ADDR x9, Ll_signature_offset
    str     x27, [x9]
    LOAD_ADDR x9, Ll_signature_size
    str     x12, [x9]
    LOAD_ADDR x9, Ll_file_size
    str     x13, [x9]
    LOAD_ADDR x9, Ll_linkedit_size
    str     x14, [x9]

    mov     x0, x13
    bl      _um_alloc
    cbz     x0, Lbuild_fail
    LOAD_ADDR x9, Ll_image
    str     x0, [x9]
    mov     x28, x0
    LOAD_ADDR x1, Lexec_header_template
    mov     x2, #EXEC_HEADER_SIZE
    bl      _um_memcpy

    // Patch every layout-dependent field in the load-command template.
    LOAD_X  x9, EXECUTABLE_BASE
    str     x21, [x28, #136]
    str     x21, [x28, #152]
    add     x10, x9, #EXEC_HEADER_SIZE
    str     x10, [x28, #208]
    str     x19, [x28, #216]
    mov     w11, #EXEC_HEADER_SIZE
    str     w11, [x28, #224]

    add     x11, x9, x21            // __DATA VM address
    str     x11, [x28, #280]
    str     x23, [x28, #288]
    str     x22, [x28, #296]
    str     x23, [x28, #304]
    str     x11, [x28, #360]
    str     x20, [x28, #368]
    str     w22, [x28, #376]

    add     x15, x11, x23           // __LINKEDIT VM address
    str     x15, [x28, #432]
    LOAD_X  x17, (VM_PAGE_SIZE - 1)
    add     x16, x14, x17
    and     x16, x16, #-VM_PAGE_SIZE
    str     x16, [x28, #440]
    str     x24, [x28, #448]
    str     x14, [x28, #456]

    LOAD_ADDR x17, Ll_entry_value
    ldr     x17, [x17]
    add     x17, x17, #EXEC_HEADER_SIZE
    str     x17, [x28, #592]
    str     w24, [x28, #672]
    mov     w17, #EMPTY_FIXUPS_SIZE
    str     w17, [x28, #676]
    str     w25, [x28, #688]
    str     w26, [x28, #696]
    str     w27, [x28, #792]
    LOAD_ADDR x17, Ll_signature_size
    ldr     w17, [x17]
    str     w17, [x28, #796]

    // Copy the object sections before applying their ARM64 relocations.
    LOAD_ADDR x9, Ll_object
    ldr     x9, [x9]
    LOAD_ADDR x10, Ll_text_offset
    ldr     x10, [x10]
    add     x1, x9, x10
    add     x0, x28, #EXEC_HEADER_SIZE
    mov     x2, x19
    bl      _um_memcpy
    LOAD_ADDR x9, Ll_object
    ldr     x9, [x9]
    LOAD_ADDR x10, Ll_data_offset
    ldr     x10, [x10]
    add     x1, x9, x10
    add     x0, x28, x22
    mov     x2, x20
    bl      _um_memcpy

    bl      _l_apply_relocations
    cbnz    x0, Lbuild_fail
    bl      _l_write_linkedit
    cbnz    x0, Lbuild_fail
    mov     x0, #0
    b       Lbuild_return
Lbuild_fail:
    mov     x0, #1
Lbuild_return:
    ldp     x27, x28, [sp], #16
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Return the final path component.
_l_path_leaf:
    mov     x1, x0
1:
    ldrb    w2, [x0], #1
    cbz     w2, 2f
    cmp     w2, #'/'
    csel    x1, x0, x1, eq
    b       1b
2:
    mov     x0, x1
    ret

// Resolve and apply the object's PAGE21/PAGEOFF12 pair.
_l_apply_relocations:
    LOAD_ADDR x9, Ll_image
    ldr     x9, [x9]
    add     x10, x9, #EXEC_HEADER_SIZE
    LOAD_X  x11, EXECUTABLE_BASE
    add     x12, x11, #EXEC_HEADER_SIZE // instruction PC
    LOAD_ADDR x13, Ll_text_file_size
    ldr     x13, [x13]
    add     x13, x11, x13           // output __DATA address
    LOAD_ADDR x14, Ll_variables_value
    ldr     x14, [x14]
    LOAD_ADDR x15, Ll_data_address
    ldr     x15, [x15]
    sub     x14, x14, x15
    add     x13, x13, x14           // final _variables address

    // ADD x19, x19, #PAGEOFF12(_variables)
    ldr     w14, [x10, #4]
    LOAD_W  w15, 0xffc003ff
    and     w14, w14, w15
    and     w15, w13, #0xfff
    lsl     w15, w15, #10
    orr     w14, w14, w15
    str     w14, [x10, #4]

    // ADRP x19, PAGE(_variables), with a signed 21-bit page delta.
    lsr     x13, x13, #12
    lsr     x12, x12, #12
    sub     x13, x13, x12
    LOAD_W  w15, 0x001fffff
    and     w13, w13, w15
    ldr     w14, [x10]
    LOAD_W  w15, 0x9f00001f
    and     w14, w14, w15
    and     w15, w13, #3
    lsl     w15, w15, #29
    orr     w14, w14, w15
    lsr     w15, w13, #2
    and     w15, w15, #0x7ffff
    lsl     w15, w15, #5
    orr     w14, w14, w15
    str     w14, [x10]
    mov     x0, #0
    ret

// Write UUID, chained-fixups metadata, symbols, strings, and code signature.
_l_write_linkedit:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    stp     x25, x26, [sp, #-16]!
    stp     x27, x28, [sp, #-16]!
    LOAD_ADDR x9, Ll_image
    ldr     x19, [x9]
    LOAD_ADDR x9, Ll_object
    ldr     x20, [x9]
    LOAD_ADDR x9, Ll_text_offset
    ldr     x9, [x9]
    add     x0, x20, x9
    LOAD_ADDR x9, Ll_text_size
    ldr     x1, [x9]
    LOAD_ADDR x9, Ll_linkedit_offset
    ldr     x21, [x9]
    add     x22, x19, x21
    mov     x2, x22                 // temporary 32-byte digest buffer
    bl      _sha256_hash
    add     x0, x19, #520
    mov     x1, x22
    mov     x2, #16
    bl      _um_memcpy
    ldrb    w9, [x19, #526]
    and     w9, w9, #0x0f
    orr     w9, w9, #0x30
    strb    w9, [x19, #526]
    ldrb    w9, [x19, #528]
    and     w9, w9, #0x3f
    orr     w9, w9, #0x80
    strb    w9, [x19, #528]

    mov     x0, x22
    mov     x1, #0
    mov     x2, #EMPTY_FIXUPS_SIZE
    bl      _um_memset
    mov     w9, #32
    str     w9, [x22, #4]
    mov     w9, #52
    str     w9, [x22, #8]
    str     w9, [x22, #12]
    mov     w9, #1
    str     w9, [x22, #20]
    mov     w9, #4
    str     w9, [x22, #32]

    LOAD_ADDR x9, Ll_symbol_offset
    ldr     x23, [x9]
    add     x24, x19, x23
    LOAD_X  x25, EXECUTABLE_BASE
    mov     w9, #1
    str     w9, [x24]
    mov     w9, #N_EXT_SECT
    strb    w9, [x24, #4]
    mov     w9, #1
    strb    w9, [x24, #5]
    mov     w9, #16
    strh    w9, [x24, #6]
    str     x25, [x24, #8]

    add     x24, x24, #16
    mov     w9, #21
    str     w9, [x24]
    mov     w9, #N_EXT_SECT
    strb    w9, [x24, #4]
    mov     w9, #1
    strb    w9, [x24, #5]
    LOAD_ADDR x9, Ll_entry_value
    ldr     x10, [x9]
    add     x10, x10, x25
    add     x10, x10, #EXEC_HEADER_SIZE
    str     x10, [x24, #8]

    add     x24, x24, #16
    mov     w9, #28
    str     w9, [x24]
    mov     w9, #N_EXT_SECT
    strb    w9, [x24, #4]
    mov     w9, #2
    strb    w9, [x24, #5]
    LOAD_ADDR x9, Ll_text_file_size
    ldr     x10, [x9]
    add     x10, x10, x25
    LOAD_ADDR x9, Ll_variables_value
    ldr     x11, [x9]
    LOAD_ADDR x9, Ll_data_address
    ldr     x12, [x9]
    sub     x11, x11, x12
    add     x10, x10, x11
    str     x10, [x24, #8]

    LOAD_ADDR x9, Ll_string_offset
    ldr     x9, [x9]
    add     x0, x19, x9
    LOAD_ADDR x1, Lexec_strings
    mov     x2, #EXEC_STRING_SIZE
    bl      _um_memcpy

    mov     x0, x19
    LOAD_ADDR x9, Ll_signature_offset
    ldr     x1, [x9]
    LOAD_ADDR x9, Ll_identifier
    ldr     x2, [x9]
    LOAD_ADDR x9, Ll_identifier_size
    ldr     x3, [x9]
    LOAD_ADDR x9, Ll_text_size
    ldr     x4, [x9]
    bl      _l_write_signature
    mov     x0, #0
    ldp     x27, x28, [sp], #16
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Write a big-endian 32-bit word. x0=destination, w1=value.
_l_store_be32:
    rev     w1, w1
    str     w1, [x0]
    ret

// Write a big-endian 64-bit word. x0=destination, x1=value.
_l_store_be64:
    rev     x1, x1
    str     x1, [x0]
    ret

// Build an ad-hoc SHA-256 CodeDirectory directly in the output mapping.
// x0=image, x1=signature offset, x2=identifier, x3=identifier length,
// x4=executable text size.
_l_write_signature:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    stp     x25, x26, [sp, #-16]!
    stp     x27, x28, [sp, #-16]!
    mov     x19, x0                 // image
    mov     x20, x1                 // code limit / signature offset
    mov     x21, x2                 // identifier
    mov     x22, x3                 // identifier size
    mov     x23, x4                 // executable segment size
    add     x24, x19, x20           // SuperBlob
    add     x25, x24, #20           // CodeDirectory
    add     x26, x20, #(SIGN_PAGE_SIZE - 1)
    lsr     x26, x26, #12           // code slots
    add     x27, x22, #89           // identifier offset + string + NUL
    lsl     x28, x26, #5
    add     x28, x28, x27           // CodeDirectory exact size
    add     x9, x28, #20            // SuperBlob exact size

    mov     x0, x24
    LOAD_W  w1, CSMAGIC_EMBEDDED_SIGNATURE
    bl      _l_store_be32
    add     x0, x24, #4
    mov     w1, w9
    bl      _l_store_be32
    add     x0, x24, #8
    mov     w1, #1
    bl      _l_store_be32
    add     x0, x24, #12
    mov     w1, #0
    bl      _l_store_be32
    add     x0, x24, #16
    mov     w1, #20
    bl      _l_store_be32

    mov     x0, x25
    LOAD_W  w1, CSMAGIC_CODEDIRECTORY
    bl      _l_store_be32
    add     x0, x25, #4
    mov     w1, w28
    bl      _l_store_be32
    add     x0, x25, #8
    LOAD_W  w1, CS_SUPPORTSEXECSEG
    bl      _l_store_be32
    add     x0, x25, #12
    LOAD_W  w1, CS_ADHOC_LINKER
    bl      _l_store_be32
    add     x0, x22, #89
    add     x0, x25, x0
    sub     x0, x0, x25             // hash offset = 89 + identifier size
    mov     x27, x0
    add     x0, x25, #16
    mov     w1, w27
    bl      _l_store_be32
    add     x0, x25, #20
    mov     w1, #88
    bl      _l_store_be32
    add     x0, x25, #24
    mov     w1, #0
    bl      _l_store_be32
    add     x0, x25, #28
    mov     w1, w26
    bl      _l_store_be32
    add     x0, x25, #32
    mov     w1, w20
    bl      _l_store_be32
    mov     w9, #32
    strb    w9, [x25, #36]
    mov     w9, #2
    strb    w9, [x25, #37]
    strb    wzr, [x25, #38]
    mov     w9, #12
    strb    w9, [x25, #39]
    add     x0, x25, #40
    mov     w1, #0
    bl      _l_store_be32
    add     x0, x25, #44
    mov     w1, #0
    bl      _l_store_be32
    add     x0, x25, #48
    mov     w1, #0
    bl      _l_store_be32
    add     x0, x25, #52
    mov     w1, #0
    bl      _l_store_be32
    add     x0, x25, #56
    mov     x1, #0
    bl      _l_store_be64
    add     x0, x25, #64
    mov     x1, #0
    bl      _l_store_be64
    add     x0, x25, #72
    mov     x1, x23
    bl      _l_store_be64
    add     x0, x25, #80
    mov     x1, #1
    bl      _l_store_be64

    add     x0, x25, #88
    mov     x1, x21
    mov     x2, x22
    bl      _um_memcpy
    add     x9, x25, #88
    strb    wzr, [x9, x22]

    add     x24, x25, x27           // hash array
    mov     x28, #0
Lsignature_hash_loop:
    cmp     x28, x26
    b.hs    Lsignature_done
    lsl     x9, x28, #12
    add     x0, x19, x9
    sub     x1, x20, x9
    cmp     x1, #SIGN_PAGE_SIZE
    mov     x10, #SIGN_PAGE_SIZE
    csel    x1, x1, x10, lo
    add     x2, x24, x28, lsl #5
    bl      _sha256_hash
    add     x28, x28, #1
    b       Lsignature_hash_loop
Lsignature_done:
    ldp     x27, x28, [sp], #16
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// One-shot SHA-256 used for UUID generation and CodeDirectory page hashes.
// x0=data, x1=length, x2=32-byte digest.
_sha256_hash:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    stp     x25, x26, [sp, #-16]!
    sub     sp, sp, #448
    mov     x19, x0
    mov     x20, x1
    mov     x21, x2
    mov     x22, sp                 // eight-word state
    add     x23, sp, #32            // 64-word schedule
    add     x24, sp, #288           // two-block tail
    mov     x25, x20                // original byte length
    mov     x0, x22
    LOAD_ADDR x1, Lsha_initial
    mov     x2, #32
    bl      _um_memcpy

Lsha_full_blocks:
    cmp     x20, #64
    b.lo    Lsha_tail
    mov     x0, x22
    mov     x1, x19
    mov     x2, x23
    bl      _sha256_compress
    add     x19, x19, #64
    sub     x20, x20, #64
    b       Lsha_full_blocks

Lsha_tail:
    mov     x0, x24
    mov     x1, #0
    mov     x2, #128
    bl      _um_memset
    mov     x0, x24
    mov     x1, x19
    mov     x2, x20
    bl      _um_memcpy
    mov     w9, #0x80
    strb    w9, [x24, x20]
    cmp     x20, #56
    mov     x26, #1
    cinc    x26, x26, hs
    lsl     x9, x26, #6
    add     x9, x24, x9
    sub     x9, x9, #8
    lsl     x10, x25, #3
    rev     x10, x10
    str     x10, [x9]
    mov     x0, x22
    mov     x1, x24
    mov     x2, x23
    bl      _sha256_compress
    cmp     x26, #2
    b.ne    Lsha_digest
    mov     x0, x22
    add     x1, x24, #64
    mov     x2, x23
    bl      _sha256_compress

Lsha_digest:
    mov     x9, #0
1:
    ldr     w10, [x22, x9, lsl #2]
    rev     w10, w10
    str     w10, [x21, x9, lsl #2]
    add     x9, x9, #1
    cmp     x9, #8
    b.lo    1b
    add     sp, sp, #448
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Compress one SHA-256 block. x0=state, x1=block, x2=schedule workspace.
_sha256_compress:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    stp     x25, x26, [sp, #-16]!
    stp     x27, x28, [sp, #-16]!
    mov     x27, x0
    mov     x28, x2
    mov     x9, #0
Lsha_load_words:
    ldr     w10, [x1, x9, lsl #2]
    rev     w10, w10
    str     w10, [x28, x9, lsl #2]
    add     x9, x9, #1
    cmp     x9, #16
    b.lo    Lsha_load_words

Lsha_expand_words:
    sub     x10, x9, #15
    ldr     w11, [x28, x10, lsl #2]
    ror     w12, w11, #7
    ror     w13, w11, #18
    eor     w12, w12, w13
    eor     w12, w12, w11, lsr #3
    sub     x10, x9, #2
    ldr     w11, [x28, x10, lsl #2]
    ror     w13, w11, #17
    ror     w14, w11, #19
    eor     w13, w13, w14
    eor     w13, w13, w11, lsr #10
    sub     x10, x9, #16
    ldr     w14, [x28, x10, lsl #2]
    add     w12, w12, w14
    sub     x10, x9, #7
    ldr     w14, [x28, x10, lsl #2]
    add     w12, w12, w14
    add     w12, w12, w13
    str     w12, [x28, x9, lsl #2]
    add     x9, x9, #1
    cmp     x9, #64
    b.lo    Lsha_expand_words

    ldp     w19, w20, [x27]
    ldp     w21, w22, [x27, #8]
    ldp     w23, w24, [x27, #16]
    ldp     w25, w26, [x27, #24]
    mov     x10, #0
Lsha_round:
    ror     w11, w23, #6
    ror     w12, w23, #11
    eor     w11, w11, w12
    ror     w12, w23, #25
    eor     w11, w11, w12           // capital sigma 1
    and     w12, w23, w24
    bic     w13, w25, w23
    eor     w12, w12, w13           // choose
    add     w11, w11, w12
    add     w11, w11, w26
    LOAD_ADDR x9, Lsha_constants
    ldr     w12, [x9, x10, lsl #2]
    add     w11, w11, w12
    ldr     w12, [x28, x10, lsl #2]
    add     w11, w11, w12           // temp1

    ror     w12, w19, #2
    ror     w13, w19, #13
    eor     w12, w12, w13
    ror     w13, w19, #22
    eor     w12, w12, w13           // capital sigma 0
    and     w13, w19, w20
    and     w14, w19, w21
    eor     w13, w13, w14
    and     w14, w20, w21
    eor     w13, w13, w14           // majority
    add     w12, w12, w13           // temp2

    mov     w26, w25
    mov     w25, w24
    mov     w24, w23
    add     w23, w22, w11
    mov     w22, w21
    mov     w21, w20
    mov     w20, w19
    add     w19, w11, w12
    add     x10, x10, #1
    cmp     x10, #64
    b.lo    Lsha_round

    ldp     w9, w10, [x27]
    add     w19, w19, w9
    add     w20, w20, w10
    stp     w19, w20, [x27]
    ldp     w9, w10, [x27, #8]
    add     w21, w21, w9
    add     w22, w22, w10
    stp     w21, w22, [x27, #8]
    ldp     w9, w10, [x27, #16]
    add     w23, w23, w9
    add     w24, w24, w10
    stp     w23, w24, [x27, #16]
    ldp     w9, w10, [x27, #24]
    add     w25, w25, w9
    add     w26, w26, w10
    stp     w25, w26, [x27, #24]
    ldp     x27, x28, [sp], #16
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

.section __TEXT,__cstring,cstring_literals
Llink_error_text: .asciz "오류: ARM64 오브젝트가 올바르지 않거나 실행 파일 출력에 실패했습니다.\n"

.section __TEXT,__const
.p2align 3
// A deterministic 800-byte Mach-O header and load-command template.
// Dynamic addresses and file offsets are patched by _l_build_image.
Lexec_header_template:
    .long MH_MAGIC_64, CPU_TYPE_ARM64, 0, MH_EXECUTE
    .long 14, 768, EXECUTE_FLAGS, 0

    // LC_SEGMENT_64 __PAGEZERO (offset 32).
    .long LC_SEGMENT_64, 72
    .ascii "__PAGEZERO"
    .zero 6
    .quad 0, EXECUTABLE_BASE, 0, 0
    .long 0, 0, 0, 0

    // LC_SEGMENT_64 __TEXT with __text (offset 104).
    .long LC_SEGMENT_64, 152
    .ascii "__TEXT"
    .zero 10
    .quad EXECUTABLE_BASE, 0, 0, 0
    .long (VM_PROT_READ | VM_PROT_EXECUTE)
    .long (VM_PROT_READ | VM_PROT_EXECUTE)
    .long 1, 0
    .ascii "__text"
    .zero 10
    .ascii "__TEXT"
    .zero 10
    .quad 0, 0
    .long 0, 2, 0, 0, S_ATTR_CODE, 0, 0, 0

    // LC_SEGMENT_64 __DATA with __data (offset 256).
    .long LC_SEGMENT_64, 152
    .ascii "__DATA"
    .zero 10
    .quad 0, 0, 0, 0
    .long (VM_PROT_READ | VM_PROT_WRITE)
    .long (VM_PROT_READ | VM_PROT_WRITE)
    .long 1, 0
    .ascii "__data"
    .zero 10
    .ascii "__DATA"
    .zero 10
    .quad 0, 0
    .long 0, 3, 0, 0, 0, 0, 0, 0

    // LC_SEGMENT_64 __LINKEDIT (offset 408).
    .long LC_SEGMENT_64, 72
    .ascii "__LINKEDIT"
    .zero 6
    .quad 0, 0, 0, 0
    .long VM_PROT_READ, VM_PROT_READ, 0, 0

    // LC_LOAD_DYLINKER (offset 480).
    .long LC_LOAD_DYLINKER, 32, 12
    .asciz "/usr/lib/dyld"
    .zero 6

    // LC_UUID (offset 512).
    .long LC_UUID, 24
    .zero 16

    // LC_BUILD_VERSION and one ld tool (offset 536).
    .long LC_BUILD_VERSION, 32, PLATFORM_MACOS, 0x000b0000
    .long 0x000b0000, 1, TOOL_LD, 0x00010000

    // LC_SOURCE_VERSION (offset 568).
    .long LC_SOURCE_VERSION, 16
    .quad 0

    // LC_MAIN (offset 584).
    .long LC_MAIN, 24
    .quad 0, 0

    // LC_LOAD_DYLIB for libSystem (offset 608).
    .long LC_LOAD_DYLIB, 56, 24, 2, 0x00010000, 0x00010000
    .asciz "/usr/lib/libSystem.B.dylib"
    .zero 5

    // LC_DYLD_CHAINED_FIXUPS (offset 664).
    .long LC_DYLD_CHAINED_FIXUPS, 16, 0, EMPTY_FIXUPS_SIZE

    // LC_SYMTAB (offset 680).
    .long LC_SYMTAB, 24, 0, 3, 0, EXEC_STRING_SIZE

    // LC_DYSYMTAB (offset 704).
    .long LC_DYSYMTAB, 80
    .long 0, 0, 0, 3, 3, 0
    .long 0, 0, 0, 0, 0, 0, 0, 0
    .long 0, 0, 0, 0

    // LC_CODE_SIGNATURE (offset 784).
    .long LC_CODE_SIGNATURE, 16, 0, 0
Lexec_header_template_end:

Lexec_strings:
    .byte 0
    .asciz "__mh_execute_header"
    .asciz "_start"
    .asciz "_variables"
    .byte 0

.p2align 2
Lsha_initial:
    .long 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
    .long 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19

Lsha_constants:
    .long 0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5
    .long 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5
    .long 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3
    .long 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174
    .long 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc
    .long 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da
    .long 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7
    .long 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967
    .long 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13
    .long 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85
    .long 0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3
    .long 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070
    .long 0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5
    .long 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3
    .long 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208
    .long 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2

.section __DATA,__data
.p2align 3
Ll_output_path:       .quad 0
Ll_object:            .quad 0
Ll_object_size:       .quad 0
Ll_text_size:         .quad 0
Ll_text_offset:       .quad 0
Ll_data_address:      .quad 0
Ll_data_size:         .quad 0
Ll_data_offset:       .quad 0
Ll_entry_value:       .quad 0
Ll_variables_value:   .quad 0
Ll_identifier:        .quad 0
Ll_identifier_size:   .quad 0
Ll_text_file_size:    .quad 0
Ll_data_file_offset:  .quad 0
Ll_data_file_size:    .quad 0
Ll_linkedit_offset:   .quad 0
Ll_linkedit_size:     .quad 0
Ll_symbol_offset:     .quad 0
Ll_string_offset:     .quad 0
Ll_signature_offset:  .quad 0
Ll_signature_size:    .quad 0
Ll_file_size:         .quad 0
Ll_image:             .quad 0
