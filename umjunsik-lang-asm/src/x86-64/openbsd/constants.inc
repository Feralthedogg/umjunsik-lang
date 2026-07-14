# OpenBSD amd64 syscall numbers and backend limits.
.equ SYS_EXIT,                    1
.equ SYS_READ,                    3
.equ SYS_WRITE,                   4
.equ SYS_OPEN,                    5
.equ SYS_CLOSE,                   6
.equ SYS_CHMOD,                  15
.equ SYS_MMAP,                   49
.equ SYS_FLOCK,                 131
.equ SYS_LSEEK,                 166
.equ SYS_FTRUNCATE,            168
.equ SYS_GETCWD,               304

.equ O_RDONLY,               0x000
.equ O_WRONLY,               0x001
.equ O_RDWR,                 0x002
.equ O_CREAT,                0x200
.equ O_TRUNC,                0x400
.equ OUTPUT_OPEN_FLAGS,      0x601
.equ PGO_OPEN_FLAGS,         0x202
.equ PGO_LOCK_EX,                2
.equ PGO_LOCK_UN,                8
.equ SEEK_SET,                   0
.equ PROT_READ_WRITE,            3
.equ MAP_PRIVATE_ANON,       0x1002

.equ SOURCE_CAPACITY,      0x01000001
.equ CODE_CAPACITY,        0x03000000
.equ OBJECT_CAPACITY,      0x04000000
.equ VM_PAGE_SIZE,             0x1000
.equ EXECUTABLE_BASE,        0x400000

# ELF64 constants.
.equ ELFCLASS64,                  2
.equ ELFDATA2LSB,                 1
.equ ELF_OSABI,                  12
.equ EV_CURRENT,                  1
.equ ET_REL,                      1
.equ ET_EXEC,                     2
.equ EM_X86_64,                  62
.equ PT_LOAD,                     1
.equ PT_OPENBSD_SYSCALLS, 0x65a3dbe9
.equ PF_X,                        1
.equ PF_W,                        2
.equ PF_R,                        4
.equ SHT_PROGBITS,                1
.equ SHT_SYMTAB,                  2
.equ SHT_STRTAB,                  3
.equ SHT_RELA,                    4
.equ SHF_WRITE,                   1
.equ SHF_ALLOC,                   2
.equ SHF_EXECINSTR,               4
.equ R_X86_64_PC32,               2
.equ R_X86_64_32,                10

.equ F23_TARGET_ABI,              4
