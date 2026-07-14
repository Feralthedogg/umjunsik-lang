# Windows x86-64 backend limits and PE/COFF constants.
.equ SOURCE_CAPACITY,      0x01000001
.equ CODE_CAPACITY,        0x07800000
.equ OBJECT_CAPACITY,      0x08000000
.equ VM_PAGE_SIZE,             0x1000
.equ F23_TARGET_ABI,              4

.equ COFF_MACHINE_AMD64,     0x8664
.equ COFF_REL_AMD64_REL32,   0x0004
.equ COFF_SCN_CODE_RX,   0x60000020
.equ COFF_SCN_DATA_RW,   0xc0000040
.equ PE_IMAGE_BASE,      0x140000000
.equ PE_SECTION_ALIGN,       0x1000
.equ PE_FILE_ALIGN,           0x0200
