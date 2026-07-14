// Darwin ARM64 system calls.
.equ SYS_EXIT,                  1
.equ SYS_FORK,                  2
.equ SYS_READ,                  3
.equ SYS_WRITE,                 4
.equ SYS_OPEN,                  5
.equ SYS_CLOSE,                 6
.equ SYS_WAIT4,                 7
.equ SYS_UNLINK,               10
.equ SYS_CHMOD,                15
.equ SYS_FCNTL,                92
.equ SYS_FLOCK,               131
.equ SYS_LSEEK,               199
.equ SYS_FTRUNCATE,           201
.equ SYS_EXECVE,               59
.equ SYS_MMAP,                197

.equ O_RDONLY,             0x000
.equ O_WRONLY,             0x001
.equ O_RDWR,               0x002
.equ O_CREAT,              0x200
.equ O_TRUNC,              0x400
.equ OUTPUT_OPEN_FLAGS,    0x601
.equ PGO_OPEN_FLAGS,       0x202
.equ PGO_LOCK_EX,               2
.equ PGO_LOCK_UN,               8
.equ SEEK_SET,                  0
.equ F_GETPATH,                50
.equ PROT_READ_WRITE,          3
.equ MAP_PRIVATE_ANON,    0x1002

// Mach-O constants.
.equ MH_MAGIC_64,       0xfeedfacf
.equ CPU_TYPE_ARM64,    0x0100000c
.equ MH_OBJECT,                  1
.equ MH_EXECUTE,                 2
.equ MH_NOUNDEFS,       0x00000001
.equ MH_DYLDLINK,       0x00000004
.equ MH_TWOLEVEL,       0x00000080
.equ MH_PIE,            0x00200000
.equ EXECUTE_FLAGS,     0x00200085
.equ LC_SEGMENT_64,           0x19
.equ LC_SYMTAB,                0x02
.equ LC_DYSYMTAB,              0x0b
.equ LC_LOAD_DYLINKER,         0x0e
.equ LC_UUID,                  0x1b
.equ LC_BUILD_VERSION,         0x32
.equ LC_SOURCE_VERSION,        0x2a
.equ LC_MAIN,           0x80000028
.equ LC_LOAD_DYLIB,            0x0c
.equ LC_CODE_SIGNATURE,        0x1d
.equ LC_DYLD_CHAINED_FIXUPS, 0x80000034
.equ PLATFORM_MACOS,              1
.equ TOOL_LD,                     3
.equ VM_PROT_READ,                1
.equ VM_PROT_WRITE,               2
.equ VM_PROT_EXECUTE,             4
.equ S_ATTR_CODE,        0x80000400
.equ N_EXT_SECT,                0x0f

// ARM64 relocation constants.
.equ ARM64_RELOC_PAGE21,           3
.equ ARM64_RELOC_PAGEOFF12,        4
.equ RELOC_PAGE21_WORD,   0x3d000001
.equ RELOC_PAGEOFF_WORD,  0x4c000001

// Code-signing constants are stored big-endian in the file.
.equ CSMAGIC_CODEDIRECTORY,      0xfade0c02
.equ CSMAGIC_EMBEDDED_SIGNATURE, 0xfade0cc0
.equ CS_SUPPORTSEXECSEG,         0x00020400
.equ CS_ADHOC_LINKER,            0x00020002
.equ CS_EXECSEG_MAIN_BINARY,              1

.equ SOURCE_CAPACITY,      0x01000001
.equ CODE_CAPACITY,        0x07800000
.equ OBJECT_CAPACITY,      0x08000000
.equ VM_PAGE_SIZE,             0x4000
.equ SIGN_PAGE_SIZE,           0x1000
.equ EXECUTABLE_BASE,      0x100000000

.macro LOAD_ADDR reg, symbol
    adrp \reg, \symbol@PAGE
    add  \reg, \reg, \symbol@PAGEOFF
.endm

.macro LOAD_W reg, value
    movz \reg, #((\value) & 0xffff)
    movk \reg, #(((\value) >> 16) & 0xffff), lsl #16
.endm

.macro LOAD_X reg, value
    movz \reg, #((\value) & 0xffff)
    movk \reg, #(((\value) >> 16) & 0xffff), lsl #16
    movk \reg, #(((\value) >> 32) & 0xffff), lsl #32
    movk \reg, #(((\value) >> 48) & 0xffff), lsl #48
.endm
