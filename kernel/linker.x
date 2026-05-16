SECTIONS
{
    . = 0x7Fc000000000;    /* Set location counter to start VA */
    .rodata   ALIGN(0x2000) : { . = (. & ~0xFFF) + 0x1000; *(.rodata) }
    .types    : { *(.types) }
    .eh_frame : { *(.eh_frame) }
    .text     ALIGN(0x2000) : { . = (. & ~0xFFF) + 0x1000; *(.text) }
    .data     ALIGN(0x2000) : { . = (. & ~0xFFF) + 0x1000; *(.data) }
    .noreset  : { *(.noreset) }
    .bss      ALIGN(0x2000) : { . = (. & ~0xFFF) + 0x1000; *(.bss) }
}