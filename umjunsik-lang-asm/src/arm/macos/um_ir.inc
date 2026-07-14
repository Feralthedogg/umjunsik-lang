// Um IR is a fixed-width, stack-oriented intermediate representation.
// Every instruction is 32 bytes and has the following stable memory layout:
//
//   +0   u32 opcode
//   +4   u32 one-based source line
//   +8   u64 operand 0
//   +16  u64 operand 1
//   +24  u64 operand 2
//
// Expressions lower to pushes followed by ADD/MUL reductions. Statements
// consume their result from the stack. Branch operands refer to source-line
// or IR indices and are resolved only after all source has been lowered.
.equ UMIR_OPCODE_OFFSET,          0
.equ UMIR_SOURCE_LINE_OFFSET,     4
.equ UMIR_OPERAND0_OFFSET,        8
.equ UMIR_OPERAND1_OFFSET,       16
.equ UMIR_OPERAND2_OFFSET,       24
.equ UMIR_INSTRUCTION_SIZE,      32
.equ UMIR_SCHEMA_VERSION,         1

// Late layout stores one-based UMPGO edge indices in the otherwise unused
// operand slots. Operand 1 is the sole/taken edge; operand 2 is fallthrough.
.equ UMIR_PGO_EDGE0_OFFSET,      16
.equ UMIR_PGO_EDGE1_OFFSET,      24

.equ UMIR_CONST,                  1
.equ UMIR_LOAD,                   2
.equ UMIR_READ,                   3
.equ UMIR_ADD,                    4
.equ UMIR_MUL,                    5
.equ UMIR_STORE,                  6
.equ UMIR_PRINT_INT,              7
.equ UMIR_PRINT_CHAR,             8
.equ UMIR_JUMP,                   9
.equ UMIR_SKIP_NONZERO,          10
.equ UMIR_EXIT,                  11

// Canonical opcodes introduced by optimization passes.
.equ UMIR_DROP,                  12  // Pop an otherwise unused value.
.equ UMIR_JUMP_IR,               13  // Unconditional branch to an IR index.
.equ UMIR_NEG,                   14  // Negate the top value.
.equ UMIR_SHL,                   15  // Shift the top value by operand 0.
.equ UMIR_ZERO,                  16  // Replace the top value with zero.
.equ UMIR_ADD_CONST,             17  // Add operand 0 to the top value.
.equ UMIR_MUL_CONST,             18  // Multiply the top value by operand 0.
.equ UMIR_SKIP_ZERO,             19  // Pop and branch when the value is zero.
