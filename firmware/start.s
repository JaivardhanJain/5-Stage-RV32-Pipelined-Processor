# Startup code: the first instructions the CPU runs after reset.
#
# C code assumes that the stack is ready and that zeroed variables really are 0. Nothing has
# set those up when the CPU comes out of reset, so this file does it and then calls main().
#
# _stack_top, _bss_start and _bss_end are addresses that the linker script (link.ld) defines.

.section .text.init             # link.ld puts this section first, at address 0
.globl _start                   # lets the linker see this label

_start:
        # The stack grows down from the top of RAM. main uses it, so sp must be set first
        la   sp, _stack_top

        # Store 0 to every word from _bss_start up to (not including) _bss_end. The check comes
        # before the first store, because .bss may be empty
        la   t0, _bss_start         # the word to clear next
        la   t1, _bss_end           # where to stop
clear:  bgeu t0, t1, run            # unsigned, because these are addresses
        sw   x0, 0(t0)
        addi t0, t0, 4
        j    clear

run:    call main                   # jumps to main, with the return address in ra

        # main should never return. If it does, wait here, or the CPU would run on into
        # whatever comes after this in memory
stop:   j    stop
