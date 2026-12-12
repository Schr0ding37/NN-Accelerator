
OUTPUT_ARCH("riscv")
ENTRY(_entry)

SECTIONS
{
    . = 0x80000000;

    .text : ALIGN(16)
    {
        KEEP(*(.text.init))
        *(.text)
        *(.text.*)
    }

    .rodata : ALIGN(16)
    {
        *(.rodata)
        *(.rodata.*)
    }

    .tohost : ALIGN(8)
    {
        KEEP(*(.tohost))
    }

    .fromhost : ALIGN(8)
    {
        KEEP(*(.fromhost))
    }

    .debug_mailbox : ALIGN(16)
    {
        KEEP(*(.debug_mailbox))
    }

    .profile_mailbox : ALIGN(16)
    {
        KEEP(*(.profile_mailbox))
    }


    .data : ALIGN(16)
    {
        *(.data)
        *(.data.*)
    }

    .sdata : ALIGN(16)
    {
        __global_pointer$ = . + 0x800;
        *(.sdata)
        *(.sdata.*)
    }

    .bss (NOLOAD) : ALIGN(16)
    {
        __bss_start = .;

        *(.sbss)
        *(.sbss.*)
        *(.bss)
        *(.bss.*)
        *(COMMON)

        . = ALIGN(8);
        __bss_end = .;
    }

    . = ALIGN(16);
    __image_end = .;

    __stack_top = 0x88000000;

    /DISCARD/ :
    {
        *(.comment)
        *(.note*)
        *(.eh_frame*)
    }
}


