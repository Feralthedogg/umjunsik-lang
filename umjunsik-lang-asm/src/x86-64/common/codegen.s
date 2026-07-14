.include "target.inc"
.include "um_ir.inc"

.equ FIX_IR,          0
.equ FIX_READ,        1
.equ FIX_PRINT_INT,   2
.equ FIX_PRINT_CHAR,  3
.equ FIX_EXIT,        4
.equ FIX_SKIP,        5
.equ FIX_SKIP_ZERO,   6

.equ OBJ_DATA_LOCAL,       -8
.equ OBJ_RELA_TEXT_LOCAL, -16
.ifdef UM_OPENBSD_TARGET
.equ OBJ_PINS_LOCAL,      -24
.equ OBJ_RELA_PINS_LOCAL, -32
.equ OBJ_SYMTAB_LOCAL,    -40
.equ OBJ_STRTAB_LOCAL,    -48
.equ OBJ_SHSTRTAB_LOCAL,  -56
.equ OBJ_SHDR_LOCAL,      -64
.equ OBJ_LENGTH_LOCAL,    -72
.else
.equ OBJ_SYMTAB_LOCAL,    -24
.equ OBJ_STRTAB_LOCAL,    -32
.equ OBJ_SHSTRTAB_LOCAL,  -40
.equ OBJ_SHDR_LOCAL,      -48
.equ OBJ_LENGTH_LOCAL,    -56
.endif

.text
.p2align 4
.globl um_codegen_ir
.globl um_append_runtime_and_patch
.globl um_write_object
.extern um_alloc
.extern um_write_file
.extern um_memcpy
.extern um_runtime_start
.extern umrt_read_int
.extern umrt_print_int
.extern umrt_print_char
.extern umrt_exit
.extern um_runtime_end
.extern lc_output_path
.extern lc_line_ir
.extern lc_ir
.extern lc_ir_count
.extern lc_ir_offsets
.extern lc_code
.extern lc_code_length
.extern lc_code_capacity
.extern lc_runtime_offset
.extern lc_fixups
.extern lc_fixup_count
.extern lc_max_variable
.extern lc_failed
.extern lc_pgo_data
.extern lc_pgo_size
.extern lc_pgo_runtime_path
.extern lc_pgo_offset
.extern lc_pgo_path_offset
.extern lc_data_size
.ifdef UM_OPENBSD_TARGET
.extern um_runtime_syscall_table
.extern um_runtime_syscall_count
.endif

.macro EMIT8 value
    movl    $\value, %edi
    call    emit8
.endm

# Append fixed-width little-endian values to the native code buffer.
emit8:
    movq    lc_code_length(%rip), %rax
    cmpq    lc_code_capacity(%rip), %rax
    jae     Lemit_overflow
    movq    lc_code(%rip), %rcx
    movb    %dil, (%rcx,%rax)
    incq    %rax
    movq    %rax, lc_code_length(%rip)
    ret
emit32:
    movq    lc_code_length(%rip), %rax
    leaq    4(%rax), %rdx
    cmpq    lc_code_capacity(%rip), %rdx
    ja      Lemit_overflow
    movq    lc_code(%rip), %rcx
    movl    %edi, (%rcx,%rax)
    movq    %rdx, lc_code_length(%rip)
    ret
emit64:
    movq    lc_code_length(%rip), %rax
    leaq    8(%rax), %rdx
    cmpq    lc_code_capacity(%rip), %rdx
    ja      Lemit_overflow
    movq    lc_code(%rip), %rcx
    movq    %rdi, (%rcx,%rax)
    movq    %rdx, lc_code_length(%rip)
    ret
Lemit_overflow:
    movq    $1, lc_failed(%rip)
    ret

# EDI=kind, RSI=target, RDX=instruction offset.
record_fixup:
    movq    lc_fixup_count(%rip), %rax
    movq    lc_fixups(%rip), %rcx
    shlq    $4, %rax
    addq    %rax, %rcx
    movl    %edx, 0(%rcx)
    movl    %edi, 4(%rcx)
    movq    %rsi, 8(%rcx)
    incq    lc_fixup_count(%rip)
    ret

# Emit one edge-counter increment. RDI is a one-based UMPGO edge marker.
emit_pgo_increment:
    pushq   %r12
    testq   %rdi, %rdi
    jz      .Lpgo_increment_return
    decq    %rdi
    shlq    $4, %rdi
    addq    $40, %rdi
    addq    lc_pgo_offset(%rip), %rdi
    movq    %rdi, %r12
    EMIT8   0x49
    EMIT8   0xff
    EMIT8   0x87
    movl    %r12d, %edi
    call    emit32
.Lpgo_increment_return:
    popq    %r12
    ret

# Emit CALL rel32 and record a runtime target kind from EDI.
emit_runtime_call:
    subq    $24, %rsp
    movq    %rdi, 0(%rsp)
    movq    lc_code_length(%rip), %rdx
    movq    %rdx, 8(%rsp)
    EMIT8   0xe8
    xorl    %edi, %edi
    call    emit32
    movq    8(%rsp), %rdx
    movq    0(%rsp), %rdi
    xorl    %esi, %esi
    call    record_fixup
    addq    $24, %rsp
    ret

# Lower optimized Um IR to position-independent x86-64 machine code.
um_codegen_ir:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $24, %rsp
    # lea r15,[rip+disp32]; the object attaches PC32 to bytes 3..6.
    EMIT8   0x4c
    EMIT8   0x8d
    EMIT8   0x3d
    xorl    %edi, %edi
    call    emit32
    movq    lc_ir(%rip), %r12
    movq    lc_ir_count(%rip), %r13
    movq    lc_ir_offsets(%rip), %r14
    movq    $0, -48(%rbp)          # generated evaluation-stack depth
    xorq    %r15, %r15
Lcodegen_loop:
    cmpq    %r13, %r15
    jae     Lcodegen_done
    movq    lc_code_length(%rip), %rax
    movq    %rax, (%r14,%r15,8)
    movq    %r15, %rbx
    shlq    $5, %rbx
    addq    %r12, %rbx
    movl    0(%rbx), %eax
    testl   %eax, %eax
    jz      Lcodegen_next
    cmpl    $UMIR_SKIP_NONZERO, %eax
    je      1f
    cmpl    $UMIR_SKIP_ZERO, %eax
    je      1f
    movq    UMIR_PGO_EDGE0_OFFSET(%rbx), %rdi
    call    emit_pgo_increment
    movl    0(%rbx), %eax
1:
    cmpl    $UMIR_CONST, %eax
    je      Lcodegen_const
    cmpl    $UMIR_LOAD, %eax
    je      Lcodegen_load
    cmpl    $UMIR_READ, %eax
    je      Lcodegen_read
    cmpl    $UMIR_ADD, %eax
    je      Lcodegen_add
    cmpl    $UMIR_MUL, %eax
    je      Lcodegen_mul
    cmpl    $UMIR_STORE, %eax
    je      Lcodegen_store
    cmpl    $UMIR_PRINT_INT, %eax
    je      Lcodegen_print_int
    cmpl    $UMIR_PRINT_CHAR, %eax
    je      Lcodegen_print_char
    cmpl    $UMIR_JUMP, %eax
    je      Lcodegen_jump_line
    cmpl    $UMIR_JUMP_IR, %eax
    je      Lcodegen_jump_ir
    cmpl    $UMIR_SKIP_NONZERO, %eax
    je      Lcodegen_skip_nonzero
    cmpl    $UMIR_SKIP_ZERO, %eax
    je      Lcodegen_skip_zero
    cmpl    $UMIR_EXIT, %eax
    je      Lcodegen_exit
    cmpl    $UMIR_DROP, %eax
    je      Lcodegen_drop
    cmpl    $UMIR_NEG, %eax
    je      Lcodegen_neg
    cmpl    $UMIR_SHL, %eax
    je      Lcodegen_shl
    cmpl    $UMIR_ZERO, %eax
    je      Lcodegen_zero
    cmpl    $UMIR_ADD_CONST, %eax
    je      Lcodegen_add_const
    cmpl    $UMIR_MUL_CONST, %eax
    je      Lcodegen_mul_const
    jmp     Lcodegen_fail

Lcodegen_const:
    EMIT8   0x48
    EMIT8   0xb8
    movq    8(%rbx), %rdi
    call    emit64
    EMIT8   0x50
    incq    -48(%rbp)
    jmp     Lcodegen_next
Lcodegen_load:
    movq    8(%rbx), %r11
    cmpq    lc_max_variable(%rip), %r11
    jbe     1f
    movq    %r11, lc_max_variable(%rip)
1:
    decq    %r11
    shlq    $3, %r11
    EMIT8   0x49
    EMIT8   0x8b
    EMIT8   0x87
    movl    %r11d, %edi
    call    emit32
    EMIT8   0x50
    incq    -48(%rbp)
    jmp     Lcodegen_next
Lcodegen_read:
    testq   $1, -48(%rbp)
    jz      1f
    # Keep RSP 16-byte aligned at the generated System V call site.
    EMIT8   0x48
    EMIT8   0x83
    EMIT8   0xec
    EMIT8   0x08
1:
    movl    $FIX_READ, %edi
    call    emit_runtime_call
    testq   $1, -48(%rbp)
    jz      2f
    EMIT8   0x48
    EMIT8   0x83
    EMIT8   0xc4
    EMIT8   0x08
2:
    EMIT8   0x50
    incq    -48(%rbp)
    jmp     Lcodegen_next
Lcodegen_add:
    EMIT8   0x59
    EMIT8   0x58
    EMIT8   0x48
    EMIT8   0x01
    EMIT8   0xc8
    EMIT8   0x50
    decq    -48(%rbp)
    jmp     Lcodegen_next
Lcodegen_mul:
    EMIT8   0x59
    EMIT8   0x58
    EMIT8   0x48
    EMIT8   0x0f
    EMIT8   0xaf
    EMIT8   0xc1
    EMIT8   0x50
    decq    -48(%rbp)
    jmp     Lcodegen_next
Lcodegen_store:
    movq    8(%rbx), %r11
    cmpq    lc_max_variable(%rip), %r11
    jbe     2f
    movq    %r11, lc_max_variable(%rip)
2:
    decq    %r11
    shlq    $3, %r11
    EMIT8   0x58
    EMIT8   0x49
    EMIT8   0x89
    EMIT8   0x87
    movl    %r11d, %edi
    call    emit32
    decq    -48(%rbp)
    jmp     Lcodegen_next
Lcodegen_print_int:
    EMIT8   0x5f
    decq    -48(%rbp)
    testq   $1, -48(%rbp)
    jz      3f
    EMIT8   0x48
    EMIT8   0x83
    EMIT8   0xec
    EMIT8   0x08
3:
    movl    $FIX_PRINT_INT, %edi
    call    emit_runtime_call
    testq   $1, -48(%rbp)
    jz      4f
    EMIT8   0x48
    EMIT8   0x83
    EMIT8   0xc4
    EMIT8   0x08
4:
    jmp     Lcodegen_next
Lcodegen_print_char:
    EMIT8   0x5f
    decq    -48(%rbp)
    testq   $1, -48(%rbp)
    jz      5f
    EMIT8   0x48
    EMIT8   0x83
    EMIT8   0xec
    EMIT8   0x08
5:
    movl    $FIX_PRINT_CHAR, %edi
    call    emit_runtime_call
    testq   $1, -48(%rbp)
    jz      6f
    EMIT8   0x48
    EMIT8   0x83
    EMIT8   0xc4
    EMIT8   0x08
6:
    jmp     Lcodegen_next
Lcodegen_jump_line:
    movq    8(%rbx), %rax
    movq    lc_line_ir(%rip), %rcx
    movq    (%rcx,%rax,8), %rsi
    jmp     Lcodegen_emit_jump
Lcodegen_jump_ir:
    movq    8(%rbx), %rsi
Lcodegen_emit_jump:
    movq    lc_code_length(%rip), %rdx
    pushq   %rdx
    pushq   %rsi
    EMIT8   0xe9
    xorl    %edi, %edi
    call    emit32
    popq    %rsi
    popq    %rdx
    movl    $FIX_IR, %edi
    call    record_fixup
    jmp     Lcodegen_next
Lcodegen_skip_nonzero:
    EMIT8   0x58
    decq    -48(%rbp)
    EMIT8   0x48
    EMIT8   0x85
    EMIT8   0xc0
    movq    lc_code_length(%rip), %rax
    movq    %rax, -56(%rbp)
    EMIT8   0x0f
    EMIT8   0x84
    xorl    %edi, %edi
    call    emit32
    movq    UMIR_PGO_EDGE0_OFFSET(%rbx), %rdi
    call    emit_pgo_increment
    movq    lc_code_length(%rip), %rdx
    movq    %rdx, -64(%rbp)
    EMIT8   0xe9
    xorl    %edi, %edi
    call    emit32
    movq    -64(%rbp), %rdx
    movl    $FIX_IR, %edi
    movq    8(%rbx), %rsi
    call    record_fixup
    movq    lc_code_length(%rip), %rax
    movq    -56(%rbp), %rdx
    leaq    6(%rdx), %rcx
    subq    %rcx, %rax
    movq    lc_code(%rip), %rcx
    movl    %eax, 2(%rcx,%rdx)
    movq    UMIR_PGO_EDGE1_OFFSET(%rbx), %rdi
    call    emit_pgo_increment
    jmp     Lcodegen_next
Lcodegen_skip_zero:
    EMIT8   0x58
    decq    -48(%rbp)
    EMIT8   0x48
    EMIT8   0x85
    EMIT8   0xc0
    movq    lc_code_length(%rip), %rax
    movq    %rax, -56(%rbp)
    EMIT8   0x0f
    EMIT8   0x85
    xorl    %edi, %edi
    call    emit32
    movq    UMIR_PGO_EDGE0_OFFSET(%rbx), %rdi
    call    emit_pgo_increment
    movq    lc_code_length(%rip), %rdx
    movq    %rdx, -64(%rbp)
    EMIT8   0xe9
    xorl    %edi, %edi
    call    emit32
    movq    -64(%rbp), %rdx
    movl    $FIX_IR, %edi
    movq    8(%rbx), %rsi
    call    record_fixup
    movq    lc_code_length(%rip), %rax
    movq    -56(%rbp), %rdx
    leaq    6(%rdx), %rcx
    subq    %rcx, %rax
    movq    lc_code(%rip), %rcx
    movl    %eax, 2(%rcx,%rdx)
    movq    UMIR_PGO_EDGE1_OFFSET(%rbx), %rdi
    call    emit_pgo_increment
    jmp     Lcodegen_next
Lcodegen_exit:
    EMIT8   0x5f
    decq    -48(%rbp)
    testq   $1, -48(%rbp)
    jz      7f
    EMIT8   0x48
    EMIT8   0x83
    EMIT8   0xec
    EMIT8   0x08
7:
    EMIT8   0x4c
    EMIT8   0x89
    EMIT8   0xfe
    EMIT8   0xba
    movq    lc_pgo_offset(%rip), %rdi
    call    emit32
    EMIT8   0xb9
    movq    lc_pgo_size(%rip), %rdi
    call    emit32
    EMIT8   0x41
    EMIT8   0xb8
    movq    lc_pgo_path_offset(%rip), %rdi
    call    emit32
    movl    $FIX_EXIT, %edi
    call    emit_runtime_call
    jmp     Lcodegen_next
Lcodegen_drop:
    EMIT8   0x48
    EMIT8   0x83
    EMIT8   0xc4
    EMIT8   0x08
    decq    -48(%rbp)
    jmp     Lcodegen_next
Lcodegen_neg:
    EMIT8   0x48
    EMIT8   0xf7
    EMIT8   0x1c
    EMIT8   0x24
    jmp     Lcodegen_next
Lcodegen_shl:
    EMIT8   0x48
    EMIT8   0xc1
    EMIT8   0x24
    EMIT8   0x24
    movq    8(%rbx), %rdi
    call    emit8
    jmp     Lcodegen_next
Lcodegen_zero:
    EMIT8   0x48
    EMIT8   0xc7
    EMIT8   0x04
    EMIT8   0x24
    xorl    %edi, %edi
    call    emit32
    jmp     Lcodegen_next
Lcodegen_add_const:
    EMIT8   0x48
    EMIT8   0xb8
    movq    8(%rbx), %rdi
    call    emit64
    EMIT8   0x48
    EMIT8   0x01
    EMIT8   0x04
    EMIT8   0x24
    jmp     Lcodegen_next
Lcodegen_mul_const:
    EMIT8   0x48
    EMIT8   0xb8
    movq    8(%rbx), %rdi
    call    emit64
    EMIT8   0x48
    EMIT8   0x0f
    EMIT8   0xaf
    EMIT8   0x04
    EMIT8   0x24
    EMIT8   0x48
    EMIT8   0x89
    EMIT8   0x04
    EMIT8   0x24
Lcodegen_next:
    cmpq    $0, lc_failed(%rip)
    jne     Lcodegen_fail
    incq    %r15
    jmp     Lcodegen_loop
Lcodegen_done:
    movq    lc_code_length(%rip), %rax
    movq    %rax, (%r14,%r13,8)
    xorl    %eax, %eax
    jmp     Lcodegen_return
Lcodegen_fail:
    movl    $1, %eax
Lcodegen_return:
    addq    $24, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

# Append the raw-syscall runtime and resolve every rel32 fixup.
um_append_runtime_and_patch:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $8, %rsp
    movq    lc_code_length(%rip), %r12
    movq    %r12, lc_runtime_offset(%rip)
    leaq    um_runtime_start(%rip), %rsi
    leaq    um_runtime_end(%rip), %rax
    subq    %rsi, %rax
    movq    %rax, %r13
    movq    lc_code(%rip), %rdi
    addq    %r12, %rdi
    movq    %r13, %rdx
    call    um_memcpy
    leaq    (%r12,%r13), %rax
    movq    %rax, lc_code_length(%rip)
    movq    lc_fixups(%rip), %r14
    movq    lc_fixup_count(%rip), %r15
    xorq    %rbx, %rbx
Lpatch_loop:
    cmpq    %r15, %rbx
    jae     Lpatch_done
    movq    %rbx, %rax
    shlq    $4, %rax
    addq    %r14, %rax
    movl    0(%rax), %edx
    movl    4(%rax), %ecx
    movq    8(%rax), %rsi
    cmpl    $FIX_IR, %ecx
    je      Lpatch_ir
    cmpl    $FIX_SKIP, %ecx
    je      Lpatch_cond
    cmpl    $FIX_SKIP_ZERO, %ecx
    je      Lpatch_cond
    leaq    um_runtime_start(%rip), %r8
    cmpl    $FIX_READ, %ecx
    jne     1f
    leaq    umrt_read_int(%rip), %r9
    jmp     4f
1:
    cmpl    $FIX_PRINT_INT, %ecx
    jne     2f
    leaq    umrt_print_int(%rip), %r9
    jmp     4f
2:
    cmpl    $FIX_PRINT_CHAR, %ecx
    jne     3f
    leaq    umrt_print_char(%rip), %r9
    jmp     4f
3:
    leaq    umrt_exit(%rip), %r9
4:
    subq    %r8, %r9
    addq    %r12, %r9
    movq    %r9, %rsi
    movl    $5, %r10d
    movl    $1, %r11d
    jmp     Lpatch_rel32
Lpatch_ir:
    movq    lc_ir_offsets(%rip), %r8
    movq    (%r8,%rsi,8), %rsi
    movl    $5, %r10d
    movl    $1, %r11d
    jmp     Lpatch_rel32
Lpatch_cond:
    movq    lc_ir_offsets(%rip), %r8
    movq    (%r8,%rsi,8), %rsi
    movl    $6, %r10d
    movl    $2, %r11d
Lpatch_rel32:
    movl    %edx, %r8d
    addq    %r10, %r8
    subq    %r8, %rsi
    movq    lc_code(%rip), %r8
    addq    %rdx, %r8
    addq    %r11, %r8
    movl    %esi, (%r8)
    incq    %rbx
    jmp     Lpatch_loop
Lpatch_done:
    xorl    %eax, %eax
    addq    $8, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

.ifndef UM_CUSTOM_OBJECT_WRITER
# Emit a standard ELF64 ET_REL object.
um_write_object:
    pushq   %rbp
    movq    %rsp, %rbp
    subq    $96, %rsp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $8, %rsp
    movq    lc_code_length(%rip), %r12
    movq    lc_data_size(%rip), %r13
    leaq    64(%r12), %rax
    addq    $7, %rax
    andq    $-8, %rax
    movq    %rax, OBJ_DATA_LOCAL(%rbp)
    addq    %r13, %rax
    addq    $7, %rax
    andq    $-8, %rax
    movq    %rax, OBJ_RELA_TEXT_LOCAL(%rbp)
    addq    $24, %rax
.ifdef UM_OPENBSD_TARGET
    movq    %rax, OBJ_PINS_LOCAL(%rbp)
    movq    um_runtime_syscall_count(%rip), %rcx
    leaq    (,%rcx,8), %rdx
    addq    %rdx, %rax
    addq    $7, %rax
    andq    $-8, %rax
    movq    %rax, OBJ_RELA_PINS_LOCAL(%rbp)
    imulq   $24, %rcx, %rdx
    addq    %rdx, %rax
.endif
    movq    %rax, OBJ_SYMTAB_LOCAL(%rbp)
    addq    $72, %rax
    movq    %rax, OBJ_STRTAB_LOCAL(%rbp)
    addq    $19, %rax
    movq    %rax, OBJ_SHSTRTAB_LOCAL(%rbp)
.ifdef UM_OPENBSD_TARGET
    addq    $91, %rax
.else
    addq    $50, %rax
.endif
    addq    $7, %rax
    andq    $-8, %rax
    movq    %rax, OBJ_SHDR_LOCAL(%rbp)
.ifdef UM_OPENBSD_TARGET
    addq    $576, %rax
.else
    addq    $448, %rax
.endif
    movq    %rax, OBJ_LENGTH_LOCAL(%rbp)
    movq    %rax, %rdi
    call    um_alloc
    testq   %rax, %rax
    jz      Lobject_fail
    movq    %rax, %r15
    movl    $0x464c457f, 0(%r15)
    movb    $ELFCLASS64, 4(%r15)
    movb    $ELFDATA2LSB, 5(%r15)
    movb    $EV_CURRENT, 6(%r15)
    movb    $ELF_OSABI, 7(%r15)
    movw    $ET_REL, 16(%r15)
    movw    $EM_X86_64, 18(%r15)
    movl    $EV_CURRENT, 20(%r15)
    movq    OBJ_SHDR_LOCAL(%rbp), %rax
    movq    %rax, 40(%r15)
    movw    $64, 52(%r15)
    movw    $64, 58(%r15)
.ifdef UM_OPENBSD_TARGET
    movw    $9, 60(%r15)
    movw    $8, 62(%r15)
.else
    movw    $7, 60(%r15)
    movw    $6, 62(%r15)
.endif
    movq    lc_code(%rip), %rsi
    leaq    64(%r15), %rdi
    movq    %r12, %rdx
    call    um_memcpy

    # Seed .data with a zero-count profile and its absolute sidecar path.
    movq    OBJ_DATA_LOCAL(%rbp), %rdi
    addq    %r15, %rdi
    addq    lc_pgo_offset(%rip), %rdi
    movq    lc_pgo_data(%rip), %rsi
    movq    lc_pgo_size(%rip), %rdx
    call    um_memcpy
    movq    OBJ_DATA_LOCAL(%rbp), %r8
    addq    %r15, %r8
    addq    lc_pgo_offset(%rip), %r8
    movl    24(%r8), %r9d
    xorq    %rcx, %rcx
.Lobject_zero_counts:
    cmpq    %r9, %rcx
    jae     .Lobject_copy_path
    movq    %rcx, %rax
    shlq    $4, %rax
    movq    $0, 40(%r8,%rax)
    incq    %rcx
    jmp     .Lobject_zero_counts
.Lobject_copy_path:
    movq    lc_pgo_runtime_path(%rip), %rdi
    call    um_strlen
    leaq    1(%rax), %rdx
    movq    OBJ_DATA_LOCAL(%rbp), %rdi
    addq    %r15, %rdi
    addq    lc_pgo_path_offset(%rip), %rdi
    movq    lc_pgo_runtime_path(%rip), %rsi
    call    um_memcpy

    movq    OBJ_RELA_TEXT_LOCAL(%rbp), %rax
    addq    %r15, %rax
    movq    $3, 0(%rax)
    movabsq $0x0000000200000002, %rcx
    movq    %rcx, 8(%rax)
    movq    $-4, 16(%rax)
.ifdef UM_OPENBSD_TARGET
    # Build the syscall-site table and its R_X86_64_32 relocations.
    movq    OBJ_PINS_LOCAL(%rbp), %rdi
    addq    %r15, %rdi
    movq    OBJ_RELA_PINS_LOCAL(%rbp), %rbx
    addq    %r15, %rbx
    leaq    um_runtime_syscall_table(%rip), %rsi
    movq    um_runtime_syscall_count(%rip), %r14
    xorq    %rcx, %rcx
.Lobject_pin_loop:
    cmpq    %r14, %rcx
    jae     .Lobject_pin_done
    movq    %rcx, %rax
    shlq    $3, %rax
    movl    4(%rsi,%rax), %edx
    movl    %edx, 4(%rdi,%rax)
    movq    %rcx, %r8
    imulq   $24, %r8, %r8
    movq    %rax, 0(%rbx,%r8)
    movabsq $0x000000010000000a, %r9
    movq    %r9, 8(%rbx,%r8)
    movl    0(%rsi,%rax), %edx
    addq    lc_runtime_offset(%rip), %rdx
    movq    %rdx, 16(%rbx,%r8)
    incq    %rcx
    jmp     .Lobject_pin_loop
.Lobject_pin_done:
.endif
    movq    OBJ_SYMTAB_LOCAL(%rbp), %rax
    addq    %r15, %rax
    addq    $24, %rax
    movl    $1, 0(%rax)
    movb    $0x12, 4(%rax)
    movw    $1, 6(%rax)
    movq    %r12, 16(%rax)
    addq    $24, %rax
    movl    $8, 0(%rax)
    movb    $0x11, 4(%rax)
    movw    $2, 6(%rax)
    movq    %r13, 16(%rax)
    movq    OBJ_STRTAB_LOCAL(%rbp), %rdi
    addq    %r15, %rdi
    leaq    object_strtab(%rip), %rsi
    movq    $19, %rdx
    call    um_memcpy
    movq    OBJ_SHSTRTAB_LOCAL(%rbp), %rdi
    addq    %r15, %rdi
.ifdef UM_OPENBSD_TARGET
    leaq    object_shstrtab_openbsd(%rip), %rsi
    movq    $91, %rdx
.else
    leaq    object_shstrtab(%rip), %rsi
    movq    $50, %rdx
.endif
    call    um_memcpy

    movq    OBJ_SHDR_LOCAL(%rbp), %rbx
    addq    %r15, %rbx
    addq    $64, %rbx
    movl    $1, 0(%rbx)
    movl    $SHT_PROGBITS, 4(%rbx)
    movq    $(SHF_ALLOC|SHF_EXECINSTR), 8(%rbx)
    movq    $64, 24(%rbx)
    movq    %r12, 32(%rbx)
    movq    $16, 48(%rbx)
    addq    $64, %rbx
    movl    $7, 0(%rbx)
    movl    $SHT_PROGBITS, 4(%rbx)
    movq    $(SHF_ALLOC|SHF_WRITE), 8(%rbx)
    movq    OBJ_DATA_LOCAL(%rbp), %rax
    movq    %rax, 24(%rbx)
    movq    %r13, 32(%rbx)
    movq    $8, 48(%rbx)
    addq    $64, %rbx
    movl    $13, 0(%rbx)
    movl    $SHT_RELA, 4(%rbx)
    movq    OBJ_RELA_TEXT_LOCAL(%rbp), %rax
    movq    %rax, 24(%rbx)
    movq    $24, 32(%rbx)
.ifdef UM_OPENBSD_TARGET
    movl    $6, 40(%rbx)
.else
    movl    $4, 40(%rbx)
.endif
    movl    $1, 44(%rbx)
    movq    $8, 48(%rbx)
    movq    $24, 56(%rbx)
    addq    $64, %rbx
.ifdef UM_OPENBSD_TARGET
    movl    $24, 0(%rbx)
    movl    $SHT_PROGBITS, 4(%rbx)
    movq    OBJ_PINS_LOCAL(%rbp), %rax
    movq    %rax, 24(%rbx)
    movq    um_runtime_syscall_count(%rip), %rax
    shlq    $3, %rax
    movq    %rax, 32(%rbx)
    movq    $4, 48(%rbx)
    addq    $64, %rbx
    movl    $42, 0(%rbx)
    movl    $SHT_RELA, 4(%rbx)
    movq    OBJ_RELA_PINS_LOCAL(%rbp), %rax
    movq    %rax, 24(%rbx)
    movq    um_runtime_syscall_count(%rip), %rax
    imulq   $24, %rax, %rax
    movq    %rax, 32(%rbx)
    movl    $6, 40(%rbx)
    movl    $4, 44(%rbx)
    movq    $8, 48(%rbx)
    movq    $24, 56(%rbx)
    addq    $64, %rbx
    movl    $65, 0(%rbx)
.else
    movl    $24, 0(%rbx)
.endif
    movl    $SHT_SYMTAB, 4(%rbx)
    movq    OBJ_SYMTAB_LOCAL(%rbp), %rax
    movq    %rax, 24(%rbx)
    movq    $72, 32(%rbx)
.ifdef UM_OPENBSD_TARGET
    movl    $7, 40(%rbx)
.else
    movl    $5, 40(%rbx)
.endif
    movl    $1, 44(%rbx)
    movq    $8, 48(%rbx)
    movq    $24, 56(%rbx)
    addq    $64, %rbx
.ifdef UM_OPENBSD_TARGET
    movl    $73, 0(%rbx)
.else
    movl    $32, 0(%rbx)
.endif
    movl    $SHT_STRTAB, 4(%rbx)
    movq    OBJ_STRTAB_LOCAL(%rbp), %rax
    movq    %rax, 24(%rbx)
    movq    $19, 32(%rbx)
    movq    $1, 48(%rbx)
    addq    $64, %rbx
.ifdef UM_OPENBSD_TARGET
    movl    $81, 0(%rbx)
.else
    movl    $40, 0(%rbx)
.endif
    movl    $SHT_STRTAB, 4(%rbx)
    movq    OBJ_SHSTRTAB_LOCAL(%rbp), %rax
    movq    %rax, 24(%rbx)
.ifdef UM_OPENBSD_TARGET
    movq    $91, 32(%rbx)
.else
    movq    $50, 32(%rbx)
.endif
    movq    $1, 48(%rbx)
    movq    lc_output_path(%rip), %rdi
    movq    %r15, %rsi
    movq    OBJ_LENGTH_LOCAL(%rbp), %rdx
    movq    $420, %rcx
    call    um_write_file
    jmp     Lobject_return
Lobject_fail:
    movl    $1, %eax
Lobject_return:
    addq    $8, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

.section .rodata
object_strtab:
    .byte 0
    .asciz "_start"
    .asciz "_variables"
object_shstrtab:
    .byte 0
    .asciz ".text"
    .asciz ".data"
    .asciz ".rela.text"
    .asciz ".symtab"
    .asciz ".strtab"
    .asciz ".shstrtab"
.ifdef UM_OPENBSD_TARGET
object_shstrtab_openbsd:
    .byte 0
    .asciz ".text"
    .asciz ".data"
    .asciz ".rela.text"
    .asciz ".openbsd.syscalls"
    .asciz ".rela.openbsd.syscalls"
    .asciz ".symtab"
    .asciz ".strtab"
    .asciz ".shstrtab"
.endif

.endif

.ifndef UM_COFF_TARGET
.section .note.GNU-stack,"",@progbits
.endif
