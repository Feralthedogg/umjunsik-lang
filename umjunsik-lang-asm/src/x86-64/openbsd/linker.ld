PHDRS
{
    text     PT_LOAD FLAGS(5) FILEHDR PHDRS;
    data     PT_LOAD FLAGS(6);
    note     PT_NOTE FLAGS(4);
    syscalls 0x65a3dbe9 FLAGS(0);
    stack    PT_GNU_STACK FLAGS(6);
}

SECTIONS
{
    . = 0x400000 + SIZEOF_HEADERS;
    .text : ALIGN(16)
    {
        *(.text .text.*)
        *(.rodata .rodata.*)
    } :text

    .note.openbsd.ident : ALIGN(4)
    {
        LONG(8)
        LONG(0)
        LONG(0)
        BYTE(0x4f) BYTE(0x70) BYTE(0x65) BYTE(0x6e)
        BYTE(0x42) BYTE(0x53) BYTE(0x44) BYTE(0x00)
    } :text :note

    . = ALIGN(0x1000);
    .data : ALIGN(8)
    {
        *(.data .data.*)
    } :data
    .bss : ALIGN(16)
    {
        *(.bss .bss.* COMMON)
    } :data

    .openbsd.syscalls 0 : ALIGN(4)
    {
        KEEP(*(.openbsd.syscalls))
    } :syscalls

    /DISCARD/ :
    {
        *(.note.GNU-stack)
        *(.comment)
    }
}
