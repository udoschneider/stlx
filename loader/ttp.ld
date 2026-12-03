/* LINUX.TTP: a flat image linked at 0, text (code + read-only data), data,
 * bss in the order GEMDOS lays a program out; tools/mkprg.py turns the ELF
 * into the program file. The entry point must be the first byte of text. */
OUTPUT_ARCH(m68k)
ENTRY(_start)
SECTIONS
{
	. = 0;
	.text : {
		KEEP(*(.text.entry))
		*(.text .text.*)
		*(.rodata .rodata.*)
		. = ALIGN(2);
	}
	.data : {
		*(.data .data.*)
		. = ALIGN(2);
	}
	.bss : {
		*(.bss .bss.*)
		*(COMMON)
		. = ALIGN(4);
	}
	/DISCARD/ : { *(.comment) *(.note*) *(.eh_frame) *(.debug*) }
}
