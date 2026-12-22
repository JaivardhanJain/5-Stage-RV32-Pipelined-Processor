/* Code and data share one image starting at 0. The core has separate
   instruction and data memories, so the testbench loads it into both. */
OUTPUT_ARCH(riscv)
ENTRY(_start)
SECTIONS
{
  . = 0x0;
  .text : { *(.text.init) *(.text .text.*) }
  . = ALIGN(16);
  .data : { *(.data .data.* .rodata .rodata.* .sdata .sdata.*) }
  .bss  : { *(.bss .bss.* .sbss .sbss.*) }
  _end = .;
  ASSERT(_end <= 0x2000, "image does not fit in MEM_BYTES (riscv_tb.sv)")
}
