.include "target.inc"
.include "um_ir.inc"

.text
.p2align 4
.globl um_compile_file
.extern um_alloc
.extern um_read_file
.extern um_file_exists
.extern um_strlen
.extern um_streq
.extern um_print_error
.extern um_getcwd
.extern um_optimize_ir
.extern um_layout_f23
.extern um_allocate_global_registers
.extern um_codegen_ir
.extern um_append_runtime_and_patch
.extern um_write_object

# Compile one UTF-8 Umjunsik source file to an ELF64 relocatable object.
# RDI=input and RSI=object. PGO uses an automatic output-side sidecar.
um_compile_file:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $4104, %rsp
    movq    %rdi, %r12
    movq    %rsi, %r13
    movq    %r12, lc_input_path(%rip)
    movq    %r13, lc_output_path(%rip)
    movq    $0, lc_failed(%rip)
    movq    $0, lc_ir_count(%rip)
    movq    $0, lc_code_length(%rip)
    movq    $0, lc_fixup_count(%rip)
    movq    $0, lc_max_variable(%rip)

    movq    %rsp, %r14
    movq    %r13, %rdi
    movq    %r14, %rsi
    movq    $4096, %rdx
    call    build_auto_pgo_path
    testq   %rax, %rax
    jz      Lcompile_fail
    movq    %r14, lc_pgo_runtime_path(%rip)
    movq    %r14, %rdi
    call    um_file_exists
    testl   %eax, %eax
    jz      .Lcompile_auto_template
    movq    %r14, lc_pgo_path(%rip)
    movq    $0, lc_pgo_template_path(%rip)
    jmp     .Lcompile_auto_pgo_ready
.Lcompile_auto_template:
    movq    $0, lc_pgo_path(%rip)
    movq    %r14, lc_pgo_template_path(%rip)
.Lcompile_auto_pgo_ready:
    movq    lc_pgo_path(%rip), %r14
    movq    lc_pgo_template_path(%rip), %r15

    movq    %r12, %rdi
    movq    $SOURCE_CAPACITY, %rsi
    call    um_read_file
    testq   %rax, %rax
    jz      Lcompile_fail
    movq    %rax, lc_source(%rip)
    movq    %rdx, lc_source_length(%rip)
    call    prepare_source
    testl   %eax, %eax
    jnz     Lcompile_fail

    movq    lc_source_length(%rip), %rax
    addq    $1024, %rax
    movq    %rax, lc_ir_capacity(%rip)
    shlq    $5, %rax
    movq    %rax, %rdi
    call    um_alloc
    testq   %rax, %rax
    jz      Lcompile_fail
    movq    %rax, lc_ir(%rip)

    movq    lc_line_count(%rip), %rax
    shlq    $3, %rax
    movq    %rax, %rdi
    call    um_alloc
    testq   %rax, %rax
    jz      Lcompile_fail
    movq    %rax, lc_line_ir(%rip)
    xorq    %rbx, %rbx
Lcompile_lower_loop:
    cmpq    lc_line_count(%rip), %rbx
    jae     Lcompile_lower_done
    movq    lc_ir_count(%rip), %rax
    movq    lc_line_ir(%rip), %rcx
    movq    %rax, (%rcx,%rbx,8)
    movq    lc_lines(%rip), %rax
    movq    (%rax,%rbx,8), %rdi
    leaq    1(%rbx), %rsi
    xorl    %edx, %edx
    call    lower_operation
    testl   %eax, %eax
    jz      Lcompile_fail
    incq    %rbx
    jmp     Lcompile_lower_loop
Lcompile_lower_done:
    movq    lc_ir(%rip), %rdi
    movq    lc_ir_count(%rip), %rsi
    movq    lc_line_ir(%rip), %rdx
    movq    lc_line_count(%rip), %rcx
    call    um_optimize_ir
    cmpq    $-1, %rax
    je      Lcompile_fail
    movq    %rax, lc_ir_count(%rip)

    movq    lc_ir(%rip), %rdi
    movq    lc_ir_count(%rip), %rsi
    movq    lc_line_ir(%rip), %rdx
    movq    lc_line_count(%rip), %rcx
    movq    %r14, %r8
    movq    %r15, %r9
    call    um_layout_f23
    testq   %rcx, %rcx
    jz      1f
    cmpq    $1, %rcx
    jne     2f
    leaq    pgo_error_text(%rip), %rdi
    call    fail_message
    jmp     Lcompile_fail
2:
    leaq    pgo_template_error_text(%rip), %rdi
    call    fail_message
    jmp     Lcompile_fail
1:
    movq    %rax, lc_ir(%rip)
    movq    %rdx, lc_ir_count(%rip)

    call    prepare_runtime_pgo
    testl   %eax, %eax
    jz      3f
    leaq    runtime_pgo_error_text(%rip), %rdi
    call    fail_message
    jmp     Lcompile_fail
3:

    movq    lc_ir(%rip), %rdi
    movq    lc_ir_count(%rip), %rsi
    movq    lc_max_variable(%rip), %rdx
    movq    lc_pgo_data(%rip), %rcx
    movq    lc_pgo_size(%rip), %r8
    call    um_allocate_global_registers
    testl   %eax, %eax
    jz      3f
    leaq    regalloc_error_text(%rip), %rdi
    call    fail_message
    jmp     Lcompile_fail
3:

    movq    lc_ir_count(%rip), %rdi
    incq    %rdi
    shlq    $3, %rdi
    call    um_alloc
    testq   %rax, %rax
    jnz     3f
    leaq    offsets_alloc_error_text(%rip), %rdi
    call    fail_message
    jmp     Lcompile_fail
3:
    movq    %rax, lc_ir_offsets(%rip)
    # Reserve by optimized IR size instead of mapping the backend maximum.
    movq    lc_ir_count(%rip), %rdi
    incq    %rdi
    shlq    $6, %rdi
    addq    $65536, %rdi
    cmpq    $CODE_CAPACITY, %rdi
    jbe     4f
    movq    $CODE_CAPACITY, %rdi
4:
    movq    %rdi, lc_code_capacity(%rip)
    call    um_alloc
    testq   %rax, %rax
    jnz     3f
    leaq    code_alloc_error_text(%rip), %rdi
    call    fail_message
    jmp     Lcompile_fail
3:
    movq    %rax, lc_code(%rip)
    movq    lc_source_length(%rip), %rdi
    addq    $1024, %rdi
    shlq    $4, %rdi
    call    um_alloc
    testq   %rax, %rax
    jnz     3f
    leaq    fixup_alloc_error_text(%rip), %rdi
    call    fail_message
    jmp     Lcompile_fail
3:
    movq    %rax, lc_fixups(%rip)
    call    um_codegen_ir
    testl   %eax, %eax
    jz      3f
    leaq    codegen_error_text(%rip), %rdi
    call    fail_message
    jmp     Lcompile_fail
3:
    call    um_append_runtime_and_patch
    testl   %eax, %eax
    jz      3f
    leaq    runtime_error_text(%rip), %rdi
    call    fail_message
    jmp     Lcompile_fail
3:
    call    um_write_object
    testl   %eax, %eax
    jz      3f
    leaq    object_error_text(%rip), %rdi
    call    fail_message
    jmp     Lcompile_fail
3:
    xorl    %eax, %eax
    jmp     Lcompile_return
Lcompile_fail:
    cmpq    $0, lc_failed(%rip)
    jne     1f
    call    compile_fail
1:
    movl    $1, %eax
Lcompile_return:
    addq    $4104, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

# Derive "name.umpgo" from an object path, replacing a final ".o".
# RDI=object, RSI=4096-byte destination, RDX=capacity; RAX=path or zero.
build_auto_pgo_path:
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    movq    %rdi, %r12
    movq    %rsi, %r13
    movq    %rdx, %r14
    call    um_strlen
    movq    %rax, %rbx
    movq    %rbx, %rcx
    cmpq    $2, %rbx
    jb      .Lpgo_path_append
    cmpb    $'.', -2(%r12,%rbx)
    jne     .Lpgo_path_append
    cmpb    $'o', -1(%r12,%rbx)
    jne     .Lpgo_path_append
    subq    $2, %rbx
.Lpgo_path_append:
    xorq    %r15, %r15
    cmpb    $'/', 0(%r12)
    je      .Lpgo_path_check
    movq    %r13, %rdi
    movq    %r14, %rsi
    call    um_getcwd
    testl   %eax, %eax
    jnz     .Lpgo_path_fail
    movq    %r13, %rdi
    call    um_strlen
    movq    %rax, %r15
    testq   %r15, %r15
    jz      .Lpgo_path_fail
    cmpb    $'/', -1(%r13,%r15)
    je      .Lpgo_path_check
    movb    $'/', 0(%r13,%r15)
    incq    %r15
.Lpgo_path_check:
    leaq    7(%r15,%rbx), %rax
    cmpq    %r14, %rax
    ja      .Lpgo_path_fail
    movq    %r12, %rsi
    leaq    0(%r13,%r15), %rdi
    movq    %rbx, %rcx
    rep movsb
    movb    $'.', 0(%rdi)
    movb    $'u', 1(%rdi)
    movb    $'m', 2(%rdi)
    movb    $'p', 3(%rdi)
    movb    $'g', 4(%rdi)
    movb    $'o', 5(%rdi)
    movb    $0, 6(%rdi)
    movq    %r13, %rax
    jmp     .Lpgo_path_return
.Lpgo_path_fail:
    xorl    %eax, %eax
.Lpgo_path_return:
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    ret

# Load the validated sidecar and compute the generated data-section layout.
prepare_runtime_pgo:
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    subq    $8, %rsp
    movq    lc_pgo_runtime_path(%rip), %rdi
    movq    $8192, %rsi
    call    um_read_file
    testq   %rax, %rax
    jz      .Lruntime_pgo_fail
    cmpq    $32, %rdx
    jb      .Lruntime_pgo_fail
    movq    %rax, lc_pgo_data(%rip)
    movq    %rdx, lc_pgo_size(%rip)
    movq    lc_ir(%rip), %r12
    movq    lc_ir_count(%rip), %r13
    xorq    %rbx, %rbx
    xorq    %r14, %r14
.Lruntime_pgo_scan:
    cmpq    %r13, %rbx
    jae     .Lruntime_pgo_sizes
    movq    %rbx, %rax
    shlq    $5, %rax
    addq    %r12, %rax
    movl    UMIR_OPCODE_OFFSET(%rax), %ecx
    cmpl    $UMIR_LOAD, %ecx
    je      .Lruntime_pgo_variable
    cmpl    $UMIR_STORE, %ecx
    jne     .Lruntime_pgo_next
.Lruntime_pgo_variable:
    movq    UMIR_OPERAND0_OFFSET(%rax), %rcx
    cmpq    %r14, %rcx
    cmovaq  %rcx, %r14
.Lruntime_pgo_next:
    incq    %rbx
    jmp     .Lruntime_pgo_scan
.Lruntime_pgo_sizes:
    testq   %r14, %r14
    jnz     1f
    movq    $1, %r14
1:
    movq    %r14, lc_max_variable(%rip)
    shlq    $3, %r14
    movq    %r14, lc_variable_size(%rip)
    movq    %r14, lc_pgo_offset(%rip)
    addq    lc_pgo_size(%rip), %r14
    movq    %r14, lc_pgo_path_offset(%rip)
    movq    lc_pgo_runtime_path(%rip), %rdi
    call    um_strlen
    leaq    8(%r14,%rax), %rax
    andq    $-8, %rax
    movq    %rax, lc_data_size(%rip)
    xorl    %eax, %eax
    jmp     .Lruntime_pgo_return
.Lruntime_pgo_fail:
    movl    $1, %eax
.Lruntime_pgo_return:
    addq    $8, %rsp
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    ret

# Normalize CRLF, split physical lines or tilde units, and validate wrappers.
prepare_source:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $8, %rsp
    movq    lc_source(%rip), %r12
    movq    lc_source_length(%rip), %r13
    cmpq    $3, %r13
    jb      1f
    cmpb    $0xef, 0(%r12)
    jne     1f
    cmpb    $0xbb, 1(%r12)
    jne     1f
    cmpb    $0xbf, 2(%r12)
    jne     1f
    addq    $3, %r12
    subq    $3, %r13
1:
    movq    %r12, %r14             # read cursor
    leaq    (%r12,%r13), %r15      # input end
    movq    %r12, %rbx             # write cursor
Lprepare_normalize:
    cmpq    %r15, %r14
    jae     Lprepare_normalized
    movzbl  (%r14), %eax
    incq    %r14
    cmpb    $13, %al
    jne     2f
    cmpq    %r15, %r14
    jae     2f
    cmpb    $10, (%r14)
    je      Lprepare_normalize
2:
    movb    %al, (%rbx)
    incq    %rbx
    jmp     Lprepare_normalize
Lprepare_normalized:
    subq    %r12, %rbx
    movq    %rbx, %r13
Lprepare_trim:
    testq   %r13, %r13
    jz      Lprepare_trimmed
    movzbl  -1(%r12,%r13), %eax
    cmpb    $10, %al
    je      3f
    cmpb    $13, %al
    jne     Lprepare_trimmed
3:
    decq    %r13
    jmp     Lprepare_trim
Lprepare_trimmed:
    movb    $0, (%r12,%r13)
    movq    %r12, lc_source(%rip)
    movq    %r13, lc_source_length(%rip)
    testq   %r13, %r13
    jz      Lprepare_error

    movl    $10, %r15d             # default newline delimiter
    xorq    %rbx, %rbx
4:
    cmpq    %r13, %rbx
    jae     5f
    cmpb    $'~', (%r12,%rbx)
    jne     6f
    movl    $'~', %r15d
    jmp     5f
6:
    incq    %rbx
    jmp     4b
5:
    movq    $1, %r14
    xorq    %rbx, %rbx
7:
    cmpq    %r13, %rbx
    jae     8f
    movzbl  (%r12,%rbx), %eax
    cmpb    %r15b, %al
    jne     9f
    incq    %r14
9:
    incq    %rbx
    jmp     7b
8:
    leaq    (,%r14,8), %rdi
    call    um_alloc
    testq   %rax, %rax
    jz      Lprepare_error
    movq    %rax, lc_lines(%rip)
    movq    %r14, lc_line_count(%rip)
    movq    %r12, 0(%rax)
    xorq    %rbx, %rbx
    movq    $1, %rcx
10:
    cmpq    %r13, %rbx
    jae     Lprepare_validate
    movzbl  (%r12,%rbx), %edx
    cmpb    %r15b, %dl
    jne     11f
    movb    $0, (%r12,%rbx)
    leaq    1(%r12,%rbx), %rdx
    movq    %rdx, (%rax,%rcx,8)
    incq    %rcx
11:
    incq    %rbx
    jmp     10b
Lprepare_validate:
    movq    0(%rax), %rdi
    leaq    tok_start(%rip), %rsi
    call    um_streq
    testl   %eax, %eax
    jz      Lprepare_error
    movq    lc_lines(%rip), %rax
    movq    lc_line_count(%rip), %rcx
    movq    -8(%rax,%rcx,8), %r12
    movq    %r12, %rdi
    leaq    tok_end(%rip), %rsi
    call    um_streq
    testl   %eax, %eax
    jnz     Lprepare_success
    movq    %r12, %rdi
    leaq    tok_end_legacy(%rip), %rsi
    call    um_streq
    testl   %eax, %eax
    jz      Lprepare_error
Lprepare_success:
    xorl    %eax, %eax
    jmp     Lprepare_return
Lprepare_error:
    call    compile_fail
    movl    $1, %eax
Lprepare_return:
    addq    $8, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

# Append one fixed-width IR instruction.
# RDI=opcode, RSI..RCX=operands, R8=source line; RAX=index or -1.
emit_ir:
    movq    lc_ir_count(%rip), %rax
    cmpq    lc_ir_capacity(%rip), %rax
    jae     1f
    movq    lc_ir(%rip), %r9
    movq    %rax, %r10
    shlq    $5, %r10
    addq    %r9, %r10
    movl    %edi, 0(%r10)
    movl    %r8d, 4(%r10)
    movq    %rsi, 8(%r10)
    movq    %rdx, 16(%r10)
    movq    %rcx, 24(%r10)
    leaq    1(%rax), %r9
    movq    %r9, lc_ir_count(%rip)
    ret
1:
    pushq   %rbp
    movq    %rsp, %rbp
    call    compile_fail
    movq    $-1, %rax
    leave
    ret

# Return the byte after a matching prefix, or zero.
prefix:
    movq    %rdi, %rax
1:
    movzbl  (%rsi), %edx
    testb   %dl, %dl
    jz      2f
    cmpb    (%rax), %dl
    jne     3f
    incq    %rsi
    incq    %rax
    jmp     1b
2:
    ret
3:
    xorl    %eax, %eax
    ret

# Find the first occurrence of RSI in the zero-terminated RDI string.
find_token:
    pushq   %r12
    pushq   %r13
    subq    $8, %rsp
    movq    %rdi, %r12
    movq    %rsi, %r13
1:
    cmpb    $0, (%r12)
    je      3f
    movq    %r12, %rdi
    movq    %r13, %rsi
    call    prefix
    testq   %rax, %rax
    jnz     2f
    incq    %r12
    jmp     1b
2:
    movq    %r12, %rax
    jmp     4f
3:
    xorl    %eax, %eax
4:
    addq    $8, %rsp
    popq    %r13
    popq    %r12
    ret

# Evaluate a dot/comma/space constant. RAX=value, EDX=valid.
eval_constant:
    xorq    %r8, %r8               # cursor
    movq    $1, %r9                # product
    xorq    %r10, %r10             # current factor
1:
    cmpq    %rsi, %r8
    je      4f
    movzbl  (%rdi,%r8), %eax
    cmpb    $'.', %al
    jne     2f
    incq    %r10
    jmp     3f
2:
    cmpb    $',', %al
    jne     5f
    decq    %r10
    jmp     3f
5:
    cmpb    $' ', %al
    jne     6f
    imulq   %r10, %r9
    xorq    %r10, %r10
3:
    incq    %r8
    jmp     1b
4:
    movq    %r9, %rax
    imulq   %r10, %rax
    movl    $1, %edx
    ret
6:
    xorl    %eax, %eax
    xorl    %edx, %edx
    ret

# Lower one additive factor.
lower_factor:
    pushq   %rbp
    movq    %rsp, %rbp
    subq    $32, %rsp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $8, %rsp
    movq    %rdi, %r12
    movq    %rsi, %r13
    movq    %rdx, %r14
    xorq    %r15, %r15             # cursor
    xorq    %rbx, %rbx             # constant adjustment
    movq    $0, -8(%rbp)           # variable index
    movq    $0, -16(%rbp)          # input present
Lfactor_scan:
    cmpq    %r13, %r15
    jae     Lfactor_emit
    movzbl  (%r12,%r15), %eax
    cmpb    $'.', %al
    jne     1f
    incq    %rbx
    incq    %r15
    jmp     Lfactor_scan
1:
    cmpb    $',', %al
    jne     2f
    decq    %rbx
    incq    %r15
    jmp     Lfactor_scan
2:
    movq    %r13, %rax
    subq    %r15, %rax
    cmpq    $3, %rax
    jb      Lfactor_error
    movzwl  tok_var(%rip), %ecx
    cmpw    (%r12,%r15), %cx
    jne     3f
    movzbl  tok_var+2(%rip), %ecx
    cmpb    2(%r12,%r15), %cl
    jne     3f
    incq    -8(%rbp)
    addq    $3, %r15
    jmp     Lfactor_scan
3:
    cmpq    $4, %rax
    jb      Lfactor_error
    movl    tok_input(%rip), %ecx
    cmpl    (%r12,%r15), %ecx
    jne     Lfactor_error
    movq    $1, -16(%rbp)
    addq    $4, %r15
    jmp     Lfactor_scan
Lfactor_emit:
    movq    $0, -24(%rbp)          # stack value present
    cmpq    $0, -8(%rbp)
    je      4f
    movl    $UMIR_LOAD, %edi
    movq    -8(%rbp), %rsi
    xorl    %edx, %edx
    xorl    %ecx, %ecx
    movq    %r14, %r8
    call    emit_ir
    cmpq    $-1, %rax
    je      Lfactor_return_fail
    movq    $1, -24(%rbp)
4:
    cmpq    $0, -16(%rbp)
    je      6f
    movl    $UMIR_READ, %edi
    xorl    %esi, %esi
    xorl    %edx, %edx
    xorl    %ecx, %ecx
    movq    %r14, %r8
    call    emit_ir
    cmpq    $-1, %rax
    je      Lfactor_return_fail
    cmpq    $0, -24(%rbp)
    je      5f
    movl    $UMIR_ADD, %edi
    xorl    %esi, %esi
    xorl    %edx, %edx
    xorl    %ecx, %ecx
    movq    %r14, %r8
    call    emit_ir
    cmpq    $-1, %rax
    je      Lfactor_return_fail
5:
    movq    $1, -24(%rbp)
6:
    testq   %rbx, %rbx
    jnz     7f
    cmpq    $0, -24(%rbp)
    jne     Lfactor_success
7:
    movl    $UMIR_CONST, %edi
    movq    %rbx, %rsi
    xorl    %edx, %edx
    xorl    %ecx, %ecx
    movq    %r14, %r8
    call    emit_ir
    cmpq    $-1, %rax
    je      Lfactor_return_fail
    cmpq    $0, -24(%rbp)
    je      Lfactor_success
    movl    $UMIR_ADD, %edi
    xorl    %esi, %esi
    xorl    %edx, %edx
    xorl    %ecx, %ecx
    movq    %r14, %r8
    call    emit_ir
    cmpq    $-1, %rax
    je      Lfactor_return_fail
Lfactor_success:
    movl    $1, %eax
    jmp     Lfactor_return
Lfactor_error:
    movq    %r14, %rdi
    call    fail_at_line
Lfactor_return_fail:
    xorl    %eax, %eax
Lfactor_return:
    addq    $8, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

# Lower a space-separated multiplication expression.
lower_expression:
    pushq   %rbp
    movq    %rsp, %rbp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    movq    %rdi, %r12
    movq    %rsi, %r13
    movq    %rdx, %r14
    xorq    %rbx, %rbx             # factor start
    xorq    %r15, %r15             # cursor
    xorq    %rcx, %rcx             # factor count
    pushq   %rcx
Lexpression_scan:
    cmpq    %r13, %r15
    je      Lexpression_factor
    cmpb    $' ', (%r12,%r15)
    je      Lexpression_factor
    incq    %r15
    jmp     Lexpression_scan
Lexpression_factor:
    leaq    (%r12,%rbx), %rdi
    movq    %r15, %rsi
    subq    %rbx, %rsi
    movq    %r14, %rdx
    call    lower_factor
    testl   %eax, %eax
    jz      Lexpression_fail
    cmpq    $0, (%rsp)
    je      1f
    movl    $UMIR_MUL, %edi
    xorl    %esi, %esi
    xorl    %edx, %edx
    xorl    %ecx, %ecx
    movq    %r14, %r8
    call    emit_ir
    cmpq    $-1, %rax
    je      Lexpression_fail
1:
    incq    (%rsp)
    cmpq    %r13, %r15
    je      Lexpression_success
    incq    %r15
    movq    %r15, %rbx
    jmp     Lexpression_scan
Lexpression_success:
    movl    $1, %eax
    jmp     Lexpression_return
Lexpression_fail:
    xorl    %eax, %eax
Lexpression_return:
    addq    $8, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

# Lower one complete source operation. Nested conditionals recurse only over
# the operation following the final question mark.
lower_operation:
    pushq   %rbp
    movq    %rsp, %rbp
    subq    $32, %rsp
    pushq   %rbx
    pushq   %r12
    pushq   %r13
    pushq   %r14
    pushq   %r15
    subq    $8, %rsp
    movq    %rdi, %r12
    movq    %rsi, %r13
    movq    %rdx, %r14
    cmpq    $64, %r14
    ja      Loperation_error
    cmpb    $0, (%r12)
    je      Loperation_success
    movq    %r12, %rdi
    call    um_strlen
    movq    %rax, %r15
    movq    %rax, -32(%rbp)        # original line length

    movq    %r12, %rdi
    leaq    tok_start(%rip), %rsi
    call    um_streq
    testl   %eax, %eax
    jnz     Loperation_success
    movq    %r12, %rdi
    leaq    tok_end(%rip), %rsi
    call    um_streq
    testl   %eax, %eax
    jnz     Loperation_end
    movq    %r12, %rdi
    leaq    tok_end_legacy(%rip), %rsi
    call    um_streq
    testl   %eax, %eax
    jnz     Loperation_end

    movq    %r12, %rdi
    leaq    tok_if(%rip), %rsi
    call    prefix
    testq   %rax, %rax
    jz      Loperation_exit
    movq    %rax, -8(%rbp)         # expression start
    movq    $0, -16(%rbp)          # last question mark
    movq    %rax, %rbx
1:
    cmpb    $0, (%rbx)
    je      2f
    cmpb    $'?', (%rbx)
    jne     3f
    movq    %rbx, -16(%rbp)
3:
    incq    %rbx
    jmp     1b
2:
    cmpq    $0, -16(%rbp)
    je      Loperation_error
    movq    -8(%rbp), %rdi
    movq    -16(%rbp), %rsi
    subq    %rdi, %rsi
    movq    %r13, %rdx
    call    lower_expression
    testl   %eax, %eax
    jz      Loperation_error
    movl    $UMIR_SKIP_NONZERO, %edi
    xorl    %esi, %esi
    xorl    %edx, %edx
    xorl    %ecx, %ecx
    movq    %r13, %r8
    call    emit_ir
    cmpq    $-1, %rax
    je      Loperation_error
    movq    %rax, -24(%rbp)
    movq    -16(%rbp), %rdi
    incq    %rdi
    movq    %r13, %rsi
    leaq    1(%r14), %rdx
    call    lower_operation
    testl   %eax, %eax
    jz      Loperation_error
    movq    lc_ir(%rip), %rax
    movq    -24(%rbp), %rcx
    shlq    $5, %rcx
    addq    %rcx, %rax
    movq    lc_ir_count(%rip), %rcx
    movq    %rcx, 8(%rax)
    jmp     Loperation_success

Loperation_exit:
    movq    %r12, %rdi
    leaq    tok_exit(%rip), %rsi
    call    prefix
    testq   %rax, %rax
    jz      Loperation_legacy_exit
    movq    %rax, %rdi
    leaq    (%r12,%r15), %rsi
    subq    %rdi, %rsi
    movq    %r13, %rdx
    call    lower_expression
    testl   %eax, %eax
    jz      Loperation_error
    jmp     Loperation_emit_exit
Loperation_legacy_exit:
    movq    %r12, %rdi
    leaq    tok_exit_stem(%rip), %rsi
    call    prefix
    testq   %rax, %rax
    jz      Loperation_jump
    cmpb    $'!', -1(%r12,%r15)
    jne     Loperation_jump
    movq    %rax, %rdi
    leaq    -1(%r12,%r15), %rsi
    subq    %rdi, %rsi
    movq    %r13, %rdx
    call    lower_expression
    testl   %eax, %eax
    jz      Loperation_error
Loperation_emit_exit:
    movl    $UMIR_EXIT, %edi
    xorl    %esi, %esi
    xorl    %edx, %edx
    xorl    %ecx, %ecx
    movq    %r13, %r8
    call    emit_ir
    cmpq    $-1, %rax
    je      Loperation_error
    jmp     Loperation_success

Loperation_jump:
    movq    %r12, %rdi
    leaq    tok_jump(%rip), %rsi
    call    prefix
    testq   %rax, %rax
    jz      Loperation_io
    movq    %rax, %rdi
    leaq    (%r12,%r15), %rsi
    subq    %rdi, %rsi
    call    eval_constant
    testl   %edx, %edx
    jz      Loperation_error
    testq   %rax, %rax
    jz      Loperation_error
    cmpq    lc_line_count(%rip), %rax
    ja      Loperation_error
    leaq    -1(%rax), %rsi
    movl    $UMIR_JUMP, %edi
    xorl    %edx, %edx
    xorl    %ecx, %ecx
    movq    %r13, %r8
    call    emit_ir
    cmpq    $-1, %rax
    je      Loperation_error
    jmp     Loperation_success

Loperation_io:
    movq    %r12, %rdi
    leaq    tok_io(%rip), %rsi
    call    prefix
    testq   %rax, %rax
    jz      Loperation_assignment
    movq    %rax, %rbx
    cmpb    $'!', -1(%r12,%r15)
    jne     Loperation_char
    movq    %rbx, %rdi
    leaq    -1(%r12,%r15), %rsi
    subq    %rdi, %rsi
    movq    %r13, %rdx
    call    lower_expression
    testl   %eax, %eax
    jz      Loperation_error
    movl    $UMIR_PRINT_INT, %edi
    jmp     Loperation_emit_io
Loperation_char:
    cmpq    $3, %r15
    jb      Loperation_assignment
    leaq    -3(%r12,%r15), %rcx
    movzwl  tok_char_end(%rip), %eax
    cmpw    (%rcx), %ax
    jne     Loperation_assignment
    movzbl  tok_char_end+2(%rip), %eax
    cmpb    2(%rcx), %al
    jne     Loperation_assignment
    movq    %rcx, %rsi
    subq    %rbx, %rsi
    testq   %rsi, %rsi
    jnz     4f
    movl    $UMIR_CONST, %edi
    movq    $10, %rsi
    xorl    %edx, %edx
    xorl    %ecx, %ecx
    movq    %r13, %r8
    call    emit_ir
    cmpq    $-1, %rax
    je      Loperation_error
    jmp     5f
4:
    movq    %rbx, %rdi
    movq    %r13, %rdx
    call    lower_expression
    testl   %eax, %eax
    jz      Loperation_error
5:
    movl    $UMIR_PRINT_CHAR, %edi
Loperation_emit_io:
    xorl    %esi, %esi
    xorl    %edx, %edx
    xorl    %ecx, %ecx
    movq    %r13, %r8
    call    emit_ir
    cmpq    $-1, %rax
    je      Loperation_error
    jmp     Loperation_success

Loperation_assignment:
    movq    %r12, %rdi
    leaq    tok_assign(%rip), %rsi
    call    find_token
    testq   %rax, %rax
    jz      Loperation_error
    movq    %rax, %rbx             # assignment token
    movq    %r12, %rcx
    xorq    %r15, %r15             # prefix variable count
6:
    cmpq    %rbx, %rcx
    jae     7f
    movq    %rbx, %rax
    subq    %rcx, %rax
    cmpq    $3, %rax
    jb      Loperation_error
    movzwl  tok_var(%rip), %eax
    cmpw    (%rcx), %ax
    jne     Loperation_error
    movzbl  tok_var+2(%rip), %eax
    cmpb    2(%rcx), %al
    jne     Loperation_error
    addq    $3, %rcx
    incq    %r15
    jmp     6b
7:
    leaq    3(%rbx), %rdi
    movq    %r12, %rsi
    addq    -32(%rbp), %rsi
    subq    %rdi, %rsi
    movq    %r13, %rdx
    call    lower_expression
    testl   %eax, %eax
    jz      Loperation_error
    leaq    1(%r15), %rsi
    movl    $UMIR_STORE, %edi
    xorl    %edx, %edx
    xorl    %ecx, %ecx
    movq    %r13, %r8
    call    emit_ir
    cmpq    $-1, %rax
    je      Loperation_error
    jmp     Loperation_success

Loperation_end:
    movl    $UMIR_CONST, %edi
    xorl    %esi, %esi
    xorl    %edx, %edx
    xorl    %ecx, %ecx
    movq    %r13, %r8
    call    emit_ir
    cmpq    $-1, %rax
    je      Loperation_error
    movl    $UMIR_EXIT, %edi
    xorl    %esi, %esi
    xorl    %edx, %edx
    xorl    %ecx, %ecx
    movq    %r13, %r8
    call    emit_ir
    cmpq    $-1, %rax
    je      Loperation_error
Loperation_success:
    movl    $1, %eax
    jmp     Loperation_return
Loperation_error:
    movq    %r13, %rdi
    call    fail_at_line
    xorl    %eax, %eax
Loperation_return:
    addq    $8, %rsp
    popq    %r15
    popq    %r14
    popq    %r13
    popq    %r12
    popq    %rbx
    leave
    ret

compile_fail:
    cmpq    $0, lc_failed(%rip)
    jne     1f
    movq    $1, lc_failed(%rip)
    leaq    compile_error_text(%rip), %rdi
    subq    $8, %rsp
    call    um_print_error
    addq    $8, %rsp
1:
    ret

fail_message:
    cmpq    $0, lc_failed(%rip)
    jne     1f
    movq    $1, lc_failed(%rip)
    subq    $8, %rsp
    call    um_print_error
    addq    $8, %rsp
1:
    ret

# Report input:line with a decimal line number. RDI=line.
fail_at_line:
    pushq   %rbp
    movq    %rsp, %rbp
    subq    $64, %rsp
    pushq   %rbx
    subq    $8, %rsp
    movq    %rdi, %rbx
    cmpq    $0, lc_failed(%rip)
    jne     Lfail_line_return
    movq    $1, lc_failed(%rip)
    movq    lc_input_path(%rip), %rdi
    call    um_print_error
    leaq    diagnostic_colon(%rip), %rdi
    call    um_print_error
    leaq    -1(%rbp), %rsi
    movb    $0, (%rsi)
    movq    %rbx, %rax
    movq    $10, %rcx
1:
    xorq    %rdx, %rdx
    divq    %rcx
    addb    $'0', %dl
    decq    %rsi
    movb    %dl, (%rsi)
    testq   %rax, %rax
    jnz     1b
    movq    %rsi, %rdi
    call    um_print_error
    leaq    operation_error_text(%rip), %rdi
    call    um_print_error
Lfail_line_return:
    addq    $8, %rsp
    popq    %rbx
    leave
    ret

.section .rodata
tok_start:          .asciz "어떻게"
tok_end:            .asciz "이 사람이름이냐ㅋㅋ"
tok_end_legacy:     .asciz "이 사람이름이냐!"
tok_var:            .asciz "어"
tok_assign:         .asciz "엄"
tok_io:             .asciz "식"
tok_char_end:       .asciz "ㅋ"
tok_jump:           .asciz "준"
tok_if:             .asciz "동탄"
tok_exit:           .asciz "화이팅!"
tok_exit_stem:      .asciz "화이팅"
tok_input:          .asciz "식?"
compile_error_text: .asciz "오류: 엄랭 소스가 올바르지 않거나 출력에 실패했습니다.\n"
pgo_error_text:     .asciz "오류: UMPGO 프로필이 올바르지 않거나 호환되지 않습니다.\n"
pgo_template_error_text: .asciz "오류: UMPGO 템플릿을 쓸 수 없습니다.\n"
runtime_pgo_error_text: .asciz "오류: 실행 시 PGO 데이터를 구성할 수 없습니다.\n"
regalloc_error_text: .asciz "오류: 전역 변수 레지스터를 할당할 수 없습니다.\n"
codegen_error_text: .asciz "오류: x86-64 기계어를 생성할 수 없습니다.\n"
runtime_error_text: .asciz "오류: 실행 시간 코드를 연결할 수 없습니다.\n"
object_error_text: .asciz "오류: x86-64 오브젝트를 쓸 수 없습니다.\n"
offsets_alloc_error_text: .asciz "오류: 기계어 위치표 메모리를 할당할 수 없습니다.\n"
code_alloc_error_text: .asciz "오류: 기계어 버퍼 메모리를 할당할 수 없습니다.\n"
fixup_alloc_error_text: .asciz "오류: 기계어 수정표 메모리를 할당할 수 없습니다.\n"
diagnostic_colon:   .asciz ":"
operation_error_text: .asciz ": 오류: 올바르지 않은 엄랭 연산입니다.\n"

.data
.p2align 3
.globl lc_input_path
.globl lc_output_path
.globl lc_pgo_path
.globl lc_pgo_template_path
.globl lc_pgo_runtime_path
.globl lc_pgo_data
.globl lc_pgo_size
.globl lc_variable_size
.globl lc_pgo_offset
.globl lc_pgo_path_offset
.globl lc_data_size
.globl lc_source
.globl lc_source_length
.globl lc_lines
.globl lc_line_count
.globl lc_line_ir
.globl lc_ir
.globl lc_ir_count
.globl lc_ir_capacity
.globl lc_ir_offsets
.globl lc_code
.globl lc_code_length
.globl lc_code_capacity
.globl lc_runtime_offset
.globl lc_fixups
.globl lc_fixup_count
.globl lc_max_variable
.globl lc_failed
lc_input_path:          .quad 0
lc_output_path:         .quad 0
lc_pgo_path:            .quad 0
lc_pgo_template_path:   .quad 0
lc_pgo_runtime_path:    .quad 0
lc_pgo_data:            .quad 0
lc_pgo_size:            .quad 0
lc_variable_size:       .quad 0
lc_pgo_offset:          .quad 0
lc_pgo_path_offset:     .quad 0
lc_data_size:           .quad 0
lc_source:              .quad 0
lc_source_length:       .quad 0
lc_lines:               .quad 0
lc_line_count:          .quad 0
lc_line_ir:             .quad 0
lc_ir:                  .quad 0
lc_ir_count:            .quad 0
lc_ir_capacity:         .quad 0
lc_ir_offsets:          .quad 0
lc_code:                .quad 0
lc_code_length:         .quad 0
lc_code_capacity:       .quad 0
lc_runtime_offset:      .quad 0
lc_fixups:              .quad 0
lc_fixup_count:         .quad 0
lc_max_variable:        .quad 0
lc_failed:              .quad 0

.ifndef UM_COFF_TARGET
.section .note.GNU-stack,"",@progbits
.endif
