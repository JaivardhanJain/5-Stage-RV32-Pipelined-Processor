/* Linker script: decides where each part of the program goes in memory.

   The SoC has 64 KB of RAM, from 0x0000 to 0xFFFF:

     0x0000   .text   code, with _start first, because the CPU starts at address 0
              .data   variables with a starting value, constants and strings
              .bss    variables that start at 0. start.s clears them
                |
              free
                |
     0x10000  the stack, growing down

   "." means "the current address". It moves up as each section is placed. */

OUTPUT_ARCH(riscv)
ENTRY(_start)

SECTIONS
{
  . = 0x0;
  .text : { *(.text.init) *(.text .text.*) }        /* .text.init is start.s */
  . = ALIGN(16);
  .data : { *(.data .data.* .sdata .sdata.* .rodata .rodata.* .srodata .srodata.*) }

  /* start.s clears whole words from _bss_start to _bss_end, so both must be multiples of 4 */
  . = ALIGN(4);
  _bss_start = .;
  .bss  : { *(.bss .bss.* .sbss .sbss.* COMMON) }
  . = ALIGN(4);
  _bss_end = .;

  /* Just past the end of RAM. A function moves sp down before it stores anything */
  _stack_top = 0x10000;

  /* Nothing stops the stack from growing into .bss while the program runs, so keep 4 KB free */
  ASSERT(_bss_end <= _stack_top - 0x1000, "the program leaves less than 4 KB for the stack")
}
