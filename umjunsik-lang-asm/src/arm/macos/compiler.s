.include "constants.inc"
.include "um_ir.inc"

.equ FIX_IR,         0
.equ FIX_READ,       1
.equ FIX_PRINT_INT,  2
.equ FIX_PRINT_CHAR, 3
.equ FIX_EXIT,       4
.equ FIX_SKIP,       5
.equ FIX_SKIP_ZERO,  6
.equ OBJECT_HEADER_SIZE, 312

.section __TEXT,__text,regular,pure_instructions
.p2align 2
.globl _um_compile_file
.extern _um_alloc
.extern _um_read_file
.extern _um_file_exists
.extern _um_write_file
.extern _um_strlen
.extern _um_streq
.extern _um_memcpy
.extern _um_print_error
.extern _um_optimize_ir
.extern _um_layout_f23
.extern _um_allocate_global_registers
.extern _um_lookup_promoted_variable
.extern _um_regalloc_count
.extern _um_runtime_start
.extern _umrt_read_int
.extern _umrt_print_int
.extern _umrt_print_char
.extern _umrt_exit
.extern _um_runtime_end

// Compile one UTF-8 Umjunsik source file into an ARM64 Mach-O object.
// x0=input path and x1=object path. PGO uses an automatic output sidecar.
_um_compile_file:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    stp     x25, x26, [sp, #-16]!
    stp     x27, x28, [sp, #-16]!
    sub     sp, sp, #4096
    mov     x19, x0
    mov     x20, x1

    LOAD_ADDR x9, Lc_input_path
    str     x19, [x9]
    LOAD_ADDR x9, Lc_output_path
    str     x20, [x9]
    LOAD_ADDR x9, Lc_failed
    str     xzr, [x9]
    LOAD_ADDR x9, Lc_code_length
    str     xzr, [x9]
    LOAD_ADDR x9, Lc_fixup_count
    str     xzr, [x9]
    LOAD_ADDR x9, Lc_max_variable
    str     xzr, [x9]
    LOAD_ADDR x9, Lc_ir_count
    str     xzr, [x9]

    mov     x0, x20
    mov     x1, sp
    bl      _c_build_auto_pgo_path
    cbz     x0, Lcompile_fail
    mov     x22, x0
    LOAD_ADDR x9, Lc_pgo_runtime_path
    str     x22, [x9]
    bl      _um_file_exists
    cbz     x0, Lcompile_auto_template
    LOAD_ADDR x9, Lc_pgo_path
    str     x22, [x9]
    LOAD_ADDR x9, Lc_pgo_template_path
    str     xzr, [x9]
    b       Lcompile_auto_pgo_ready
Lcompile_auto_template:
    LOAD_ADDR x9, Lc_pgo_path
    str     xzr, [x9]
    LOAD_ADDR x9, Lc_pgo_template_path
    str     x22, [x9]
Lcompile_auto_pgo_ready:

    mov     x0, x19
    LOAD_X   x1, SOURCE_CAPACITY
    bl      _um_read_file
    cbz     x0, Lcompile_fail
    LOAD_ADDR x9, Lc_source
    str     x0, [x9]
    LOAD_ADDR x9, Lc_source_length
    str     x1, [x9]
    bl      _c_prepare_source
    cbnz    x0, Lcompile_fail

    // Allocate and lower the normalized source into fixed-width Um IR first.
    LOAD_ADDR x9, Lc_source_length
    ldr     x10, [x9]
    add     x10, x10, #1024
    LOAD_ADDR x9, Lc_ir_capacity
    str     x10, [x9]
    lsl     x0, x10, #5
    bl      _um_alloc
    cbz     x0, Lcompile_fail
    LOAD_ADDR x9, Lc_ir
    str     x0, [x9]

    LOAD_ADDR x9, Lc_line_count
    ldr     x25, [x9]
    lsl     x0, x25, #3
    bl      _um_alloc
    cbz     x0, Lcompile_fail
    LOAD_ADDR x9, Lc_line_ir
    str     x0, [x9]
    mov     x26, x0
    LOAD_ADDR x9, Lc_lines
    ldr     x23, [x9]
    mov     x24, #0
Llower_line_loop:
    cmp     x24, x25
    b.hs    Llower_lines_done
    LOAD_ADDR x9, Lc_ir_count
    ldr     x10, [x9]
    str     x10, [x26, x24, lsl #3]
    ldr     x0, [x23, x24, lsl #3]
    add     x1, x24, #1
    mov     x2, #0
    bl      _c_lower_operation
    cbz     x0, Lcompile_fail
    add     x24, x24, #1
    b       Llower_line_loop
Llower_lines_done:
    // Run the assembly-only optimization pipeline before native lowering.
    LOAD_ADDR x9, Lc_ir
    ldr     x0, [x9]
    LOAD_ADDR x9, Lc_ir_count
    ldr     x1, [x9]
    mov     x2, x26
    mov     x3, x25
    bl      _um_optimize_ir
    cmn     x0, #1
    b.eq    Lcompile_fail
    LOAD_ADDR x9, Lc_ir_count
    str     x0, [x9]

    // Perform late structural block placement after scalar/control-flow
    // optimization and before native instruction offsets are assigned.
    LOAD_ADDR x9, Lc_ir
    ldr     x0, [x9]
    LOAD_ADDR x9, Lc_ir_count
    ldr     x1, [x9]
    mov     x2, x26
    mov     x3, x25
    LOAD_ADDR x9, Lc_pgo_path
    ldr     x4, [x9]
    LOAD_ADDR x9, Lc_pgo_template_path
    ldr     x5, [x9]
    bl      _um_layout_f23
    cbz     x2, 1f
    cmp     x2, #1
    b.ne    2f
    LOAD_ADDR x0, Lpgo_error_text
    bl      _c_fail_with_message
    b       Lcompile_fail
2:
    LOAD_ADDR x0, Lpgo_template_error_text
    bl      _c_fail_with_message
    b       Lcompile_fail
1:
    LOAD_ADDR x9, Lc_ir
    str     x0, [x9]
    LOAD_ADDR x9, Lc_ir_count
    str     x1, [x9]

    bl      _c_prepare_runtime_pgo
    cbnz    x0, Lcompile_fail

    LOAD_ADDR x9, Lc_ir
    ldr     x0, [x9]
    LOAD_ADDR x9, Lc_ir_count
    ldr     x1, [x9]
    LOAD_ADDR x9, Lc_max_variable
    ldr     x2, [x9]
    LOAD_ADDR x9, Lc_pgo_data
    ldr     x3, [x9]
    LOAD_ADDR x9, Lc_pgo_size
    ldr     x4, [x9]
    bl      _um_allocate_global_registers
    cbnz    x0, Lcompile_fail

    // Allocate the IR-index to native-code-offset map used by branch lowering.
    LOAD_ADDR x9, Lc_ir_count
    ldr     x10, [x9]
    add     x0, x10, #1
    lsl     x0, x0, #3
    bl      _um_alloc
    cbz     x0, Lcompile_fail
    LOAD_ADDR x9, Lc_ir_offsets
    str     x0, [x9]

    LOAD_X  x0, CODE_CAPACITY
    bl      _um_alloc
    cbz     x0, Lcompile_fail
    LOAD_ADDR x9, Lc_code
    str     x0, [x9]

    LOAD_ADDR x9, Lc_source_length
    ldr     x0, [x9]
    add     x0, x0, #1024
    lsl     x0, x0, #4
    bl      _um_alloc
    cbz     x0, Lcompile_fail
    LOAD_ADDR x9, Lc_fixups
    str     x0, [x9]

    bl      _c_codegen_ir
    cbnz    x0, Lcompile_fail
    bl      _c_append_runtime_and_patch
    cbnz    x0, Lcompile_fail
    bl      _c_write_object
    cbnz    x0, Lcompile_fail
    mov     x0, #0
    b       Lcompile_return

Lcompile_fail:
    LOAD_ADDR x9, Lc_failed
    ldr     x10, [x9]
    cbnz    x10, 1f
    bl      _c_fail
1:
    mov     x0, #1
Lcompile_return:
    add     sp, sp, #4096
    ldp     x27, x28, [sp], #16
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Derive "name.umpgo" from an object path, replacing a final ".o".
// x0=object and x1=4096-byte destination; x0=path or zero.
_c_build_auto_pgo_path:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    mov     x19, x0
    mov     x20, x1
    bl      _um_strlen
    mov     x21, x0
    mov     x22, x21
    cmp     x21, #2
    b.lo    Lauto_pgo_append
    sub     x9, x21, #2
    ldrb    w10, [x19, x9]
    cmp     w10, #'.'
    b.ne    Lauto_pgo_append
    add     x9, x9, #1
    ldrb    w10, [x19, x9]
    cmp     w10, #'o'
    b.ne    Lauto_pgo_append
    sub     x22, x22, #2
Lauto_pgo_append:
    mov     x23, #0
    ldrb    w9, [x19]
    cmp     w9, #'/'
    b.eq    Lauto_pgo_check
    LOAD_ADDR x0, Lcurrent_directory
    mov     x1, #O_RDONLY
    mov     x2, #0
    mov     x16, #SYS_OPEN
    svc     #0x80
    b.cs    Lauto_pgo_fail
    mov     x24, x0
    mov     x0, x24
    mov     x1, #F_GETPATH
    mov     x2, x20
    mov     x16, #SYS_FCNTL
    svc     #0x80
    b.cs    Lauto_pgo_close_fail
    mov     x0, x24
    mov     x16, #SYS_CLOSE
    svc     #0x80
    mov     x0, x20
    bl      _um_strlen
    mov     x23, x0
    cbz     x23, Lauto_pgo_fail
    sub     x9, x23, #1
    ldrb    w10, [x20, x9]
    cmp     w10, #'/'
    b.eq    Lauto_pgo_check
    mov     w10, #'/'
    strb    w10, [x20, x23]
    add     x23, x23, #1
Lauto_pgo_check:
    add     x9, x23, x22
    add     x9, x9, #7
    cmp     x9, #4096
    b.hi    Lauto_pgo_fail
    mov     x24, #0
Lauto_pgo_copy:
    cmp     x24, x22
    b.hs    Lauto_pgo_suffix
    ldrb    w11, [x19, x24]
    add     x10, x23, x24
    strb    w11, [x20, x10]
    add     x24, x24, #1
    b       Lauto_pgo_copy
Lauto_pgo_suffix:
    add     x10, x23, x22
    mov     w11, #'.'
    strb    w11, [x20, x10]
    add     x10, x10, #1
    mov     w11, #'u'
    strb    w11, [x20, x10]
    add     x10, x10, #1
    mov     w11, #'m'
    strb    w11, [x20, x10]
    add     x10, x10, #1
    mov     w11, #'p'
    strb    w11, [x20, x10]
    add     x10, x10, #1
    mov     w11, #'g'
    strb    w11, [x20, x10]
    add     x10, x10, #1
    mov     w11, #'o'
    strb    w11, [x20, x10]
    add     x10, x10, #1
    strb    wzr, [x20, x10]
    mov     x0, x20
    b       Lauto_pgo_return
Lauto_pgo_close_fail:
    mov     x0, x24
    mov     x16, #SYS_CLOSE
    svc     #0x80
Lauto_pgo_fail:
    mov     x0, #0
Lauto_pgo_return:
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Load the validated sidecar and compute the generated data-section layout.
_c_prepare_runtime_pgo:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    LOAD_ADDR x9, Lc_pgo_runtime_path
    ldr     x0, [x9]
    mov     x1, #8192
    bl      _um_read_file
    cbz     x0, 9f
    cmp     x1, #32
    b.lo    9f
    LOAD_ADDR x9, Lc_pgo_data
    str     x0, [x9]
    LOAD_ADDR x9, Lc_pgo_size
    str     x1, [x9]

    LOAD_ADDR x9, Lc_ir
    ldr     x19, [x9]
    LOAD_ADDR x9, Lc_ir_count
    ldr     x20, [x9]
    mov     x21, #0
    mov     x22, #0
1:
    cmp     x21, x20
    b.hs    4f
    add     x9, x19, x21, lsl #5
    ldr     w10, [x9, #UMIR_OPCODE_OFFSET]
    cmp     w10, #UMIR_LOAD
    b.eq    2f
    cmp     w10, #UMIR_STORE
    b.ne    3f
2:
    ldr     x10, [x9, #UMIR_OPERAND0_OFFSET]
    cmp     x10, x22
    csel    x22, x10, x22, hi
3:
    add     x21, x21, #1
    b       1b
4:
    cmp     x22, #1
    csel    x22, x22, xzr, hs
    cbnz    x22, 5f
    mov     x22, #1
5:
    LOAD_ADDR x9, Lc_max_variable
    str     x22, [x9]
    lsl     x22, x22, #3
    LOAD_ADDR x9, Lc_variable_size
    str     x22, [x9]
    LOAD_ADDR x9, Lc_pgo_offset
    str     x22, [x9]
    LOAD_ADDR x9, Lc_pgo_size
    ldr     x10, [x9]
    add     x22, x22, x10
    LOAD_ADDR x9, Lc_pgo_path_offset
    str     x22, [x9]
    LOAD_ADDR x9, Lc_pgo_runtime_path
    ldr     x0, [x9]
    bl      _um_strlen
    add     x22, x22, x0
    add     x22, x22, #1
    add     x22, x22, #7
    and     x22, x22, #-8
    LOAD_ADDR x9, Lc_data_size
    str     x22, [x9]
    mov     x0, #0
    b       10f
9:
    mov     x0, #1
10:
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Normalize line endings, split physical lines or '~' units, and validate wrappers.
_c_prepare_source:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    LOAD_ADDR x9, Lc_source
    ldr     x19, [x9]
    LOAD_ADDR x9, Lc_source_length
    ldr     x20, [x9]
    cmp     x20, #3
    b.lo    Lprepare_after_bom
    ldrb    w9, [x19]
    cmp     w9, #0xef
    b.ne    Lprepare_after_bom
    ldrb    w9, [x19, #1]
    cmp     w9, #0xbb
    b.ne    Lprepare_after_bom
    ldrb    w9, [x19, #2]
    cmp     w9, #0xbf
    b.ne    Lprepare_after_bom
    add     x19, x19, #3
    sub     x20, x20, #3
Lprepare_after_bom:
    mov     x21, x19                 // read cursor
    add     x22, x19, x20            // input end
    mov     x23, x19                 // write cursor
Lprepare_normalize:
    cmp     x21, x22
    b.hs    Lprepare_normalized
    ldrb    w9, [x21], #1
    cmp     w9, #13
    b.ne    1f
    cmp     x21, x22
    b.hs    1f
    ldrb    w10, [x21]
    cmp     w10, #10
    b.eq    Lprepare_normalize
1:
    strb    w9, [x23], #1
    b       Lprepare_normalize
Lprepare_normalized:
    sub     x20, x23, x19
Lprepare_trim:
    cbz     x20, Lprepare_trimmed
    ldrb    w9, [x19, x20]
    // The byte above is the terminator slot; inspect the preceding byte.
    sub     x10, x20, #1
    ldrb    w9, [x19, x10]
    cmp     w9, #10
    b.eq    1f
    cmp     w9, #13
    b.ne    Lprepare_trimmed
1:
    sub     x20, x20, #1
    b       Lprepare_trim
Lprepare_trimmed:
    strb    wzr, [x19, x20]
    LOAD_ADDR x9, Lc_source
    str     x19, [x9]
    LOAD_ADDR x9, Lc_source_length
    str     x20, [x9]
    cbz     x20, Lprepare_fail

    mov     w24, #10                 // newline delimiter
    mov     x21, #0
Lprepare_find_tilde:
    cmp     x21, x20
    b.hs    Lprepare_count
    ldrb    w9, [x19, x21]
    cmp     w9, #'~'
    b.ne    1f
    mov     w24, #'~'
    b       Lprepare_count
1:
    add     x21, x21, #1
    b       Lprepare_find_tilde

Lprepare_count:
    mov     x22, #1
    mov     x21, #0
1:
    cmp     x21, x20
    b.hs    2f
    ldrb    w9, [x19, x21]
    cmp     w9, w24
    cinc    x22, x22, eq
    add     x21, x21, #1
    b       1b
2:
    lsl     x0, x22, #3
    bl      _um_alloc
    cbz     x0, Lprepare_fail
    mov     x23, x0
    LOAD_ADDR x9, Lc_lines
    str     x23, [x9]
    LOAD_ADDR x9, Lc_line_count
    str     x22, [x9]
    str     x19, [x23]
    mov     x21, #0
    mov     x10, #1
Lprepare_split:
    cmp     x21, x20
    b.hs    Lprepare_validate
    ldrb    w9, [x19, x21]
    cmp     w9, w24
    b.ne    1f
    strb    wzr, [x19, x21]
    add     x11, x19, x21
    add     x11, x11, #1
    str     x11, [x23, x10, lsl #3]
    add     x10, x10, #1
1:
    add     x21, x21, #1
    b       Lprepare_split

Lprepare_validate:
    ldr     x0, [x23]
    LOAD_ADDR x1, Ltok_start
    bl      _um_streq
    cbz     x0, Lprepare_fail
    sub     x10, x22, #1
    ldr     x0, [x23, x10, lsl #3]
    mov     x19, x0
    LOAD_ADDR x1, Ltok_end
    bl      _um_streq
    cbnz    x0, Lprepare_success
    mov     x0, x19
    LOAD_ADDR x1, Ltok_end_legacy
    bl      _um_streq
    cbz     x0, Lprepare_fail
Lprepare_success:
    mov     x0, #0
    b       Lprepare_return
Lprepare_fail:
    bl      _c_fail
    mov     x0, #1
Lprepare_return:
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Append one little-endian ARM64 instruction to the code buffer.
_c_emit32:
    LOAD_ADDR x9, Lc_code_length
    ldr     x10, [x9]
    LOAD_X  x11, CODE_CAPACITY
    add     x12, x10, #4
    cmp     x12, x11
    b.hi    Lemission_fail
    LOAD_ADDR x11, Lc_code
    ldr     x11, [x11]
    str     w0, [x11, x10]
    str     x12, [x9]
    mov     x0, #1
    ret
Lemission_fail:
    b       _c_fail

// Materialize an arbitrary 64-bit immediate. x0=register, x1=value.
_c_emit_move_imm:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    mov     x19, x0
    mov     x20, x1
    mov     x21, #0
Lmove_imm_loop:
    lsr     x22, x20, x21
    and     w22, w22, #0xffff
    cbnz    x21, 1f
    LOAD_W  w0, 0xd2800000
    b       2f
1:
    cbz     w22, Lmove_imm_next
    LOAD_W  w0, 0xf2800000
    lsr     x9, x21, #4
    lsl     w9, w9, #21
    orr     w0, w0, w9
2:
    lsl     w9, w22, #5
    orr     w0, w0, w9
    orr     w0, w0, w19
    bl      _c_emit32
Lmove_imm_next:
    add     x21, x21, #16
    cmp     x21, #64
    b.lo    Lmove_imm_loop
    mov     x0, #1
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Record and emit a line branch or runtime call. x0=kind, x1=target index.
_c_emit_fixup:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    mov     x10, x0
    mov     x11, x1
    LOAD_ADDR x9, Lc_fixup_count
    ldr     x12, [x9]
    LOAD_ADDR x13, Lc_fixups
    ldr     x13, [x13]
    add     x13, x13, x12, lsl #4
    LOAD_ADDR x14, Lc_code_length
    ldr     x14, [x14]
    str     w14, [x13]
    str     w10, [x13, #4]
    str     x11, [x13, #8]
    add     x12, x12, #1
    str     x12, [x9]
    cbnz    x10, 1f
    LOAD_W  w0, 0x14000000
    b       2f
1:
    cmp     x10, #FIX_SKIP
    b.ne    4f
    LOAD_W  w0, 0xb5000000
    b       2f
4:
    cmp     x10, #FIX_SKIP_ZERO
    b.ne    3f
    LOAD_W  w0, 0xb4000000
    b       2f
3:
    LOAD_W  w0, 0x94000000
2:
    bl      _c_emit32
    ldp     x29, x30, [sp], #16
    ret

// Evaluate a constant jump expression. x0=pointer, x1=length; x0=value,x1=valid.
_c_eval_constant:
    mov     x2, #0
    mov     x3, #1
    mov     x4, #0
1:
    cmp     x2, x1
    b.eq    4f
    ldrb    w5, [x0, x2]
    cmp     w5, #'.'
    b.ne    2f
    add     x4, x4, #1
    b       3f
2:
    cmp     w5, #','
    b.ne    5f
    sub     x4, x4, #1
    b       3f
5:
    cmp     w5, #' '
    b.ne    6f
    mul     x3, x3, x4
    mov     x4, #0
3:
    add     x2, x2, #1
    b       1b
4:
    mul     x0, x3, x4
    mov     x1, #1
    ret
6:
    mov     x0, #0
    mov     x1, #0
    ret

// Return the byte after a matching prefix, or zero.
_c_prefix:
    mov     x2, x0
1:
    ldrb    w3, [x1], #1
    cbz     w3, 2f
    ldrb    w4, [x2], #1
    cmp     w3, w4
    b.eq    1b
    mov     x0, #0
    ret
2:
    mov     x0, x2
    ret

// Find the first occurrence of a zero-terminated token.
_c_find_token:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    mov     x19, x0
    mov     x20, x1
1:
    ldrb    w2, [x19]
    cbz     w2, 3f
    mov     x0, x19
    mov     x1, x20
    bl      _c_prefix
    cbnz    x0, 2f
    add     x19, x19, #1
    b       1b
2:
    mov     x0, x19
    b       4f
3:
    mov     x0, #0
4:
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Append one fixed-width Um IR instruction.
// x0=opcode, x1..x3=operands, x4=source line; returns its index or -1.
_c_emit_ir:
    LOAD_ADDR x9, Lc_ir_count
    ldr     x10, [x9]
    LOAD_ADDR x11, Lc_ir_capacity
    ldr     x11, [x11]
    cmp     x10, x11
    b.hs    Lemission_ir_fail
    LOAD_ADDR x11, Lc_ir
    ldr     x11, [x11]
    add     x12, x11, x10, lsl #5
    str     w0, [x12]
    str     w4, [x12, #4]
    str     x1, [x12, #8]
    str     x2, [x12, #16]
    str     x3, [x12, #24]
    add     x13, x10, #1
    str     x13, [x9]
    mov     x0, x10
    ret
Lemission_ir_fail:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    bl      _c_fail
    mov     x0, #-1
    ldp     x29, x30, [sp], #16
    ret

// Lower one additive factor into stack-oriented Um IR.
// A factor always starts with its dot/comma constant and then adds a variable
// and/or input value. x0=bytes, x1=length, x2=source line.
_c_lower_factor_ir:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    str     x25, [sp, #-16]!
    mov     x19, x0
    mov     x20, x1
    mov     x25, x2
    mov     x21, #0
    mov     x22, #0
    mov     x23, #0
    mov     x24, #0
Llower_factor_scan:
    cmp     x21, x20
    b.hs    Llower_factor_emit
    ldrb    w9, [x19, x21]
    cmp     w9, #'.'
    b.ne    1f
    add     x22, x22, #1
    add     x21, x21, #1
    b       Llower_factor_scan
1:
    cmp     w9, #','
    b.ne    2f
    sub     x22, x22, #1
    add     x21, x21, #1
    b       Llower_factor_scan
2:
    sub     x10, x20, x21
    cmp     x10, #3
    b.lo    Llower_factor_fail
    add     x11, x19, x21
    LOAD_ADDR x12, Ltok_var
    ldrb    w13, [x11]
    ldrb    w14, [x12]
    cmp     w13, w14
    b.ne    3f
    ldrb    w13, [x11, #1]
    ldrb    w14, [x12, #1]
    cmp     w13, w14
    b.ne    3f
    ldrb    w13, [x11, #2]
    ldrb    w14, [x12, #2]
    cmp     w13, w14
    b.ne    3f
    add     x23, x23, #1
    add     x21, x21, #3
    b       Llower_factor_scan
3:
    cmp     x10, #4
    b.lo    Llower_factor_fail
    LOAD_ADDR x12, Ltok_input
    ldr     w13, [x11]
    ldr     w14, [x12]
    cmp     w13, w14
    b.ne    Llower_factor_fail
    mov     x24, #1
    add     x21, x21, #4
    b       Llower_factor_scan

Llower_factor_emit:
    // Canonical postfix order puts dynamic values first and the adjustment
    // constant last. This exposes ADD_CONST and removes synthetic zero adds.
    mov     x21, #0                 // factor already has a stack value
    cbz     x23, 4f
    mov     x0, #UMIR_LOAD
    mov     x1, x23
    mov     x2, #0
    mov     x3, #0
    mov     x4, x25
    bl      _c_emit_ir
    cmn     x0, #1
    b.eq    Llower_factor_return_fail
    mov     x21, #1
4:
    cbz     x24, 6f
    mov     x0, #UMIR_READ
    mov     x1, #0
    mov     x2, #0
    mov     x3, #0
    mov     x4, x25
    bl      _c_emit_ir
    cmn     x0, #1
    b.eq    Llower_factor_return_fail
    cbz     x21, 5f
    mov     x0, #UMIR_ADD
    mov     x1, #0
    mov     x2, #0
    mov     x3, #0
    mov     x4, x25
    bl      _c_emit_ir
    cmn     x0, #1
    b.eq    Llower_factor_return_fail
5:
    mov     x21, #1
6:
    cbnz    x22, 7f
    cbnz    x21, Llower_factor_success
7:
    mov     x0, #UMIR_CONST
    mov     x1, x22
    mov     x2, #0
    mov     x3, #0
    mov     x4, x25
    bl      _c_emit_ir
    cmn     x0, #1
    b.eq    Llower_factor_return_fail
    cbz     x21, Llower_factor_success
    mov     x0, #UMIR_ADD
    mov     x1, #0
    mov     x2, #0
    mov     x3, #0
    mov     x4, x25
    bl      _c_emit_ir
    cmn     x0, #1
    b.eq    Llower_factor_return_fail
Llower_factor_success:
    mov     x0, #1
    b       Llower_factor_return
Llower_factor_fail:
    mov     x0, x25
    bl      _c_fail_at_line
Llower_factor_return_fail:
    mov     x0, #0
Llower_factor_return:
    ldr     x25, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Lower a space-separated multiplication expression into Um IR.
_c_lower_expression_ir:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    mov     x19, x0
    mov     x20, x1
    mov     x24, x2
    mov     x21, #0
    mov     x22, #0
    mov     x23, #0
Llower_expression_loop:
    cmp     x22, x20
    b.eq    Llower_expression_factor
    ldrb    w9, [x19, x22]
    cmp     w9, #' '
    b.eq    Llower_expression_factor
    add     x22, x22, #1
    b       Llower_expression_loop
Llower_expression_factor:
    add     x0, x19, x21
    sub     x1, x22, x21
    mov     x2, x24
    bl      _c_lower_factor_ir
    cbz     x0, Llower_expression_fail
    cbz     x23, 1f
    mov     x0, #UMIR_MUL
    mov     x1, #0
    mov     x2, #0
    mov     x3, #0
    mov     x4, x24
    bl      _c_emit_ir
    cmn     x0, #1
    b.eq    Llower_expression_fail
1:
    add     x23, x23, #1
    cmp     x22, x20
    b.eq    Llower_expression_success
    add     x22, x22, #1
    mov     x21, x22
    b       Llower_expression_loop
Llower_expression_success:
    mov     x0, #1
    b       Llower_expression_return
Llower_expression_fail:
    mov     x0, #0
Llower_expression_return:
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Lower one complete source operation. Nested conditionals become a linear
// UMIR_SKIP_NONZERO followed by their nested operation.
_c_lower_operation:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    stp     x25, x26, [sp, #-16]!
    mov     x19, x0
    mov     x20, x1
    mov     x21, x2
    cmp     x21, #64
    b.hi    Llower_operation_fail
    ldrb    w9, [x19]
    cbz     w9, Llower_operation_success
    mov     x0, x19
    bl      _um_strlen
    mov     x22, x0

    mov     x0, x19
    LOAD_ADDR x1, Ltok_start
    bl      _um_streq
    cbnz    x0, Llower_operation_success
    mov     x0, x19
    LOAD_ADDR x1, Ltok_end
    bl      _um_streq
    cbnz    x0, Llower_operation_end
    mov     x0, x19
    LOAD_ADDR x1, Ltok_end_legacy
    bl      _um_streq
    cbnz    x0, Llower_operation_end

    mov     x0, x19
    LOAD_ADDR x1, Ltok_if
    bl      _c_prefix
    cbz     x0, Llower_operation_exit
    mov     x23, x0
    mov     x24, #0
    mov     x9, x23
1:
    ldrb    w10, [x9]
    cbz     w10, 2f
    cmp     w10, #'?'
    csel    x24, x9, x24, eq
    add     x9, x9, #1
    b       1b
2:
    cbz     x24, Llower_operation_fail
    ldrb    w9, [x24, #1]
    cbz     w9, Llower_operation_fail
    mov     x0, x23
    sub     x1, x24, x23
    mov     x2, x20
    bl      _c_lower_expression_ir
    cbz     x0, Llower_operation_fail
    mov     x0, #UMIR_SKIP_NONZERO
    mov     x1, #0
    mov     x2, #0
    mov     x3, #0
    mov     x4, x20
    bl      _c_emit_ir
    cmn     x0, #1
    b.eq    Llower_operation_fail
    mov     x25, x0
    add     x0, x24, #1
    mov     x1, x20
    add     x2, x21, #1
    bl      _c_lower_operation
    cbz     x0, Llower_operation_fail
    LOAD_ADDR x9, Lc_ir_count
    ldr     x10, [x9]
    LOAD_ADDR x9, Lc_ir
    ldr     x9, [x9]
    add     x9, x9, x25, lsl #5
    str     x10, [x9, #8]
    b       Llower_operation_success

Llower_operation_exit:
    mov     x0, x19
    LOAD_ADDR x1, Ltok_exit
    bl      _c_prefix
    cbz     x0, Llower_operation_legacy_exit
    mov     x23, x0
    mov     x0, x23
    sub     x1, x19, x23
    add     x1, x1, x22
    mov     x2, x20
    bl      _c_lower_expression_ir
    cbz     x0, Llower_operation_fail
    b       Llower_operation_emit_exit

Llower_operation_legacy_exit:
    mov     x0, x19
    LOAD_ADDR x1, Ltok_exit_stem
    bl      _c_prefix
    cbz     x0, Llower_operation_jump
    sub     x10, x22, #1
    ldrb    w9, [x19, x10]
    cmp     w9, #'!'
    b.ne    Llower_operation_jump
    mov     x23, x0
    mov     x0, x23
    sub     x1, x19, x23
    add     x1, x1, x22
    sub     x1, x1, #1
    mov     x2, x20
    bl      _c_lower_expression_ir
    cbz     x0, Llower_operation_fail
Llower_operation_emit_exit:
    mov     x0, #UMIR_EXIT
    mov     x1, #0
    mov     x2, #0
    mov     x3, #0
    mov     x4, x20
    bl      _c_emit_ir
    cmn     x0, #1
    b.eq    Llower_operation_fail
    b       Llower_operation_success

Llower_operation_jump:
    mov     x0, x19
    LOAD_ADDR x1, Ltok_jump
    bl      _c_prefix
    cbz     x0, Llower_operation_io
    mov     x23, x0
    sub     x1, x19, x23
    add     x1, x1, x22
    mov     x0, x23
    bl      _c_eval_constant
    cbz     x1, Llower_operation_fail
    cbz     x0, Llower_operation_fail
    LOAD_ADDR x9, Lc_line_count
    ldr     x10, [x9]
    cmp     x0, x10
    b.hi    Llower_operation_fail
    sub     x1, x0, #1
    mov     x0, #UMIR_JUMP
    mov     x2, #0
    mov     x3, #0
    mov     x4, x20
    bl      _c_emit_ir
    cmn     x0, #1
    b.eq    Llower_operation_fail
    b       Llower_operation_success

Llower_operation_io:
    mov     x0, x19
    LOAD_ADDR x1, Ltok_io
    bl      _c_prefix
    cbz     x0, Llower_operation_assignment
    mov     x23, x0
    sub     x10, x22, #1
    ldrb    w9, [x19, x10]
    cmp     w9, #'!'
    b.ne    Llower_operation_char
    mov     x0, x23
    sub     x1, x19, x23
    add     x1, x1, x22
    sub     x1, x1, #1
    mov     x2, x20
    bl      _c_lower_expression_ir
    cbz     x0, Llower_operation_fail
    mov     x0, #UMIR_PRINT_INT
    b       Llower_operation_emit_io

Llower_operation_char:
    subs    x10, x22, #3
    b.mi    Llower_operation_assignment
    add     x11, x19, x10
    LOAD_ADDR x12, Ltok_char_end
    ldrb    w13, [x11]
    ldrb    w14, [x12]
    cmp     w13, w14
    b.ne    Llower_operation_assignment
    ldrb    w13, [x11, #1]
    ldrb    w14, [x12, #1]
    cmp     w13, w14
    b.ne    Llower_operation_assignment
    ldrb    w13, [x11, #2]
    ldrb    w14, [x12, #2]
    cmp     w13, w14
    b.ne    Llower_operation_assignment
    sub     x1, x11, x23
    cbnz    x1, 3f
    mov     x0, #UMIR_CONST
    mov     x1, #10
    mov     x2, #0
    mov     x3, #0
    mov     x4, x20
    bl      _c_emit_ir
    cmn     x0, #1
    b.eq    Llower_operation_fail
    b       4f
3:
    mov     x0, x23
    mov     x2, x20
    bl      _c_lower_expression_ir
    cbz     x0, Llower_operation_fail
4:
    mov     x0, #UMIR_PRINT_CHAR
Llower_operation_emit_io:
    mov     x1, #0
    mov     x2, #0
    mov     x3, #0
    mov     x4, x20
    bl      _c_emit_ir
    cmn     x0, #1
    b.eq    Llower_operation_fail
    b       Llower_operation_success

Llower_operation_assignment:
    mov     x0, x19
    LOAD_ADDR x1, Ltok_assign
    bl      _c_find_token
    cbz     x0, Llower_operation_fail
    mov     x23, x0
    mov     x24, x19
    mov     x25, #0
Llower_assignment_prefix:
    cmp     x24, x23
    b.hs    Llower_assignment_expression
    sub     x10, x23, x24
    cmp     x10, #3
    b.lo    Llower_operation_fail
    LOAD_ADDR x11, Ltok_var
    ldrb    w12, [x24]
    ldrb    w13, [x11]
    cmp     w12, w13
    b.ne    Llower_operation_fail
    ldrb    w12, [x24, #1]
    ldrb    w13, [x11, #1]
    cmp     w12, w13
    b.ne    Llower_operation_fail
    ldrb    w12, [x24, #2]
    ldrb    w13, [x11, #2]
    cmp     w12, w13
    b.ne    Llower_operation_fail
    add     x24, x24, #3
    add     x25, x25, #1
    b       Llower_assignment_prefix
Llower_assignment_expression:
    add     x23, x23, #3
    mov     x0, x23
    sub     x1, x19, x23
    add     x1, x1, x22
    mov     x2, x20
    bl      _c_lower_expression_ir
    cbz     x0, Llower_operation_fail
    add     x1, x25, #1
    mov     x0, #UMIR_STORE
    mov     x2, #0
    mov     x3, #0
    mov     x4, x20
    bl      _c_emit_ir
    cmn     x0, #1
    b.eq    Llower_operation_fail
    b       Llower_operation_success

Llower_operation_end:
    mov     x0, #UMIR_CONST
    mov     x1, #0
    mov     x2, #0
    mov     x3, #0
    mov     x4, x20
    bl      _c_emit_ir
    cmn     x0, #1
    b.eq    Llower_operation_fail
    mov     x0, #UMIR_EXIT
    mov     x1, #0
    mov     x2, #0
    mov     x3, #0
    mov     x4, x20
    bl      _c_emit_ir
    cmn     x0, #1
    b.eq    Llower_operation_fail
Llower_operation_success:
    mov     x0, #1
    b       Llower_operation_return
Llower_operation_fail:
    mov     x0, x20
    bl      _c_fail_at_line
    mov     x0, #0
Llower_operation_return:
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// The generated value stack keeps its four hottest values in x9-x12.  Cache
// slots are ordered bottom-to-top, while older values remain in 16-byte stack
// slots.  Calls and control-flow merge points materialize a canonical stack.
_c_emit_cache_push_slot:
    LOAD_W  w9, 0xf81f0fe9          // str x9, [sp, #-16]!
    add     w0, w9, w0
    b       _c_emit32

_c_emit_cache_pop_slot:
    LOAD_W  w9, 0xf84107e9          // ldr x9, [sp], #16
    add     w0, w9, w0
    b       _c_emit32

// x0=source slot, x1=destination slot.
_c_emit_cache_move_slot:
    add     w9, w0, #9
    add     w10, w1, #9
    LOAD_W  w0, 0xaa0003e0          // mov xD, xS
    orr     w0, w0, w9, lsl #16
    orr     w0, w0, w10
    b       _c_emit32

_c_cache_prepare_producer:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    cmp     x28, #4
    b.lo    1f
    mov     x0, #0
    bl      _c_emit_cache_push_slot
    mov     x0, #1
    mov     x1, #0
    bl      _c_emit_cache_move_slot
    mov     x0, #2
    mov     x1, #1
    bl      _c_emit_cache_move_slot
    mov     x0, #3
    mov     x1, #2
    bl      _c_emit_cache_move_slot
    mov     x0, #3
    b       2f
1:
    mov     x0, x28
    add     x28, x28, #1
2:
    ldp     x29, x30, [sp], #16
    ret

_c_cache_ensure_one:
    cbnz    x28, 1f
    stp     x29, x30, [sp, #-16]!
    mov     x0, #0
    bl      _c_emit_cache_pop_slot
    mov     x28, #1
    ldp     x29, x30, [sp], #16
1:
    ret

_c_cache_ensure_two:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    bl      _c_cache_ensure_one
    cmp     x28, #2
    b.hs    1f
    mov     x0, #0
    mov     x1, #1
    bl      _c_emit_cache_move_slot
    mov     x0, #0
    bl      _c_emit_cache_pop_slot
    mov     x28, #2
1:
    ldp     x29, x30, [sp], #16
    ret

_c_cache_flush:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    mov     x19, #0
1:
    cmp     x19, x28
    b.hs    2f
    mov     x0, x19
    bl      _c_emit_cache_push_slot
    add     x19, x19, #1
    b       1b
2:
    mov     x28, #0
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Spill cached values below the consumed top and return its slot in x0.
_c_cache_consume_top:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    bl      _c_cache_ensure_one
    sub     x20, x28, #1
    mov     x19, #0
1:
    cmp     x19, x20
    b.hs    2f
    mov     x0, x19
    bl      _c_emit_cache_push_slot
    add     x19, x19, #1
    b       1b
2:
    mov     x0, x20
    mov     x28, #0
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Move between generated x0 and one cache slot.
_c_emit_x0_to_cache_slot:
    add     w9, w0, #9
    LOAD_W  w0, 0xaa0003e0
    orr     w0, w0, w9
    b       _c_emit32

_c_emit_cache_slot_to_x0:
    add     w9, w0, #9
    LOAD_W  w0, 0xaa0003e0
    orr     w0, w0, w9, lsl #16
    b       _c_emit32

// x0=one-based variable, x1=cache slot.
_c_emit_load_variable_slot:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    mov     x19, x0
    add     x20, x1, #9
    LOAD_ADDR x10, Lc_max_variable
    ldr     x11, [x10]
    cmp     x19, x11
    csel    x11, x19, x11, hi
    str     x11, [x10]
    mov     x0, x19
    bl      _um_lookup_promoted_variable
    cbz     x0, Lemit_load_variable_memory
    LOAD_W  w9, 0xaa0003e0          // mov xCache, xPromoted
    orr     w9, w9, w0, lsl #16
    orr     w0, w9, w20
    bl      _c_emit32
    b       Lemit_load_variable_return
Lemit_load_variable_memory:
    sub     x12, x19, #1
    cmp     x12, #4095
    b.hi    Lemit_load_variable_wide
    LOAD_W  w0, 0xf9400260          // ldr xT, [x19, #scaled-offset]
    lsl     w12, w12, #10
    orr     w0, w0, w12
    orr     w0, w0, w20
    bl      _c_emit32
    b       Lemit_load_variable_return
Lemit_load_variable_wide:
    lsl     x1, x12, #3
    mov     x0, #16
    bl      _c_emit_move_imm
    LOAD_W  w0, 0xf8706a60          // ldr xT, [x19, x16]
    orr     w0, w0, w20
    bl      _c_emit32
Lemit_load_variable_return:
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

_c_emit_store_variable_slot:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    mov     x19, x0
    add     x20, x1, #9
    LOAD_ADDR x10, Lc_max_variable
    ldr     x11, [x10]
    cmp     x19, x11
    csel    x11, x19, x11, hi
    str     x11, [x10]
    mov     x0, x19
    bl      _um_lookup_promoted_variable
    cbz     x0, Lemit_store_variable_memory
    LOAD_W  w9, 0xaa0003e0          // mov xPromoted, xCache
    orr     w9, w9, w20, lsl #16
    orr     w0, w9, w0
    bl      _c_emit32
    b       Lemit_store_variable_return
Lemit_store_variable_memory:
    sub     x12, x19, #1
    cmp     x12, #4095
    b.hi    Lemit_store_variable_wide
    LOAD_W  w0, 0xf9000260          // str xT, [x19, #scaled-offset]
    lsl     w12, w12, #10
    orr     w0, w0, w12
    orr     w0, w0, w20
    bl      _c_emit32
    b       Lemit_store_variable_return
Lemit_store_variable_wide:
    lsl     x1, x12, #3
    mov     x0, #16
    bl      _c_emit_move_imm
    LOAD_W  w0, 0xf8306a60          // str xT, [x19, x16]
    orr     w0, w0, w20
    bl      _c_emit32
Lemit_store_variable_return:
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// x0=cache slot, x1=constant.
_c_emit_add_const_slot:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    add     x19, x0, #9
    mov     x20, x1
    tbnz    x20, #63, 1f
    cmp     x20, #4095
    b.hi    2f
    LOAD_W  w0, 0x91000000
    lsl     w9, w20, #10
    orr     w0, w0, w9
    orr     w0, w0, w19, lsl #5
    orr     w0, w0, w19
    bl      _c_emit32
    b       3f
1:
    neg     x10, x20
    cmp     x10, #4095
    b.hi    2f
    LOAD_W  w0, 0xd1000000
    lsl     w9, w10, #10
    orr     w0, w0, w9
    orr     w0, w0, w19, lsl #5
    orr     w0, w0, w19
    bl      _c_emit32
    b       3f
2:
    mov     x0, #16
    mov     x1, x20
    bl      _c_emit_move_imm
    LOAD_W  w0, 0x8b000000
    mov     w9, #16
    orr     w0, w0, w9, lsl #16
    orr     w0, w0, w19, lsl #5
    orr     w0, w0, w19
    bl      _c_emit32
3:
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

_c_emit_mul_const_slot:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    add     x19, x0, #9
    mov     x20, x1
    mov     x0, #16
    mov     x1, x20
    bl      _c_emit_move_imm
    LOAD_W  w0, 0x9b007c00
    mov     w9, #16
    orr     w0, w0, w9, lsl #16
    orr     w0, w0, w19, lsl #5
    orr     w0, w0, w19
    bl      _c_emit32
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Emit one edge-counter increment. x0 is a one-based UMPGO edge marker.
_c_emit_pgo_increment:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    cbz     x0, 1f
    sub     x19, x0, #1
    lsl     x19, x19, #4
    add     x19, x19, #40
    LOAD_ADDR x9, Lc_pgo_offset
    ldr     x10, [x9]
    add     x19, x19, x10
    mov     x0, #16
    mov     x1, x19
    bl      _c_emit_move_imm
    LOAD_W  w0, 0xf8706a71          // ldr x17, [x19, x16]
    bl      _c_emit32
    LOAD_W  w0, 0x91000631          // add x17, x17, #1
    bl      _c_emit32
    LOAD_W  w0, 0xf8306a71          // str x17, [x19, x16]
    bl      _c_emit32
1:
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Generate ARM64 machine code from Um IR with a four-register value-stack
// cache.  Control-flow targets and runtime-call boundaries use canonical stack
// state, so allocation never changes Um IR semantics.
_c_codegen_ir:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    stp     x25, x26, [sp, #-16]!
    stp     x27, x28, [sp, #-16]!

    LOAD_ADDR x9, Lc_ir
    ldr     x19, [x9]
    LOAD_ADDR x9, Lc_ir_count
    ldr     x20, [x9]
    LOAD_ADDR x9, Lc_ir_offsets
    ldr     x21, [x9]
    mov     x28, #0

    // Reuse the empty native-offset map as a target bitmap until each entry is
    // assigned.  Forward and backward edges therefore share one stack form.
    mov     x9, #0
Lcodegen_clear_targets:
    cmp     x9, x20
    b.hi    Lcodegen_mark_targets
    str     xzr, [x21, x9, lsl #3]
    add     x9, x9, #1
    b       Lcodegen_clear_targets
Lcodegen_mark_targets:
    mov     x9, #1
    str     x9, [x21]
    mov     x24, #0
Lcodegen_target_loop:
    cmp     x24, x20
    b.hs    Lcodegen_targets_done
    add     x25, x19, x24, lsl #5
    ldr     w26, [x25]
    cmp     w26, #UMIR_JUMP
    b.ne    1f
    ldr     x9, [x25, #8]
    LOAD_ADDR x10, Lc_line_ir
    ldr     x10, [x10]
    ldr     x9, [x10, x9, lsl #3]
    b       4f
1:
    cmp     w26, #UMIR_JUMP_IR
    b.eq    3f
    cmp     w26, #UMIR_SKIP_NONZERO
    b.eq    3f
    cmp     w26, #UMIR_SKIP_ZERO
    b.ne    5f
3:
    ldr     x9, [x25, #8]
4:
    cmp     x9, x20
    b.hi    5f
    mov     x10, #1
    str     x10, [x21, x9, lsl #3]
5:
    add     x24, x24, #1
    b       Lcodegen_target_loop
Lcodegen_targets_done:

    // Materialize __DATA,__data through standard PAGE21/PAGEOFF12 relocations.
    LOAD_W  w0, 0x90000013
    bl      _c_emit32
    LOAD_W  w0, 0x91000273
    bl      _c_emit32

    // Promoted globals begin with the same zero value as the data tape.
    LOAD_ADDR x9, _um_regalloc_count
    ldr     x24, [x9]
    mov     x25, #0
Lcodegen_clear_promoted:
    cmp     x25, x24
    b.hs    Lcodegen_promoted_ready
    add     w10, w25, #20
    LOAD_W  w0, 0xaa1f03e0          // mov xPromoted, xzr
    orr     w0, w0, w10
    bl      _c_emit32
    add     x25, x25, #1
    b       Lcodegen_clear_promoted
Lcodegen_promoted_ready:

    mov     x22, #0
Lcodegen_ir_loop:
    cmp     x22, x20
    b.hs    Lcodegen_ir_done
    ldr     x9, [x21, x22, lsl #3]
    cbz     x9, 1f
    bl      _c_cache_flush
1:
    LOAD_ADDR x9, Lc_code_length
    ldr     x10, [x9]
    str     x10, [x21, x22, lsl #3]
    add     x27, x19, x22, lsl #5
    ldr     w23, [x27]
    cbz     w23, Lcodegen_ir_next
    cmp     w23, #UMIR_SKIP_NONZERO
    b.eq    1f
    cmp     w23, #UMIR_SKIP_ZERO
    b.eq    1f
    ldr     x0, [x27, #UMIR_PGO_EDGE0_OFFSET]
    bl      _c_emit_pgo_increment
1:
    cmp     w23, #UMIR_CONST
    b.ne    Lcodegen_ir_load
    bl      _c_cache_prepare_producer
    add     x0, x0, #9
    ldr     x1, [x27, #8]
    bl      _c_emit_move_imm
    b       Lcodegen_ir_next

Lcodegen_ir_load:
    cmp     w23, #UMIR_LOAD
    b.ne    Lcodegen_ir_read
    ldr     x0, [x27, #8]
    bl      _c_cache_prepare_producer
    mov     x1, x0
    ldr     x0, [x27, #8]
    bl      _c_emit_load_variable_slot
    b       Lcodegen_ir_next

Lcodegen_ir_read:
    cmp     w23, #UMIR_READ
    b.ne    Lcodegen_ir_add
    bl      _c_cache_flush
    mov     x0, #FIX_READ
    mov     x1, #0
    bl      _c_emit_fixup
    bl      _c_cache_prepare_producer
    bl      _c_emit_x0_to_cache_slot
    b       Lcodegen_ir_next

Lcodegen_ir_add:
    cmp     w23, #UMIR_ADD
    b.ne    Lcodegen_ir_mul
    bl      _c_cache_ensure_two
    sub     w9, w28, #2
    add     w9, w9, #9
    sub     w10, w28, #1
    add     w10, w10, #9
    LOAD_W  w0, 0x8b000000          // add xLower, xLower, xTop
    orr     w0, w0, w10, lsl #16
    orr     w0, w0, w9, lsl #5
    orr     w0, w0, w9
    bl      _c_emit32
    sub     x28, x28, #1
    b       Lcodegen_ir_next

Lcodegen_ir_mul:
    cmp     w23, #UMIR_MUL
    b.ne    Lcodegen_ir_store
    bl      _c_cache_ensure_two
    sub     w9, w28, #2
    add     w9, w9, #9
    sub     w10, w28, #1
    add     w10, w10, #9
    LOAD_W  w0, 0x9b007c00          // mul xLower, xLower, xTop
    orr     w0, w0, w10, lsl #16
    orr     w0, w0, w9, lsl #5
    orr     w0, w0, w9
    bl      _c_emit32
    sub     x28, x28, #1
    b       Lcodegen_ir_next

Lcodegen_ir_store:
    cmp     w23, #UMIR_STORE
    b.ne    Lcodegen_ir_print_int
    bl      _c_cache_ensure_one
    sub     x1, x28, #1
    ldr     x0, [x27, #8]
    bl      _c_emit_store_variable_slot
    sub     x28, x28, #1
    b       Lcodegen_ir_next

Lcodegen_ir_print_int:
    cmp     w23, #UMIR_PRINT_INT
    b.ne    Lcodegen_ir_print_char
    bl      _c_cache_consume_top
    bl      _c_emit_cache_slot_to_x0
    mov     x0, #FIX_PRINT_INT
    mov     x1, #0
    bl      _c_emit_fixup
    b       Lcodegen_ir_next

Lcodegen_ir_print_char:
    cmp     w23, #UMIR_PRINT_CHAR
    b.ne    Lcodegen_ir_jump
    bl      _c_cache_consume_top
    bl      _c_emit_cache_slot_to_x0
    mov     x0, #FIX_PRINT_CHAR
    mov     x1, #0
    bl      _c_emit_fixup
    b       Lcodegen_ir_next

Lcodegen_ir_jump:
    cmp     w23, #UMIR_JUMP
    b.ne    Lcodegen_ir_jump_ir
    bl      _c_cache_flush
    ldr     x9, [x27, #8]
    LOAD_ADDR x10, Lc_line_ir
    ldr     x10, [x10]
    ldr     x1, [x10, x9, lsl #3]
    mov     x0, #FIX_IR
    bl      _c_emit_fixup
    b       Lcodegen_ir_next

Lcodegen_ir_jump_ir:
    cmp     w23, #UMIR_JUMP_IR
    b.ne    Lcodegen_ir_skip
    bl      _c_cache_flush
    mov     x0, #FIX_IR
    ldr     x1, [x27, #8]
    bl      _c_emit_fixup
    b       Lcodegen_ir_next

Lcodegen_ir_skip:
    cmp     w23, #UMIR_SKIP_NONZERO
    b.ne    Lcodegen_ir_skip_zero
    bl      _c_cache_consume_top
    add     x23, x0, #9
    ldr     x25, [x27, #UMIR_PGO_EDGE0_OFFSET]
    ldr     x26, [x27, #UMIR_PGO_EDGE1_OFFSET]
    LOAD_ADDR x9, Lc_code_length
    ldr     x24, [x9]
    LOAD_W  w0, 0xb4000000          // cbz xCache, local fallthrough counter
    orr     w0, w0, w23
    bl      _c_emit32
    mov     x0, x25
    bl      _c_emit_pgo_increment
    mov     x0, #FIX_IR
    ldr     x1, [x27, #8]
    bl      _c_emit_fixup
    mov     x0, x24
    LOAD_ADDR x9, Lc_code_length
    ldr     x1, [x9]
    bl      _c_patch_conditional
    mov     x0, x26
    bl      _c_emit_pgo_increment
    b       Lcodegen_ir_next

Lcodegen_ir_skip_zero:
    cmp     w23, #UMIR_SKIP_ZERO
    b.ne    Lcodegen_ir_exit
    bl      _c_cache_consume_top
    add     x23, x0, #9
    ldr     x25, [x27, #UMIR_PGO_EDGE0_OFFSET]
    ldr     x26, [x27, #UMIR_PGO_EDGE1_OFFSET]
    LOAD_ADDR x9, Lc_code_length
    ldr     x24, [x9]
    LOAD_W  w0, 0xb5000000          // cbnz xCache, local fallthrough counter
    orr     w0, w0, w23
    bl      _c_emit32
    mov     x0, x25
    bl      _c_emit_pgo_increment
    mov     x0, #FIX_IR
    ldr     x1, [x27, #8]
    bl      _c_emit_fixup
    mov     x0, x24
    LOAD_ADDR x9, Lc_code_length
    ldr     x1, [x9]
    bl      _c_patch_conditional
    mov     x0, x26
    bl      _c_emit_pgo_increment
    b       Lcodegen_ir_next

Lcodegen_ir_exit:
    cmp     w23, #UMIR_EXIT
    b.ne    Lcodegen_ir_drop
    bl      _c_cache_consume_top
    bl      _c_emit_cache_slot_to_x0
    LOAD_W  w0, 0xaa1303e1          // mov x1, x19
    bl      _c_emit32
    mov     x0, #2
    LOAD_ADDR x9, Lc_pgo_offset
    ldr     x1, [x9]
    bl      _c_emit_move_imm
    mov     x0, #3
    LOAD_ADDR x9, Lc_pgo_size
    ldr     x1, [x9]
    bl      _c_emit_move_imm
    mov     x0, #4
    LOAD_ADDR x9, Lc_pgo_path_offset
    ldr     x1, [x9]
    bl      _c_emit_move_imm
    mov     x0, #FIX_EXIT
    mov     x1, #0
    bl      _c_emit_fixup
    b       Lcodegen_ir_next

Lcodegen_ir_drop:
    cmp     w23, #UMIR_DROP
    b.ne    Lcodegen_ir_neg
    cbz     x28, 1f
    sub     x28, x28, #1
    b       Lcodegen_ir_next
1:
    LOAD_W  w0, 0x910043ff          // add sp, sp, #16
    bl      _c_emit32
    b       Lcodegen_ir_next

Lcodegen_ir_neg:
    cmp     w23, #UMIR_NEG
    b.ne    Lcodegen_ir_shift
    bl      _c_cache_ensure_one
    sub     w9, w28, #1
    add     w9, w9, #9
    LOAD_W  w0, 0xcb0003e0          // neg xCache, xCache
    orr     w0, w0, w9, lsl #16
    orr     w0, w0, w9
    bl      _c_emit32
    b       Lcodegen_ir_next

Lcodegen_ir_shift:
    cmp     w23, #UMIR_SHL
    b.ne    Lcodegen_ir_zero
    bl      _c_cache_ensure_one
    mov     x0, #16
    ldr     x1, [x27, #8]
    bl      _c_emit_move_imm
    sub     w9, w28, #1
    add     w9, w9, #9
    LOAD_W  w0, 0x9ac02000          // lslv xCache, xCache, x16
    mov     w10, #16
    orr     w0, w0, w10, lsl #16
    orr     w0, w0, w9, lsl #5
    orr     w0, w0, w9
    bl      _c_emit32
    b       Lcodegen_ir_next

Lcodegen_ir_zero:
    cmp     w23, #UMIR_ZERO
    b.ne    Lcodegen_ir_add_const
    bl      _c_cache_ensure_one
    sub     w9, w28, #1
    add     w9, w9, #9
    LOAD_W  w0, 0xaa1f03e0          // mov xCache, xzr
    orr     w0, w0, w9
    bl      _c_emit32
    b       Lcodegen_ir_next

Lcodegen_ir_add_const:
    cmp     w23, #UMIR_ADD_CONST
    b.ne    Lcodegen_ir_mul_const
    bl      _c_cache_ensure_one
    sub     x0, x28, #1
    ldr     x1, [x27, #8]
    bl      _c_emit_add_const_slot
    b       Lcodegen_ir_next

Lcodegen_ir_mul_const:
    cmp     w23, #UMIR_MUL_CONST
    b.ne    Lcodegen_ir_fail
    bl      _c_cache_ensure_one
    sub     x0, x28, #1
    ldr     x1, [x27, #8]
    bl      _c_emit_mul_const_slot
    b       Lcodegen_ir_next

Lcodegen_ir_next:
    LOAD_ADDR x9, Lc_failed
    ldr     x10, [x9]
    cbnz    x10, Lcodegen_ir_return_fail
    add     x22, x22, #1
    b       Lcodegen_ir_loop
Lcodegen_ir_done:
    bl      _c_cache_flush
    LOAD_ADDR x9, Lc_code_length
    ldr     x10, [x9]
    str     x10, [x21, x20, lsl #3]
    mov     x0, #0
    b       Lcodegen_ir_return
Lcodegen_ir_fail:
    bl      _c_fail
Lcodegen_ir_return_fail:
    mov     x0, #1
Lcodegen_ir_return:
    ldp     x27, x28, [sp], #16
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

_c_patch_branch:
    LOAD_ADDR x9, Lc_code
    ldr     x9, [x9]
    add     x10, x9, x0
    sub     x11, x1, x0
    asr     x11, x11, #2
    ldr     w12, [x10]
    LOAD_W  w13, 0xfc000000
    and     w12, w12, w13
    and     w11, w11, #0x03ffffff
    orr     w12, w12, w11
    str     w12, [x10]
    ret

_c_patch_conditional:
    LOAD_ADDR x9, Lc_code
    ldr     x9, [x9]
    add     x10, x9, x0
    sub     x11, x1, x0
    asr     x11, x11, #2
    and     w11, w11, #0x7ffff
    lsl     w11, w11, #5
    ldr     w12, [x10]
    LOAD_W  w13, 0xff00001f
    and     w12, w12, w13
    orr     w12, w12, w11
    str     w12, [x10]
    ret

_c_append_runtime_and_patch:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    LOAD_ADDR x9, Lc_code_length
    ldr     x19, [x9]
    LOAD_ADDR x20, _um_runtime_start
    LOAD_ADDR x21, _um_runtime_end
    sub     x22, x21, x20
    LOAD_ADDR x9, Lc_code
    ldr     x23, [x9]
    add     x0, x23, x19
    mov     x1, x20
    mov     x2, x22
    bl      _um_memcpy
    add     x24, x19, x22
    LOAD_ADDR x9, Lc_code_length
    str     x24, [x9]

    LOAD_ADDR x9, Lc_fixups
    ldr     x20, [x9]
    LOAD_ADDR x9, Lc_fixup_count
    ldr     x21, [x9]
    mov     x22, #0
Lpatch_loop:
    cmp     x22, x21
    b.hs    Lpatch_done
    add     x9, x20, x22, lsl #4
    ldr     w0, [x9]
    ldr     w10, [x9, #4]
    ldr     x11, [x9, #8]
    cbnz    w10, 1f
    LOAD_ADDR x12, Lc_ir_offsets
    ldr     x12, [x12]
    ldr     x1, [x12, x11, lsl #3]
    b       6f
1:
    cmp     w10, #FIX_SKIP
    b.eq    8f
    cmp     w10, #FIX_SKIP_ZERO
    b.ne    7f
8:
    LOAD_ADDR x12, Lc_ir_offsets
    ldr     x12, [x12]
    ldr     x1, [x12, x11, lsl #3]
    bl      _c_patch_conditional
    add     x22, x22, #1
    b       Lpatch_loop
7:
    cmp     w10, #FIX_READ
    b.ne    2f
    LOAD_ADDR x12, _umrt_read_int
    b       5f
2:
    cmp     w10, #FIX_PRINT_INT
    b.ne    3f
    LOAD_ADDR x12, _umrt_print_int
    b       5f
3:
    cmp     w10, #FIX_PRINT_CHAR
    b.ne    4f
    LOAD_ADDR x12, _umrt_print_char
    b       5f
4:
    LOAD_ADDR x12, _umrt_exit
5:
    LOAD_ADDR x13, _um_runtime_start
    sub     x12, x12, x13
    add     x1, x19, x12
6:
    bl      _c_patch_branch
    add     x22, x22, #1
    b       Lpatch_loop
Lpatch_done:
    mov     x0, #0
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Emit the standard two-section Mach-O object expected by the assembly linker.
_c_write_object:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    stp     x21, x22, [sp, #-16]!
    stp     x23, x24, [sp, #-16]!
    stp     x25, x26, [sp, #-16]!
    LOAD_ADDR x9, Lc_code_length
    ldr     x19, [x9]                // text size
    add     x20, x19, #7
    and     x20, x20, #-8            // data section address
    LOAD_ADDR x9, Lc_data_size
    ldr     x21, [x9]                 // variables, profile, and path
    add     x22, x20, x21
    add     x22, x22, #OBJECT_HEADER_SIZE
    add     x22, x22, #7
    and     x22, x22, #-8            // relocation offset
    add     x23, x22, #16            // symbol offset
    add     x24, x23, #32            // string offset
    add     x25, x24, #20            // file size
    mov     x0, x25
    bl      _um_alloc
    cbz     x0, Lobject_fail
    mov     x26, x0

    LOAD_W  w9, MH_MAGIC_64
    str     w9, [x26]
    LOAD_W  w9, CPU_TYPE_ARM64
    str     w9, [x26, #4]
    str     wzr, [x26, #8]
    mov     w9, #MH_OBJECT
    str     w9, [x26, #12]
    mov     w9, #3
    str     w9, [x26, #16]
    mov     w9, #280
    str     w9, [x26, #20]

    mov     w9, #LC_SEGMENT_64
    str     w9, [x26, #32]
    mov     w9, #232
    str     w9, [x26, #36]
    add     x9, x20, x21
    str     x9, [x26, #64]
    mov     x9, #OBJECT_HEADER_SIZE
    str     x9, [x26, #72]
    add     x9, x20, x21
    str     x9, [x26, #80]
    mov     w9, #7
    str     w9, [x26, #88]
    str     w9, [x26, #92]
    mov     w9, #2
    str     w9, [x26, #96]

    add     x0, x26, #104
    LOAD_ADDR x1, Lname_text_pair
    mov     x2, #32
    bl      _um_memcpy
    str     x19, [x26, #144]
    mov     w9, #OBJECT_HEADER_SIZE
    str     w9, [x26, #152]
    mov     w9, #2
    str     w9, [x26, #156]
    str     w22, [x26, #160]
    mov     w9, #2
    str     w9, [x26, #164]
    LOAD_W  w9, S_ATTR_CODE
    str     w9, [x26, #168]

    add     x0, x26, #184
    LOAD_ADDR x1, Lname_data_pair
    mov     x2, #32
    bl      _um_memcpy
    str     x20, [x26, #216]
    str     x21, [x26, #224]
    add     x9, x20, #OBJECT_HEADER_SIZE
    str     w9, [x26, #232]
    mov     w9, #3
    str     w9, [x26, #236]

    mov     w9, #LC_BUILD_VERSION
    str     w9, [x26, #264]
    mov     w9, #24
    str     w9, [x26, #268]
    mov     w9, #PLATFORM_MACOS
    str     w9, [x26, #272]
    LOAD_W  w9, 0x000b0000
    str     w9, [x26, #276]

    mov     w9, #LC_SYMTAB
    str     w9, [x26, #288]
    mov     w9, #24
    str     w9, [x26, #292]
    str     w23, [x26, #296]
    mov     w9, #2
    str     w9, [x26, #300]
    str     w24, [x26, #304]
    mov     w9, #20
    str     w9, [x26, #308]

    add     x0, x26, #OBJECT_HEADER_SIZE
    LOAD_ADDR x1, Lc_code
    ldr     x1, [x1]
    mov     x2, x19
    bl      _um_memcpy

    // Seed the writable data section with a zero-count profile and its path.
    add     x0, x26, #OBJECT_HEADER_SIZE
    add     x0, x0, x20
    LOAD_ADDR x9, Lc_pgo_offset
    ldr     x10, [x9]
    add     x0, x0, x10
    LOAD_ADDR x9, Lc_pgo_data
    ldr     x1, [x9]
    LOAD_ADDR x9, Lc_pgo_size
    ldr     x2, [x9]
    bl      _um_memcpy
    add     x9, x26, #OBJECT_HEADER_SIZE
    add     x9, x9, x20
    LOAD_ADDR x10, Lc_pgo_offset
    ldr     x10, [x10]
    add     x9, x9, x10
    ldr     w10, [x9, #24]
    mov     x11, #0
1:
    cmp     x11, x10
    b.hs    2f
    add     x12, x9, #32
    add     x12, x12, x11, lsl #4
    str     xzr, [x12, #8]
    add     x11, x11, #1
    b       1b
2:
    add     x0, x26, #OBJECT_HEADER_SIZE
    add     x0, x0, x20
    LOAD_ADDR x9, Lc_pgo_path_offset
    ldr     x10, [x9]
    add     x0, x0, x10
    LOAD_ADDR x9, Lc_pgo_runtime_path
    ldr     x1, [x9]
    mov     x0, x1
    bl      _um_strlen
    add     x2, x0, #1
    add     x0, x26, #OBJECT_HEADER_SIZE
    add     x0, x0, x20
    LOAD_ADDR x9, Lc_pgo_path_offset
    ldr     x10, [x9]
    add     x0, x0, x10
    LOAD_ADDR x9, Lc_pgo_runtime_path
    ldr     x1, [x9]
    bl      _um_memcpy

    add     x9, x26, x22
    mov     w10, #4
    str     w10, [x9]
    LOAD_W  w10, RELOC_PAGEOFF_WORD
    str     w10, [x9, #4]
    str     wzr, [x9, #8]
    LOAD_W  w10, RELOC_PAGE21_WORD
    str     w10, [x9, #12]

    add     x9, x26, x23
    mov     w10, #1
    str     w10, [x9]
    mov     w10, #N_EXT_SECT
    strb    w10, [x9, #4]
    mov     w10, #1
    strb    w10, [x9, #5]
    add     x9, x9, #16
    mov     w10, #8
    str     w10, [x9]
    mov     w10, #N_EXT_SECT
    strb    w10, [x9, #4]
    mov     w10, #2
    strb    w10, [x9, #5]
    str     x20, [x9, #8]

    add     x0, x26, x24
    LOAD_ADDR x1, Lobject_strings
    mov     x2, #20
    bl      _um_memcpy
    LOAD_ADDR x9, Lc_output_path
    ldr     x0, [x9]
    mov     x1, x26
    mov     x2, x25
    mov     x3, #420
    bl      _um_write_file
    b       Lobject_return
Lobject_fail:
    bl      _c_fail
    mov     x0, #1
Lobject_return:
    ldp     x25, x26, [sp], #16
    ldp     x23, x24, [sp], #16
    ldp     x21, x22, [sp], #16
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

_c_fail:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    LOAD_ADDR x9, Lc_failed
    ldr     x10, [x9]
    cbnz    x10, 1f
    mov     x10, #1
    str     x10, [x9]
    LOAD_ADDR x0, Lcompile_error_text
    bl      _um_print_error
1:
    mov     x0, #0
    ldp     x29, x30, [sp], #16
    ret

// Report a non-source-specific compiler diagnostic. x0=message.
_c_fail_with_message:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    mov     x19, x0
    LOAD_ADDR x9, Lc_failed
    ldr     x10, [x9]
    cbnz    x10, 1f
    mov     x10, #1
    str     x10, [x9]
    mov     x0, x19
    bl      _um_print_error
1:
    mov     x0, #0
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

// Report a source operation error with its one-based physical line number.
// x0=line number. The first diagnostic wins, matching _c_fail.
_c_fail_at_line:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    stp     x19, x20, [sp, #-16]!
    sub     sp, sp, #64
    mov     x19, x0
    LOAD_ADDR x9, Lc_failed
    ldr     x10, [x9]
    cbnz    x10, Lfail_line_done
    mov     x10, #1
    str     x10, [x9]
    LOAD_ADDR x9, Lc_input_path
    ldr     x0, [x9]
    bl      _um_print_error
    LOAD_ADDR x0, Ldiagnostic_colon
    bl      _um_print_error

    add     x20, sp, #63
    strb    wzr, [x20]
    mov     x10, #10
1:
    udiv    x11, x19, x10
    msub    x12, x11, x10, x19
    add     w12, w12, #'0'
    strb    w12, [x20, #-1]!
    mov     x19, x11
    cbnz    x19, 1b
    mov     x0, x20
    bl      _um_print_error
    LOAD_ADDR x0, Loperation_error_text
    bl      _um_print_error
Lfail_line_done:
    add     sp, sp, #64
    ldp     x19, x20, [sp], #16
    ldp     x29, x30, [sp], #16
    ret

.section __TEXT,__cstring,cstring_literals
Ltok_start:       .asciz "어떻게"
Ltok_end:         .asciz "이 사람이름이냐ㅋㅋ"
Ltok_end_legacy:  .asciz "이 사람이름이냐!"
Ltok_var:         .asciz "어"
Ltok_assign:      .asciz "엄"
Ltok_io:          .asciz "식"
Ltok_char_end:    .asciz "ㅋ"
Ltok_jump:        .asciz "준"
Ltok_if:          .asciz "동탄"
Ltok_exit:        .asciz "화이팅!"
Ltok_exit_stem:   .asciz "화이팅"
Ltok_input:       .asciz "식?"
Lcurrent_directory: .asciz "."
Lcompile_error_text: .asciz "오류: 엄랭 소스가 올바르지 않거나 출력에 실패했습니다.\n"
Lpgo_error_text: .asciz "오류: UMPGO 프로필이 올바르지 않거나 호환되지 않습니다.\n"
Lpgo_template_error_text: .asciz "오류: UMPGO 템플릿을 쓸 수 없습니다.\n"
Ldiagnostic_colon:   .asciz ":"
Loperation_error_text: .asciz ": 오류: 올바르지 않은 엄랭 연산입니다.\n"

.section __TEXT,__const
Lname_text_pair:  .ascii "__text"
                  .zero 10
                  .ascii "__TEXT"
                  .zero 10
Lname_data_pair:  .ascii "__data"
                  .zero 10
                  .ascii "__DATA"
                  .zero 10
Lobject_strings:  .byte 0
                  .asciz "_start"
                  .asciz "_variables"
                  .byte 0

.section __DATA,__data
.p2align 3
Lc_input_path:       .quad 0
Lc_output_path:      .quad 0
Lc_pgo_path:         .quad 0
Lc_pgo_template_path: .quad 0
Lc_pgo_runtime_path: .quad 0
Lc_pgo_data:         .quad 0
Lc_pgo_size:         .quad 0
Lc_variable_size:    .quad 0
Lc_pgo_offset:       .quad 0
Lc_pgo_path_offset:  .quad 0
Lc_data_size:        .quad 0
Lc_source:           .quad 0
Lc_source_length:    .quad 0
Lc_lines:            .quad 0
Lc_line_count:       .quad 0
Lc_line_ir:          .quad 0
Lc_ir:               .quad 0
Lc_ir_count:         .quad 0
Lc_ir_capacity:      .quad 0
Lc_ir_offsets:       .quad 0
Lc_code:             .quad 0
Lc_code_length:      .quad 0
Lc_fixups:           .quad 0
Lc_fixup_count:      .quad 0
Lc_max_variable:     .quad 0
Lc_failed:           .quad 0
